package com.carvigym.api.config;

import com.carvigym.api.auth.jwt.JwtProvider;
import com.carvigym.api.auth.jwt.TokenRevocationService;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.organization.entity.OrganizationRole;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import io.jsonwebtoken.Claims;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.messaging.Message;
import org.springframework.messaging.MessageChannel;
import org.springframework.messaging.MessagingException;
import org.springframework.messaging.simp.config.ChannelRegistration;
import org.springframework.messaging.simp.config.MessageBrokerRegistry;
import org.springframework.messaging.simp.stomp.StompCommand;
import org.springframework.messaging.simp.stomp.StompHeaderAccessor;
import org.springframework.messaging.support.ChannelInterceptor;
import org.springframework.messaging.support.MessageHeaderAccessor;
import org.springframework.scheduling.concurrent.ThreadPoolTaskScheduler;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.config.annotation.EnableWebSocketMessageBroker;
import org.springframework.web.socket.config.annotation.StompEndpointRegistry;
import org.springframework.web.socket.config.annotation.WebSocketMessageBrokerConfigurer;
import org.springframework.web.socket.config.annotation.WebSocketTransportRegistration;
import org.springframework.web.socket.handler.WebSocketHandlerDecorator;

import java.time.Instant;
import java.util.Collections;
import java.util.Date;
import java.util.EnumSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

@Configuration
@EnableWebSocketMessageBroker
@RequiredArgsConstructor
public class WebSocketConfig implements WebSocketMessageBrokerConfigurer {

    private static final Pattern TOPIC_PATTERN =
            Pattern.compile("^/topic/(live|org)/([1-9][0-9]*)(/(public|staff))?$");
    private static final Set<String> ALLOWED_SEND_DESTINATIONS = Set.of("/app/chat.send");
    private static final Set<OrganizationRole> STAFF_ROLES =
            EnumSet.of(OrganizationRole.OWNER, OrganizationRole.ADMIN, OrganizationRole.COACH);

    private static final int MAX_STOMP_FRAMES_PER_MINUTE = 20;
    private static final long STOMP_WINDOW_MS = 60_000L;
    private static final int MAX_TRACKED_SESSIONS = 20_000;

    private final JwtProvider jwtProvider;
    private final TokenRevocationService tokenRevocationService;
    private final UserRepository userRepository;
    private final FriendshipRepository friendshipRepository;
    private final OrganizationMemberRepository organizationMemberRepository;
    private final WebSocketSessionRegistry sessionRegistry;

    private final ConcurrentHashMap<String, SessionRateWindow> sessionRateWindows = new ConcurrentHashMap<>();

    @org.springframework.beans.factory.annotation.Autowired
    private org.springframework.core.env.Environment environment;

    @Value("${cors.allowed-origins}")
    private List<String> allowedOrigins;

    @Bean("webSocketHeartbeatScheduler")
    public ThreadPoolTaskScheduler webSocketHeartbeatScheduler() {
        ThreadPoolTaskScheduler scheduler = new ThreadPoolTaskScheduler();
        scheduler.setPoolSize(4);
        scheduler.setThreadNamePrefix("ws-heartbeat-");
        return scheduler;
    }

    @Override
    public void configureMessageBroker(MessageBrokerRegistry config) {
        config.enableSimpleBroker("/topic", "/queue")
                .setHeartbeatValue(new long[]{10000, 10000})
                .setTaskScheduler(webSocketHeartbeatScheduler());
        config.setApplicationDestinationPrefixes("/app");
        config.setUserDestinationPrefix("/user");
    }

    @Override
    public void registerStompEndpoints(StompEndpointRegistry registry) {
        CorsConfig.validateAllowedOrigins(allowedOrigins, environment);
        String[] origins = allowedOrigins.toArray(String[]::new);
        registry.addEndpoint("/ws").setAllowedOriginPatterns(origins);
    }

    @Override
    public void configureWebSocketTransport(WebSocketTransportRegistration registration) {
        registration
                .setMessageSizeLimit(16 * 1024)
                .setSendBufferSizeLimit(256 * 1024)
                .setSendTimeLimit(15 * 1000)
                .addDecoratorFactory(handler -> new WebSocketHandlerDecorator(handler) {
                    @Override
                    public void afterConnectionEstablished(WebSocketSession session) throws Exception {
                        sessionRegistry.registerTransportSession(session);
                        super.afterConnectionEstablished(session);
                    }

                    @Override
                    public void afterConnectionClosed(WebSocketSession session, CloseStatus closeStatus) throws Exception {
                        sessionRegistry.unregisterTransportSession(session.getId());
                        sessionRateWindows.remove(session.getId());
                        super.afterConnectionClosed(session, closeStatus);
                    }
                });
    }

    @Override
    public void configureClientInboundChannel(ChannelRegistration registration) {
        registration.interceptors(new ChannelInterceptor() {
            @Override
            public Message<?> preSend(Message<?> message, MessageChannel channel) {
                StompHeaderAccessor accessor =
                        MessageHeaderAccessor.getAccessor(message, StompHeaderAccessor.class);
                if (accessor == null) {
                    return message;
                }
                StompCommand command = accessor.getCommand();
                if (command == null) {
                    return message;
                }
                if (StompCommand.CONNECT.equals(command) || StompCommand.STOMP.equals(command)) {
                    authenticateConnect(accessor);
                    return message;
                }
                if (StompCommand.DISCONNECT.equals(command)) {
                    String sid = accessor.getSessionId();
                    if (sid != null) {
                        sessionRateWindows.remove(sid);
                    }
                    return message;
                }
                if (accessor.getUser() == null) {
                    throw new MessagingException("Token requerido");
                }
                if (StompCommand.SUBSCRIBE.equals(command)) {
                    enforceSessionRateLimit(accessor);
                    validateSubscription(accessor);
                } else if (StompCommand.SEND.equals(command)) {
                    enforceSessionRateLimit(accessor);
                    validateSend(accessor);
                }
                return message;
            }
        });
    }

    private void authenticateConnect(StompHeaderAccessor accessor) {
        String header = accessor.getFirstNativeHeader("Authorization");
        if (header == null || !header.startsWith("Bearer ")) {
            throw new MessagingException("Token requerido");
        }
        String token = header.substring(7);
        Claims claims = jwtProvider.parseClaims(token)
                .orElseThrow(() -> new MessagingException("Token inválido"));
        if (!"access".equals(claims.get("type", String.class))) {
            throw new MessagingException("Token inválido");
        }
        String jti = claims.getId();
        if (jti == null || jti.isBlank() || tokenRevocationService.isRevoked(jti)) {
            throw new MessagingException("Token revocado o inválido");
        }
        String userIdStr = claims.getSubject();
        Long userId;
        try {
            userId = Long.parseLong(userIdStr);
        } catch (NumberFormatException e) {
            throw new MessagingException("Token inválido");
        }
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new MessagingException("Usuario no encontrado"));
        int currentVersion = user.getTokenVersion() == null ? 0 : user.getTokenVersion();
        int tokenVersion = jwtProvider.extractTokenVersion(claims);
        if (tokenVersion != currentVersion) {
            throw new MessagingException("Sesión revocada");
        }

        accessor.setUser(new UsernamePasswordAuthenticationToken(userIdStr, null, Collections.emptyList()));
        Date exp = claims.getExpiration();
        Instant expiresAt = exp != null ? exp.toInstant() : Instant.now().plusSeconds(900);
        sessionRegistry.bindAuthenticatedSession(accessor.getSessionId(), userId, expiresAt, jti, tokenVersion);
    }

    private void enforceSessionRateLimit(StompHeaderAccessor accessor) {
        String sessionId = accessor.getSessionId();
        if (sessionId == null || sessionId.isBlank()) {
            return;
        }
        long now = System.currentTimeMillis();
        if (sessionRateWindows.size() >= MAX_TRACKED_SESSIONS) {
            sessionRateWindows.entrySet().removeIf(e -> now - e.getValue().windowStartMs > STOMP_WINDOW_MS * 2);
        }
        SessionRateWindow window = sessionRateWindows.computeIfAbsent(sessionId, k -> new SessionRateWindow(now));
        synchronized (window) {
            if (now - window.windowStartMs >= STOMP_WINDOW_MS) {
                window.windowStartMs = now;
                window.count = 0;
            }
            window.count++;
            if (window.count > MAX_STOMP_FRAMES_PER_MINUTE) {
                throw new MessagingException("Límite de mensajes WebSocket excedido");
            }
        }
    }

    private void validateSubscription(StompHeaderAccessor accessor) {
        String destination = accessor.getDestination();
        if (destination == null || destination.contains("*") || destination.contains("?") || destination.contains("..")) {
            throw new MessagingException("Destino no permitido");
        }
        if ("/user/queue/messages".equals(destination) || "/topic/boss".equals(destination)) {
            return;
        }

        Matcher matcher = TOPIC_PATTERN.matcher(destination);
        if (!matcher.matches()) {
            throw new MessagingException("Suscripción no permitida");
        }

        String channelType = matcher.group(1);
        Long targetId;
        try {
            targetId = Long.valueOf(matcher.group(2));
        } catch (NumberFormatException e) {
            throw new MessagingException("Destino no válido");
        }
        String scopeSuffix = matcher.group(4); // null, "public", or "staff"
        Long viewerId = Long.valueOf(accessor.getUser().getName());

        if ("live".equals(channelType)) {
            if (scopeSuffix != null) {
                throw new MessagingException("Suscripción no permitida");
            }
            if (!viewerId.equals(targetId) && !friendshipRepository.areFriends(viewerId, targetId)) {
                throw new MessagingException("Solo tus amigos pueden ver tu entreno en directo");
            }
            return;
        }

        if ("org".equals(channelType)) {
            if ("public".equals(scopeSuffix)) {
                if (!organizationMemberRepository.existsByOrganizationIdAndUserId(targetId, viewerId)) {
                    throw new MessagingException("Solo los miembros activos de esta organización pueden suscribirse");
                }
                return;
            }
            // Both /topic/org/{id} (legacy staff feed with check-in PII) and /topic/org/{id}/staff require active staff role
            if (!organizationMemberRepository.existsActiveStaff(targetId, viewerId, STAFF_ROLES)) {
                throw new MessagingException("Solo el personal activo de la organización puede suscribirse a eventos de staff");
            }
            return;
        }

        throw new MessagingException("Suscripción no permitida");
    }

    private void validateSend(StompHeaderAccessor accessor) {
        String destination = accessor.getDestination();
        if (destination == null || !ALLOWED_SEND_DESTINATIONS.contains(destination)) {
            throw new MessagingException("Destino de envío no permitido");
        }
    }

    private static final class SessionRateWindow {
        long windowStartMs;
        int count;

        SessionRateWindow(long windowStartMs) {
            this.windowStartMs = windowStartMs;
            this.count = 0;
        }
    }
}
