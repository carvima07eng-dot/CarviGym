package com.carvigym.api.auth.service;

import com.carvigym.api.auth.dto.*;
import com.carvigym.api.auth.entity.RefreshToken;
import com.carvigym.api.auth.jwt.JwtProvider;
import com.carvigym.api.auth.jwt.TokenRevocationService;
import com.carvigym.api.auth.repository.RefreshTokenRepository;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.UnauthorizedException;
import com.carvigym.api.config.RateLimitFilter;
import com.carvigym.api.config.WebSocketSessionRegistry;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import io.jsonwebtoken.Claims;
import lombok.extern.slf4j.Slf4j;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDateTime;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.UUID;

@Slf4j
@Service
public class AuthService {

    private static final int MAX_ACTIVE_FAMILIES_PER_USER = 10;
    private static final Duration MAX_SESSION_LIFETIME = Duration.ofDays(30);
    private static final int MAX_BCRYPT_PASSWORD_BYTES = 72;
    private static final int MAX_REFRESH_TOKEN_LENGTH = 2048;

    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtProvider jwtProvider;
    private final RefreshTokenRepository refreshTokenRepository;
    private final TokenRevocationService tokenRevocationService;
    private final WebSocketSessionRegistry webSocketSessionRegistry;
    private final RateLimitFilter rateLimitFilter;
    private final String dummyPasswordHash;

    public AuthService(UserRepository userRepository,
                       PasswordEncoder passwordEncoder,
                       JwtProvider jwtProvider,
                       RefreshTokenRepository refreshTokenRepository,
                       TokenRevocationService tokenRevocationService,
                       WebSocketSessionRegistry webSocketSessionRegistry,
                       RateLimitFilter rateLimitFilter) {
        this.userRepository = userRepository;
        this.passwordEncoder = passwordEncoder;
        this.jwtProvider = jwtProvider;
        this.refreshTokenRepository = refreshTokenRepository;
        this.tokenRevocationService = tokenRevocationService;
        this.webSocketSessionRegistry = webSocketSessionRegistry;
        this.rateLimitFilter = rateLimitFilter;
        this.dummyPasswordHash = passwordEncoder.encode("CarviGymTimingShield#2026!Dummy");
    }

    @Transactional
    public AuthResponse register(RegisterRequest request) {
        return register(request, null, null);
    }

    @Transactional
    public AuthResponse register(RegisterRequest request, String ipAddress, String userAgent) {
        String username = request.getUsername().trim();
        if (username.length() < 3 || username.length() > 20) {
            throw new BadRequestException("El nombre de usuario debe tener entre 3 y 20 caracteres");
        }
        validatePasswordPolicy(request.getPassword());

        String usernameNormalized = username.toLowerCase(Locale.ROOT);
        String email = request.getEmail().trim().toLowerCase(Locale.ROOT);
        String displayName = request.getDisplayName() != null && !request.getDisplayName().isBlank()
                ? request.getDisplayName().trim()
                : username;

        // Unified conflict message prevents username/email account enumeration
        if (userRepository.existsByUsernameNormalized(usernameNormalized)
                || userRepository.existsByEmail(email)) {
            throw new BadRequestException("No se pudo completar el registro con los datos proporcionados");
        }

        User user = User.builder()
                .username(username)
                .usernameNormalized(usernameNormalized)
                .email(email)
                .passwordHash(passwordEncoder.encode(request.getPassword()))
                .displayName(displayName)
                .tokenVersion(0)
                .lastSeen(LocalDateTime.now())
                .build();

        try {
            user = userRepository.saveAndFlush(user);
        } catch (DataIntegrityViolationException ex) {
            // Race: a concurrent insert won the pre-check; preserve anti-enumeration response.
            log.debug("Registro rechazado por conflicto de unicidad (posible carrera): {}", ex.getMostSpecificCause().getMessage());
            throw new BadRequestException("No se pudo completar el registro con los datos proporcionados");
        }

        String refreshId = createNewRefreshFamily(user, ipAddress, userAgent);
        return buildAuthResponse(user, refreshId);
    }

    @Transactional
    public AuthResponse login(LoginRequest request) {
        return login(request, null, null);
    }

    @Transactional
    public AuthResponse login(LoginRequest request, String ipAddress, String userAgent) {
        String identifier = request.getUsername().trim();
        String lower = identifier.toLowerCase(Locale.ROOT);

        rateLimitFilter.checkLoginLockout(ipAddress, lower);

        User user = (identifier.contains("@")
                ? userRepository.findByEmail(lower)
                        .or(() -> userRepository.findByEmail(identifier))
                        .or(() -> userRepository.findByUsernameNormalized(lower))
                : userRepository.findByUsernameNormalized(lower)
                        .or(() -> userRepository.findByEmail(lower))
                        .or(() -> userRepository.findByEmail(identifier)))
                .orElse(null);

        String rawPassword = request.getPassword();
        boolean exceedsBcryptLimit = rawPassword == null
                || rawPassword.getBytes(StandardCharsets.UTF_8).length > MAX_BCRYPT_PASSWORD_BYTES;

        if (user == null || exceedsBcryptLimit) {
            // Timing-oracle mitigation: perform constant-cost BCrypt check even when user does not exist
            passwordEncoder.matches(exceedsBcryptLimit ? "CarviGym#OverflowGuard" : rawPassword, dummyPasswordHash);
            rateLimitFilter.recordFailedLogin(ipAddress, lower);
            throw new UnauthorizedException("Credenciales inválidas");
        }

        if (!passwordEncoder.matches(rawPassword, user.getPasswordHash())) {
            rateLimitFilter.recordFailedLogin(ipAddress, lower);
            throw new UnauthorizedException("Credenciales inválidas");
        }

        rateLimitFilter.recordSuccessfulLogin(ipAddress, lower);

        LocalDateTime now = LocalDateTime.now();
        user.setLastSeen(now);
        userRepository.save(user);

        evictOverflowFamilies(user.getId(), now);
        String refreshId = createNewRefreshFamily(user, ipAddress, userAgent);
        return buildAuthResponse(user, refreshId);
    }

    @Transactional(noRollbackFor = UnauthorizedException.class)
    public AuthResponse refresh(RefreshRequest request) {
        return refresh(request, null, null);
    }

    @Transactional(noRollbackFor = UnauthorizedException.class)
    public AuthResponse refresh(RefreshRequest request, String ipAddress, String userAgent) {
        Claims claims = jwtProvider.parseClaims(request.getRefreshToken())
                .orElseThrow(() -> new UnauthorizedException("Refresh token inválido o expirado"));

        if (!"refresh".equals(claims.get("type", String.class))) {
            throw new UnauthorizedException("Token no es un refresh token");
        }

        Long userId;
        try {
            userId = Long.parseLong(claims.getSubject());
        } catch (NumberFormatException e) {
            throw new UnauthorizedException("Refresh token inválido");
        }
        String tokenId = claims.getId();
        RefreshToken session = tokenId == null
                ? null
                : refreshTokenRepository.findByIdForUpdate(tokenId).orElse(null);

        if (session == null || !session.getUser().getId().equals(userId)) {
            throw new UnauthorizedException("La sesión se ha cerrado, vuelve a iniciar sesión");
        }

        LocalDateTime now = LocalDateTime.now();
        User user = session.getUser();
        int currentVersion = user.getTokenVersion() == null ? 0 : user.getTokenVersion();
        if (jwtProvider.extractTokenVersion(claims) != currentVersion) {
            refreshTokenRepository.revokeFamily(session.getFamilyId(), now);
            throw new UnauthorizedException("Sesión revocada por seguridad. Vuelve a iniciar sesión.");
        }

        // Reuse detection: any replay of an already-rotated or revoked refresh token immediately kills the whole family!
        if (session.getUsedAt() != null || session.getRevokedAt() != null) {
            log.warn("Reutilización de refresh token detectada para usuario {} (familia {}); revocando familia completa.",
                    userId, session.getFamilyId());
            refreshTokenRepository.revokeFamily(session.getFamilyId(), now);
            throw new UnauthorizedException("Sesión revocada por seguridad. Vuelve a iniciar sesión.");
        }

        if (session.getExpiresAt().isBefore(now) || session.getMaxExpiresAt().isBefore(now)) {
            session.setRevokedAt(now);
            refreshTokenRepository.save(session);
            throw new UnauthorizedException("La sesión ha expirado, vuelve a iniciar sesión");
        }

        String nextId = UUID.randomUUID().toString();
        session.setUsedAt(now);
        session.setReplacedById(nextId);
        refreshTokenRepository.save(session);

        LocalDateTime slidingExp = refreshTokenExpiry(now);
        LocalDateTime boundedExp = slidingExp.isAfter(session.getMaxExpiresAt())
                ? session.getMaxExpiresAt()
                : slidingExp;

        RefreshToken rotated = RefreshToken.builder()
                .id(nextId)
                .user(user)
                .familyId(session.getFamilyId())
                .createdAt(now)
                .expiresAt(boundedExp)
                .maxExpiresAt(session.getMaxExpiresAt())
                .ipAddress(truncate(ipAddress, 64))
                .userAgent(truncate(userAgent, 255))
                .build();
        refreshTokenRepository.save(rotated);

        long remainingMs = Math.max(1000L, Duration.between(now, boundedExp).toMillis());
        return buildAuthResponse(user, nextId, remainingMs);
    }

    @Transactional
    public void logout(String refreshToken) {
        logout(refreshToken, null);
    }

    @Transactional
    public void logout(String refreshToken, String authHeader) {
        String revokedJti = extractAccessJti(authHeader);

        if (refreshToken != null && !refreshToken.isBlank() && refreshToken.length() <= MAX_REFRESH_TOKEN_LENGTH) {
            Claims claims = jwtProvider.parseClaims(refreshToken).orElse(null);
            if (claims != null && "refresh".equals(claims.get("type", String.class))) {
                String tokenId = claims.getId();
                if (tokenId != null) {
                    refreshTokenRepository.findByIdForUpdate(tokenId).ifPresent(session -> {
                        LocalDateTime now = LocalDateTime.now();
                        Long userId = session.getUser().getId();
                        String familyId = session.getFamilyId();
                        // revokeFamily clears persistence context; use targeted JPQL update on User to avoid stale merge
                        refreshTokenRepository.revokeFamily(familyId, now);
                        boolean stillOnline = webSocketSessionRegistry.hasActiveSessionsExcludingJti(userId, revokedJti);
                        if (!stillOnline) {
                            userRepository.updateOnlineStatus(userId, false, now);
                        } else {
                            userRepository.updateLastSeen(userId, now);
                        }
                    });
                }
            }
        }

        runAfterCommit(() -> revokeAccessTokenFromHeader(authHeader));
    }

    @Transactional
    public void logoutAll(Long userId, String authHeader) {
        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new UnauthorizedException("Usuario no encontrado"));
        LocalDateTime now = LocalDateTime.now();
        int nextVersion = (user.getTokenVersion() == null ? 0 : user.getTokenVersion()) + 1;
        user.setTokenVersion(nextVersion);
        user.setIsOnline(false);
        user.setLastSeen(now);
        userRepository.saveAndFlush(user);

        refreshTokenRepository.revokeAllByUserId(userId, now);
        runAfterCommit(() -> {
            revokeAccessTokenFromHeader(authHeader);
            webSocketSessionRegistry.closeUserSessions(userId);
        });
    }

    @Transactional
    public void changePassword(Long userId, ChangePasswordRequest request, String authHeader) {
        validatePasswordPolicy(request.getNewPassword());

        User user = userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new UnauthorizedException("Usuario no encontrado"));
        String currentPassword = request.getCurrentPassword();
        if (currentPassword == null
                || currentPassword.getBytes(StandardCharsets.UTF_8).length > MAX_BCRYPT_PASSWORD_BYTES
                || !passwordEncoder.matches(currentPassword, user.getPasswordHash())) {
            throw new UnauthorizedException("La contraseña actual no es correcta");
        }
        if (currentPassword.equals(request.getNewPassword())) {
            throw new BadRequestException("La nueva contraseña debe ser diferente a la actual");
        }

        LocalDateTime now = LocalDateTime.now();
        user.setPasswordHash(passwordEncoder.encode(request.getNewPassword()));
        user.setTokenVersion((user.getTokenVersion() == null ? 0 : user.getTokenVersion()) + 1);
        user.setIsOnline(false);
        user.setLastSeen(now);
        userRepository.saveAndFlush(user);

        refreshTokenRepository.revokeAllByUserId(userId, now);
        runAfterCommit(() -> {
            revokeAccessTokenFromHeader(authHeader);
            webSocketSessionRegistry.closeUserSessions(userId);
        });
    }

    public static void validatePasswordPolicy(String password) {
        if (password == null || password.length() < 8) {
            throw new BadRequestException("La contraseña debe tener al menos 8 caracteres");
        }
        if (password.getBytes(StandardCharsets.UTF_8).length > MAX_BCRYPT_PASSWORD_BYTES) {
            throw new BadRequestException("La contraseña no puede superar los 72 bytes UTF-8");
        }
        boolean hasLetter = false;
        boolean hasDigit = false;
        for (int i = 0; i < password.length(); i++) {
            char c = password.charAt(i);
            if (Character.isLetter(c)) hasLetter = true;
            if (Character.isDigit(c)) hasDigit = true;
        }
        if (!hasLetter || !hasDigit) {
            throw new BadRequestException("La contraseña debe contener al menos una letra y un número");
        }
    }

    private String extractAccessJti(String authHeader) {
        if (authHeader == null || !authHeader.startsWith("Bearer ")) {
            return null;
        }
        String token = authHeader.substring(7).trim();
        return jwtProvider.parseClaims(token)
                .filter(claims -> "access".equals(claims.get("type", String.class)))
                .map(Claims::getId)
                .filter(id -> id != null && !id.isBlank())
                .orElse(null);
    }

    private static void runAfterCommit(Runnable action) {
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    action.run();
                }
            });
        } else {
            action.run();
        }
    }

    private void revokeAccessTokenFromHeader(String authHeader) {
        if (authHeader == null || !authHeader.startsWith("Bearer ")) {
            return;
        }
        String token = authHeader.substring(7).trim();
        jwtProvider.parseClaims(token).ifPresent(claims -> {
            if ("access".equals(claims.get("type", String.class))) {
                String jti = claims.getId();
                Date exp = claims.getExpiration();
                if (jti != null && !jti.isBlank()) {
                    tokenRevocationService.revoke(jti, exp != null ? exp.toInstant() : Instant.now().plusSeconds(900));
                    webSocketSessionRegistry.closeSessionsByJti(jti);
                }
            }
        });
    }

    private void evictOverflowFamilies(Long userId, LocalDateTime now) {
        List<String> activeFamilies = refreshTokenRepository.findActiveFamilyIdsOldestFirst(userId, now);
        int toEvict = activeFamilies.size() - (MAX_ACTIVE_FAMILIES_PER_USER - 1);
        for (int i = 0; i < toEvict; i++) {
            refreshTokenRepository.revokeFamily(activeFamilies.get(i), now);
        }
    }

    private String createNewRefreshFamily(User user, String ipAddress, String userAgent) {
        LocalDateTime now = LocalDateTime.now();
        String id = UUID.randomUUID().toString();
        LocalDateTime maxExp = now.plus(MAX_SESSION_LIFETIME);
        LocalDateTime slidingExp = refreshTokenExpiry(now);
        LocalDateTime exp = slidingExp.isAfter(maxExp) ? maxExp : slidingExp;

        RefreshToken token = RefreshToken.builder()
                .id(id)
                .user(user)
                .familyId(id)
                .createdAt(now)
                .expiresAt(exp)
                .maxExpiresAt(maxExp)
                .ipAddress(truncate(ipAddress, 64))
                .userAgent(truncate(userAgent, 255))
                .build();
        return refreshTokenRepository.save(token).getId();
    }

    private LocalDateTime refreshTokenExpiry(LocalDateTime now) {
        return now.plus(Duration.ofMillis(jwtProvider.getRefreshTokenExpiration()));
    }

    private AuthResponse buildAuthResponse(User user, String refreshTokenId) {
        return buildAuthResponse(user, refreshTokenId, jwtProvider.getRefreshTokenExpiration());
    }

    private AuthResponse buildAuthResponse(User user, String refreshTokenId, long refreshExpirationMs) {
        int tokenVersion = user.getTokenVersion() == null ? 0 : user.getTokenVersion();
        String accessToken = jwtProvider.generateAccessToken(user.getId(), user.getUsername(), tokenVersion);
        String refreshToken = jwtProvider.generateRefreshToken(
                user.getId(), user.getUsername(), refreshTokenId, tokenVersion, refreshExpirationMs);

        return AuthResponse.builder()
                .accessToken(accessToken)
                .refreshToken(refreshToken)
                .userId(user.getId())
                .username(user.getUsername())
                .displayName(user.getDisplayName())
                .profileImageUrl(user.getProfileImageUrl())
                .build();
    }

    private static String truncate(String value, int maxLen) {
        if (value == null || value.isBlank()) return null;
        String trimmed = value.trim();
        return trimmed.length() <= maxLen ? trimmed : trimmed.substring(0, maxLen);
    }
}
