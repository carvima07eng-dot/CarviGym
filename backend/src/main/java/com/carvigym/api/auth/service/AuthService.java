package com.carvigym.api.auth.service;

import com.carvigym.api.auth.dto.*;
import com.carvigym.api.auth.entity.RefreshToken;
import com.carvigym.api.auth.jwt.JwtProvider;
import com.carvigym.api.auth.repository.RefreshTokenRepository;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.UnauthorizedException;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import io.jsonwebtoken.Claims;
import lombok.RequiredArgsConstructor;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Duration;
import java.time.LocalDateTime;
import java.util.Locale;
import java.util.UUID;

@Service
@RequiredArgsConstructor
public class AuthService {

    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtProvider jwtProvider;
    private final RefreshTokenRepository refreshTokenRepository;

    @Transactional
    public AuthResponse register(RegisterRequest request) {
        String username = request.getUsername().trim();
        if (username.length() < 3 || username.length() > 20) {
            throw new BadRequestException("El nombre de usuario debe tener entre 3 y 20 caracteres");
        }
        String email = request.getEmail().trim().toLowerCase(Locale.ROOT);
        String displayName = request.getDisplayName() != null && !request.getDisplayName().isBlank()
                ? request.getDisplayName().trim()
                : username;

        if (userRepository.existsByUsername(username)) {
            throw new BadRequestException("El nombre de usuario ya está en uso");
        }
        if (userRepository.existsByEmail(email)) {
            throw new BadRequestException("El email ya está registrado");
        }

        User user = User.builder()
                .username(username)
                .email(email)
                .passwordHash(passwordEncoder.encode(request.getPassword()))
                .displayName(displayName)
                .lastSeen(LocalDateTime.now())
                .build();

        user = userRepository.save(user);

        return buildAuthResponse(user, createRefreshToken(user));
    }

    @Transactional
    public AuthResponse login(LoginRequest request) {
        String identifier = request.getUsername().trim();
        String lower = identifier.toLowerCase(Locale.ROOT);
        User user = (identifier.contains("@")
                ? userRepository.findByEmail(identifier)
                        .or(() -> userRepository.findByEmail(lower))
                        .or(() -> userRepository.findByUsername(identifier))
                : userRepository.findByUsername(identifier)
                        .or(() -> userRepository.findByEmail(identifier))
                        .or(() -> userRepository.findByEmail(lower)))
                .orElseThrow(() -> new UnauthorizedException("Credenciales inválidas"));

        if (!passwordEncoder.matches(request.getPassword(), user.getPasswordHash())) {
            throw new UnauthorizedException("Credenciales inválidas");
        }

        LocalDateTime now = LocalDateTime.now();
        user.setLastSeen(now);
        userRepository.save(user);
        refreshTokenRepository.deleteExpired(now);
        return buildAuthResponse(user, createRefreshToken(user));
    }

    @Transactional(noRollbackFor = UnauthorizedException.class)
    public AuthResponse refresh(RefreshRequest request) {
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
        RefreshToken session = tokenId == null ? null : refreshTokenRepository.findById(tokenId).orElse(null);
        if (session == null || !session.getUser().getId().equals(userId)) {
            throw new UnauthorizedException("La sesión se ha cerrado, vuelve a iniciar sesión");
        }
        if (session.getExpiresAt().isBefore(LocalDateTime.now())) {
            refreshTokenRepository.delete(session);
            throw new UnauthorizedException("La sesión ha expirado, vuelve a iniciar sesión");
        }

        session.setExpiresAt(refreshTokenExpiry());
        return buildAuthResponse(session.getUser(), session.getId());
    }

    @Transactional
    public void logout(String refreshToken) {
        Claims claims = jwtProvider.parseClaims(refreshToken).orElse(null);
        if (claims == null || !"refresh".equals(claims.get("type", String.class))) {
            return;
        }
        String tokenId = claims.getId();
        if (tokenId != null) {
            refreshTokenRepository.findById(tokenId).ifPresent(session -> {
                User user = session.getUser();
                user.setIsOnline(false);
                user.setLastSeen(LocalDateTime.now());
                userRepository.save(user);
                refreshTokenRepository.delete(session);
            });
        }
    }

    private String createRefreshToken(User user) {
        RefreshToken token = RefreshToken.builder()
                .id(UUID.randomUUID().toString())
                .user(user)
                .expiresAt(refreshTokenExpiry())
                .build();
        return refreshTokenRepository.save(token).getId();
    }

    private LocalDateTime refreshTokenExpiry() {
        return LocalDateTime.now().plus(Duration.ofMillis(jwtProvider.getRefreshTokenExpiration()));
    }

    private AuthResponse buildAuthResponse(User user, String refreshTokenId) {
        String accessToken = jwtProvider.generateAccessToken(user.getId(), user.getUsername());
        String refreshToken = jwtProvider.generateRefreshToken(user.getId(), user.getUsername(), refreshTokenId);

        return AuthResponse.builder()
                .accessToken(accessToken)
                .refreshToken(refreshToken)
                .userId(user.getId())
                .username(user.getUsername())
                .displayName(user.getDisplayName())
                .profileImageUrl(user.getProfileImageUrl())
                .build();
    }
}
