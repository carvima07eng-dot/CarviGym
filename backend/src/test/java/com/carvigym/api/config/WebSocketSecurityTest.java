package com.carvigym.api.config;

import com.carvigym.api.auth.jwt.JwtProvider;
import com.carvigym.api.auth.jwt.TokenRevocationService;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.organization.entity.OrganizationRole;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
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

import java.util.Date;
import java.util.EnumSet;
import java.util.List;
import java.util.Optional;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class WebSocketSecurityTest {

    private static final Set<OrganizationRole> STAFF_ROLES =
            EnumSet.of(OrganizationRole.OWNER, OrganizationRole.ADMIN, OrganizationRole.COACH);

    private JwtProvider jwtProvider;
    private TokenRevocationService tokenRevocationService;
    private UserRepository userRepository;
    private FriendshipRepository friendshipRepository;
    private OrganizationMemberRepository organizationMemberRepository;
    private WebSocketSessionRegistry sessionRegistry;
    private ChannelInterceptor interceptor;
    private MessageChannel channel;

    @BeforeEach
    void setUp() {
        jwtProvider = mock(JwtProvider.class);
        tokenRevocationService = new TokenRevocationService();
        userRepository = mock(UserRepository.class);
        friendshipRepository = mock(FriendshipRepository.class);
        organizationMemberRepository = mock(OrganizationMemberRepository.class);
        sessionRegistry = new WebSocketSessionRegistry(tokenRevocationService);
        channel = mock(MessageChannel.class);

        WebSocketConfig config = new WebSocketConfig(
                jwtProvider,
                tokenRevocationService,
                userRepository,
                friendshipRepository,
                organizationMemberRepository,
                sessionRegistry);
        CapturingRegistration registration = new CapturingRegistration();
        config.configureClientInboundChannel(registration);
        interceptor = registration.captured;
        assertNotNull(interceptor);
    }

    @Test
    void subscribeEnforcesStaffOnlyForOrgStaffFeedAndMemberOnlyForOrgPublicFeed() {
        when(friendshipRepository.areFriends(1L, 2L)).thenReturn(true);
        when(organizationMemberRepository.existsByOrganizationIdAndUserId(10L, 1L)).thenReturn(true);
        when(organizationMemberRepository.existsActiveStaff(10L, 1L, STAFF_ROLES)).thenReturn(false);
        when(organizationMemberRepository.existsActiveStaff(10L, 9L, STAFF_ROLES)).thenReturn(true);

        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/user/queue/messages", "1", "s1"), channel));
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/boss", "1", "s1"), channel));
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/live/1", "1", "s1"), channel));
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/live/2", "1", "s1"), channel));

        // Regular member CAN subscribe to /topic/org/10/public, but CANNOT subscribe to /topic/org/10 or /topic/org/10/staff (blocks check-in PII stalking!)
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/10/public", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/10", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/10/staff", "1", "s1"), channel));

        // Active staff CAN subscribe to /topic/org/10 and /topic/org/10/staff
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/10", "9", "s2"), channel));
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/10/staff", "9", "s2"), channel));
    }

    @Test
    void subscribeRejectsNonFriendNonMemberWildcardsLeadingZerosAndOtherUsersQueues() {
        when(friendshipRepository.areFriends(1L, 3L)).thenReturn(false);
        when(organizationMemberRepository.existsByOrganizationIdAndUserId(99L, 1L)).thenReturn(false);
        when(organizationMemberRepository.existsActiveStaff(99L, 1L, STAFF_ROLES)).thenReturn(false);

        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/boss", null, "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/live/3", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/live/01", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/live/*", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/99/public", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/99/staff", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/abc", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/*", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/topic/org/10/admin", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/user/2/queue/messages", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/queue/messages", "1", "s1"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SUBSCRIBE, "/user/queue/messages", null, "s1"), channel));
    }

    @Test
    void sendOnlyAllowsExactChatAllowlistAndEnforcesPerSessionRateLimit() {
        assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SEND, "/app/chat.send", "1", "s-send"), channel));

        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SEND, "/app/other.endpoint", "1", "s-send"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SEND, "/topic/live/1", "1", "s-send"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SEND, "/user/2/queue/messages", "1", "s-send"), channel));
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SEND, "/app/chat.send", null, "s-send"), channel));

        // Per-session rate limit: 20 frames/min allowed, 21st rejected
        for (int i = 0; i < 20; i++) {
            assertDoesNotThrow(() -> interceptor.preSend(stompMessage(StompCommand.SEND, "/app/chat.send", "1", "s-rate"), channel));
        }
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(stompMessage(StompCommand.SEND, "/app/chat.send", "1", "s-rate"), channel));
    }

    @Test
    void connectAndStomp12ValidateTokenVersionRevokedJtiAndRejectRefreshOrMissingHeader() {
        User user42 = User.builder().id(42L).username("u42").email("u42@t.com").passwordHash("x").tokenVersion(2).build();
        when(userRepository.findById(42L)).thenReturn(Optional.of(user42));

        Claims refreshClaims = mock(Claims.class);
        when(refreshClaims.get("type", String.class)).thenReturn("refresh");
        when(jwtProvider.parseClaims("refresh-tok")).thenReturn(Optional.of(refreshClaims));

        Claims staleVerClaims = mock(Claims.class);
        when(staleVerClaims.get("type", String.class)).thenReturn("access");
        when(staleVerClaims.getId()).thenReturn("jti-stale");
        when(staleVerClaims.getSubject()).thenReturn("42");
        when(jwtProvider.parseClaims("stale-ver-tok")).thenReturn(Optional.of(staleVerClaims));
        when(jwtProvider.extractTokenVersion(staleVerClaims)).thenReturn(1);

        Claims revokedClaims = mock(Claims.class);
        when(revokedClaims.get("type", String.class)).thenReturn("access");
        when(revokedClaims.getId()).thenReturn("jti-revoked");
        when(revokedClaims.getSubject()).thenReturn("42");
        when(jwtProvider.parseClaims("revoked-tok")).thenReturn(Optional.of(revokedClaims));
        when(jwtProvider.extractTokenVersion(revokedClaims)).thenReturn(2);
        tokenRevocationService.revoke("jti-revoked", new Date(System.currentTimeMillis() + 60_000).toInstant());

        Claims validClaims = mock(Claims.class);
        when(validClaims.get("type", String.class)).thenReturn("access");
        when(validClaims.getId()).thenReturn("jti-valid");
        when(validClaims.getSubject()).thenReturn("42");
        when(validClaims.getExpiration()).thenReturn(new Date(System.currentTimeMillis() + 60_000));
        when(jwtProvider.parseClaims("access-tok")).thenReturn(Optional.of(validClaims));
        when(jwtProvider.extractTokenVersion(validClaims)).thenReturn(2);

        // Missing header
        StompHeaderAccessor noHeader = StompHeaderAccessor.create(StompCommand.CONNECT);
        noHeader.setLeaveMutable(true);
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(MessageBuilder.createMessage(new byte[0], noHeader.getMessageHeaders()), channel));

        // Refresh token rejected
        StompHeaderAccessor refreshHeader = StompHeaderAccessor.create(StompCommand.CONNECT);
        refreshHeader.addNativeHeader("Authorization", "Bearer refresh-tok");
        refreshHeader.setLeaveMutable(true);
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(MessageBuilder.createMessage(new byte[0], refreshHeader.getMessageHeaders()), channel));

        // Stale tokenVersion rejected
        StompHeaderAccessor staleHeader = StompHeaderAccessor.create(StompCommand.CONNECT);
        staleHeader.addNativeHeader("Authorization", "Bearer stale-ver-tok");
        staleHeader.setLeaveMutable(true);
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(MessageBuilder.createMessage(new byte[0], staleHeader.getMessageHeaders()), channel));

        // Revoked jti rejected (even on STOMP 1.2 frame!)
        StompHeaderAccessor revokedHeader = StompHeaderAccessor.create(StompCommand.STOMP);
        revokedHeader.addNativeHeader("Authorization", "Bearer revoked-tok");
        revokedHeader.setLeaveMutable(true);
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(MessageBuilder.createMessage(new byte[0], revokedHeader.getMessageHeaders()), channel));

        // Valid STOMP 1.2 frame authenticates cleanly
        StompHeaderAccessor validStomp12 = StompHeaderAccessor.create(StompCommand.STOMP);
        validStomp12.setSessionId("ws-42");
        validStomp12.addNativeHeader("Authorization", "Bearer access-tok");
        validStomp12.setLeaveMutable(true);
        Message<?> result = interceptor.preSend(MessageBuilder.createMessage(new byte[0], validStomp12.getMessageHeaders()), channel);
        assertNotNull(result);
        assertEquals("42", validStomp12.getUser().getName());

        // Unauthenticated non-DISCONNECT frame rejected, DISCONNECT allowed
        StompHeaderAccessor unauthUnsub = StompHeaderAccessor.create(StompCommand.UNSUBSCRIBE);
        unauthUnsub.setLeaveMutable(true);
        assertThrows(MessagingException.class,
                () -> interceptor.preSend(MessageBuilder.createMessage(new byte[0], unauthUnsub.getMessageHeaders()), channel));

        StompHeaderAccessor disconnect = StompHeaderAccessor.create(StompCommand.DISCONNECT);
        disconnect.setSessionId("ws-42");
        disconnect.setLeaveMutable(true);
        assertDoesNotThrow(() -> interceptor.preSend(MessageBuilder.createMessage(new byte[0], disconnect.getMessageHeaders()), channel));
    }

    private Message<byte[]> stompMessage(StompCommand command, String destination, String principalName, String sessionId) {
        StompHeaderAccessor accessor = StompHeaderAccessor.create(command);
        accessor.setDestination(destination);
        accessor.setSessionId(sessionId);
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
