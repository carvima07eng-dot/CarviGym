package com.carvigym.api.config;

import com.carvigym.api.auth.jwt.JwtProvider;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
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
import org.springframework.web.socket.config.annotation.EnableWebSocketMessageBroker;
import org.springframework.web.socket.config.annotation.StompEndpointRegistry;
import org.springframework.web.socket.config.annotation.WebSocketMessageBrokerConfigurer;

import java.util.Collections;
import java.util.List;

@Configuration
@EnableWebSocketMessageBroker
@RequiredArgsConstructor
public class WebSocketConfig implements WebSocketMessageBrokerConfigurer {

    private final JwtProvider jwtProvider;
    private final FriendshipRepository friendshipRepository;
    private final OrganizationMemberRepository organizationMemberRepository;

    @Value("${cors.allowed-origins}")
    private List<String> allowedOrigins;

    @Bean("webSocketHeartbeatScheduler")
    public ThreadPoolTaskScheduler webSocketHeartbeatScheduler() {
        ThreadPoolTaskScheduler scheduler = new ThreadPoolTaskScheduler();
        scheduler.setPoolSize(2);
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
        String[] origins = allowedOrigins.toArray(String[]::new);
        registry.addEndpoint("/ws").setAllowedOriginPatterns(origins);
        registry.addEndpoint("/ws-sockjs").setAllowedOriginPatterns(origins).withSockJS();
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
                if (StompCommand.CONNECT.equals(command)) {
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
                    String userId = claims.getSubject();
                    try {
                        Long.parseLong(userId);
                    } catch (NumberFormatException e) {
                        throw new MessagingException("Token inválido");
                    }
                    accessor.setUser(new UsernamePasswordAuthenticationToken(userId, null, Collections.emptyList()));
                } else if (StompCommand.SUBSCRIBE.equals(command)) {
                    validateSubscription(accessor);
                } else if (StompCommand.SEND.equals(command)) {
                    validateSend(accessor);
                }
                return message;
            }
        });
    }

    private void validateSubscription(StompHeaderAccessor accessor) {
        if (accessor.getUser() == null) {
            throw new MessagingException("Token requerido");
        }
        String destination = accessor.getDestination();
        if (destination == null || destination.contains("*") || destination.contains("?") || destination.contains("..")) {
            throw new MessagingException("Destino no permitido");
        }
        if ("/user/queue/messages".equals(destination) || "/topic/boss".equals(destination)) {
            return;
        }
        if (destination.startsWith("/topic/live/")) {
            Long viewerId = Long.valueOf(accessor.getUser().getName());
            Long userId;
            try {
                userId = Long.valueOf(destination.substring("/topic/live/".length()));
            } catch (NumberFormatException e) {
                throw new MessagingException("Destino no válido");
            }
            if (!viewerId.equals(userId) && !friendshipRepository.areFriends(viewerId, userId)) {
                throw new MessagingException("Solo tus amigos pueden ver tu entreno en directo");
            }
            return;
        }
        if (destination.startsWith("/topic/org/")) {
            Long viewerId = Long.valueOf(accessor.getUser().getName());
            Long orgId;
            try {
                orgId = Long.valueOf(destination.substring("/topic/org/".length()));
            } catch (NumberFormatException e) {
                throw new MessagingException("Destino de organización no válido");
            }
            if (!organizationMemberRepository.existsByOrganizationIdAndUserId(orgId, viewerId)) {
                throw new MessagingException("Solo los miembros de esta organización pueden suscribirse a sus eventos");
            }
            return;
        }
        throw new MessagingException("Suscripción no permitida");
    }

    private void validateSend(StompHeaderAccessor accessor) {
        if (accessor.getUser() == null) {
            throw new MessagingException("Token requerido");
        }
        String destination = accessor.getDestination();
        if (destination == null || !destination.startsWith("/app/")) {
            throw new MessagingException("Solo se pueden enviar mensajes a destinos de aplicación");
        }
    }
}
