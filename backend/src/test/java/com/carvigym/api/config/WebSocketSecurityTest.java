package com.carvigym.api.config;

import com.carvigym.api.auth.jwt.JwtProvider;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import io.jsonwebtoken.Claims;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.messaging.Message;
import org.springframework.messaging.MessageChannel;
import org.springframework.messaging.MessagingException;
import org.springframework.messaging.simp.config.ChannelRegistration;
import org.springframework.messaging.simp.stomp.StompCommand;
import org.springframework.messaging.simp.stomp.StompHeaderAccessor;
import org.springframework.messaging.support.ChannelInterceptor;
import org.springframework.messaging.support.MessageBuilder;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;

import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class WebSocketSecurityTest {

    private JwtProvider jwtProvider;
    private FriendshipRepository friendshipRepository;
    private OrganizationMemberRepository organizationMemberRepository;
    private ChannelInterceptor interceptor;
    private MessageChannel channel;

    @BeforeEach
    void setUp() {
        jwtProvider = mock(JwtProvider.class);
        friendshipRepository = mock(FriendshipRepository.class);
        organizationMemberRepository = mock(OrganizationMemberRepository.class);
        channel = mock(MessageChannel.class);

        WebSocketConfig config = new WebSocketConfig(jwtProvider, friendshipRepository, organizationMemberRepository);
        CapturingRegistration registration = new CapturingRegistration();
        config.configureClientInboundChannel(registration);
        interceptor = registration.captured;
        assertNotNull(interceptor);
    }

    @Test
    void subscribeAllowsOwnMessageQueueFriendLiveTopicAndMemberOrgTopic() {
        when(friendshipRepository.areFriends(1L, 2L)).thenReturn(true);
        when(organizationMemberRepository.existsByOrganizationIdAndUserId(10L, 1L)).thenReturn(true);

        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/user/queue/messages", "1"), channel));
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/boss", "1"), channel));
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/live/1", "1"), channel));
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/live/2", "1"), channel));
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/10", "1"), channel));
    }

    @Test
    void subscribeRejectsNonFriendNonMemberOrgWildcardsAndOtherUsersQueues() {
        when(friendshipRepository.areFriends(1L, 3L)).thenReturn(false);
        when(organizationMemberRepository.existsByOrganizationIdAndUserId(99L, 1L)).thenReturn(false);

        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/boss", null), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/live/3", "1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/live/*", "1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/99", "1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/abc", "1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/*", "1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/10", null), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/user/2/queue/messages", "1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/queue/messages", "1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/user/queue/messages", null), channel));
    }

    @Test
    void sendOnlyAllowsAuthenticatedAppDestinations() {
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SEND, "/app/chat.send", "1"), channel));

        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SEND, "/topic/live/1", "1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SEND, "/user/2/queue/messages", "1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SEND, "/app/chat.send", null), channel));
    }

    @Test
    void connectValidatesAccessClaimsAndRejectsRefreshOrMissingHeader() {
        Claims refreshClaims = mock(Claims.class);
        when(refreshClaims.get("type", String.class)).thenReturn("refresh");
        when(jwtProvider.parseClaims("refresh-tok")).thenReturn(Optional.of(refreshClaims));

        Claims accessClaims = mock(Claims.class);
        when(accessClaims.get("type", String.class)).thenReturn("access");
        when(accessClaims.getSubject()).thenReturn("42");
        when(jwtProvider.parseClaims("access-tok")).thenReturn(Optional.of(accessClaims));

        StompHeaderAccessor noHeader = StompHeaderAccessor.create(StompCommand.CONNECT);
        noHeader.setLeaveMutable(true);
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(MessageBuilder.createMessage(new byte[0], noHeader.getMessageHeaders()), channel));

        StompHeaderAccessor refreshHeader = StompHeaderAccessor.create(StompCommand.CONNECT);
        refreshHeader.addNativeHeader("Authorization", "Bearer refresh-tok");
        refreshHeader.setLeaveMutable(true);
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(MessageBuilder.createMessage(new byte[0], refreshHeader.getMessageHeaders()), channel));

        StompHeaderAccessor validHeader = StompHeaderAccessor.create(StompCommand.CONNECT);
        validHeader.addNativeHeader("Authorization", "Bearer access-tok");
        validHeader.setLeaveMutable(true);
        Message<?> result = interceptor.preSend(MessageBuilder.createMessage(new byte[0], validHeader.getMessageHeaders()), channel);
        assertNotNull(result);
        assertEquals("42", validHeader.getUser().getName());
    }

    private Message<byte[]> stompMessage(StompCommand command, String destination, String principalName) {
        StompHeaderAccessor accessor = StompHeaderAccessor.create(command);
        accessor.setDestination(destination);
        if (principalName != null) {
            accessor.setUser(new UsernamePasswordAuthenticationToken(principalName, null, List.of()));
        }
        accessor.setLeaveMutable(true);
        return MessageBuilder.createMessage(new byte[0], accessor.getMessageHeaders());
    }

    private static final class CapturingRegistration extends ChannelRegistration {
        ChannelInterceptor captured;

        @Override
        public ChannelRegistration interceptors(ChannelInterceptor... interceptors) {
            this.captured = interceptors[0];
            return this;
        }
    }
}
