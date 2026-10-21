package com.carvigym.api.auth.service;

import com.carvigym.api.auth.dto.*;
import com.carvigym.api.auth.entity.RefreshToken;
import com.carvigym.api.auth.jwt.JwtProvider;
import com.carvigym.api.auth.repository.RefreshTokenRepository;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.UnauthorizedException;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Duration;
import java.time.LocalDateTime;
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
        if (userRepository.existsByUsername(request.getUsername())) {
            throw new BadRequestException("El nombre de usuario ya está en uso");
        }
        if (userRepository.existsByEmail(request.getEmail())) {
            throw new BadRequestException("El email ya está registrado");
        }

        User user = User.builder()
                .username(request.getUsername())
                .email(request.getEmail())
                .passwordHash(passwordEncoder.encode(request.getPassword()))
                .displayName(request.getDisplayName() != null ? request.getDisplayName() : request.getUsername())
                .build();

        user = userRepository.save(user);

        return buildAuthResponse(user, createRefreshToken(user));
    }

    @Transactional
    public AuthResponse login(LoginRequest request) {
        User user = userRepository.findByUsername(request.getUsername())
                .or(() -> userRepository.findByEmail(request.getUsername()))
                .orElseThrow(() -> new UnauthorizedException("Credenciales inválidas"));

        if (!passwordEncoder.matches(request.getPassword(), user.getPasswordHash())) {
            throw new UnauthorizedException("Credenciales inválidas");
        }

        refreshTokenRepository.deleteExpired(LocalDateTime.now());
        return buildAuthResponse(user, createRefreshToken(user));
    }

    @Transactional
    public AuthResponse refresh(RefreshRequest request) {
        String refreshToken = request.getRefreshToken();

        if (!jwtProvider.validateToken(refreshToken)) {
            throw new UnauthorizedException("Refresh token inválido o expirado");
        }

        if (!"refresh".equals(jwtProvider.getTokenType(refreshToken))) {
            throw new UnauthorizedException("Token no es un refresh token");
        }

        Long userId = jwtProvider.getUserIdFromToken(refreshToken);
        String tokenId = jwtProvider.getTokenId(refreshToken);
        RefreshToken session = tokenId == null ? null : refreshTokenRepository.findById(tokenId).orElse(null);
        if (session == null || !session.getUser().getId().equals(userId)) {
            throw new UnauthorizedException("La sesión se ha cerrado, vuelve a iniciar sesión");
        }

        session.setExpiresAt(refreshTokenExpiry());
        return buildAuthResponse(session.getUser(), session.getId());
    }

    @Transactional
    public void logout(String refreshToken) {
        if (refreshToken == null || !jwtProvider.validateToken(refreshToken)
                || !"refresh".equals(jwtProvider.getTokenType(refreshToken))) {
            return;
        }
        String tokenId = jwtProvider.getTokenId(refreshToken);
        if (tokenId != null) {
            refreshTokenRepository.deleteById(tokenId);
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
