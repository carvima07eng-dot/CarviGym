package com.carvigym.api.auth.jwt;

import io.jsonwebtoken.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import javax.crypto.SecretKey;
import java.util.Date;
import java.util.Optional;
import java.util.UUID;

@Component
public class JwtProvider {

    public static final String ISSUER = "carvigym-api";
    public static final String AUDIENCE = "carvigym-client";
    private static final long CLOCK_SKEW_SECONDS = 30L;

    private final SecretKey key;
    private final long accessTokenExpiration;
    private final long refreshTokenExpiration;

    public JwtProvider(JwtKeyProvider keyProvider,
                       @Value("${jwt.access-token-expiration}") long accessTokenExpiration,
                       @Value("${jwt.refresh-token-expiration}") long refreshTokenExpiration) {
        this.key = keyProvider.key();
        this.accessTokenExpiration = accessTokenExpiration;
        this.refreshTokenExpiration = refreshTokenExpiration;
    }

    public String generateAccessToken(Long userId, String username) {
        return generateAccessToken(userId, username, 0);
    }

    public String generateAccessToken(Long userId, String username, int tokenVersion) {
        return generateToken(userId, username, accessTokenExpiration, "access", UUID.randomUUID().toString(), tokenVersion);
    }

    public String generateRefreshToken(Long userId, String username, String tokenId) {
        return generateRefreshToken(userId, username, tokenId, 0);
    }

    public String generateRefreshToken(Long userId, String username, String tokenId, int tokenVersion) {
        return generateToken(userId, username, refreshTokenExpiration, "refresh", tokenId, tokenVersion);
    }

    public String generateRefreshToken(Long userId, String username, String tokenId, int tokenVersion, long expirationMs) {
        long clamped = Math.max(1000L, Math.min(expirationMs, refreshTokenExpiration));
        return generateToken(userId, username, clamped, "refresh", tokenId, tokenVersion);
    }

    public long getAccessTokenExpiration() {
        return accessTokenExpiration;
    }

    public long getRefreshTokenExpiration() {
        return refreshTokenExpiration;
    }

    private String generateToken(Long userId, String username, long expiration, String type, String tokenId, int tokenVersion) {
        Date now = new Date();
        Date expiryDate = new Date(now.getTime() + expiration);

        return Jwts.builder()
                .id(tokenId)
                .issuer(ISSUER)
                .audience().add(AUDIENCE).and()
                .subject(userId.toString())
                .claim("username", username)
                .claim("type", type)
                .claim("ver", tokenVersion)
                .issuedAt(now)
                .expiration(expiryDate)
                .signWith(key, Jwts.SIG.HS256)
                .compact();
    }

    public Long getUserIdFromToken(String token) {
        Claims claims = parseToken(token);
        return Long.parseLong(claims.getSubject());
    }

    public String getUsernameFromToken(String token) {
        Claims claims = parseToken(token);
        return claims.get("username", String.class);
    }

    public String getTokenId(String token) {
        return parseToken(token).getId();
    }

    public String getTokenType(String token) {
        Claims claims = parseToken(token);
        return claims.get("type", String.class);
    }

    public int extractTokenVersion(Claims claims) {
        if (claims == null) {
            return -1;
        }
        Number ver = claims.get("ver", Number.class);
        return ver == null ? -1 : ver.intValue();
    }

    public Optional<Claims> parseClaims(String token) {
        if (token == null || token.isBlank()) {
            return Optional.empty();
        }
        try {
            return Optional.of(parseToken(token));
        } catch (JwtException | IllegalArgumentException e) {
            return Optional.empty();
        }
    }

    public boolean validateToken(String token) {
        return parseClaims(token).isPresent();
    }

    private Claims parseToken(String token) {
        Jws<Claims> jws = Jwts.parser()
                .verifyWith(key)
                .requireIssuer(ISSUER)
                .requireAudience(AUDIENCE)
                .clockSkewSeconds(CLOCK_SKEW_SECONDS)
                .build()
                .parseSignedClaims(token);
        if (!"HS256".equals(jws.getHeader().getAlgorithm())) {
            throw new JwtException("Algoritmo JWT no permitido");
        }
        return jws.getPayload();
    }
}
