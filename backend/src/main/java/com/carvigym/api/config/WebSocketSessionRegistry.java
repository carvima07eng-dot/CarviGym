package com.carvigym.api.config;

import com.carvigym.api.auth.jwt.TokenRevocationService;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.WebSocketSession;

import java.io.IOException;
import java.time.Duration;
import java.time.Instant;
import java.util.Comparator;
import java.util.List;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

/**
 * Tracks live WebSocket transport sessions alongside their authenticated user, token expiry,
 * JTI, and tokenVersion so sessions can be capped (max 5/user) and forcibly closed with code 4401
 * on logout, logout-all, password change, unauthenticated idle timeout, or token expiry.
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class WebSocketSessionRegistry {

    public static final int MAX_SESSIONS_PER_USER = 5;
    private static final int MAX_TOTAL_SESSIONS = 20_000;
    private static final Duration UNAUTHENTICATED_HANDSHAKE_TIMEOUT = Duration.ofSeconds(30);
    public static final CloseStatus CLOSE_UNAUTHORIZED = new CloseStatus(4401, "Session revoked or expired");
    public static final CloseStatus CLOSE_SESSION_LIMIT = new CloseStatus(4401, "Session limit exceeded");

    private final TokenRevocationService tokenRevocationService;
    private final ConcurrentHashMap<String, TrackedSession> sessions = new ConcurrentHashMap<>();
    private final AtomicLong connectionSequence = new AtomicLong(0);

    public void registerTransportSession(WebSocketSession session) {
        if (session == null || session.getId() == null) return;
        if (sessions.size() >= MAX_TOTAL_SESSIONS) {
            sweepExpiredSessions();
            if (sessions.size() >= MAX_TOTAL_SESSIONS) {
                try {
                    session.close(CLOSE_SESSION_LIMIT);
                } catch (IOException ignored) {
                }
                return;
            }
        }
        sessions.put(session.getId(), new TrackedSession(session, connectionSequence.incrementAndGet(), Instant.now()));
    }

    public void unregisterTransportSession(String sessionId) {
        if (sessionId == null) return;
        sessions.remove(sessionId);
    }

    public void bindAuthenticatedSession(String sessionId,
                                         Long userId,
                                         Instant tokenExpiresAt,
                                         String tokenJti,
                                         int tokenVersion) {
        if (sessionId == null || userId == null) return;
        TrackedSession tracked = sessions.get(sessionId);
        if (tracked != null) {
            tracked.bind(userId, tokenExpiresAt, tokenJti, tokenVersion);
        }
        enforceSessionLimit(userId, sessionId);
    }

    public boolean hasActiveSessions(Long userId) {
        return hasActiveSessionsExcludingJti(userId, null);
    }

    public boolean hasActiveSessionsExcludingJti(Long userId, String excludedJti) {
        if (userId == null) return false;
        for (TrackedSession tracked : sessions.values()) {
            if (userId.equals(tracked.userId) && tracked.session.isOpen()) {
                if (excludedJti == null || !excludedJti.equals(tracked.tokenJti)) {
                    return true;
                }
            }
        }
        return false;
    }

    public void closeUserSessions(Long userId) {
        if (userId == null) return;
        for (TrackedSession tracked : sessions.values()) {
            if (userId.equals(tracked.userId)) {
                closeQuietly(tracked, CLOSE_UNAUTHORIZED);
            }
        }
    }

    public void closeSessionsByJti(String jti) {
        if (jti == null || jti.isBlank()) return;
        for (TrackedSession tracked : sessions.values()) {
            if (jti.equals(tracked.tokenJti)) {
                closeQuietly(tracked, CLOSE_UNAUTHORIZED);
            }
        }
    }

    @Scheduled(fixedDelay = 60_000)
    public void sweepExpiredSessions() {
        Instant now = Instant.now();
        for (TrackedSession tracked : sessions.values()) {
            if (!tracked.session.isOpen()) {
                sessions.remove(tracked.session.getId());
                continue;
            }
            boolean unauthenticatedTimeout = tracked.userId == null
                    && now.isAfter(tracked.connectedAt.plus(UNAUTHENTICATED_HANDSHAKE_TIMEOUT));
            boolean expired = tracked.tokenExpiresAt != null && now.isAfter(tracked.tokenExpiresAt);
            boolean revoked = tracked.tokenJti != null && tokenRevocationService.isRevoked(tracked.tokenJti);
            if (unauthenticatedTimeout || expired || revoked) {
                closeQuietly(tracked, CLOSE_UNAUTHORIZED);
            }
        }
    }

    private void enforceSessionLimit(Long userId, String keepSessionId) {
        List<TrackedSession> userSessions = sessions.values().stream()
                .filter(t -> userId.equals(t.userId) && t.session.isOpen())
                .sorted(Comparator.comparingLong(t -> t.sequence))
                .toList();
        int overflow = userSessions.size() - MAX_SESSIONS_PER_USER;
        if (overflow <= 0) return;

        int closed = 0;
        for (TrackedSession candidate : userSessions) {
            if (closed >= overflow) break;
            if (keepSessionId.equals(candidate.session.getId())) continue;
            closeQuietly(candidate, CLOSE_SESSION_LIMIT);
            closed++;
        }
    }

    private void closeQuietly(TrackedSession tracked, CloseStatus status) {
        sessions.remove(tracked.session.getId());
        if (tracked.session.isOpen()) {
            try {
                tracked.session.close(status);
            } catch (IOException e) {
                log.debug("No se pudo cerrar la sesión WebSocket {}: {}", tracked.session.getId(), e.getMessage());
            }
        }
    }

    private static final class TrackedSession {
        final WebSocketSession session;
        final long sequence;
        final Instant connectedAt;
        volatile Long userId;
        volatile Instant tokenExpiresAt;
        volatile String tokenJti;
        volatile int tokenVersion;

        TrackedSession(WebSocketSession session, long sequence, Instant connectedAt) {
            this.session = session;
            this.sequence = sequence;
            this.connectedAt = connectedAt;
        }

        void bind(Long userId, Instant tokenExpiresAt, String tokenJti, int tokenVersion) {
            this.userId = userId;
            this.tokenExpiresAt = tokenExpiresAt;
            this.tokenJti = tokenJti;
            this.tokenVersion = tokenVersion;
        }
    }
}
