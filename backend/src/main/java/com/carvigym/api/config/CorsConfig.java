package com.carvigym.api.config;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.env.Environment;
import org.springframework.core.env.Profiles;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.CorsConfigurationSource;
import org.springframework.web.cors.UrlBasedCorsConfigurationSource;

import java.util.List;

@Configuration
public class CorsConfig {

    private final List<String> allowedOrigins;
    private final Environment environment;

    public CorsConfig(@Value("${cors.allowed-origins}") List<String> allowedOrigins,
                      Environment environment) {
        this.allowedOrigins = allowedOrigins;
        this.environment = environment;
        validateOrigins();
    }

    private void validateOrigins() {
        validateAllowedOrigins(allowedOrigins, environment);
    }

    static void validateAllowedOrigins(List<String> allowedOrigins, Environment environment) {
        if (environment != null && environment.acceptsProfiles(Profiles.of("local", "h2", "test"))) {
            return;
        }
        if (allowedOrigins == null || allowedOrigins.isEmpty()) {
            throw new IllegalStateException("CORS allowed-origins debe estar configurado expl\u00edcitamente en producci\u00f3n.");
        }
        for (String origin : allowedOrigins) {
            if (origin == null) continue;
            String trimmed = origin.trim();
            if (trimmed.isEmpty()) continue;
            // Public/prod deployments must declare explicit origins. Wildcards like
            // http://localhost:* are convenient for dev but weaken origin boundaries when
            // a real deployment forgets to override them.
            if ("*".equals(trimmed)
                    || "*://*".equals(trimmed)
                    || trimmed.contains("*")) {
                throw new IllegalStateException(
                        "CORS wildcard '" + trimmed + "' no est\u00e1 permitido fuera de los perfiles local/h2/test. "
                                + "Configura CORS_ALLOWED_ORIGINS con or\u00edgenes expl\u00edcitos.");
            }
            if (!(trimmed.startsWith("https://") || trimmed.startsWith("http://"))) {
                throw new IllegalStateException("Origen CORS inv\u00e1lido: " + trimmed);
            }
        }
    }

    @Bean
    public CorsConfigurationSource corsConfigurationSource() {
        CorsConfiguration configuration = new CorsConfiguration();
        configuration.setAllowedOriginPatterns(allowedOrigins);
        configuration.setAllowedMethods(List.of("GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"));
        configuration.setAllowedHeaders(List.of(
                "Authorization", "Content-Type", "Accept", "If-None-Match", "X-Requested-With", "X-Request-Id"
        ));
        configuration.setExposedHeaders(List.of("Retry-After", "ETag", "Content-Disposition"));
        configuration.setAllowCredentials(false);
        configuration.setMaxAge(3600L);

        UrlBasedCorsConfigurationSource source = new UrlBasedCorsConfigurationSource();
        source.registerCorsConfiguration("/**", configuration);
        return source;
    }
}
