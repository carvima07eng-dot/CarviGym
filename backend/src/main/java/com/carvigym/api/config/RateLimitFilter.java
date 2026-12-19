package com.carvigym.api.config;

import com.carvigym.api.common.exception.TooManyRequestsException;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.time.LocalDateTime;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.regex.Pattern;

/**
 * Bounded per-IP and composite (IP + identifier) rate-limiting filter mounted after CorsFilter
 * so 429 Too Many Requests responses retain CORS headers and always return a valid Retry-After header.
 */
@Slf4j
@Component
public class RateLimitFilter extends OncePerRequestFilter {

    private static final int MAX_BUCKETS = 50_000;
    private static final long ONE_MINUTE_MS = 60_000L;
    private static final long ONE_HOUR_MS = 3_600_000L;

    private static final Pattern ORG_CHECKIN_PATTERN =
            Pattern.compile("^/api/organizations/[^/]+/(check-in|check-out)$");

    private final ClientIpResolver clientIpResolver;
    private final ObjectMapper objectMapper;
    private final boolean enabled;

    private final ConcurrentHashMap<String, WindowBucket> buckets = new ConcurrentHashMap<>();
    private final ConcurrentHashMap<String, LockoutState> loginLockouts = new ConcurrentHashMap<>();

    public RateLimitFilter(ClientIpResolver clientIpResolver,
                           ObjectMapper objectMapper,
                           @Value("${carvigym.rate-limit.enabled:true}") boolean enabled) {
        this.clientIpResolver = clientIpResolver;
        this.objectMapper = objectMapper;
        this.enabled = enabled;
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request,
                                    HttpServletResponse response,
                                    FilterChain filterChain) throws ServletException, IOException {
        if (!enabled || HttpMethod.OPTIONS.matches(request.getMethod())) {
            filterChain.doFilter(request, response);
            return;
        }

        String path = normalizePath(request.getRequestURI());
        if (path == null || !path.startsWith("/api/") || "/api/health".equals(path)) {
            filterChain.doFilter(request, response);
            return;
        }

        String method = request.getMethod();
        String ip = clientIpResolver.resolve(request);

        long retryAfter = checkLimits(method, path, ip);
        if (retryAfter > 0) {
            writeTooManyRequests(response, retryAfter);
            return;
        }

        filterChain.doFilter(request, response);
    }

    /**
     * Checks progressive lockout for a composite (IP, normalizedIdentifier) key before verifying credentials.
     */
    public void checkLoginLockout(String ipAddress, String normalizedIdentifier) {
        if (!enabled || normalizedIdentifier == null || normalizedIdentifier.isBlank()) {
            return;
        }
        String key = loginKey(ipAddress, normalizedIdentifier);
        LockoutState state = loginLockouts.get(key);
        if (state == null) {
            return;
        }
        long now = System.currentTimeMillis();
        synchronized (state) {
            if (state.lockedUntilMs > now) {
                long retrySeconds = Math.max(1L, (state.lockedUntilMs - now + 999L) / 1000L);
                throw new TooManyRequestsException(
                        "Demasiados intentos de inicio de sesión fallidos. Espera antes de reintentar.",
                        retrySeconds);
            }
        }
    }

    public void recordFailedLogin(String ipAddress, String normalizedIdentifier) {
        if (!enabled || normalizedIdentifier == null || normalizedIdentifier.isBlank()) {
            return;
        }
        ensureLockoutCapacity(MAX_BUCKETS / 2);
        String key = loginKey(ipAddress, normalizedIdentifier);
        long now = System.currentTimeMillis();
        LockoutState state = loginLockouts.computeIfAbsent(key, k -> new LockoutState(now));
        synchronized (state) {
            if (now - state.lastFailureMs > ONE_HOUR_MS) {
                state.failures = 0;
            }
            state.failures++;
            state.lastFailureMs = now;
            if (state.failures >= 15) {
                state.lockedUntilMs = now + 300_000L; // 5 min
            } else if (state.failures >= 10) {
                state.lockedUntilMs = now + 120_000L; // 2 min
            } else if (state.failures >= 5) {
                state.lockedUntilMs = now + 30_000L;  // 30 s
            }
        }
    }

    public void recordSuccessfulLogin(String ipAddress, String normalizedIdentifier) {
        if (normalizedIdentifier == null || normalizedIdentifier.isBlank()) {
            return;
        }
        loginLockouts.remove(loginKey(ipAddress, normalizedIdentifier));
    }

    public void reset() {
        buckets.clear();
        loginLockouts.clear();
    }

    @Scheduled(fixedDelay = 60_000)
    public void evictStaleBuckets() {
        long now = System.currentTimeMillis();
        buckets.entrySet().removeIf(e -> now - e.getValue().windowStartMs > e.getValue().windowMs * 2);
        loginLockouts.entrySet().removeIf(e -> now - e.getValue().lastFailureMs > ONE_HOUR_MS && e.getValue().lockedUntilMs <= now);
    }

    private long checkLimits(String method, String path, String ip) {
        long globalRetry = tryConsume("global:" + ip, 300, ONE_MINUTE_MS);
        if (globalRetry > 0) {
            return globalRetry;
        }

        if ("POST".equalsIgnoreCase(method)) {
            if ("/api/auth/login".equals(path)) {
                return tryConsume("auth:login:" + ip, 10, ONE_MINUTE_MS);
            }
            if ("/api/auth/register".equals(path)) {
                long burst = tryConsume("auth:register:min:" + ip, 3, ONE_MINUTE_MS);
                if (burst > 0) return burst;
                return tryConsume("auth:register:hr:" + ip, 5, ONE_HOUR_MS);
            }
            if ("/api/auth/refresh".equals(path) || "/api/auth/logout".equals(path) || "/api/auth/logout-all".equals(path)) {
                return tryConsume("auth:session:" + ip, 30, ONE_MINUTE_MS);
            }
            if ("/api/auth/change-password".equals(path)) {
                return tryConsume("auth:change-password:" + ip, 5, ONE_MINUTE_MS);
            }
            if ("/api/organizations/join".equals(path)) {
                return tryConsume("org:join:" + ip, 10, ONE_MINUTE_MS);
            }
            if (ORG_CHECKIN_PATTERN.matcher(path).matches()) {
                return tryConsume("org:checkin:" + ip, 60, ONE_MINUTE_MS);
            }
            if ("/api/safety/reports".equals(path)) {
                return tryConsume("safety:report:" + ip, 10, ONE_MINUTE_MS);
            }
        }

        if ("DELETE".equalsIgnoreCase(method) && "/api/users/me".equals(path)) {
            return tryConsume("users:delete-me:" + ip, 5, ONE_MINUTE_MS);
        }

        if ("/api/coach/key".equals(path) && ("PUT".equalsIgnoreCase(method)
                || "POST".equalsIgnoreCase(method)
                || "DELETE".equalsIgnoreCase(method))) {
            return tryConsume("coach:key:" + ip, 5, ONE_MINUTE_MS);
        }

        return 0L;
    }

    private long tryConsume(String key, int maxRequests, long windowMs) {
        ensureBucketCapacity(MAX_BUCKETS);
        long now = System.currentTimeMillis();
        WindowBucket bucket = buckets.computeIfAbsent(key, k -> new WindowBucket(now, windowMs));
        synchronized (bucket) {
            if (now - bucket.windowStartMs >= bucket.windowMs) {
                bucket.windowStartMs = now;
                bucket.count = 0;
            }
            if (bucket.count >= maxRequests) {
                long remainingMs = (bucket.windowStartMs + bucket.windowMs) - now;
                return Math.max(1L, (remainingMs + 999L) / 1000L);
            }
            bucket.count++;
            return 0L;
        }
    }

    private void ensureBucketCapacity(int limit) {
        if (buckets.size() >= limit) {
            evictStaleBuckets();
            if (buckets.size() >= limit) {
                int toEvict = Math.max(1, limit / 10);
                buckets.entrySet().stream()
                        .sorted(Comparator.comparingLong(e -> e.getValue().windowStartMs))
                        .limit(toEvict)
                        .forEach(e -> buckets.remove(e.getKey(), e.getValue()));
            }
        }
    }

    private void ensureLockoutCapacity(int limit) {
        if (loginLockouts.size() >= limit) {
            evictStaleBuckets();
            if (loginLockouts.size() >= limit) {
                long now = System.currentTimeMillis();
                int toEvict = Math.max(1, limit / 10);
                // Evict unlocked / earliest-failing entries first so active lockouts are preserved
                loginLockouts.entrySet().stream()
                        .sorted(Comparator
                                .comparing((Map.Entry<String, LockoutState> e) -> e.getValue().lockedUntilMs > now)
                                .thenComparingLong(e -> e.getValue().lastFailureMs))
                        .limit(toEvict)
                        .forEach(e -> loginLockouts.remove(e.getKey(), e.getValue()));
            }
        }
    }

    public static String normalizePath(String rawUri) {
        if (rawUri == null || rawUri.isEmpty()) {
            return null;
        }
        StringBuilder sb = new StringBuilder(rawUri.length());
        boolean inMatrix = false;
        char prev = 0;
        for (int i = 0; i < rawUri.length(); i++) {
            char c = rawUri.charAt(i);
            if (c == ';') {
                inMatrix = true;
                continue;
            }
            if (c == '/') {
                inMatrix = false;
                if (prev == '/') {
                    continue;
                }
            }
            if (!inMatrix) {
                sb.append(c);
                prev = c;
            }
        }
        int len = sb.length();
        while (len > 1 && sb.charAt(len - 1) == '/') {
            len--;
        }
        return sb.substring(0, len);
    }

    private void writeTooManyRequests(HttpServletResponse response, long retryAfterSeconds) throws IOException {
        response.setStatus(HttpStatus.TOO_MANY_REQUESTS.value());
        response.setHeader(HttpHeaders.RETRY_AFTER, String.valueOf(retryAfterSeconds));
        response.setContentType(MediaType.APPLICATION_JSON_VALUE);
        response.setCharacterEncoding(StandardCharsets.UTF_8.name());

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("timestamp", LocalDateTime.now().toString());
        body.put("status", HttpStatus.TOO_MANY_REQUESTS.value());
        body.put("error", "Demasiadas peticiones. Inténtalo de nuevo en unos segundos.");
        body.put("retryAfterSeconds", retryAfterSeconds);
        response.getWriter().write(objectMapper.writeValueAsString(body));
    }

    private static String loginKey(String ipAddress, String identifier) {
        String ip = ipAddress == null ? "unknown" : ipAddress.trim();
        String id = identifier.trim().toLowerCase(Locale.ROOT);
        return ip + "|" + id;
    }

    private static final class WindowBucket {
        long windowStartMs;
        final long windowMs;
        int count;

        WindowBucket(long windowStartMs, long windowMs) {
            this.windowStartMs = windowStartMs;
            this.windowMs = windowMs;
            this.count = 0;
        }
    }

    private static final class LockoutState {
        int failures;
        long lastFailureMs;
        long lockedUntilMs;

        LockoutState(long now) {
            this.lastFailureMs = now;
        }
    }
}
