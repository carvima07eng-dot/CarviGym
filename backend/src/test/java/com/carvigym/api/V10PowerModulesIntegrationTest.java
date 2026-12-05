package com.carvigym.api;

import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.organization.dto.MarkAttendanceRequest;
import com.carvigym.api.organization.service.OrganizationService;
import com.carvigym.api.program.dto.GenerateProgramRequest;
import com.carvigym.api.program.dto.TrainingProgramDTO;
import com.carvigym.api.program.entity.ProgramGoal;
import com.carvigym.api.program.service.ProgramService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.dto.UpsertBodyMeasurementRequest;
import com.carvigym.api.wellness.service.BodyMeasurementService;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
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
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import java.nio.charset.StandardCharsets;
import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.temporal.TemporalAdjusters;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest(properties = {
        "carvigym.coach.key-file=target/no-coach-key.txt",
        "upload.dir=target/test-uploads"
})
@AutoConfigureMockMvc
@ActiveProfiles("h2")
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_EACH_TEST_METHOD)
class V10PowerModulesIntegrationTest {

    @Autowired private MockMvc mvc;
    @Autowired private ObjectMapper json;
    @Autowired private UserRepository userRepository;
    @Autowired private ExerciseRepository exerciseRepository;
    @Autowired private WorkoutRepository workoutRepository;
    @Autowired private ProgramService programService;
    @Autowired private BodyMeasurementService bodyMeasurementService;
    @Autowired private OrganizationService organizationService;

    private JsonNode call(MockHttpServletRequestBuilder request, String token, Object body, int expectedStatus)
            throws Exception {
        if (token != null) request.header("Authorization", "Bearer " + token);
        if (body != null) request.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(body));
        String response = mvc.perform(request).andExpect(status().is(expectedStatus))
                .andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8);
        return response.isEmpty() ? null : json.readTree(response);
    }

    private JsonNode register(String username, String displayName) throws Exception {
        return call(post("/api/auth/register"), null, Map.of(
                "username", username,
                "email", username + "@test.com",
                "password", "Secret123!",
                "displayName", displayName), 201);
    }

    // ------------------------------------------------------------------ 1. AI Periodization Programs + Idempotent XP + IDOR

    @Test
    void mesocycleGenerationPeriodizationDayCompletionIdempotentXpAndIdorProtection() throws Exception {
        JsonNode userA = register("proga", "Atleta A");
        String tokenA = userA.get("accessToken").asText();

        JsonNode userB = register("progb", "Atleta B");
        String tokenB = userB.get("accessToken").asText();

        // 1. No active program initially -> 204 No Content
        call(get("/api/programs/active"), tokenA, null, 204);

        // 2. Invalid generation bounds rejected with 400
        call(post("/api/programs/generate"), tokenA, Map.of(
                "goal", "HYPERTROPHY", "durationWeeks", 2, "daysPerWeek", 4), 400);
        call(post("/api/programs/generate"), tokenA, Map.of(
                "goal", "HYPERTROPHY", "durationWeeks", 6, "daysPerWeek", 7), 400);

        // 3. Generate 4-week, 3-day Full Body HYPERTROPHY program with deload week
        JsonNode p1 = call(post("/api/programs/generate"), tokenA, Map.of(
                "name", "Bloque Hipertrofia Primavera",
                "goal", "HYPERTROPHY",
                "durationWeeks", 4,
                "daysPerWeek", 3,
                "experienceLevel", "INTERMEDIATE",
                "includeDeloadWeek", true), 201);

        long p1Id = p1.get("id").asLong();
        assertThat(p1.get("active").asBoolean()).isTrue();
        assertThat(p1.get("durationWeeks").asInt()).isEqualTo(4);
        assertThat(p1.get("daysPerWeek").asInt()).isEqualTo(3);
        assertThat(p1.get("currentWeek").asInt()).isEqualTo(1);
        assertThat(p1.get("deloadWeek").asInt()).isEqualTo(4);
        assertThat(p1.get("totalDays").asInt()).isEqualTo(12);
        assertThat(p1.get("completedDays").asInt()).isEqualTo(0);
        assertThat(p1.get("adherencePct").asDouble()).isEqualTo(0.0);
        assertThat(p1.get("weeks").size()).isEqualTo(4);
        assertThat(p1.get("days").size()).isEqualTo(12);
        assertThat(p1.get("nextDay").get("weekNumber").asInt()).isEqualTo(1);
        assertThat(p1.get("nextDay").get("dayNumber").asInt()).isEqualTo(1);

        // Verify scientific RPE & volume ramping + deload week dial-down
        JsonNode w1 = p1.get("weeks").get(0);
        JsonNode w2 = p1.get("weeks").get(1);
        JsonNode w3 = p1.get("weeks").get(2);
        JsonNode w4 = p1.get("weeks").get(3);
        assertThat(w1.get("intensityRpeTarget").asDouble()).isEqualTo(7.0);
        assertThat(w1.get("volumeMultiplier").asDouble()).isEqualTo(1.0);
        assertThat(w1.get("isDeload").asBoolean()).isFalse();
        assertThat(w2.get("intensityRpeTarget").asDouble()).isEqualTo(8.0);
        assertThat(w2.get("volumeMultiplier").asDouble()).isEqualTo(1.1);
        assertThat(w3.get("intensityRpeTarget").asDouble()).isEqualTo(9.0);
        assertThat(w3.get("volumeMultiplier").asDouble()).isEqualTo(1.2);
        assertThat(w4.get("isDeload").asBoolean()).isTrue();
        assertThat(w4.get("intensityRpeTarget").asDouble()).isEqualTo(6.5);
        assertThat(w4.get("volumeMultiplier").asDouble()).isEqualTo(0.65);

        // Verify linked template Routine was created & accessible by owner
        long linkedRoutineId = p1.get("days").get(0).get("routineId").asLong();
        assertThat(linkedRoutineId).isPositive();
        JsonNode routine = call(get("/api/routines/" + linkedRoutineId), tokenA, null, 200);
        assertThat(routine.get("exercises").size()).isGreaterThanOrEqualTo(4);

        // 4. IDOR protection: User B cannot view, complete, or delete User A's program
        long day1Id = p1.get("days").get(0).get("id").asLong();
        call(get("/api/programs/" + p1Id), tokenB, null, 403);
        call(post("/api/programs/" + p1Id + "/days/" + day1Id + "/complete"), tokenB, null, 403);
        call(delete("/api/programs/" + p1Id), tokenB, null, 403);

        // 5. Foreign workoutId check on day completion -> 403
        JsonNode workoutB = call(post("/api/workouts"), tokenB, Map.of("notes", "B"), 201);
        call(post("/api/programs/" + p1Id + "/days/" + day1Id + "/complete"), tokenA,
                Map.of("workoutId", workoutB.get("id").asLong()), 403);

        // Own FINISHED workoutId succeeds and awards +30 XP (unfinished/manual check-offs award 0 XP)
        User userAEntity = userRepository.findById(userA.get("userId").asLong()).orElseThrow();
        Exercise bench = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow();
        long workoutAId = seedFinishedWorkoutAndReturnId(userAEntity, LocalDateTime.now().minusHours(2),
                List.of(setSpec(bench, 80.0, 8, null, false)));
        JsonNode afterDay1 = call(post("/api/programs/" + p1Id + "/days/" + day1Id + "/complete"), tokenA,
                Map.of("workoutId", workoutAId), 200);
        assertThat(afterDay1.get("completedDays").asInt()).isEqualTo(1);
        assertThat(afterDay1.get("xpAwarded").asInt()).isEqualTo(30);
        assertThat(afterDay1.get("days").get(0).get("completedWorkoutId").asLong()).isEqualTo(workoutAId);

        // Re-completing day 1 is strictly idempotent (0 duplicate XP!)
        JsonNode repeatDay1 = call(post("/api/programs/" + p1Id + "/days/" + day1Id + "/complete"), tokenA, null, 200);
        assertThat(repeatDay1.get("xpAwarded").asInt()).isEqualTo(0);

        // Complete remaining days of Week 1 with finished workouts -> currentWeek automatically advances to 2
        long wDay2Id = seedFinishedWorkoutAndReturnId(userAEntity, LocalDateTime.now().minusHours(1),
                List.of(setSpec(bench, 80.0, 8, null, false)));
        long wDay3Id = seedFinishedWorkoutAndReturnId(userAEntity, LocalDateTime.now().minusMinutes(50),
                List.of(setSpec(bench, 80.0, 8, null, false)));
        call(post("/api/programs/" + p1Id + "/days/" + p1.get("days").get(1).get("id").asLong() + "/complete"), tokenA,
                Map.of("workoutId", wDay2Id), 200);
        JsonNode afterWeek1 = call(post("/api/programs/" + p1Id + "/days/" + p1.get("days").get(2).get("id").asLong() + "/complete"), tokenA,
                Map.of("workoutId", wDay3Id), 200);
        assertThat(afterWeek1.get("currentWeek").asInt()).isEqualTo(2);
        assertThat(afterWeek1.get("completedDays").asInt()).isEqualTo(3);

        // Complete days 4..11 with finished workouts, then final day 12 -> program completedAt set & +200 XP bonus awarded!
        for (int i = 3; i < 11; i++) {
            long wid = seedFinishedWorkoutAndReturnId(userAEntity, LocalDateTime.now().minusMinutes(45 - i),
                    List.of(setSpec(bench, 80.0, 8, null, false)));
            call(post("/api/programs/" + p1Id + "/days/" + p1.get("days").get(i).get("id").asLong() + "/complete"), tokenA,
                    Map.of("workoutId", wid), 200);
        }
        long lastDayId = p1.get("days").get(11).get("id").asLong();
        long wLastId = seedFinishedWorkoutAndReturnId(userAEntity, LocalDateTime.now().minusMinutes(5),
                List.of(setSpec(bench, 85.0, 8, null, false)));
        JsonNode completedProgram = call(post("/api/programs/" + p1Id + "/days/" + lastDayId + "/complete"), tokenA,
                Map.of("workoutId", wLastId), 200);
        assertThat(completedProgram.get("completedDays").asInt()).isEqualTo(12);
        assertThat(completedProgram.get("adherencePct").asDouble()).isEqualTo(100.0);
        assertThat(completedProgram.get("completedAt").isNull()).isFalse();
        assertThat(completedProgram.get("nextDay").isNull()).isTrue();
        assertThat(completedProgram.get("xpAwarded").asInt()).isEqualTo(230); // +30 day +200 completion

        // Re-completing final day awards 0 XP
        JsonNode repeatLast = call(post("/api/programs/" + p1Id + "/days/" + lastDayId + "/complete"), tokenA, null, 200);
        assertThat(repeatLast.get("xpAwarded").asInt()).isEqualTo(0);

        // Verify exact total milestone XP = 12 * 30 + 200 = 560 XP
        JsonNode progress = call(get("/api/progress/me"), tokenA, null, 200);
        assertThat(progress.get("level").get("totalXp").asLong()).isEqualTo(560L);

        // 6. Generating a second program deactivates the first while preserving history (active listed first)
        JsonNode p2 = call(post("/api/programs/generate"), tokenA, Map.of(
                "goal", "POWERBUILDING",
                "durationWeeks", 6,
                "daysPerWeek", 5,
                "includeDeloadWeek", false), 201);
        long p2Id = p2.get("id").asLong();
        assertThat(p2.get("deloadWeek").isNull()).isTrue();
        assertThat(p2.get("totalDays").asInt()).isEqualTo(30);

        JsonNode list = call(get("/api/programs"), tokenA, null, 200);
        assertThat(list.size()).isEqualTo(2);
        assertThat(list.get(0).get("id").asLong()).isEqualTo(p2Id);
        assertThat(list.get(0).get("active").asBoolean()).isTrue();
        assertThat(list.get(1).get("id").asLong()).isEqualTo(p1Id);
        assertThat(list.get(1).get("active").asBoolean()).isFalse();

        JsonNode active = call(get("/api/programs/active"), tokenA, null, 200);
        assertThat(active.get("id").asLong()).isEqualTo(p2Id);

        // 7. Delete program -> 204, then GET -> 404
        call(delete("/api/programs/" + p2Id), tokenA, null, 204);
        call(get("/api/programs/" + p2Id), tokenA, null, 404);

        // 8. Verify 6-day PPL x2 split generates 6 distinct split days/week cleanly
        JsonNode p6 = call(post("/api/programs/generate"), tokenA, Map.of(
                "goal", "FAT_LOSS",
                "durationWeeks", 4,
                "daysPerWeek", 6,
                "experienceLevel", "ADVANCED",
                "includeDeloadWeek", true), 201);
        assertThat(p6.get("days").size()).isEqualTo(24);
        assertThat(p6.get("weeks").get(3).get("isDeload").asBoolean()).isTrue();
    }

    // ------------------------------------------------------------------ 2. Coach Assign Program & Org Dismantle FK Safety

    @Test
    void coachAssignProgramGatedOnCoachingCrmNotifiesViaChatAndSurvivesOrgDismantle() throws Exception {
        JsonNode owner = register("crmowner", "Coach Jefe");
        String ownerToken = owner.get("accessToken").asText();
        long ownerId = owner.get("userId").asLong();

        JsonNode client = register("crmclient", "Cliente Pro");
        String clientToken = client.get("accessToken").asText();
        long clientId = client.get("userId").asLong();

        // Create STARTER gym first -> COACHING_CRM must be gated (403 PLAN_UPGRADE_REQUIRED)
        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Studio Fuerza",
                "orgType", "STUDIO",
                "subscriptionTier", "STARTER"), 201);
        long orgId = org.get("id").asLong();
        String invite = org.get("inviteCode").asText();

        call(post("/api/organizations/join"), clientToken, Map.of("inviteCode", invite), 200);

        JsonNode gatedErr = call(post("/api/organizations/" + orgId + "/coaching/clients/" + clientId + "/assign-program"),
                ownerToken, Map.of("goal", "STRENGTH", "durationWeeks", 4, "daysPerWeek", 4), 403);
        assertThat(gatedErr.get("code").asText()).isEqualTo("PLAN_UPGRADE_REQUIRED");

        // Upgrade to PRO -> assign-program succeeds and notifies client via ChatService
        call(put("/api/organizations/" + orgId + "/subscription"), ownerToken, Map.of("subscriptionTier", "PRO"), 200);

        // Regular member cannot assign programs (403)
        call(post("/api/organizations/" + orgId + "/coaching/clients/" + ownerId + "/assign-program"),
                clientToken, Map.of("goal", "STRENGTH", "durationWeeks", 4, "daysPerWeek", 4), 403);

        JsonNode assigned = call(post("/api/organizations/" + orgId + "/coaching/clients/" + clientId + "/assign-program"),
                ownerToken, Map.of(
                        "name", "Fuerza Competition Prep",
                        "goal", "STRENGTH",
                        "durationWeeks", 4,
                        "daysPerWeek", 4,
                        "coachNote", "Controla pausa de 1s en banca"), 201);
        assertThat(assigned.get("userId").asLong()).isEqualTo(clientId);
        assertThat(assigned.get("assignedByUserId").asLong()).isEqualTo(ownerId);
        assertThat(assigned.get("organizationId").asLong()).isEqualTo(orgId);

        // Client sees it as their active program and got notified in chat
        JsonNode clientActive = call(get("/api/programs/active"), clientToken, null, 200);
        assertThat(clientActive.get("id").asLong()).isEqualTo(assigned.get("id").asLong());

        JsonNode convs = call(get("/api/chat/conversations"), clientToken, null, 200);
        assertThat(convs.size()).isEqualTo(1);
        assertThat(convs.get(0).get("lastMessage").asText()).contains("Fuerza Competition Prep");

        // Verify demo-org dismantle cleans up training_programs.organization_id with zero FK errors!
        JsonNode demoOrg = call(post("/api/organizations/demo-sandbox?type=STUDIO"), ownerToken, null, 201);
        long demoOrgId = demoOrg.get("id").asLong();
        JsonNode demoProg = call(post("/api/organizations/" + demoOrgId + "/coaching/clients/" + ownerId + "/assign-program"),
                ownerToken, Map.of("goal", "ATHLETIC", "durationWeeks", 4, "daysPerWeek", 3), 201);
        long demoProgId = demoProg.get("id").asLong();
        assertThat(demoProg.get("organizationId").asLong()).isEqualTo(demoOrgId);

        call(delete("/api/organizations/" + demoOrgId + "/leave"), ownerToken, null, 204);
        JsonNode survived = call(get("/api/programs/" + demoProgId), ownerToken, null, 200);
        assertThat(survived.get("organizationId").isNull()).isTrue();
    }

    // ------------------------------------------------------------------ 3. Body Measurements + Symmetry + Weight Sync + IDOR

    @Test
    void bodyMeasurementsUpsertDeltasSymmetryTodayWeightSyncAndIdor() throws Exception {
        JsonNode userA = register("measa", "Atleta Medicion");
        String tokenA = userA.get("accessToken").asText();
        JsonNode userB = register("measb", "Otro Usuario");
        String tokenB = userB.get("accessToken").asText();

        // Empty overview
        JsonNode empty = call(get("/api/wellness/measurements"), tokenA, null, 200);
        assertThat(empty.get("latest").isNull()).isTrue();
        assertThat(empty.get("history").size()).isEqualTo(0);

        // Validation guards
        call(post("/api/wellness/measurements"), tokenA, Map.of("notes", "sin datos"), 400);
        call(post("/api/wellness/measurements"), tokenA, Map.of(
                "measuredOn", LocalDate.now().minusDays(400).toString(), "weightKg", 80.0), 400);
        call(post("/api/wellness/measurements"), tokenA, Map.of(
                "measuredOn", LocalDate.now().plusDays(5).toString(), "weightKg", 80.0), 400);
        call(post("/api/wellness/measurements"), tokenA, Map.of("weightKg", 500.0), 400);
        call(post("/api/wellness/measurements"), tokenA, Map.of("bodyFatPct", 90.0), 400);

        // 1. Baseline 30 days ago (must NOT touch today's wellness log weight!)
        call(post("/api/wellness/measurements"), tokenA, Map.of(
                "measuredOn", LocalDate.now().minusDays(30).toString(),
                "weightKg", 85.0,
                "bodyFatPct", 20.0,
                "chestCm", 100.0,
                "waistCm", 90.0,
                "leftBicepCm", 36.0,
                "rightBicepCm", 38.0,
                "leftThighCm", 58.0,
                "rightThighCm", 60.0), 200);

        JsonNode todayBefore = call(get("/api/wellness/today"), tokenA, null, 200);
        assertThat(todayBefore.get("today").get("bodyWeightKg").isNull()).isTrue();

        // 2. Intermediate measurement 10 days ago
        call(post("/api/wellness/measurements"), tokenA, Map.of(
                "measuredOn", LocalDate.now().minusDays(10).toString(),
                "weightKg", 82.0,
                "bodyFatPct", 18.5,
                "chestCm", 101.0,
                "waistCm", 87.0,
                "leftBicepCm", 37.0,
                "rightBicepCm", 38.0), 200);

        // 3. Today's measurement -> syncs weightKg to today's DailyWellnessLog without fabricating sleep/meals
        JsonNode overview = call(post("/api/wellness/measurements"), tokenA, Map.of(
                "measuredOn", LocalDate.now().toString(),
                "weightKg", 80.0,
                "bodyFatPct", 17.0,
                "chestCm", 102.0,
                "waistCm", 84.0,
                "leftBicepCm", 38.0,
                "rightBicepCm", 40.0,
                "leftThighCm", 60.0,
                "rightThighCm", 60.0), 200);

        assertThat(overview.get("history").size()).isEqualTo(3);
        assertThat(overview.get("baseline").get("weightKg").asDouble()).isEqualTo(85.0);
        assertThat(overview.get("latest").get("weightKg").asDouble()).isEqualTo(80.0);
        assertThat(overview.get("bicepSymmetryPct").asDouble()).isEqualTo(95.0);
        assertThat(overview.get("thighSymmetryPct").asDouble()).isEqualTo(100.0);

        JsonNode deltas = overview.get("deltas");
        assertThat(deltas.get("weightVsBaselineKg").asDouble()).isEqualTo(-5.0);
        assertThat(deltas.get("weightVsPreviousKg").asDouble()).isEqualTo(-2.0);
        assertThat(deltas.get("bodyFatVsBaselinePct").asDouble()).isEqualTo(-3.0);
        assertThat(deltas.get("waistVsBaselineCm").asDouble()).isEqualTo(-6.0);
        assertThat(deltas.get("chestVsBaselineCm").asDouble()).isEqualTo(2.0);
        assertThat(deltas.get("armsAvgVsBaselineCm").asDouble()).isEqualTo(2.0);
        assertThat(deltas.get("thighsAvgVsBaselineCm").asDouble()).isEqualTo(1.0);

        JsonNode todayWellness = call(get("/api/wellness/today"), tokenA, null, 200);
        assertThat(todayWellness.get("today").get("bodyWeightKg").asDouble()).isEqualTo(80.0);
        assertThat(todayWellness.get("today").get("wellbeingCheckInLogged").asBoolean()).isFalse();
        assertThat(todayWellness.get("today").get("sleepHours").asDouble()).isEqualTo(0.0);
        assertThat(todayWellness.get("meals").size()).isEqualTo(0);

        // 4. Upsert same date (today) updates weight in-place, preserves waist, and re-syncs wellness
        JsonNode updated = call(post("/api/wellness/measurements"), tokenA, Map.of(
                "measuredOn", LocalDate.now().toString(),
                "weightKg", 79.5), 200);
        assertThat(updated.get("history").size()).isEqualTo(3);
        assertThat(updated.get("latest").get("weightKg").asDouble()).isEqualTo(79.5);
        assertThat(updated.get("latest").get("waistCm").asDouble()).isEqualTo(84.0);

        JsonNode todayWellness2 = call(get("/api/wellness/today"), tokenA, null, 200);
        assertThat(todayWellness2.get("today").get("bodyWeightKg").asDouble()).isEqualTo(79.5);

        // 5. IDOR delete: User B MUST receive 404
        long latestId = updated.get("latest").get("id").asLong();
        call(delete("/api/wellness/measurements/" + latestId), tokenB, null, 404);

        // Owner delete succeeds
        JsonNode afterDel = call(delete("/api/wellness/measurements/" + latestId), tokenA, null, 200);
        assertThat(afterDel.get("history").size()).isEqualTo(2);
    }

    // ------------------------------------------------------------------ 4. 16-Week Training Heatmap & Big-6 Strength Standards

    @Test
    void trainingHeatmapClampingStreakReadinessAndBigSixStrengthStandards() throws Exception {
        JsonNode auth = register("statspro", "Fuerza Pro");
        String token = auth.get("accessToken").asText();
        long userId = auth.get("userId").asLong();

        // Empty defaults + clamping checks
        JsonNode h16 = call(get("/api/stats/heatmap"), token, null, 200);
        assertThat(h16.get("weeks").asInt()).isEqualTo(16);
        assertThat(h16.get("days").size()).isEqualTo(112);
        assertThat(h16.get("totalWorkouts").asInt()).isEqualTo(0);

        assertThat(call(get("/api/stats/heatmap?weeks=1"), token, null, 200).get("days").size()).isEqualTo(28);
        assertThat(call(get("/api/stats/heatmap?weeks=100"), token, null, 200).get("days").size()).isEqualTo(364);

        JsonNode emptyStandards = call(get("/api/stats/strength-standards"), token, null, 200);
        assertThat(emptyStandards.get("bodyWeightKg").asDouble()).isEqualTo(75.0);
        assertThat(emptyStandards.get("overallTier").asText()).isEqualTo("NOVICE");
        assertThat(emptyStandards.get("lifts").size()).isEqualTo(6);

        // Log body weight 80.0 kg + wellbeing check-in today (for heatmap readinessScore!)
        call(post("/api/wellness/measurements"), token, Map.of("weightKg", 80.0), 200);
        call(put("/api/wellness/metrics"), token, Map.of(
                "sleepHours", 8.0, "energyLevel", 5, "stressLevel", 1, "sorenessLevel", 1), 200);

        // Seed 3 consecutive finished workouts (today-2, today-1, today) with Big 6 lifts
        User user = userRepository.findById(userId).orElseThrow();
        Exercise squat = exerciseRepository.findByNameIgnoreCase("Sentadilla").orElseThrow();
        Exercise bench = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow();
        Exercise benchDb = exerciseRepository.findByNameIgnoreCase("Press Banca Mancuernas").orElseThrow();
        Exercise deadlift = exerciseRepository.findByNameIgnoreCase("Peso Muerto Convencional").orElseThrow();
        Exercise ohp = exerciseRepository.findByNameIgnoreCase("Press Militar").orElseThrow();
        Exercise row = exerciseRepository.findByNameIgnoreCase("Remo con Barra").orElseThrow();
        Exercise pullup = exerciseRepository.findByNameIgnoreCase("Dominadas").orElseThrow();

        seedFinishedWorkout(user, LocalDateTime.now().minusDays(2), List.of(
                setSpec(squat, 160.0, 1, 92, true),       // 2.0x BW -> ADVANCED (verified!)
                setSpec(row, 104.0, 1, null, false)       // 1.3x BW -> ADVANCED
        ));
        seedFinishedWorkout(user, LocalDateTime.now().minusDays(1), List.of(
                setSpec(bench, 120.0, 1, null, false),    // 1.5x BW -> ADVANCED
                setSpec(benchDb, 300.0, 1, null, false),  // Dumbbell variant must NOT override barbell bench!
                setSpec(ohp, 80.0, 1, null, false)        // 1.0x BW -> ADVANCED
        ));
        seedFinishedWorkout(user, LocalDateTime.now(), List.of(
                setSpec(deadlift, 200.0, 1, 90, true),    // 2.5x BW -> ADVANCED (verified!)
                setSpec(pullup, 112.0, 1, null, false)    // 1.4x BW -> ADVANCED
        ));

        // Verify Heatmap metrics
        JsonNode heatmap = call(get("/api/stats/heatmap?weeks=16"), token, null, 200);
        assertThat(heatmap.get("totalWorkouts").asInt()).isEqualTo(3);
        assertThat(heatmap.get("activeDays").asInt()).isEqualTo(3);
        assertThat(heatmap.get("longestStreakInWindow").asInt()).isEqualTo(3);
        assertThat(heatmap.get("totalVolumeKg").asDouble()).isGreaterThan(0.0);
        assertThat(heatmap.get("bestDayVolumeKg").asDouble()).isGreaterThan(0.0);

        JsonNode todayCell = heatmap.get("days").get(heatmap.get("days").size() - 1);
        assertThat(todayCell.get("date").asText()).isEqualTo(LocalDate.now().toString());
        assertThat(todayCell.get("workouts").asInt()).isEqualTo(1);
        assertThat(todayCell.get("sets").asInt()).isEqualTo(2);
        assertThat(todayCell.get("intensityLevel").asInt()).isBetween(1, 4);
        assertThat(todayCell.get("readinessScore").asInt()).isEqualTo(100);

        // Verify Big-6 Strength Standards
        JsonNode standards = call(get("/api/stats/strength-standards"), token, null, 200);
        assertThat(standards.get("bodyWeightKg").asDouble()).isEqualTo(80.0);
        assertThat(standards.get("powerTotalKg").asDouble()).isEqualTo(480.0); // 160 + 120 + 200
        assertThat(standards.get("dotsScore").asDouble()).isGreaterThan(320.0);
        assertThat(standards.get("overallScore").asInt()).isGreaterThanOrEqualTo(70);
        assertThat(standards.get("overallTier").asText()).isEqualTo("ADVANCED");

        Map<String, JsonNode> byKey = new HashMap<>();
        for (JsonNode lift : standards.get("lifts")) {
            byKey.put(lift.get("liftKey").asText(), lift);
        }
        assertThat(byKey.get("SQUAT").get("best1RmKg").asDouble()).isEqualTo(160.0);
        assertThat(byKey.get("SQUAT").get("tier").asText()).isEqualTo("ADVANCED");
        assertThat(byKey.get("SQUAT").get("verified").asBoolean()).isTrue();
        assertThat(byKey.get("BENCH").get("best1RmKg").asDouble()).isEqualTo(120.0); // Not polluted by dumbbell!
        assertThat(byKey.get("DEADLIFT").get("best1RmKg").asDouble()).isEqualTo(200.0);
        assertThat(byKey.get("DEADLIFT").get("verified").asBoolean()).isTrue();
        assertThat(byKey.get("OHP").get("best1RmKg").asDouble()).isEqualTo(80.0);
        assertThat(byKey.get("ROW").get("best1RmKg").asDouble()).isEqualTo(104.0);
        assertThat(byKey.get("PULL_UP").get("best1RmKg").asDouble()).isEqualTo(112.0);
    }

    // ------------------------------------------------------------------ 5. B2B Pro: Recurring Classes, Attendance Roster, QR Poster & SVG Report

    @Test
    void b2bRecurringClassesAttendanceRosterQrPosterAndSvgExecutiveReport() throws Exception {
        JsonNode owner = register("b2bpro", "Director Club");
        String ownerToken = owner.get("accessToken").asText();
        JsonNode m1 = register("att1", "Socio Uno");
        String m1Token = m1.get("accessToken").asText();
        long m1Id = m1.get("userId").asLong();
        JsonNode m2 = register("att2", "Socio Dos");
        String m2Token = m2.get("accessToken").asText();
        long m2Id = m2.get("userId").asLong();
        JsonNode m3 = register("att3", "Socio Tres");
        String m3Token = m3.get("accessToken").asText();
        long m3Id = m3.get("userId").asLong();
        JsonNode outsider = register("outb2b", "Ajeno");
        String outsiderToken = outsider.get("accessToken").asText();

        // Include HTML characters in club name to prove XSS escaping in QR Poster & Executive Report!
        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Titan <script>Gym</script> Club",
                "tagline", "Fuerza & Rendimiento",
                "orgType", "GYM",
                "brandColor", "#FF4D6D",
                "secondaryColor", "#00E5FF",
                "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        String invite = org.get("inviteCode").asText();

        call(post("/api/organizations/join"), m1Token, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), m2Token, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), m3Token, Map.of("inviteCode", invite), 200);

        // 1. Recurring class generator: RBAC, past-date, batch cap >40, and happy path
        LocalDate nextMonday = LocalDate.now().with(TemporalAdjusters.next(DayOfWeek.MONDAY));
        call(post("/api/organizations/" + orgId + "/classes/recurring"), m1Token, Map.of(
                "title", "HIIT Pro", "category", "HIIT", "coachName", "Coach",
                "startDate", nextMonday.toString(), "startTimeOfDay", "18:30",
                "daysOfWeek", List.of(1, 3, 5), "weeks", 2), 403);

        // Past start date rejected (400)
        call(post("/api/organizations/" + orgId + "/classes/recurring"), ownerToken, Map.of(
                "title", "HIIT Pasado", "category", "HIIT", "coachName", "Coach",
                "startDate", LocalDate.now().minusDays(2).toString(), "startTimeOfDay", "18:30",
                "daysOfWeek", List.of(1, 3), "weeks", 1), 400);

        // >40 batch cap rejected (7 days * 6 weeks = 42 > 40)
        call(post("/api/organizations/" + orgId + "/classes/recurring"), ownerToken, Map.of(
                "title", "Demasiadas Clases", "category", "HIIT", "coachName", "Coach",
                "startDate", nextMonday.toString(), "startTimeOfDay", "09:00",
                "daysOfWeek", List.of(1, 2, 3, 4, 5, 6, 7), "weeks", 6), 400);

        // Valid 4-week Mon/Wed/Fri series = 12 classes with shared recurrenceGroupId
        JsonNode series = call(post("/api/organizations/" + orgId + "/classes/recurring"), ownerToken, Map.of(
                "title", "Strength Lab",
                "category", "STRENGTH",
                "coachName", "Director Club",
                "room", "Zona Rack",
                "capacity", 2,
                "durationMinutes", 60,
                "startDate", nextMonday.toString(),
                "startTimeOfDay", "18:30",
                "daysOfWeek", List.of(1, 3, 5),
                "weeks", 4), 201);

        assertThat(series.size()).isEqualTo(12);
        String groupId = series.get(0).get("recurrenceGroupId").asText();
        assertThat(groupId).hasSize(36);
        for (JsonNode c : series) {
            assertThat(c.get("recurrenceGroupId").asText()).isEqualTo(groupId);
        }

        // 2. Live Class Attendance Roster: book 2 confirmed + 1 waitlisted, mark ATTENDED & NO_SHOW
        long classId = series.get(0).get("id").asLong();
        call(post("/api/organizations/" + orgId + "/classes/" + classId + "/book"), m1Token, null, 200);
        call(post("/api/organizations/" + orgId + "/classes/" + classId + "/book"), m2Token, null, 200);
        call(post("/api/organizations/" + orgId + "/classes/" + classId + "/book"), m3Token, null, 200);

        // Member & outsider blocked from roster and attendance marking
        call(get("/api/organizations/" + orgId + "/classes/" + classId + "/roster"), m1Token, null, 403);
        call(put("/api/organizations/" + orgId + "/classes/" + classId + "/attendance"), m1Token,
                Map.of("userId", m1Id, "attended", true), 403);
        call(get("/api/organizations/" + orgId + "/classes/" + classId + "/roster"), outsiderToken, null, 403);

        JsonNode initialRoster = call(get("/api/organizations/" + orgId + "/classes/" + classId + "/roster"), ownerToken, null, 200);
        assertThat(initialRoster.get("confirmedCount").asLong()).isEqualTo(2L);
        assertThat(initialRoster.get("waitlistCount").asLong()).isEqualTo(1L);
        assertThat(initialRoster.get("attendedCount").asLong()).isEqualTo(0L);
        assertThat(initialRoster.get("noShowCount").asLong()).isEqualTo(0L);
        assertThat(initialRoster.get("attendees").size()).isEqualTo(3);

        // Mark m1 ATTENDED
        JsonNode afterAtt = call(put("/api/organizations/" + orgId + "/classes/" + classId + "/attendance"), ownerToken,
                Map.of("userId", m1Id, "attended", true), 200);
        assertThat(afterAtt.get("attendedCount").asLong()).isEqualTo(1L);
        assertThat(afterAtt.get("confirmedCount").asLong()).isEqualTo(1L);

        // Mark m2 NO_SHOW
        JsonNode afterNoShow = call(put("/api/organizations/" + orgId + "/classes/" + classId + "/attendance"), ownerToken,
                Map.of("userId", m2Id, "attended", false), 200);
        assertThat(afterNoShow.get("attendedCount").asLong()).isEqualTo(1L);
        assertThat(afterNoShow.get("noShowCount").asLong()).isEqualTo(1L);
        assertThat(afterNoShow.get("confirmedCount").asLong()).isEqualTo(0L);
        assertThat(afterNoShow.get("waitlistCount").asLong()).isEqualTo(1L);

        // Marking waitlisted m3 fails with 400
        call(put("/api/organizations/" + orgId + "/classes/" + classId + "/attendance"), ownerToken,
                Map.of("userId", m3Id, "attended", true), 400);

        // m2 cannot cancel a NO_SHOW booking
        call(delete("/api/organizations/" + orgId + "/classes/" + classId + "/book"), m2Token, null, 400);

        // 3. Printable Branded QR Wall Poster HTML (403 returns JSON, 200 returns print-ready branded HTML)
        MvcResult forbiddenPoster = mvc.perform(get("/api/organizations/" + orgId + "/export/qr-poster.html")
                        .header("Authorization", "Bearer " + m1Token))
                .andExpect(status().isForbidden())
                .andReturn();
        assertThat(forbiddenPoster.getResponse().getContentType()).contains("application/json");

        MvcResult posterRes = mvc.perform(get("/api/organizations/" + orgId + "/export/qr-poster.html")
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isOk())
                .andReturn();
        assertThat(posterRes.getResponse().getContentType()).contains("text/html");
        String posterHtml = posterRes.getResponse().getContentAsString(StandardCharsets.UTF_8);
        assertThat(posterHtml).contains(invite);
        assertThat(posterHtml).contains("CGJOIN:" + invite);
        assertThat(posterHtml).contains("#FF4D6D");
        assertThat(posterHtml).contains("#00E5FF");
        assertThat(posterHtml).contains("<svg");
        assertThat(posterHtml).contains("@media print");
        assertThat(posterHtml).contains("window.print()");
        assertThat(posterHtml).doesNotContain("<script>Gym</script>");
        assertThat(posterHtml).contains("&lt;script&gt;Gym&lt;/script&gt;");
        assertThat(posterHtml).doesNotContain(">T&lt;<");

        // Unknown orgId on QR poster returns JSON error (no produces attribute)
        MvcResult unknownPoster = mvc.perform(get("/api/organizations/999999/export/qr-poster.html")
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isForbidden())
                .andReturn();
        assertThat(unknownPoster.getResponse().getContentType()).contains("application/json");

        // 4. Upgraded Executive Report HTML: 0 check-ins first (no NaN/Infinity!), then with check-in
        MvcResult zeroCheckInReport = mvc.perform(get("/api/organizations/" + orgId + "/export/executive-report.html")
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isOk())
                .andReturn();
        String zeroHtml = zeroCheckInReport.getResponse().getContentAsString(StandardCharsets.UTF_8);
        assertThat(zeroHtml).contains("<svg").doesNotContain("NaN").doesNotContain("Infinity");

        call(post("/api/organizations/" + orgId + "/check-in"), m1Token, null, 200);
        MvcResult reportRes = mvc.perform(get("/api/organizations/" + orgId + "/export/executive-report.html")
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isOk())
                .andReturn();
        String reportHtml = reportRes.getResponse().getContentAsString(StandardCharsets.UTF_8);
        assertThat(reportHtml).contains("Gráfico de Afluencia por Franja Horaria");
        assertThat(reportHtml).contains("Gráfico de Salud de Membresías");
        assertThat(reportHtml).contains("<svg");
        assertThat(reportHtml).doesNotContain("<script");
        assertThat(reportHtml).doesNotContain("NaN").doesNotContain("Infinity");
    }

    // ------------------------------------------------------------------ 6. Regression: NO_SHOW Capacity, Routine Delete SET NULL, CRM Adherence & Strength Precision

    @Test
    void noShowBookingPreservesCapacityPreventsWaitlistJumpAndOverbooking() throws Exception {
        JsonNode owner = register("capowner", "Cap Owner");
        String ownerToken = owner.get("accessToken").asText();
        JsonNode m1 = register("capm1", "Socio Cap 1");
        String m1Token = m1.get("accessToken").asText();
        long m1Id = m1.get("userId").asLong();
        JsonNode m2 = register("capm2", "Socio Cap 2");
        String m2Token = m2.get("accessToken").asText();
        JsonNode m3 = register("capm3", "Socio Cap 3");
        String m3Token = m3.get("accessToken").asText();

        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Capacity Lab", "orgType", "GYM", "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        String invite = org.get("inviteCode").asText();
        call(post("/api/organizations/join"), m1Token, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), m2Token, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), m3Token, Map.of("inviteCode", invite), 200);

        LocalDate nextMon = LocalDate.now().with(TemporalAdjusters.next(DayOfWeek.MONDAY));
        JsonNode series = call(post("/api/organizations/" + orgId + "/classes/recurring"), ownerToken, Map.of(
                "title", "1-on-1 Mobility", "category", "MOBILITY", "coachName", "Cap Owner",
                "capacity", 1, "durationMinutes", 45,
                "startDate", nextMon.toString(), "startTimeOfDay", "10:00",
                "daysOfWeek", List.of(1), "weeks", 1), 201);
        long classId = series.get(0).get("id").asLong();

        // m1 gets CONFIRMED, m2 gets WAITLISTED
        assertThat(call(post("/api/organizations/" + orgId + "/classes/" + classId + "/book"), m1Token, null, 200)
                .get("myBookingStatus").asText()).isEqualTo("CONFIRMED");
        assertThat(call(post("/api/organizations/" + orgId + "/classes/" + classId + "/book"), m2Token, null, 200)
                .get("myBookingStatus").asText()).isEqualTo("WAITLISTED");

        // Staff marks m1 NO_SHOW -> class MUST still report full=true and confirmedCount=1
        JsonNode rosterAfterNoShow = call(put("/api/organizations/" + orgId + "/classes/" + classId + "/attendance"),
                ownerToken, Map.of("userId", m1Id, "attended", false), 200);
        assertThat(rosterAfterNoShow.get("noShowCount").asLong()).isEqualTo(1L);
        assertThat(rosterAfterNoShow.get("classInfo").get("full").asBoolean()).isTrue();
        assertThat(rosterAfterNoShow.get("classInfo").get("confirmedCount").asLong()).isEqualTo(1L);

        // m3 booking MUST go to WAITLISTED (never jump ahead of waitlisted m2!)
        JsonNode m3Book = call(post("/api/organizations/" + orgId + "/classes/" + classId + "/book"), m3Token, null, 200);
        assertThat(m3Book.get("myBookingStatus").asText()).isEqualTo("WAITLISTED");

        // Staff toggles late arrival m1 from NO_SHOW -> ATTENDED -> zero overbooking (1 attended, 0 confirmed, 2 waitlisted)
        JsonNode rosterAfterLateArrival = call(put("/api/organizations/" + orgId + "/classes/" + classId + "/attendance"),
                ownerToken, Map.of("userId", m1Id, "attended", true), 200);
        assertThat(rosterAfterLateArrival.get("attendedCount").asLong()).isEqualTo(1L);
        assertThat(rosterAfterLateArrival.get("confirmedCount").asLong()).isEqualTo(0L);
        assertThat(rosterAfterLateArrival.get("waitlistCount").asLong()).isEqualTo(2L);
        assertThat(rosterAfterLateArrival.get("classInfo").get("confirmedCount").asLong()).isEqualTo(1L);
    }

    @Test
    void deletingLinkedRoutineNullifiesProgramDayCleanlyAndCrmAssignedRoutineAdherenceIsAccurate() throws Exception {
        JsonNode owner = register("crmadh_owner", "Coach Adh");
        String ownerToken = owner.get("accessToken").asText();
        JsonNode client = register("crmadh_client", "Client Adh");
        String clientToken = client.get("accessToken").asText();
        long clientId = client.get("userId").asLong();

        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Adherence Club", "orgType", "STUDIO", "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        call(post("/api/organizations/join"), clientToken, Map.of("inviteCode", org.get("inviteCode").asText()), 200);

        // Coach assigns 4-day mesocycle
        JsonNode prog = call(post("/api/organizations/" + orgId + "/coaching/clients/" + clientId + "/assign-program"),
                ownerToken, Map.of("goal", "HYPERTROPHY", "durationWeeks", 4, "daysPerWeek", 4), 201);
        long progId = prog.get("id").asLong();
        long day1Id = prog.get("days").get(0).get("id").asLong();
        long day1RoutineId = prog.get("days").get(0).get("routineId").asLong();
        long day2RoutineId = prog.get("days").get(1).get("routineId").asLong();

        // Client completes 1 workout of Day 1's split routine -> CRM adherence for that routine must be 100% (targetDaysPerWeek=1)
        Exercise squat = exerciseRepository.findByNameIgnoreCase("Sentadilla").orElseThrow();
        JsonNode started = call(post("/api/workouts"), clientToken, Map.of("routineId", day1RoutineId), 201);
        long workoutId = started.get("id").asLong();
        call(post("/api/workouts/" + workoutId + "/sets"), clientToken, Map.of(
                "exerciseId", squat.getId(), "weight", 100.0, "reps", 8), 201);
        call(put("/api/workouts/" + workoutId + "/finish"), clientToken, Map.of(), 200);

        JsonNode dossier = call(get("/api/organizations/" + orgId + "/coaching/clients/" + clientId), ownerToken, null, 200);
        JsonNode matchedRoutine = null;
        for (JsonNode ar : dossier.get("assignedRoutines")) {
            if (ar.get("routine").get("id").asLong() == day1RoutineId) {
                matchedRoutine = ar;
                break;
            }
        }
        assertThat(matchedRoutine).isNotNull();
        assertThat(matchedRoutine.get("targetDaysPerWeek").asInt()).isEqualTo(1);
        assertThat(matchedRoutine.get("weeklyAdherencePct").asInt()).isEqualTo(100);

        // Deleting a routine linked to ProgramDay must succeed (ON DELETE SET NULL) and leave program readable & completable
        call(delete("/api/routines/" + day2RoutineId), clientToken, null, 204);
        JsonNode reloaded = call(get("/api/programs/" + progId), clientToken, null, 200);
        assertThat(reloaded.get("days").get(1).get("routineId").isNull()).isTrue();
        assertThat(reloaded.get("days").get(1).get("routineName").isNull()).isTrue();

        JsonNode doneDay = call(post("/api/programs/" + progId + "/days/" + day1Id + "/complete"), clientToken, null, 200);
        assertThat(doneDay.get("completedDays").asInt()).isEqualTo(1);
    }

    @Test
    void strengthStandardsThresholdPrecisionSameDayWeightOverrideAndBodyweightPullUps() throws Exception {
        JsonNode auth = register("strprec", "Precision Lifter");
        String token = auth.get("accessToken").asText();
        long userId = auth.get("userId").asLong();

        // Log 80.0 kg measurement today (syncs to DailyWellnessLog)
        call(post("/api/wellness/measurements"), token, Map.of("weightKg", 80.0), 200);

        User user = userRepository.findById(userId).orElseThrow();
        Exercise squat = exerciseRepository.findByNameIgnoreCase("Sentadilla").orElseThrow();
        Exercise pullup = exerciseRepository.findByNameIgnoreCase("Dominadas").orElseThrow();

        // 119.7 kg @ 80 kg BW = 1.49625x BW (0.3 kg short of 120.0 kg INTERMEDIATE threshold!)
        // Plus bodyweight pull-ups (weight = 0, reps = 10 -> computed from body weight!)
        seedFinishedWorkout(user, LocalDateTime.now().minusHours(2), List.of(
                setSpec(squat, 119.7, 1, null, false),
                setSpec(pullup, 0.0, 10, null, false)
        ));

        JsonNode standards = call(get("/api/stats/strength-standards"), token, null, 200);
        assertThat(standards.get("bodyWeightKg").asDouble()).isEqualTo(80.0);

        Map<String, JsonNode> byKey = new HashMap<>();
        for (JsonNode lift : standards.get("lifts")) {
            byKey.put(lift.get("liftKey").asText(), lift);
        }
        // Must NOT prematurely promote 119.7 kg to INTERMEDIATE
        assertThat(byKey.get("SQUAT").get("tier").asText()).isEqualTo("BEGINNER");
        assertThat(byKey.get("SQUAT").get("nextTierName").asText()).isEqualTo("INTERMEDIATE");
        assertThat(byKey.get("SQUAT").get("kgToNextTier").asDouble()).isEqualTo(0.3);
        // Bodyweight pull-ups (weight=0, reps=10) must yield estimated 1RM = 80 * (1 + 10/30) = 106.7 kg
        assertThat(byKey.get("PULL_UP").get("best1RmKg").asDouble()).isEqualTo(106.7);

        // Updating today's weight via DailyWellnessLog to 78.5 kg must take precedence over earlier same-day measurement
        call(put("/api/wellness/metrics"), token, Map.of("bodyWeightKg", 78.5), 200);
        JsonNode updatedStandards = call(get("/api/stats/strength-standards"), token, null, 200);
        assertThat(updatedStandards.get("bodyWeightKg").asDouble()).isEqualTo(78.5);
    }

    // ------------------------------------------------------------------ 7. Multi-Threaded Concurrency Tests

    @Test
    void concurrentSameDateBodyMeasurementUpsertsNeverFail409AndMergeCleanly() throws Exception {
        JsonNode auth = register("concmeas", "Conc Meas");
        User user = userRepository.findById(auth.get("userId").asLong()).orElseThrow();
        LocalDate targetDate = LocalDate.now().minusDays(3);

        UpsertBodyMeasurementRequest req1 = new UpsertBodyMeasurementRequest();
        req1.setMeasuredOn(targetDate);
        req1.setWeightKg(81.2);
        req1.setChestCm(103.0);

        UpsertBodyMeasurementRequest req2 = new UpsertBodyMeasurementRequest();
        req2.setMeasuredOn(targetDate);
        req2.setWaistCm(83.5);
        req2.setLeftBicepCm(39.0);
        req2.setRightBicepCm(39.0);

        ExecutorService pool = Executors.newFixedThreadPool(2);
        CountDownLatch startGate = new CountDownLatch(1);
        try {
            Future<?> f1 = pool.submit(() -> {
                awaitQuietly(startGate);
                return bodyMeasurementService.upsert(user, req1);
            });
            Future<?> f2 = pool.submit(() -> {
                awaitQuietly(startGate);
                return bodyMeasurementService.upsert(user, req2);
            });
            startGate.countDown();
            f1.get(15, TimeUnit.SECONDS);
            f2.get(15, TimeUnit.SECONDS);
        } finally {
            pool.shutdownNow();
        }

        var overview = bodyMeasurementService.getOverview(user);
        assertThat(overview.getHistory()).hasSize(1);
        assertThat(overview.getLatest().getWeightKg()).isEqualTo(81.2);
        assertThat(overview.getLatest().getChestCm()).isEqualTo(103.0);
        assertThat(overview.getLatest().getWaistCm()).isEqualTo(83.5);
        assertThat(overview.getBicepSymmetryPct()).isEqualTo(100.0);
    }

    @Test
    void concurrentProgramGenerationAndDayCompletionMaintainSingleActiveProgramAndIdempotentXp() throws Exception {
        JsonNode auth = register("concprog", "Conc Prog");
        String token = auth.get("accessToken").asText();
        User user = userRepository.findById(auth.get("userId").asLong()).orElseThrow();

        // 1. Concurrent program generation -> strictly 1 active program afterwards
        ExecutorService pool = Executors.newFixedThreadPool(3);
        CountDownLatch genGate = new CountDownLatch(1);
        try {
            List<Future<TrainingProgramDTO>> futures = new ArrayList<>();
            for (int i = 0; i < 3; i++) {
                final int idx = i;
                futures.add(pool.submit(() -> {
                    awaitQuietly(genGate);
                    GenerateProgramRequest r = new GenerateProgramRequest();
                    r.setName("Concurrent Mesocycle " + idx);
                    r.setGoal(ProgramGoal.STRENGTH);
                    r.setDurationWeeks(4);
                    r.setDaysPerWeek(3);
                    return programService.generateProgram(user, r);
                }));
            }
            genGate.countDown();
            for (Future<TrainingProgramDTO> f : futures) {
                f.get(20, TimeUnit.SECONDS);
            }

            List<TrainingProgramDTO> allPrograms = programService.listPrograms(user);
            assertThat(allPrograms).hasSize(3);
            assertThat(allPrograms.stream().filter(TrainingProgramDTO::isActive).count()).isEqualTo(1L);

            TrainingProgramDTO active = programService.getActiveProgram(user).orElseThrow();
            Long progId = active.getId();
            Long day1Id = active.getDays().get(0).getId();
            Exercise bench = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow();

            // 2. Concurrent completion of the SAME day with a finished workout -> strictly +30 XP once
            long day1WorkoutId = seedFinishedWorkoutAndReturnId(user, LocalDateTime.now().minusHours(2),
                    List.of(setSpec(bench, 80.0, 8, null, false)));
            com.carvigym.api.program.dto.CompleteProgramDayRequest day1Req = new com.carvigym.api.program.dto.CompleteProgramDayRequest();
            day1Req.setWorkoutId(day1WorkoutId);
            CountDownLatch dayGate = new CountDownLatch(1);
            List<Future<Integer>> dayFutures = new ArrayList<>();
            for (int i = 0; i < 3; i++) {
                dayFutures.add(pool.submit(() -> {
                    awaitQuietly(dayGate);
                    return programService.completeProgramDay(user, progId, day1Id, day1Req).getXpAwarded();
                }));
            }
            dayGate.countDown();
            int dayXpSum = 0;
            for (Future<Integer> f : dayFutures) {
                dayXpSum += f.get(15, TimeUnit.SECONDS);
            }
            assertThat(dayXpSum).isEqualTo(30);

            // 3. Complete days 2..10 sequentially with finished workouts, then race the final two days (11 & 12) concurrently -> +200 bonus awarded strictly once
            for (int i = 1; i < 10; i++) {
                long wid = seedFinishedWorkoutAndReturnId(user, LocalDateTime.now().minusMinutes(90 - i),
                        List.of(setSpec(bench, 80.0, 8, null, false)));
                com.carvigym.api.program.dto.CompleteProgramDayRequest r = new com.carvigym.api.program.dto.CompleteProgramDayRequest();
                r.setWorkoutId(wid);
                programService.completeProgramDay(user, progId, active.getDays().get(i).getId(), r);
            }
            Long day11Id = active.getDays().get(10).getId();
            Long day12Id = active.getDays().get(11).getId();
            com.carvigym.api.program.dto.CompleteProgramDayRequest req11 = new com.carvigym.api.program.dto.CompleteProgramDayRequest();
            req11.setWorkoutId(seedFinishedWorkoutAndReturnId(user, LocalDateTime.now().minusMinutes(10),
                    List.of(setSpec(bench, 85.0, 8, null, false))));
            com.carvigym.api.program.dto.CompleteProgramDayRequest req12 = new com.carvigym.api.program.dto.CompleteProgramDayRequest();
            req12.setWorkoutId(seedFinishedWorkoutAndReturnId(user, LocalDateTime.now().minusMinutes(5),
                    List.of(setSpec(bench, 85.0, 8, null, false))));
            CountDownLatch finalGate = new CountDownLatch(1);
            Future<Integer> f11 = pool.submit(() -> {
                awaitQuietly(finalGate);
                return programService.completeProgramDay(user, progId, day11Id, req11).getXpAwarded();
            });
            Future<Integer> f12 = pool.submit(() -> {
                awaitQuietly(finalGate);
                return programService.completeProgramDay(user, progId, day12Id, req12).getXpAwarded();
            });
            finalGate.countDown();
            int finalPairXp = f11.get(15, TimeUnit.SECONDS) + f12.get(15, TimeUnit.SECONDS);
            assertThat(finalPairXp).isEqualTo(260); // 30 + 30 + 200 completion bonus once

            JsonNode progress = call(get("/api/progress/me"), token, null, 200);
            assertThat(progress.get("level").get("totalXp").asLong()).isEqualTo(560L);
        } finally {
            pool.shutdownNow();
        }
    }

    @Test
    void concurrentMarkAttendanceAndCancelBookingSerializeCleanly() throws Exception {
        JsonNode ownerNode = register("concatt_owner", "Owner Att");
        String ownerToken = ownerNode.get("accessToken").asText();
        User owner = userRepository.findById(ownerNode.get("userId").asLong()).orElseThrow();

        JsonNode memberNode = register("concatt_member", "Member Att");
        String memberToken = memberNode.get("accessToken").asText();
        User member = userRepository.findById(memberNode.get("userId").asLong()).orElseThrow();

        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Conc Attendance Gym", "orgType", "GYM", "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        call(post("/api/organizations/join"), memberToken, Map.of("inviteCode", org.get("inviteCode").asText()), 200);

        LocalDate nextMon = LocalDate.now().with(TemporalAdjusters.next(DayOfWeek.MONDAY));
        JsonNode series = call(post("/api/organizations/" + orgId + "/classes/recurring"), ownerToken, Map.of(
                "title", "Spinning", "category", "CARDIO", "coachName", "Owner Att",
                "capacity", 10, "durationMinutes", 45,
                "startDate", nextMon.toString(), "startTimeOfDay", "12:00",
                "daysOfWeek", List.of(1), "weeks", 1), 201);
        long classId = series.get(0).get("id").asLong();

        call(post("/api/organizations/" + orgId + "/classes/" + classId + "/book"), memberToken, null, 200);

        MarkAttendanceRequest attReq = new MarkAttendanceRequest();
        attReq.setUserId(member.getId());
        attReq.setAttended(true);

        ExecutorService pool = Executors.newFixedThreadPool(2);
        CountDownLatch gate = new CountDownLatch(1);
        AtomicInteger successes = new AtomicInteger();
        AtomicInteger failures = new AtomicInteger();
        try {
            Future<?> staffTask = pool.submit(() -> {
                awaitQuietly(gate);
                try {
                    organizationService.markClassAttendance(owner, orgId, classId, attReq);
                    successes.incrementAndGet();
                } catch (RuntimeException ex) {
                    failures.incrementAndGet();
                }
            });
            Future<?> memberTask = pool.submit(() -> {
                awaitQuietly(gate);
                try {
                    organizationService.cancelBooking(member, orgId, classId);
                    successes.incrementAndGet();
                } catch (RuntimeException ex) {
                    failures.incrementAndGet();
                }
            });
            gate.countDown();
            staffTask.get(15, TimeUnit.SECONDS);
            memberTask.get(15, TimeUnit.SECONDS);
        } finally {
            pool.shutdownNow();
        }

        // Under PESSIMISTIC_WRITE lock on GymClass, strictly one succeeds and the other is cleanly rejected
        assertThat(successes.get()).isEqualTo(1);
        assertThat(failures.get()).isEqualTo(1);
    }

    private static void awaitQuietly(CountDownLatch latch) {
        try {
            latch.await(5, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    private record SetSpec(Exercise exercise, double weight, int reps, Integer formScore, boolean verified) {}

    private static SetSpec setSpec(Exercise ex, double weight, int reps, Integer formScore, boolean verified) {
        return new SetSpec(ex, weight, reps, formScore, verified);
    }

    private void seedFinishedWorkout(User user, LocalDateTime finishedAt, List<SetSpec> specs) {
        seedFinishedWorkoutAndReturnId(user, finishedAt, specs);
    }

    private long seedFinishedWorkoutAndReturnId(User user, LocalDateTime finishedAt, List<SetSpec> specs) {
        double totalVol = specs.stream().mapToDouble(s -> s.weight() * s.reps()).sum();
        Workout w = Workout.builder()
                .user(user)
                .startedAt(finishedAt.minusMinutes(45))
                .finishedAt(finishedAt)
                .durationMinutes(45)
                .totalVolume(totalVol)
                .isLive(false)
                .build();
        List<WorkoutSet> sets = new ArrayList<>();
        int num = 1;
        for (SetSpec sp : specs) {
            sets.add(WorkoutSet.builder()
                    .workout(w)
                    .exercise(sp.exercise())
                    .setNumber(num++)
                    .weight(sp.weight())
                    .reps(sp.reps())
                    .estimated1RM(sp.weight() * (sp.reps() == 1 ? 1.0 : (1.0 + sp.reps() / 30.0)))
                    .formScore(sp.formScore())
                    .verified(sp.verified())
                    .completedAt(finishedAt.minusMinutes(5))
                    .build());
        }
        w.setSets(sets);
        return workoutRepository.saveAndFlush(w).getId();
    }
}
