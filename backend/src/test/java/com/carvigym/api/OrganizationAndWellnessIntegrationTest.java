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
import java.time.LocalDateTime;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest(properties = "carvigym.coach.key-file=target/no-coach-key.txt")
@AutoConfigureMockMvc
@ActiveProfiles("h2")
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_EACH_TEST_METHOD)
class OrganizationAndWellnessIntegrationTest {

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

    private JsonNode register(String username) throws Exception {
        return call(post("/api/auth/register"), null, Map.of(
                "username", username,
                "email", username + "@test.com",
                "password", "Secret123!",
                "displayName", username.toUpperCase()), 201);
    }

    @Test
    void fullB2bGymFlowCheckInWaitlistPromotionOutreachRoutineAssignmentAndSecurity() throws Exception {
        JsonNode ownerAuth = register("gymowner");
        String ownerToken = ownerAuth.get("accessToken").asText();

        JsonNode m1Auth = register("socio1");
        String m1Token = m1Auth.get("accessToken").asText();
        long m1Id = m1Auth.get("userId").asLong();

        JsonNode m2Auth = register("socio2");
        String m2Token = m2Auth.get("accessToken").asText();

        // 1. Owner creates a Gym organization
        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Iron Pulse Club",
                "orgType", "GYM",
                "city", "Valencia",
                "maxCapacity", 60,
                "monthlyFeeEur", 59.0,
                "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        String inviteCode = org.get("inviteCode").asText();
        assertThat(org.get("myRole").asText()).isEqualTo("OWNER");
        assertThat(inviteCode).startsWith("GYM-");

        // 2. Members join with invite code
        JsonNode joined1 = call(post("/api/organizations/join"), m1Token, Map.of(
                "inviteCode", inviteCode, "department", "Fuerza"), 200);
        String qrPayload1 = joined1.get("myQrPayload").asText();
        assertThat(qrPayload1).startsWith("CGPASS:" + orgId + ":");
        assertThat(qrPayload1).doesNotContain(inviteCode);

        call(post("/api/organizations/join"), m2Token, Map.of("inviteCode", inviteCode), 200);

        // 3. Regular member MUST be blocked from B2B dashboard and admin endpoints
        call(get("/api/organizations/" + orgId + "/b2b-dashboard"), m1Token, null, 403);
        call(put("/api/organizations/" + orgId + "/subscription"), m1Token, Map.of("subscriptionTier", "ENTERPRISE"), 403);
        call(post("/api/organizations/" + orgId + "/check-in"), m1Token, Map.of("passCode", qrPayload1), 403);

        // 4. Owner scans member 1's QR pass -> access granted & occupancy increments
        JsonNode checkIn = call(post("/api/organizations/" + orgId + "/check-in"), ownerToken,
                Map.of("passCode", qrPayload1), 200);
        assertThat(checkIn.get("accessGranted").asBoolean()).isTrue();
        assertThat(checkIn.get("currentOccupancy").asLong()).isEqualTo(1L);

        // 5. Capacity-1 class tests booking -> waitlist -> automatic promotion on cancel
        JsonNode createdClass = call(post("/api/organizations/" + orgId + "/classes"), ownerToken, Map.of(
                "title", "Sesión VIP Spotter IA",
                "category", "STRENGTH",
                "coachName", "Coach Owner",
                "room", "Rack Pro",
                "startTime", LocalDateTime.now().plusHours(4).withNano(0).toString(),
                "durationMinutes", 45,
                "capacity", 1), 201);
        long classId = createdClass.get("id").asLong();

        JsonNode b1 = call(post("/api/organizations/" + orgId + "/classes/" + classId + "/book"), m1Token, null, 200);
        assertThat(b1.get("myBookingStatus").asText()).isEqualTo("CONFIRMED");
        assertThat(b1.get("full").asBoolean()).isTrue();

        JsonNode b2 = call(post("/api/organizations/" + orgId + "/classes/" + classId + "/book"), m2Token, null, 200);
        assertThat(b2.get("myBookingStatus").asText()).isEqualTo("WAITLISTED");
        assertThat(b2.get("waitlistCount").asLong()).isEqualTo(1L);

        // Member 1 cancels -> Member 2 must be promoted to CONFIRMED automatically
        call(delete("/api/organizations/" + orgId + "/classes/" + classId + "/book"), m1Token, null, 200);
        JsonNode m2Detail = call(get("/api/organizations/" + orgId), m2Token, null, 200);
        boolean promoted = false;
        for (JsonNode c : m2Detail.get("upcomingClasses")) {
            if (c.get("id").asLong() == classId) {
                assertThat(c.get("myBookingStatus").asText()).isEqualTo("CONFIRMED");
                promoted = true;
            }
        }
        assertThat(promoted).isTrue();

        // 6. Owner marks member 1 EXPIRED -> QR check-in MUST be denied
        call(put("/api/organizations/" + orgId + "/members/" + m1Id), ownerToken,
                Map.of("membershipStatus", "EXPIRED"), 200);
        JsonNode denied = call(post("/api/organizations/" + orgId + "/check-in"), ownerToken,
                Map.of("passCode", qrPayload1), 200);
        assertThat(denied.get("accessGranted").asBoolean()).isFalse();

        // 7. Owner views B2B dashboard -> sees MRR, expired member in churn radar, sends retention outreach
        JsonNode dash = call(get("/api/organizations/" + orgId + "/b2b-dashboard"), ownerToken, null, 200);
        assertThat(dash.get("totalMembers").asLong()).isEqualTo(3L);
        assertThat(dash.get("expiredMembers").asLong()).isEqualTo(1L);
        assertThat(dash.get("atRiskCount").asLong()).isGreaterThanOrEqualTo(1L);

        call(post("/api/organizations/" + orgId + "/members/" + m1Id + "/outreach"), ownerToken,
                Map.of("message", "¡Te echamos de menos! Te regalamos una sesión con Spotter IA."), 204);

        // Member 1 receives the message in CarviGym chat
        JsonNode convs = call(get("/api/chat/conversations"), m1Token, null, 200);
        assertThat(convs.size()).isEqualTo(1);
        assertThat(convs.get(0).get("lastMessage").asText()).contains("Iron Pulse Club");

        // 8. Owner creates a routine and assigns it directly to Member 1
        JsonNode exercises = call(get("/api/exercises"), ownerToken, null, 200);
        long exId = exercises.get(0).get("id").asLong();
        JsonNode routine = call(post("/api/routines"), ownerToken, Map.of(
                "name", "Fuerza Club Semana 1",
                "description", "Base fuerza",
                "isPublic", false,
                "exercises", List.of(Map.of("exerciseId", exId, "targetSets", 4, "targetReps", "8", "restSeconds", 90))), 201);
        JsonNode assigned = call(post("/api/organizations/" + orgId + "/members/" + m1Id + "/assign-routine"), ownerToken,
                Map.of("routineId", routine.get("id").asLong(), "coachNote", "Controla la bajada 3s"), 201);
        assertThat(assigned.get("creatorId").asLong()).isEqualTo(m1Id);
        assertThat(assigned.get("description").asText()).contains("Iron Pulse Club");

        // 9. Owner upgrades SaaS tier to ENTERPRISE
        JsonNode upgraded = call(put("/api/organizations/" + orgId + "/subscription"), ownerToken,
                Map.of("subscriptionTier", "ENTERPRISE", "maxCapacity", 200), 200);
        assertThat(upgraded.get("subscriptionTier").asText()).isEqualTo("ENTERPRISE");
        assertThat(upgraded.get("maxMembers").asInt()).isEqualTo(5000);

        // 10. RBAC role hierarchy: COACH cannot expire OWNER; ADMIN cannot escalate to OWNER
        long ownerId = ownerAuth.get("userId").asLong();
        long m2Id = m2Auth.get("userId").asLong();
        call(put("/api/organizations/" + orgId + "/members/" + m2Id), ownerToken,
                Map.of("role", "COACH"), 200);
        call(put("/api/organizations/" + orgId + "/members/" + ownerId), m2Token,
                Map.of("membershipStatus", "EXPIRED"), 403);
        call(put("/api/organizations/" + orgId + "/members/" + m2Id), ownerToken,
                Map.of("role", "ADMIN"), 200);
        call(put("/api/organizations/" + orgId + "/members/" + m2Id), m2Token,
                Map.of("role", "OWNER"), 403);

        // 11. Past class cannot be booked
        JsonNode pastClass = call(post("/api/organizations/" + orgId + "/classes"), ownerToken, Map.of(
                "title", "Clase pasada",
                "category", "HIIT",
                "coachName", "Coach Owner",
                "startTime", LocalDateTime.now().minusHours(2).withNano(0).toString(),
                "durationMinutes", 45,
                "capacity", 10), 201);
        call(post("/api/organizations/" + orgId + "/classes/" + pastClass.get("id").asLong() + "/book"),
                m2Token, null, 400);

        // 12. Corporate organizations default to private (not leaked in public directory)
        JsonNode corpOrg = call(post("/api/organizations/demo-sandbox?type=CORPORATE"), ownerToken, null, 201);
        long corpId = corpOrg.get("id").asLong();
        JsonNode directory = call(get("/api/organizations/directory"), m1Token, null, 200);
        for (JsonNode entry : directory) {
            assertThat(entry.get("id").asLong()).isNotEqualTo(corpId);
        }

        // 13. Owner cannot leave org with other members, member can leave, solo owner can dismantle demo org
        call(delete("/api/organizations/" + orgId + "/leave"), ownerToken, null, 400);
        call(delete("/api/organizations/" + orgId + "/leave"), m1Token, null, 204);
        call(delete("/api/organizations/" + corpId + "/leave"), ownerToken, null, 204);
    }

    @Test
    void wellnessNutritionTrackingAndSpotterConversationalVoiceWorkWithoutLlmKey() throws Exception {
        String token = register("atleta_pro").get("accessToken").asText();

        // 1. Wellness default targets & metrics update
        JsonNode initial = call(get("/api/wellness/today"), token, null, 200);
        assertThat(initial.get("today").get("caloriesTarget").asInt()).isGreaterThan(1500);
        assertThat(initial.get("today").get("readinessScore").asInt()).isBetween(15, 100);

        // Add water delta + sleep + weight
        JsonNode updated = call(put("/api/wellness/metrics"), token, Map.of(
                "addWaterMl", 500,
                "sleepHours", 8.0,
                "energyLevel", 5,
                "stressLevel", 1,
                "bodyWeightKg", 78.5,
                "steps", 9200), 200);
        assertThat(updated.get("today").get("waterMl").asInt()).isEqualTo(500);
        assertThat(updated.get("today").get("sleepHours").asDouble()).isEqualTo(8.0);
        assertThat(updated.get("today").get("bodyWeightKg").asDouble()).isEqualTo(78.5);

        // Add meals and verify macros recalculate automatically
        JsonNode withMeal = call(post("/api/wellness/meals"), token, Map.of(
                "mealType", "LUNCH",
                "name", "Pollo con arroz basmati y aguacate",
                "calories", 680,
                "proteinG", 52,
                "carbsG", 74,
                "fatG", 18), 201);
        assertThat(withMeal.get("today").get("caloriesConsumed").asInt()).isEqualTo(680);
        assertThat(withMeal.get("today").get("proteinG").asInt()).isEqualTo(52);
        long mealId = withMeal.get("meals").get(0).get("id").asLong();

        // Delete meal -> totals drop back to 0
        JsonNode afterDelete = call(delete("/api/wellness/meals/" + mealId), token, null, 200);
        assertThat(afterDelete.get("today").get("caloriesConsumed").asInt()).isEqualTo(0);
        assertThat(afterDelete.get("meals").size()).isEqualTo(0);

        // 2. Spotter conversational endpoint works out-of-the-box without Groq key
        JsonNode depthAnswer = call(post("/api/coach/spotter-chat"), token, Map.ofEntries(
                Map.entry("question", "¿Estoy bajando suficiente en sentadilla?"),
                Map.entry("exerciseName", "Sentadilla con barra"),
                Map.entry("profile", "squat"),
                Map.entry("reps", 4),
                Map.entry("formScore", 81),
                Map.entry("primaryAngle", 162.0),
                Map.entry("minAngleReached", 112.0),
                Map.entry("secondaryAngle", 28.0),
                Map.entry("avgVelocity", 0.68),
                Map.entry("velocityLossPct", 12.0),
                Map.entry("estimatedRir", 3),
                Map.entry("recentIssues", List.of("Baja un poco más para romper el paralelo"))), 200);
        assertThat(depthAnswer.get("source").asText()).isEqualTo("BIOMECHANICS_ENGINE");
        assertThat(depthAnswer.get("reply").asText()).contains("112");

        // Pain safety trigger returns PAUSE action, and multi-turn exchanges >350 chars remain valid
        String longExchange = "Atleta: ¿Estoy bajando suficiente en sentadilla y cómo ves la velocidad de la barra? | Spotter: "
                + "Tu profundidad es buena a 92 grados y la velocidad media se mantiene sólida en 0.68 metros por segundo con solo doce por ciento de pérdida. "
                + "Controla la respiración antes de bajar, mantén el pecho firme y en la siguiente serie puedes subir dos kilos y medio si sigues igual.";
        assertThat(longExchange.length()).isGreaterThan(350);
        JsonNode painAnswer = call(post("/api/coach/spotter-chat"), token, Map.of(
                "question", "Me da un pinchazo en la rodilla al bajar",
                "exerciseName", "Sentadilla con barra",
                "profile", "squat",
                "reps", 2,
                "recentExchanges", List.of(longExchange)), 200);
        assertThat(painAnswer.get("suggestedAction").asText()).isEqualTo("PAUSE");
        assertThat(painAnswer.get("reply").asText().toLowerCase()).contains("para");
    }
}
