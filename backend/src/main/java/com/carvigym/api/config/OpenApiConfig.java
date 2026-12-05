package com.carvigym.api.config;

import io.swagger.v3.oas.models.Components;
import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.info.Contact;
import io.swagger.v3.oas.models.info.Info;
import io.swagger.v3.oas.models.security.SecurityRequirement;
import io.swagger.v3.oas.models.security.SecurityScheme;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class OpenApiConfig {

    @Value("${carvigym.openapi.contact-email:security@carvigym.app}")
    private String contactEmail;

    @Bean
    public OpenAPI carviGymOpenAPI() {
        return new OpenAPI()
                .info(new Info()
                        .title("CarviGym API")
                        .description("API REST para la plataforma de entrenamiento fitness CarviGym")
                        .version("4.0.0")
                        .contact(new Contact()
                                .name("CarviGym")
                                .email(contactEmail)))
                .addSecurityItem(new SecurityRequirement().addList("Bearer Authentication"))
                .components(new Components()
                        .addSecuritySchemes("Bearer Authentication",
                                new SecurityScheme()
                                        .type(SecurityScheme.Type.HTTP)
                                        .bearerFormat("JWT")
                                        .scheme("bearer")));
    }
}
