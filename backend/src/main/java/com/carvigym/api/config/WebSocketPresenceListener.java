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
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Tracks online presence and lastSeen timestamps from authenticated STOMP WebSocket sessions
 * using atomic map updates so concurrent reconnects/disconnects never lose sessions.
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class WebSocketPresenceListener {

    private final UserRepository userRepository;
    private final TransactionTemplate transactionTemplate;
    private final Map<Long, Integer> activeSessions = new ConcurrentHashMap<>();

    @EventListener(ApplicationReadyEvent.class)
    public void resetStalePresenceOnStartup() {
        transactionTemplate.executeWithoutResult(status -> userRepository.resetAllOnlineStatus());
    }

    @EventListener
    public void onConnected(SessionConnectedEvent event) {
        Long userId = parseUserId(event.getUser());
        if (userId == null) return;
        AtomicBoolean becameOnline = new AtomicBoolean(false);
        activeSessions.compute(userId, (id, current) -> {
            int next = (current == null ? 0 : current) + 1;
            if (next == 1) {
                becameOnline.set(true);
            }
            return next;
        });
        if (becameOnline.get()) {
            updatePresence(userId, true);
        }
    }

    @EventListener
    public void onDisconnected(SessionDisconnectEvent event) {
        Long userId = parseUserId(event.getUser());
        if (userId == null) return;
        AtomicBoolean becameOffline = new AtomicBoolean(false);
        activeSessions.compute(userId, (id, current) -> {
            if (current == null || current <= 1) {
                if (current != null) {
                    becameOffline.set(true);
                }
                return null;
            }
            return current - 1;
        });
        if (becameOffline.get()) {
            updatePresence(userId, false);
        }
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
