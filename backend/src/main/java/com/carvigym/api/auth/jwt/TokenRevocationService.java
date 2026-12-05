package com.carvigym.api.auth.jwt;

import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;

import java.time.Duration;
import java.time.Instant;
import java.util.Comparator;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Bounded in-memory JWT ID ({@code jti}) denylist for immediate access-token revocation
 * on logout, logout-all, and password changes until the short-lived access token expires.
 */
@Service
public class TokenRevocationService {

    private static final int MAX_ENTRIES = 100_000;
    private static final Duration DEFAULT_TTL = Duration.ofMinutes(20);

    private final ConcurrentHashMap<String, Instant> revokedJtis = new ConcurrentHashMap<>();

    public void revoke(String jti, Instant expiresAt) {
        if (jti == null || jti.isBlank()) {
            return;
        }
        Instant now = Instant.now();
        Instant expiry = (expiresAt != null && expiresAt.isAfter(now)) ? expiresAt : now.plus(DEFAULT_TTL);
        if (revokedJtis.size() >= MAX_ENTRIES) {
            purgeExpired();
            if (revokedJtis.size() >= MAX_ENTRIES) {
                evictEarliest(MAX_ENTRIES / 10);
            }
        }
        revokedJtis.put(jti, expiry);
    }

    public boolean isRevoked(String jti) {
        if (jti == null || jti.isBlank()) {
            return false;
        }
        Instant expiry = revokedJtis.get(jti);
        if (expiry == null) {
            return false;
        }
        if (Instant.now().isAfter(expiry)) {
            revokedJtis.remove(jti, expiry);
            return false;
        }
        return true;
    }

    @Scheduled(fixedDelay = 300_000)
    public void purgeExpired() {
        Instant now = Instant.now();
        revokedJtis.entrySet().removeIf(entry -> now.isAfter(entry.getValue()));
    }

    private void evictEarliest(int count) {
        revokedJtis.entrySet().stream()
                .sorted(Comparator.comparing(Map.Entry::getValue))
                .limit(count)
                .forEach(e -> revokedJtis.remove(e.getKey(), e.getValue()));
    }
}
