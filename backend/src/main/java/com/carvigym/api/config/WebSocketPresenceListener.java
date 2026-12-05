package com.carvigym.api.config;

import com.carvigym.api.user.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.socket.messaging.SessionConnectedEvent;
import org.springframework.web.socket.messaging.SessionDisconnectEvent;

import java.security.Principal;
import java.time.LocalDateTime;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Tracks online presence and lastSeen timestamps from authenticated STOMP WebSocket sessions.
 * Uses striped per-user synchronization around both the session counter transition and the DB write
 * so concurrent reconnects/disconnects can never commit stale online/offline transitions out of order.
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class WebSocketPresenceListener {

    private static final int LOCK_STRIPES = 256;

    private final UserRepository userRepository;
    private final TransactionTemplate transactionTemplate;
    private final Map<Long, Integer> activeSessions = new ConcurrentHashMap<>();
    private final Object[] userLocks = createLocks();

    private static Object[] createLocks() {
        Object[] locks = new Object[LOCK_STRIPES];
        for (int i = 0; i < LOCK_STRIPES; i++) {
            locks[i] = new Object();
        }
        return locks;
    }

    @EventListener(ApplicationReadyEvent.class)
    public void resetStalePresenceOnStartup() {
        transactionTemplate.executeWithoutResult(status -> userRepository.resetAllOnlineStatus());
    }

    @EventListener
    public void onConnected(SessionConnectedEvent event) {
        Long userId = parseUserId(event.getUser());
        if (userId == null) return;
        synchronized (lockFor(userId)) {
            int next = activeSessions.getOrDefault(userId, 0) + 1;
            activeSessions.put(userId, next);
            if (next == 1) {
                updatePresence(userId, true);
            }
        }
    }

    @EventListener
    public void onDisconnected(SessionDisconnectEvent event) {
        Long userId = parseUserId(event.getUser());
        if (userId == null) return;
        synchronized (lockFor(userId)) {
            Integer current = activeSessions.get(userId);
            if (current == null || current <= 1) {
                activeSessions.remove(userId);
                if (current != null) {
                    updatePresence(userId, false);
                }
            } else {
                activeSessions.put(userId, current - 1);
            }
        }
    }

    private Object lockFor(Long userId) {
        return userLocks[Math.floorMod(userId.hashCode(), LOCK_STRIPES)];
    }

    private void updatePresence(Long userId, boolean online) {
        try {
            transactionTemplate.executeWithoutResult(status ->
                    userRepository.updateOnlineStatus(userId, online, LocalDateTime.now()));
        } catch (Exception e) {
            log.debug("No se pudo actualizar el estado online del usuario {}: {}", userId, e.getMessage());
        }
    }

    private static Long parseUserId(Principal principal) {
        if (principal == null || principal.getName() == null) return null;
        try {
            return Long.parseLong(principal.getName());
        } catch (NumberFormatException e) {
            return null;
        }
    }
}
