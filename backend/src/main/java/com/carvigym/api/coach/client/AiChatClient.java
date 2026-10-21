package com.carvigym.api.coach.client;

import com.carvigym.api.coach.CoachUnavailableException;
import com.carvigym.api.common.exception.BadRequestException;
import com.fasterxml.jackson.databind.JsonNode;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.MediaType;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.HttpClientErrorException;
import org.springframework.web.client.HttpServerErrorException;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;

import java.io.IOException;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/**
 * Minimal client for any OpenAI-compatible chat completions API. Defaults to Groq's free tier;
 * pointing base-url/model elsewhere (Gemini, OpenRouter...) needs no code change.
 */
@Component
@Slf4j
public class AiChatClient {

    public static final String NOT_CONFIGURED =
            "El coach con IA no está configurado. Añade una API key gratuita de Groq para activarlo.";

    public record ChatMessage(String role, String content) {}

    private final String baseUrl;
    private final String model;
    private final Path keyFile;
    private final RestClient http;

    public AiChatClient(@Value("${carvigym.coach.base-url:https://api.groq.com/openai/v1}") String baseUrl,
                        @Value("${carvigym.coach.model:openai/gpt-oss-120b}") String model,
                        @Value("${carvigym.coach.key-file:${user.home}/.carvigym/coach-api-key.txt}") String keyFile) {
        this.baseUrl = baseUrl.endsWith("/") ? baseUrl.substring(0, baseUrl.length() - 1) : baseUrl;
        this.model = model;
        this.keyFile = Path.of(keyFile);
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(Duration.ofSeconds(10));
        factory.setReadTimeout(Duration.ofSeconds(90));
        this.http = RestClient.builder().requestFactory(factory).build();
    }

    /**
     * The key from CARVIGYM_AI_KEY or GROQ_API_KEY, else the key file. Read on every call so
     * dropping the file in place enables the coach without restarting the server.
     */
    Optional<String> apiKey() {
        for (String env : List.of("CARVIGYM_AI_KEY", "GROQ_API_KEY")) {
            String value = System.getenv(env);
            if (value != null && !value.isBlank()) return Optional.of(value.trim());
        }
        try {
            if (Files.isRegularFile(keyFile)) {
                String value = Files.readString(keyFile).trim();
                if (!value.isEmpty()) return Optional.of(value);
            }
        } catch (IOException e) {
            log.warn("No se pudo leer el archivo de la API key del coach: {}", e.getMessage());
        }
        return Optional.empty();
    }

    public boolean isConfigured() {
        return apiKey().isPresent();
    }

    public String model() {
        return model;
    }

    public String provider() {
        String host = URI.create(baseUrl).getHost();
        return host != null ? host : baseUrl;
    }

    public Path keyFile() {
        return keyFile;
    }

    /** Checks the key against the provider and, if it works, stores it in the key file. */
    public void saveKey(String key) {
        String trimmed = key == null ? "" : key.trim();
        if (trimmed.isEmpty() || trimmed.length() > 200 || trimmed.chars().anyMatch(Character::isWhitespace)) {
            throw new BadRequestException("Esa clave no tiene un formato válido");
        }
        try {
            http.get().uri(baseUrl + "/models").header("Authorization", "Bearer " + trimmed).retrieve().toBodilessEntity();
        } catch (HttpClientErrorException e) {
            throw new BadRequestException(e.getStatusCode().value() == 401 || e.getStatusCode().value() == 403
                    ? "La clave no es válida: cópiala de nuevo desde console.groq.com/keys"
                    : "No se pudo comprobar la clave (" + e.getStatusCode().value() + ")");
        } catch (HttpServerErrorException | ResourceAccessException e) {
            throw new CoachUnavailableException("No se pudo conectar con la IA para comprobar la clave. ¿Hay internet?");
        }
        try {
            Files.createDirectories(keyFile.toAbsolutePath().getParent());
            Files.writeString(keyFile, trimmed + System.lineSeparator());
        } catch (IOException e) {
            throw new IllegalStateException("No se pudo guardar la clave en " + keyFile, e);
        }
        log.info("API key del coach guardada en {}", keyFile);
    }

    /** Sends the conversation and returns the assistant's text; with jsonOutput the reply is a JSON object. */
    public String complete(List<ChatMessage> messages, boolean jsonOutput, int maxTokens) {
        String key = apiKey().orElseThrow(() -> new CoachUnavailableException(NOT_CONFIGURED));

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("model", model);
        body.put("messages", messages);
        body.put("max_tokens", maxTokens);
        body.put("temperature", jsonOutput ? 0.4 : 0.7);
        if (model.startsWith("openai/gpt-oss")) {
            // Reasoning models: think briefly and keep the reasoning out of the reply
            body.put("reasoning_effort", "low");
            body.put("include_reasoning", false);
        }
        if (jsonOutput) body.put("response_format", Map.of("type", "json_object"));

        try {
            JsonNode response = http.post()
                    .uri(baseUrl + "/chat/completions")
                    .header("Authorization", "Bearer " + key)
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(body)
                    .retrieve()
                    .body(JsonNode.class);
            String content = response == null ? ""
                    : response.path("choices").path(0).path("message").path("content").asText("");
            if (content.isBlank()) {
                throw new CoachUnavailableException("El coach no ha podido responder. Inténtalo de nuevo.");
            }
            return content.trim();
        } catch (HttpClientErrorException e) {
            int status = e.getStatusCode().value();
            if (status == 401 || status == 403) {
                throw new CoachUnavailableException("La API key del coach no es válida. Revisa la configuración.");
            }
            if (status == 429) {
                throw new CoachUnavailableException(
                        "Has llegado al límite gratuito de la IA por ahora. Prueba de nuevo en un minuto.");
            }
            log.warn("La IA rechazó la petición ({}): {}", status, e.getResponseBodyAsString());
            throw new CoachUnavailableException("La IA ha rechazado la petición (" + status + ").");
        } catch (HttpServerErrorException | ResourceAccessException e) {
            log.warn("Servicio de IA no disponible: {}", e.getMessage());
            throw new CoachUnavailableException("El servicio de IA no responde ahora mismo. Inténtalo más tarde.");
        }
    }
}
