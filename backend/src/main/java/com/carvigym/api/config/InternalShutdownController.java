package com.carvigym.api.config;

import jakarta.servlet.http.HttpServletRequest;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.SpringApplication;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Loopback-only graceful shutdown hook for the desktop launcher under the {@code local} profile.
 * Requires a constant-time match on {@code X-Shutdown-Token} against {@code CARVIGYM_SHUTDOWN_TOKEN}
 * and strictly rejects any proxied or non-loopback request.
 */
@Slf4j
@RestController
@Profile("local")
@RequestMapping("/internal")
@RequiredArgsConstructor
public class InternalShutdownController {

    private final ConfigurableApplicationContext context;
    private final ClientIpResolver clientIpResolver;
    private final AtomicBoolean shuttingDown = new AtomicBoolean(false);

    @Value("${carvigym.shutdown-token:}")
    private String configuredToken;

    @PostMapping("/shutdown")
    public ResponseEntity<Map<String, String>> shutdown(
            HttpServletRequest request,
            @RequestHeader(value = "X-Shutdown-Token", required = false) String providedToken) {

        if (clientIpResolver.hasProxyHeaders(request)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN)
                    .body(Map.of("error", "Petición proxied no permitida"));
        }
        if (!clientIpResolver.isLoopback(request.getRemoteAddr())) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN)
                    .body(Map.of("error", "Solo se permite apagado desde loopback"));
        }

        String expected = resolveExpectedToken();
        if (expected == null || expected.isBlank() || providedToken == null || providedToken.isBlank()) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN)
                    .body(Map.of("error", "Token de apagado inválido"));
        }

        boolean matches = MessageDigest.isEqual(
                expected.getBytes(StandardCharsets.UTF_8),
                providedToken.getBytes(StandardCharsets.UTF_8));
        if (!matches) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN)
                    .body(Map.of("error", "Token de apagado inválido"));
        }

        if (shuttingDown.compareAndSet(false, true)) {
            log.info("Apagado controlado solicitado vía /internal/shutdown.");
            Thread shutdownThread = new Thread(() -> {
                try {
                    Thread.sleep(150);
                } catch (InterruptedException ignored) {
                    Thread.currentThread().interrupt();
                }
                SpringApplication.exit(context, () -> 0);
            }, "internal-graceful-shutdown");
            shutdownThread.setDaemon(false);
            shutdownThread.start();
        }

        return ResponseEntity.status(HttpStatus.ACCEPTED).body(Map.of("status", "SHUTTING_DOWN"));
    }

    private String resolveExpectedToken() {
        String env = System.getenv("CARVIGYM_SHUTDOWN_TOKEN");
        if (env != null && !env.isBlank()) {
            return env.trim();
        }
        return configuredToken == null ? "" : configuredToken.trim();
    }
}
