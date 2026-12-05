package com.carvigym.api.config;

import jakarta.servlet.http.HttpServletRequest;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.net.InetAddress;
import java.net.UnknownHostException;
import java.util.ArrayList;
import java.util.List;

/**
 * Resolves the real client IP safely:
 * ignores spoofed {@code X-Forwarded-For} headers unless {@code request.getRemoteAddr()} matches
 * an explicitly configured trusted proxy IP or CIDR block ({@code carvigym.security.trusted-proxies}).
 */
@Slf4j
@Component
public class ClientIpResolver {

    private final List<CidrRule> trustedProxyRules;

    public ClientIpResolver(@Value("${carvigym.security.trusted-proxies:}") List<String> trustedProxies) {
        List<CidrRule> rules = new ArrayList<>();
        if (trustedProxies != null) {
            for (String raw : trustedProxies) {
                if (raw == null || raw.isBlank()) continue;
                for (String token : raw.split(",")) {
                    String trimmed = token.trim();
                    if (trimmed.isEmpty()) continue;
                    CidrRule parsed = CidrRule.parse(trimmed);
                    if (parsed != null) {
                        rules.add(parsed);
                    } else {
                        log.warn("Proxy de confianza inválido ignorado: '{}'", trimmed);
                    }
                }
            }
        }
        this.trustedProxyRules = List.copyOf(rules);
    }

    public String resolve(HttpServletRequest request) {
        if (request == null) {
            return "unknown";
        }
        String remote = normalizeIp(request.getRemoteAddr());
        if (remote == null) {
            return "unknown";
        }
        if (trustedProxyRules.isEmpty() || !isTrustedProxy(remote)) {
            return remote;
        }

        String xff = request.getHeader("X-Forwarded-For");
        if (xff == null || xff.isBlank()) {
            return remote;
        }
        String[] parts = xff.split(",");
        for (int i = parts.length - 1; i >= 0; i--) {
            String candidate = normalizeIp(parts[i]);
            if (candidate == null) {
                return remote;
            }
            if (!isTrustedProxy(candidate)) {
                return candidate;
            }
        }
        return remote;
    }

    public boolean hasProxyHeaders(HttpServletRequest request) {
        if (request == null) return false;
        return hasText(request.getHeader("X-Forwarded-For"))
                || hasText(request.getHeader("Forwarded"))
                || hasText(request.getHeader("X-Real-IP"))
                || hasText(request.getHeader("Via"));
    }

    public boolean isLoopback(String ip) {
        if (ip == null || ip.isBlank()) return false;
        try {
            return InetAddress.getByName(ip.trim()).isLoopbackAddress();
        } catch (UnknownHostException e) {
            return false;
        }
    }

    private boolean isTrustedProxy(String ip) {
        try {
            byte[] addr = InetAddress.getByName(ip).getAddress();
            for (CidrRule rule : trustedProxyRules) {
                if (rule.matches(addr)) {
                    return true;
                }
            }
        } catch (UnknownHostException ignored) {
        }
        return false;
    }

    private static String normalizeIp(String raw) {
        if (raw == null) return null;
        String s = raw.trim();
        if (s.isEmpty() || s.length() > 64) return null;
        if (s.startsWith("[") && s.endsWith("]")) {
            s = s.substring(1, s.length() - 1);
        }
        try {
            return InetAddress.getByName(s).getHostAddress();
        } catch (UnknownHostException e) {
            return null;
        }
    }

    private static boolean hasText(String value) {
        return value != null && !value.isBlank();
    }

    private record CidrRule(byte[] network, int prefixBits) {
        static CidrRule parse(String spec) {
            try {
                String[] parts = spec.split("/", 2);
                byte[] addr = InetAddress.getByName(parts[0].trim()).getAddress();
                int maxBits = addr.length * 8;
                int bits = parts.length == 2 ? Integer.parseInt(parts[1].trim()) : maxBits;
                if (bits < 0 || bits > maxBits) {
                    return null;
                }
                return new CidrRule(addr, bits);
            } catch (Exception e) {
                return null;
            }
        }

        boolean matches(byte[] candidate) {
            if (candidate.length != network.length) {
                return false;
            }
            int fullBytes = prefixBits / 8;
            int remainingBits = prefixBits % 8;
            for (int i = 0; i < fullBytes; i++) {
                if (candidate[i] != network[i]) {
                    return false;
                }
            }
            if (remainingBits > 0) {
                int mask = (0xFF << (8 - remainingBits)) & 0xFF;
                return (candidate[fullBytes] & mask) == (network[fullBytes] & mask);
            }
            return true;
        }
    }
}
