package com.carvigym.api.config;

import com.carvigym.api.auth.jwt.JwtProvider;
import com.carvigym.api.friends.repository.FriendshipRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Value;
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

    @Value("${cors.allowed-origins}")
    private List<String> allowedOrigins;

    @Override
    public void configureMessageBroker(MessageBrokerRegistry config) {
        config.enableSimpleBroker("/topic", "/queue");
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
                if (accessor != null && StompCommand.CONNECT.equals(accessor.getCommand())) {
                    String header = accessor.getFirstNativeHeader("Authorization");
                    if (header == null || !header.startsWith("Bearer ")) {
                        throw new MessagingException("Token requerido");
                    }
                    String token = header.substring(7);
                    if (!jwtProvider.validateToken(token) || !"access".equals(jwtProvider.getTokenType(token))) {
                        throw new MessagingException("Token inválido");
                    }
                    // Principal name = userId, so convertAndSendToUser(userId, ...) routes correctly
                    String userId = jwtProvider.getUserIdFromToken(token).toString();
                    accessor.setUser(new UsernamePasswordAuthenticationToken(userId, null, Collections.emptyList()));
                }
                if (accessor != null && StompCommand.SUBSCRIBE.equals(accessor.getCommand())) {
                    checkLiveSubscription(accessor);
                }
                return message;
            }
        });
    }

    private void checkLiveSubscription(StompHeaderAccessor accessor) {
        String destination = accessor.getDestination();
        if (destination == null || !destination.startsWith("/topic/live/")) {
            return;
        }
        if (accessor.getUser() == null) {
            throw new MessagingException("Token requerido");
        }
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
    }
}
