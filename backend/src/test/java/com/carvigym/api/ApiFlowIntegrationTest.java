package com.carvigym.api;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("h2")
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_EACH_TEST_METHOD)
class ApiFlowIntegrationTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper json;

    private JsonNode call(MockHttpServletRequestBuilder request, String token, Object body, int expectedStatus)
            throws Exception {
        if (token != null) request.header("Authorization", "Bearer " + token);
        if (body != null) request.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(body));
        String response = mvc.perform(request).andExpect(status().is(expectedStatus))
                .andReturn().getResponse().getContentAsString();
        return response.isEmpty() ? null : json.readTree(response);
    }

    private JsonNode register(String username) throws Exception {
        return call(post("/api/auth/register"), null, Map.of(
                "username", username, "email", username + "@test.com",
                "password", "Secret123!", "displayName", username.toUpperCase()), 201);
    }

    @Test
    void loginAcceptsUsernameOrEmail() throws Exception {
        register("ana");

        JsonNode byUsername = call(post("/api/auth/login"), null,
                Map.of("username", "ana", "password", "Secret123!"), 200);
        JsonNode byEmail = call(post("/api/auth/login"), null,
                Map.of("username", "ana@test.com", "password", "Secret123!"), 200);

        assertThat(byUsername.get("accessToken").asText()).isNotBlank();
        assertThat(byEmail.get("userId").asLong()).isEqualTo(byUsername.get("userId").asLong());
        call(post("/api/auth/login"), null, Map.of("username", "ana", "password", "wrong"), 401);
    }

    @Test
    void finishingWorkoutUpdatesStreakRanksRecordsAndChallenges() throws Exception {
        String token = register("luis").get("accessToken").asText();

        JsonNode challenges = call(get("/api/gamification/challenges"), token, null, 200);
        assertThat(challenges.size()).as("challenges are seeded on startup").isGreaterThan(0);
        long workoutsChallenge = -1;
        for (JsonNode c : challenges) {
            if ("total_workouts".equals(c.get("targetMetric").asText())) workoutsChallenge = c.get("id").asLong();
        }
        assertThat(workoutsChallenge).isPositive();
        call(post("/api/gamification/challenges/" + workoutsChallenge + "/join"), token, null, 204);

        JsonNode exercises = call(get("/api/exercises").param("muscleGroup", "CHEST"), token, null, 200);
        long benchId = exercises.get(0).get("id").asLong();

        long workoutId = call(post("/api/workouts"), token, Map.of("isLive", false), 201).get("id").asLong();
        JsonNode set = call(post("/api/workouts/" + workoutId + "/sets"), token,
                Map.of("exerciseId", benchId, "weight", 100, "reps", 5, "rpe", 8), 201);
        assertThat(set.get("estimated1RM").asDouble()).isCloseTo(116.67, org.assertj.core.data.Offset.offset(0.01));

        JsonNode finished = call(put("/api/workouts/" + workoutId + "/finish"), token, null, 200);
        assertThat(finished.get("totalVolume").asDouble()).isEqualTo(500.0);

        assertThat(call(get("/api/gamification/streak"), token, null, 200).get("currentStreak").asInt()).isEqualTo(1);

        JsonNode ranks = call(get("/api/rankings/me"), token, null, 200);
        assertThat(ranks.get(0).get("muscleGroup").asText()).isEqualTo("CHEST");

        JsonNode records = call(get("/api/stats/personal-records"), token, null, 200);
        assertThat(records.get(0).get("maxWeight").asDouble()).isEqualTo(100.0);
        assertThat(records.get(0).get("maxReps").asInt()).isEqualTo(5);

        for (JsonNode c : call(get("/api/gamification/challenges"), token, null, 200)) {
            if (c.get("id").asLong() == workoutsChallenge) {
                assertThat(c.get("joined").asBoolean()).isTrue();
                assertThat(c.get("myProgress").asDouble()).isEqualTo(1.0);
            }
        }
    }

    @Test
    void chatMessagesAreSentAsTheAuthenticatedUser() throws Exception {
        JsonNode sender = register("marta");
        JsonNode receiver = register("pablo");
        String senderToken = sender.get("accessToken").asText();
        long receiverId = receiver.get("userId").asLong();

        call(post("/api/chat/messages/" + receiverId), senderToken, Map.of("content", "Hola!"), 201);
        call(post("/api/chat/messages/" + receiverId), senderToken, Map.of("content", "   "), 400);
        call(post("/api/chat/messages/" + sender.get("userId").asLong()), senderToken, Map.of("content", "yo"), 400);

        String receiverToken = receiver.get("accessToken").asText();
        mvc.perform(get("/api/chat/conversations").header("Authorization", "Bearer " + receiverToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].username").value("marta"))
                .andExpect(jsonPath("$[0].unreadCount").value(1))
                .andExpect(jsonPath("$[0].lastMessage").value("Hola!"));

        mvc.perform(get("/api/chat/messages/" + sender.get("userId").asLong())
                        .header("Authorization", "Bearer " + receiverToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.content[0].senderUsername").value("marta"));
    }

    @Test
    void protectedEndpointsRequireToken() throws Exception {
        mvc.perform(get("/api/users/me")).andExpect(status().is4xxClientError());
        mvc.perform(get("/api/exercises")).andExpect(status().isOk());
    }
}
