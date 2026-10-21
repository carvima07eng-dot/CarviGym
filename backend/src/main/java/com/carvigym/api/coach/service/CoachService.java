package com.carvigym.api.coach.service;

import com.carvigym.api.coach.CoachUnavailableException;
import com.carvigym.api.coach.client.AiChatClient;
import com.carvigym.api.coach.client.AiChatClient.ChatMessage;
import com.carvigym.api.coach.dto.CoachConversationDTO;
import com.carvigym.api.coach.dto.CoachMessageDTO;
import com.carvigym.api.coach.dto.CoachStatusDTO;
import com.carvigym.api.coach.entity.CoachConversation;
import com.carvigym.api.coach.entity.CoachMessage;
import com.carvigym.api.coach.repository.CoachConversationRepository;
import com.carvigym.api.coach.repository.CoachMessageRepository;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.routine.dto.RoutineCreateRequest;
import com.carvigym.api.routine.dto.RoutineDTO;
import com.carvigym.api.routine.dto.RoutineExerciseRequest;
import com.carvigym.api.routine.service.RoutineService;
import com.carvigym.api.user.entity.User;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.text.Normalizer;
import java.time.LocalDateTime;
import java.util.*;
import java.util.stream.Collectors;

/** The AI coach: a chat that knows the athlete's data, and a routine generator. */
@Service
@RequiredArgsConstructor
public class CoachService {

    static final int HISTORY_SENT = 20;
    static final int HISTORY_SHOWN = 100;
    static final int MAX_REPLY_CHARS = 8000;
    static final int MAX_TITLE_CHARS = 60;

    static final String INSTRUCTIONS = """
            Eres el Coach de CarviGym, un entrenador personal experto en fuerza, hipertrofia y hábitos saludables.
            Hablas en español de España, con un tono cercano y motivador pero directo y honesto.
            Personaliza cada respuesta con los datos reales del atleta que aparecen abajo (pesos, récords, \
            recuperación, objetivo). No inventes datos que no estén ahí.
            Sé breve: como máximo unas 150 palabras, salvo que te pida un plan detallado. Usa listas cortas con \
            guiones y **negritas** para lo importante. No uses tablas ni encabezados.
            Cuando hables de progresar, da una sobrecarga concreta (por ejemplo +2,5 kg o +1 repetición).
            Si menciona dolor, lesiones o problemas médicos, no diagnostiques: recomienda parar y consultar a un \
            profesional sanitario.
            Si te pregunta algo ajeno al entrenamiento, la nutrición, el descanso o la app, reconduce la \
            conversación con amabilidad.
            """;

    static final String ROUTINE_INSTRUCTIONS = """
            Eres el Coach de CarviGym y diseñas rutinas de gimnasio personalizadas.
            Responde SOLO con un objeto JSON con esta forma exacta:
            {"name": "nombre corto (máx. 40 caracteres)", "description": "una frase (máx. 160 caracteres)", \
            "exercises": [{"exercise": "nombre exacto del catálogo", "sets": 3, "reps": "8-10", \
            "restSeconds": 90, "note": "consejo breve de técnica"}]}
            Reglas: entre 4 y 7 ejercicios; usa SOLO ejercicios del catálogo, escribiendo el nombre exactamente \
            igual; sets entre 2 y 6; restSeconds entre 45 y 240; ordena de multiarticulares a aislamiento; \
            adapta el volumen a la experiencia, el objetivo y la recuperación actual del atleta.
            """;

    private final AiChatClient client;
    private final CoachContextBuilder contextBuilder;
    private final CoachMessageRepository messageRepository;
    private final CoachConversationRepository conversationRepository;
    private final ExerciseRepository exerciseRepository;
    private final RoutineService routineService;
    private final ObjectMapper json;

    public CoachStatusDTO status() {
        return new CoachStatusDTO(client.isConfigured(), client.provider(), client.model());
    }

    public void saveKey(String key) {
        client.saveKey(key);
    }

    @Transactional(readOnly = true)
    public List<CoachConversationDTO> conversations(Long userId) {
        return conversationRepository.findByUserIdOrderByUpdatedAtDescIdDesc(userId).stream()
                .map(c -> new CoachConversationDTO(c.getId(), c.getTitle(), c.getCreatedAt(), c.getUpdatedAt()))
                .toList();
    }

    /** The messages of one saved chat, or of the most recent one when no id is given. */
    @Transactional(readOnly = true)
    public List<CoachMessageDTO> history(Long userId, Long conversationId) {
        Optional<CoachConversation> conversation = conversationId != null
                ? Optional.of(owned(userId, conversationId))
                : conversationRepository.findFirstByUserIdOrderByUpdatedAtDescIdDesc(userId);
        if (conversation.isEmpty()) return List.of();
        List<CoachMessage> newest = messageRepository.findByConversationIdOrderByCreatedAtDescIdDesc(
                conversation.get().getId(), PageRequest.of(0, HISTORY_SHOWN));
        List<CoachMessageDTO> out = newest.stream().map(CoachService::toDTO).collect(Collectors.toList());
        Collections.reverse(out);
        return out;
    }

    /**
     * Answers the question within the given chat, or starts a new one titled after it. Both turns, and
     * a new chat, are stored only once the AI has replied.
     */
    public CoachMessageDTO ask(User user, String question, Long conversationId) {
        if (!client.isConfigured()) throw new CoachUnavailableException(AiChatClient.NOT_CONFIGURED);

        CoachConversation conversation = conversationId != null ? owned(user.getId(), conversationId) : null;
        List<CoachMessage> recent = conversation == null ? new ArrayList<>()
                : new ArrayList<>(messageRepository.findByConversationIdOrderByCreatedAtDescIdDesc(
                        conversation.getId(), PageRequest.of(0, HISTORY_SENT)));
        Collections.reverse(recent);
        // The conversation sent to the model has to start with the user
        while (!recent.isEmpty() && !"user".equals(recent.get(0).getRole())) recent.remove(0);

        List<ChatMessage> messages = new ArrayList<>();
        messages.add(new ChatMessage("system", INSTRUCTIONS + "\n" + contextBuilder.build(user)));
        recent.forEach(m -> messages.add(new ChatMessage(m.getRole(), m.getContent())));
        messages.add(new ChatMessage("user", question.trim()));

        String reply = client.complete(messages, false, 2048);
        if (reply.length() > MAX_REPLY_CHARS) reply = reply.substring(0, MAX_REPLY_CHARS);

        LocalDateTime now = LocalDateTime.now();
        if (conversation == null) {
            conversation = CoachConversation.builder().user(user).title(title(question)).createdAt(now).build();
        }
        conversation.setUpdatedAt(now);
        conversation = conversationRepository.save(conversation);
        messageRepository.save(CoachMessage.builder().user(user).conversation(conversation).role("user")
                .content(question.trim()).createdAt(now).build());
        CoachMessage answer = messageRepository.save(CoachMessage.builder().user(user).conversation(conversation)
                .role("assistant").content(reply).createdAt(now.plusNanos(1000)).build());
        return toDTO(answer);
    }

    @Transactional
    public void deleteConversation(Long userId, Long conversationId) {
        CoachConversation conversation = owned(userId, conversationId);
        messageRepository.deleteByConversationId(conversation.getId());
        conversationRepository.delete(conversation);
    }

    /** Deletes every saved chat of the user. */
    @Transactional
    public void clear(Long userId) {
        messageRepository.deleteByUserId(userId);
        conversationRepository.deleteByUserId(userId);
    }

    private CoachConversation owned(Long userId, Long conversationId) {
        return conversationRepository.findByIdAndUserId(conversationId, userId)
                .orElseThrow(() -> new ResourceNotFoundException("Conversación no encontrada"));
    }

    /** The first question on one line, cut to fit the chat list. */
    static String title(String question) {
        String line = question.trim().replaceAll("\\s+", " ");
        return line.length() <= MAX_TITLE_CHARS ? line : line.substring(0, MAX_TITLE_CHARS - 1).trim() + "…";
    }

    /** Asks the AI for a routine built only from catalogue exercises and saves it to the user's routines. */
    public RoutineDTO generateRoutine(User user, String goal) {
        if (!client.isConfigured()) throw new CoachUnavailableException(AiChatClient.NOT_CONFIGURED);

        List<Exercise> catalogue = exerciseRepository.findAll().stream()
                .filter(e -> Boolean.TRUE.equals(e.getIsDefault())
                        || (e.getCreatedBy() != null && e.getCreatedBy().getId().equals(user.getId())))
                .sorted(Comparator.comparing((Exercise e) -> e.getMuscleGroup().name()).thenComparing(Exercise::getName))
                .toList();
        String catalogueText = catalogue.stream()
                .map(e -> "- " + e.getName() + " (" + CoachContextBuilder.MUSCLES.getOrDefault(
                        e.getMuscleGroup().name(), e.getMuscleGroup().name()) + ")")
                .collect(Collectors.joining("\n"));

        String prompt = "Petición del atleta: " + goal.trim() + "\n\n" + contextBuilder.build(user)
                + "\nCATÁLOGO DE EJERCICIOS:\n" + catalogueText;
        String reply = client.complete(List.of(
                new ChatMessage("system", ROUTINE_INSTRUCTIONS),
                new ChatMessage("user", prompt)), true, 4096);

        JsonNode generated;
        try {
            generated = json.readTree(reply);
        } catch (JsonProcessingException e) {
            throw new CoachUnavailableException("La IA no devolvió una rutina válida. Inténtalo de nuevo.");
        }
        return routineService.createRoutine(toRoutineRequest(generated, catalogue), user);
    }

    /** Maps the AI's JSON to a routine request, keeping only exercises that exist and clamping the numbers. */
    static RoutineCreateRequest toRoutineRequest(JsonNode generated, List<Exercise> catalogue) {
        Map<String, Exercise> byName = new HashMap<>();
        for (Exercise e : catalogue) byName.put(normalize(e.getName()), e);

        List<RoutineExerciseRequest> exercises = new ArrayList<>();
        Set<Long> used = new HashSet<>();
        for (JsonNode item : generated.path("exercises")) {
            Exercise e = byName.get(normalize(item.path("exercise").asText("")));
            if (e == null || !used.add(e.getId())) continue;
            RoutineExerciseRequest r = new RoutineExerciseRequest();
            r.setExerciseId(e.getId());
            r.setTargetSets(Math.max(2, Math.min(6, item.path("sets").asInt(3))));
            String reps = item.path("reps").asText("10").trim();
            r.setTargetReps(reps.isEmpty() || reps.length() > 10 ? "10" : reps);
            r.setRestSeconds(Math.max(45, Math.min(240, item.path("restSeconds").asInt(90))));
            String note = item.path("note").asText("").trim();
            if (!note.isEmpty()) r.setNotes(note.length() > 250 ? note.substring(0, 250) : note);
            exercises.add(r);
            if (exercises.size() == 8) break;
        }
        if (exercises.isEmpty()) {
            throw new CoachUnavailableException("La IA no eligió ejercicios válidos. Prueba a describir la rutina de otra forma.");
        }

        RoutineCreateRequest request = new RoutineCreateRequest();
        String name = generated.path("name").asText("").trim();
        request.setName(name.isEmpty() ? "Rutina del Coach" : name.length() > 40 ? name.substring(0, 40) : name);
        String description = generated.path("description").asText("").trim();
        request.setDescription((description.length() > 160 ? description.substring(0, 160) : description)
                + (description.isEmpty() ? "" : " ") + "· Creada con el Coach IA");
        request.setIsPublic(false);
        request.setExercises(exercises);
        return request;
    }

    static String normalize(String name) {
        return Normalizer.normalize(name, Normalizer.Form.NFD)
                .replaceAll("\\p{M}", "")
                .toLowerCase(Locale.ROOT)
                .replaceAll("[^a-z0-9]+", " ")
                .trim();
    }

    private static CoachMessageDTO toDTO(CoachMessage m) {
        return new CoachMessageDTO(m.getId(), m.getConversation().getId(), m.getRole(), m.getContent(), m.getCreatedAt());
    }
}
