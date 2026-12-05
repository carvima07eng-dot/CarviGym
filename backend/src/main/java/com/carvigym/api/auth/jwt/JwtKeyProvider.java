package com.carvigym.api.auth.jwt;

import com.carvigym.api.config.SecureFilePermissions;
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
import java.security.SecureRandom;
import java.util.Base64;

/**
 * Resolves the HS256 signing key for JWTs with fail-fast startup enforcement outside
 * {@code local}/{@code h2}/{@code test} profiles.
 *
 * <p>Order of preference:</p>
 * <ol>
 *   <li>{@code JWT_SECRET} with at least 32 UTF-8 bytes and at least 10 distinct characters.</li>
 *   <li>Under the desktop {@code local} profile: a random 48-byte secret persisted atomically
 *       in {@code ~/.carvigym/jwt-secret} with owner-only POSIX/NTFS permissions.</li>
 *   <li>Under {@code h2} or {@code test} profiles: an ephemeral HS256 secret generated at startup.</li>
 *   <li>Any other profile (including {@code prod} and default): fails fast with {@link IllegalStateException}.</li>
 * </ol>
 */
@Component
@Slf4j
public class JwtKeyProvider {

    private static final int MIN_SECRET_BYTES = 32;
    private static final int MIN_DISTINCT_CHARS = 10;

    private final SecretKey key;

    public JwtKeyProvider(@Value("${jwt.secret:}") String configuredSecret, Environment environment) {
        String secret = configuredSecret == null ? "" : configuredSecret.trim();
        boolean isLocal = environment.acceptsProfiles(Profiles.of("local"));
        boolean isDevOrTest = environment.acceptsProfiles(Profiles.of("h2", "test"));

        if (isStrongSecret(secret)) {
            this.key = Keys.hmacShaKeyFor(secret.getBytes(StandardCharsets.UTF_8));
            return;
        }

        if (!secret.isEmpty() && !isLocal && !isDevOrTest) {
            throw new IllegalStateException(
                    "JWT_SECRET es demasiado débil: debe tener al menos " + MIN_SECRET_BYTES
                            + " bytes y al menos " + MIN_DISTINCT_CHARS + " caracteres distintos.");
        }

        if (!secret.isEmpty()) {
            log.warn("JWT_SECRET no cumple los requisitos mínimos ({} bytes y {} caracteres distintos); se ignorará en perfil local/test.",
                    MIN_SECRET_BYTES, MIN_DISTINCT_CHARS);
        }

        if (isLocal) {
            this.key = loadOrCreateDesktopKey();
            return;
        }

        if (isDevOrTest) {
            this.key = Jwts.SIG.HS256.key().build();
            log.debug("Perfil h2/test sin JWT_SECRET: se generó una clave HS256 efímera para esta ejecución.");
            return;
        }

        throw new IllegalStateException(
                "JWT_SECRET no está configurado. Define una clave de al menos " + MIN_SECRET_BYTES
                        + " bytes y alta entropía (p. ej. `openssl rand -base64 48`) antes de arrancar en producción.");
    }

    public SecretKey key() {
        return key;
    }

    static boolean isStrongSecret(String secret) {
        if (secret == null || secret.isEmpty()) {
            return false;
        }
        byte[] bytes = secret.getBytes(StandardCharsets.UTF_8);
        if (bytes.length < MIN_SECRET_BYTES) {
            return false;
        }
        long distinctChars = secret.chars().distinct().count();
        return distinctChars >= MIN_DISTINCT_CHARS;
    }

    private SecretKey loadOrCreateDesktopKey() {
        Path file = Path.of(System.getProperty("user.home"), ".carvigym", "jwt-secret");
        try {
            if (Files.isRegularFile(file)) {
                String stored = Files.readString(file, StandardCharsets.UTF_8).trim();
                if (isStrongSecret(stored)) {
                    SecureFilePermissions.restrictToOwner(file);
                    return Keys.hmacShaKeyFor(stored.getBytes(StandardCharsets.UTF_8));
                }
                log.warn("La clave JWT local {} es demasiado débil; se generará una nueva.", file);
            }

            byte[] random = new byte[48];
            new SecureRandom().nextBytes(random);
            String encoded = Base64.getUrlEncoder().withoutPadding().encodeToString(random);
            SecureFilePermissions.writeRestrictedAtomically(file, encoded + System.lineSeparator());
            log.info("Clave JWT local creada de forma atómica en {}", file);
            return Keys.hmacShaKeyFor(encoded.getBytes(StandardCharsets.UTF_8));
        } catch (IOException e) {
            throw new IllegalStateException("No se pudo leer o crear la clave JWT local en " + file, e);
        }
    }
}
