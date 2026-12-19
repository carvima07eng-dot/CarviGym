package com.carvigym.api.config;

import com.carvigym.api.auth.jwt.JwtAuthFilter;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.web.servlet.FilterRegistrationBean;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.env.Environment;
import org.springframework.core.env.Profiles;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.security.authentication.AuthenticationManager;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.authentication.configuration.AuthenticationConfiguration;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configuration.EnableWebSecurity;
import org.springframework.security.config.annotation.web.configurers.AbstractHttpConfigurer;
import org.springframework.security.config.annotation.web.configurers.HeadersConfigurer;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.HttpStatusEntryPoint;
import org.springframework.security.web.authentication.UsernamePasswordAuthenticationFilter;
import org.springframework.security.web.header.writers.CrossOriginOpenerPolicyHeaderWriter;
import org.springframework.security.web.header.writers.ReferrerPolicyHeaderWriter;
import org.springframework.web.filter.CorsFilter;

@Configuration
@EnableWebSecurity
@RequiredArgsConstructor
public class SecurityConfig {

    private static final String DEFAULT_API_CSP =
            "default-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'";

    private final JwtAuthFilter jwtAuthFilter;
    private final RateLimitFilter rateLimitFilter;
    private final Environment environment;

    @Value("${carvigym.security.bcrypt-strength:12}")
    private int bcryptStrength;

    @Value("${carvigym.openapi.public-enabled:false}")
    private boolean openApiPublicEnabled;

    @Value("${carvigym.security.hsts.enabled:false}")
    private boolean hstsEnabled;

    @Value("${carvigym.security.hsts.max-age-seconds:31536000}")
    private long hstsMaxAgeSeconds;

    @Bean
    public FilterRegistrationBean<RateLimitFilter> rateLimitFilterRegistration(RateLimitFilter filter) {
        FilterRegistrationBean<RateLimitFilter> registration = new FilterRegistrationBean<>(filter);
        // Mounted explicitly inside Spring Security chain after CorsFilter so 429 preserves CORS headers.
        registration.setEnabled(false);
        return registration;
    }

    @Bean
    public FilterRegistrationBean<JwtAuthFilter> jwtAuthFilterRegistration(JwtAuthFilter filter) {
        FilterRegistrationBean<JwtAuthFilter> registration = new FilterRegistrationBean<>(filter);
        registration.setEnabled(false);
        return registration;
    }

    @Bean
    public SecurityFilterChain filterChain(HttpSecurity http) throws Exception {
        http
                .csrf(AbstractHttpConfigurer::disable)
                .cors(Customizer.withDefaults())
                .sessionManagement(session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
                .headers(headers -> {
                    headers.frameOptions(HeadersConfigurer.FrameOptionsConfig::deny);
                    headers.contentTypeOptions(Customizer.withDefaults());
                    headers.referrerPolicy(r -> r.policy(ReferrerPolicyHeaderWriter.ReferrerPolicy.NO_REFERRER));
                    headers.permissionsPolicy(p -> p.policy("camera=(), microphone=(), geolocation=(), payment=(), usb=()"));
                    if (hstsEnabled) {
                        headers.httpStrictTransportSecurity(hsts -> hsts
                                .includeSubDomains(true)
                                .maxAgeInSeconds(hstsMaxAgeSeconds));
                    } else {
                        headers.httpStrictTransportSecurity(HeadersConfigurer.HstsConfig::disable);
                    }
                    headers.crossOriginOpenerPolicy(coop -> coop
                            .policy(CrossOriginOpenerPolicyHeaderWriter.CrossOriginOpenerPolicy.SAME_ORIGIN));
                    headers.addHeaderWriter((request, response) -> {
                        String uri = RateLimitFilter.normalizePath(request.getRequestURI());
                        boolean isUpload = uri != null && uri.startsWith("/uploads/");
                        boolean isSwagger = uri != null && (uri.startsWith("/swagger-ui") || "/swagger-ui.html".equals(uri));
                        boolean isHtmlExport = uri != null && uri.endsWith(".html") && uri.contains("/export/");

                        if (!response.containsHeader("Cross-Origin-Resource-Policy")) {
                            response.setHeader("Cross-Origin-Resource-Policy", isUpload ? "cross-origin" : "same-origin");
                        }
                        // UploadController sets sandbox CSP on 200/304; error responses still receive DEFAULT_API_CSP
                        if (!isSwagger && !isHtmlExport && !response.containsHeader("Content-Security-Policy")) {
                            response.setHeader("Content-Security-Policy", DEFAULT_API_CSP);
                        }
                    });
                })
                .authorizeHttpRequests(auth -> {
                    auth.requestMatchers(HttpMethod.POST,
                                    "/api/auth/register",
                                    "/api/auth/login",
                                    "/api/auth/refresh",
                                    "/api/auth/logout")
                            .permitAll()
                            .requestMatchers(HttpMethod.GET, "/api/health").permitAll()
                            .requestMatchers(HttpMethod.HEAD, "/api/health", "/uploads/**", "/download/**").permitAll();
                    // Defense-in-depth: only expose shutdown permitAll when local profile is active
                    // (controller is @Profile("local") and has its own loopback+token checks).
                    if (environment.acceptsProfiles(Profiles.of("local"))) {
                        auth.requestMatchers(HttpMethod.POST, "/internal/shutdown").permitAll();
                    }
                    auth.requestMatchers("/ws/**").permitAll()
                            .requestMatchers(HttpMethod.GET, "/uploads/**", "/download/**").permitAll()
                            .requestMatchers(HttpMethod.GET, "/api/exercises/**").permitAll()
                            .requestMatchers(HttpMethod.GET, "/api/routines/public").permitAll();

                    if (openApiPublicEnabled) {
                        auth.requestMatchers(HttpMethod.GET,
                                "/swagger-ui/**", "/api-docs/**", "/swagger-ui.html").permitAll();
                    }

                    auth.anyRequest().authenticated();
                })
                // 401/403 JSON (consistent with API error shape) so clients can react reliably.
                .exceptionHandling(e -> e
                        .authenticationEntryPoint((request, response, ex) -> {
                            response.setStatus(HttpStatus.UNAUTHORIZED.value());
                            response.setContentType("application/json;charset=UTF-8");
                            response.getWriter().write("{\"status\":401,\"error\":\"No autenticado\"}");
                        })
                        .accessDeniedHandler((request, response, ex) -> {
                            response.setStatus(HttpStatus.FORBIDDEN.value());
                            response.setContentType("application/json;charset=UTF-8");
                            response.getWriter().write("{\"status\":403,\"error\":\"Acceso denegado\"}");
                        }))
                .addFilterAfter(rateLimitFilter, CorsFilter.class)
                .addFilterBefore(jwtAuthFilter, UsernamePasswordAuthenticationFilter.class);

        return http.build();
    }

    @Bean
    public PasswordEncoder passwordEncoder() {
        int clamped = Math.max(4, Math.min(15, bcryptStrength));
        return new BCryptPasswordEncoder(clamped);
    }

    @Bean
    public AuthenticationManager authenticationManager(AuthenticationConfiguration config) throws Exception {
        return config.getAuthenticationManager();
    }
}
