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
import org.springframework.web.client.RestClientException;

import java.io.IOException;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.attribute.PosixFilePermissions;
import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.regex.Pattern;

/**
 * Minimal client for any OpenAI-compatible chat completions API. Defaults to Groq's free tier;
 * provides a dedicated low-latency client/model path for live Spotter voice interactions.
 */
@Component
@Slf4j
public class AiChatClient {

    public static final String NOT_CONFIGURED =
            "El coach con IA no está configurado. Añade una API key gratuita de Groq para activarlo.";

    private static final Pattern VALID_KEY_PATTERN = Pattern.compile("^[!-~]{1,200}$");

    public record ChatMessage(String role, String content) {}

    private final String baseUrl;
    private final String model;
    private final String spotterModel;
    private final Path keyFile;
    private final RestClient http;
    private final RestClient spotterHttp;

    public AiChatClient(@Value("${carvigym.coach.base-url:https://api.groq.com/openai/v1}") String baseUrl,
                        @Value("${carvigym.coach.model:openai/gpt-oss-120b}") String model,
                        @Value("${carvigym.coach.spotter-model:llama-3.3-70b-versatile}") String spotterModel,
                        @Value("${carvigym.coach.key-file:${user.home}/.carvigym/coach-api-key.txt}") String keyFile) {
        this.baseUrl = baseUrl.endsWith("/") ? baseUrl.substring(0, baseUrl.length() - 1) : baseUrl;
        this.model = model;
        this.spotterModel = (spotterModel != null && !spotterModel.isBlank()) ? spotterModel.trim() : model;
        this.keyFile = Path.of(keyFile);

        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(Duration.ofSeconds(10));
        factory.setReadTimeout(Duration.ofSeconds(60));
        this.http = RestClient.builder().requestFactory(factory).build();

        SimpleClientHttpRequestFactory fastFactory = new SimpleClientHttpRequestFactory();
        fastFactory.setConnectTimeout(Duration.ofSeconds(2));
        fastFactory.setReadTimeout(Duration.ofSeconds(4));
        this.spotterHttp = RestClient.builder().requestFactory(fastFactory).build();
    }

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

    public String spotterModel() {
        return spotterModel;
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
        if (!VALID_KEY_PATTERN.matcher(trimmed).matches()) {
            throw new BadRequestException("Esa clave no tiene un formato válido");
        }
        for (String env : List.of("CARVIGYM_AI_KEY", "GROQ_API_KEY")) {
            String existing = System.getenv(env);
            if (existing != null && !existing.isBlank()) {
                throw new BadRequestException(
                        "La clave de IA está fijada por la configuración del entorno del servidor. "
                                + "Actualízala en la configuración de despliegue y reinicia el servicio.");
            }
        }
        try {
            http.get().uri(baseUrl + "/models").header("Authorization", "Bearer " + trimmed).retrieve().toBodilessEntity();
        } catch (HttpClientErrorException e) {
            throw new BadRequestException(e.getStatusCode().value() == 401 || e.getStatusCode().value() == 403
                    ? "La clave no es válida: compruébala en el panel del proveedor de IA"
                    : "No se pudo comprobar la clave (" + e.getStatusCode().value() + ")");
        } catch (HttpServerErrorException | ResourceAccessException e) {
            throw new CoachUnavailableException("No se pudo conectar con la IA para comprobar la clave. ¿Hay internet?");
        } catch (RestClientException e) {
            throw new CoachUnavailableException("Respuesta inesperada del proveedor de IA al comprobar la clave.");
        }
        Path tmp = null;
        try {
            Path abs = keyFile.toAbsolutePath();
            Path parent = abs.getParent();
            Files.createDirectories(parent);
            tmp = Files.createTempFile(parent, "coach-key-", ".tmp");
            Files.writeString(tmp, trimmed + System.lineSeparator());
            try {
                Files.setPosixFilePermissions(tmp, PosixFilePermissions.fromString("rw-------"));
            } catch (UnsupportedOperationException ignored) {
                // Windows uses profile ACLs instead of POSIX permissions
            }
            Files.move(tmp, abs, StandardCopyOption.REPLACE_EXISTING);
            tmp = null;
        } catch (IOException e) {
            if (tmp != null) {
                try {
                    Files.deleteIfExists(tmp);
                } catch (IOException ignored) {}
            }
            log.error("No se pudo guardar la API key del coach en {}", keyFile, e);
            throw new CoachUnavailableException("No se pudo guardar la clave en el servidor");
        }
        log.info("API key del coach guardada correctamente");
    }

    /** Sends the conversation using the primary model; with jsonOutput the reply is a JSON object. */
    public String complete(List<ChatMessage> messages, boolean jsonOutput, int maxTokens) {
        return doComplete(http, model, messages, jsonOutput, maxTokens);
    }

    /** Low-latency completion for live Spotter voice feedback (2s connect / 4s read timeout). */
    public String completeFast(List<ChatMessage> messages, int maxTokens) {
        return doComplete(spotterHttp, spotterModel, messages, false, maxTokens);
    }

    private String doComplete(RestClient client, String targetModel, List<ChatMessage> messages,
                              boolean jsonOutput, int maxTokens) {
        String key = apiKey().orElseThrow(() -> new CoachUnavailableException(NOT_CONFIGURED));

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("model", targetModel);
        body.put("messages", messages);
        body.put("max_tokens", maxTokens);
        body.put("temperature", jsonOutput ? 0.4 : 0.7);
        if (targetModel.startsWith("openai/gpt-oss")) {
            body.put("reasoning_effort", "low");
            body.put("include_reasoning", false);
        }
        if (jsonOutput) body.put("response_format", Map.of("type", "json_object"));

        try {
            JsonNode response = client.post()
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
        } catch (RestClientException e) {
            log.warn("Error procesando respuesta de la IA: {}", e.getMessage());
            throw new CoachUnavailableException("El servicio de IA devolvió una respuesta inesperada.");
        }
    }
}
