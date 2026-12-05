package com.carvigym.api.auth.jwt;

import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import io.jsonwebtoken.Claims;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import lombok.RequiredArgsConstructor;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.web.authentication.WebAuthenticationDetailsSource;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.util.Collections;

@Component
@RequiredArgsConstructor
public class JwtAuthFilter extends OncePerRequestFilter {

    private final JwtProvider jwtProvider;
    private final UserRepository userRepository;
    private final TokenRevocationService tokenRevocationService;

    @Override
    protected void doFilterInternal(HttpServletRequest request,
                                     HttpServletResponse response,
                                     FilterChain filterChain) throws ServletException, IOException {
        String token = extractToken(request);

        if (token != null) {
            Claims claims = jwtProvider.parseClaims(token).orElse(null);
            if (claims != null && "access".equals(claims.get("type", String.class))) {
                String jti = claims.getId();
                if (jti != null && !jti.isBlank() && !tokenRevocationService.isRevoked(jti)) {
                    try {
                        Long userId = Long.parseLong(claims.getSubject());
                        int tokenVersion = jwtProvider.extractTokenVersion(claims);
                        User user = userRepository.findById(userId).orElse(null);
                        int currentVersion = (user != null && user.getTokenVersion() != null) ? user.getTokenVersion() : 0;
                        if (user != null && tokenVersion == currentVersion) {
                            UsernamePasswordAuthenticationToken authentication =
                                    new UsernamePasswordAuthenticationToken(user, null, Collections.emptyList());
                            authentication.setDetails(new WebAuthenticationDetailsSource().buildDetails(request));
                            SecurityContextHolder.getContext().setAuthentication(authentication);
                        }
                    } catch (NumberFormatException ignored) {
                        // Malformed subject claim; proceed unauthenticated.
                    }
                }
            }
        }

        filterChain.doFilter(request, response);
    }

    private String extractToken(HttpServletRequest request) {
        String bearerToken = request.getHeader("Authorization");
        if (StringUtils.hasText(bearerToken) && bearerToken.startsWith("Bearer ")) {
            return bearerToken.substring(7);
        }
        return null;
    }
}
