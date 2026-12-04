package com.carvigym.api.auth.jwt;

import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.env.Environment;
import org.springframework.core.env.Profiles;
import org.springframework.stereotype.Component;

import javax.crypto.SecretKey;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.PosixFilePermissions;
import java.security.SecureRandom;
import java.util.Base64;

/**
 * Resolves the key used to sign JWTs.
 *
 * <p>Order of preference:</p>
 * <ol>
 *   <li>{@code JWT_SECRET} when it is at least 32 bytes long.</li>
 *   <li>For the desktop ({@code local}) profile: a random secret persisted in
 *       {@code ~/.carvigym/jwt-secret}, so phone sessions survive app restarts.</li>
 *   <li>Any other environment: a random secret generated at startup. Sessions are
 *       invalidated on restart and a warning is logged; production deployments should
 *       always set {@code JWT_SECRET}.</li>
 * </ol>
 *
 * <p>The old hardcoded development secret has been removed: sharing one secret between
 * every installation let anyone forge tokens for any server.</p>
 */
@Component
@Slf4j
public class JwtKeyProvider {

    private static final int MIN_SECRET_BYTES = 32;

    private final SecretKey key;

    public JwtKeyProvider(@Value("${jwt.secret:}") String configuredSecret, Environment environment) {
        String secret = configuredSecret == null ? "" : configuredSecret.trim();

        if (secret.getBytes(StandardCharsets.UTF_8).length >= MIN_SECRET_BYTES) {
            this.key = Keys.hmacShaKeyFor(secret.getBytes(StandardCharsets.UTF_8));
            return;
        }

        if (!secret.isEmpty()) {
            log.warn("JWT_SECRET tiene menos de {} bytes y se ignorará. "
                    + "Usa una clave más larga, por ejemplo la salida de `openssl rand -base64 48`.",
                    MIN_SECRET_BYTES);
        }

        if (environment.acceptsProfiles(Profiles.of("local"))) {
            this.key = loadOrCreateDesktopKey();
            return;
        }

        this.key = Jwts.SIG.HS256.key().build();
        log.warn("JWT_SECRET no está configurado: se ha generado una clave temporal para esta ejecución. "
                + "Las sesiones se cerrarán al reiniciar. Define JWT_SECRET antes de desplegar.");
    }

    public SecretKey key() {
        return key;
    }

    private SecretKey loadOrCreateDesktopKey() {
        Path file = Path.of(System.getProperty("user.home"), ".carvigym", "jwt-secret");
        try {
            if (Files.isRegularFile(file)) {
                String stored = Files.readString(file).trim();
                if (stored.getBytes(StandardCharsets.UTF_8).length >= MIN_SECRET_BYTES) {
                    return Keys.hmacShaKeyFor(stored.getBytes(StandardCharsets.UTF_8));
                }
                log.warn("La clave JWT local {} es demasiado corta; se generará una nueva.", file);
            }

            byte[] random = new byte[48];
            new SecureRandom().nextBytes(random);
            String encoded = Base64.getUrlEncoder().withoutPadding().encodeToString(random);
            Files.createDirectories(file.getParent());
            Files.writeString(file, encoded + System.lineSeparator(),
                    StandardOpenOption.CREATE, StandardOpenOption.TRUNCATE_EXISTING);
            try {
                Files.setPosixFilePermissions(file, PosixFilePermissions.fromString("rw-------"));
            } catch (UnsupportedOperationException ignored) {
                // Windows does not support POSIX permissions. The file lives in the user's profile.
            }
            log.info("Clave JWT local creada en {}", file);
            return Keys.hmacShaKeyFor(encoded.getBytes(StandardCharsets.UTF_8));
        } catch (IOException e) {
            throw new IllegalStateException("No se pudo leer o crear la clave JWT local en " + file, e);
        }
    }
}
