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

import java.nio.charset.StandardCharsets;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest(properties = "carvigym.coach.key-file=target/no-coach-key.txt")
@AutoConfigureMockMvc
@ActiveProfiles("h2")
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_EACH_TEST_METHOD)
class InnovationFlowIntegrationTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper json;

    private JsonNode call(MockHttpServletRequestBuilder request, String token, Object body, int expectedStatus)
            throws Exception {
        if (token != null) request.header("Authorization", "Bearer " + token);
        if (body != null) request.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(body));
        String response = mvc.perform(request).andExpect(status().is(expectedStatus))
                .andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8);
        return response.isEmpty() ? null : json.readTree(response);
    }

    private String registerToken(String username) throws Exception {
        return call(post("/api/auth/register"), null, Map.of(
                "username", username,
                "email", username + "@test.com",
                "password", "Secret123!",
                "displayName", username.toUpperCase()), 201).get("accessToken").asText();
    }

    @Test
    void verifiedSetsAwardBonusXpVerifiedPrAndDamageWeeklyBoss() throws Exception {
        String token = registerToken("spotter");
        JsonNode chest = call(get("/api/exercises").param("muscleGroup", "CHEST"), token, null, 200);
        long benchId = chest.get(0).get("id").asLong();

        JsonNode bossBefore = call(get("/api/boss/current"), token, null, 200);
        double hpBefore = bossBefore.get("currentHp").asDouble();
        assertThat(hpBefore).isGreaterThan(0);

        long workoutId = call(post("/api/workouts"), token, Map.of("isLive", false), 201).get("id").asLong();
        JsonNode set = call(post("/api/workouts/" + workoutId + "/sets"), token, Map.of(
                "exerciseId", benchId,
                "weight", 100.0,
                "reps", 8,
                "formScore", 93,
                "avgVelocity", 0.72,
                "formFeedback", "Técnica limpia y barra estable"), 201);
        assertThat(set.get("verified").asBoolean()).isTrue();
        assertThat(set.get("formScore").asInt()).isEqualTo(93);
        assertThat(set.get("avgVelocity").asDouble()).isEqualTo(0.72);

        JsonNode finished = call(put("/api/workouts/" + workoutId + "/finish"), token, null, 200);
        JsonNode xpItems = finished.get("xpAward").get("items");
        boolean hasVerifiedXp = false;
        for (JsonNode item : xpItems) {
            if (item.get("label").asText().contains("verificada")) {
                hasVerifiedXp = true;
                assertThat(item.get("amount").asInt()).isEqualTo(15);
            }
        }
        assertThat(hasVerifiedXp).isTrue();

        JsonNode bossHit = finished.get("bossHit");
        assertThat(bossHit).isNotNull();
        // 100 * 8 * 1.25 verified bonus = 1000.0 HP
        assertThat(bossHit.get("damage").asDouble()).isEqualTo(1000.0);
        assertThat(bossHit.get("verifiedBonus").asBoolean()).isTrue();

        JsonNode bossAfter = call(get("/api/boss/current"), token, null, 200);
        assertThat(bossAfter.get("currentHp").asDouble()).isEqualTo(hpBefore - 1000.0);
        assertThat(bossAfter.get("myDamage").asDouble()).isEqualTo(1000.0);
        assertThat(bossAfter.get("leaderboard").size()).isEqualTo(1);

        JsonNode prs = call(get("/api/stats/personal-records"), token, null, 200);
        assertThat(prs.get(0).get("verified").asBoolean()).isTrue();
        assertThat(prs.get(0).get("bestFormScore").asInt()).isEqualTo(93);
    }

    @Test
    void recoveryIncludesBiomechanicsAndDeloadShieldEnforcesCooldown() throws Exception {
        String token = registerToken("deloader");

        JsonNode recovery = call(get("/api/stats/recovery"), token, null, 200);
        JsonNode bio = recovery.get("biomechanics");
        assertThat(bio).isNotNull();
        assertThat(bio.get("deloadShieldActive").asBoolean()).isFalse();
        assertThat(bio.get("balanceScore").asInt()).isEqualTo(100);

        JsonNode activated = call(post("/api/stats/deload-shield"), token, null, 200);
        assertThat(activated.get("deloadShieldActive").asBoolean()).isTrue();
        assertThat(activated.get("deloadShieldUntil").asText()).isNotBlank();

        // Activating again while active must be rejected
        call(post("/api/stats/deload-shield"), token, null, 400);

        JsonNode profile = call(get("/api/users/me"), token, null, 200);
        assertThat(profile.get("deloadShieldUntil").asText()).isNotBlank();
    }
}
