package com.carvigym.api;

import com.carvigym.api.boss.entity.BossFight;
import com.carvigym.api.boss.repository.BossFightRepository;
import com.carvigym.api.boss.service.BossFightService;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.gamification.entity.Challenge;
import com.carvigym.api.gamification.repository.ChallengeRepository;
import com.carvigym.api.gamification.service.ChallengeService;
import com.carvigym.api.organization.entity.GymClass;
import com.carvigym.api.organization.entity.Organization;
import com.carvigym.api.organization.repository.GymClassRepository;
import com.carvigym.api.organization.repository.OrganizationRepository;
import com.carvigym.api.organization.service.OrganizationService;
import com.carvigym.api.program.dto.CompleteProgramDayRequest;
import com.carvigym.api.program.service.ProgramService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.repository.DailyWellnessLogRepository;
import com.carvigym.api.workout.service.WorkoutService;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.google.zxing.BarcodeFormat;
import com.google.zxing.BinaryBitmap;
import com.google.zxing.RGBLuminanceSource;
import com.google.zxing.Result;
import com.google.zxing.ResultMetadataType;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;
import io.swagger.v3.oas.models.OpenAPI;
import org.hibernate.resource.jdbc.spi.StatementInspector;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import java.nio.charset.StandardCharsets;
import java.sql.Timestamp;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.*;
import java.util.concurrent.*;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest(properties = {
        "carvigym.coach.key-file=target/no-coach-key.txt",
        "upload.dir=target/test-uploads",
        "spring.jpa.properties.hibernate.session_factory.statement_inspector=com.carvigym.api.Wave6BackendHardeningIntegrationTest$SqlCaptureInspector"
})
@AutoConfigureMockMvc
@ActiveProfiles("h2")
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_EACH_TEST_METHOD)
class Wave6BackendHardeningIntegrationTest {

    public static class SqlCaptureInspector implements StatementInspector {
        private static final CopyOnWriteArrayList<String> STATEMENTS = new CopyOnWriteArrayList<>();
        private static volatile boolean capturing = false;

        static void start() {
            STATEMENTS.clear();
            capturing = true;
        }

        static List<String> stop() {
            capturing = false;
            return new ArrayList<>(STATEMENTS);
        }

        @Override
        public String inspect(String sql) {
            if (capturing && sql != null) {
                STATEMENTS.add(sql);
            }
            return sql;
        }
    }

    @Autowired private MockMvc mvc;
    @Autowired private ObjectMapper json;
    @Autowired private JdbcTemplate jdbcTemplate;
    @Autowired private UserRepository userRepository;
    @Autowired private ExerciseRepository exerciseRepository;
    @Autowired private GymClassRepository gymClassRepository;
    @Autowired private OrganizationRepository organizationRepository;
    @Autowired private BossFightRepository bossFightRepository;
    @Autowired private ChallengeRepository challengeRepository;
    @Autowired private DailyWellnessLogRepository wellnessLogRepository;
    @Autowired private WorkoutService workoutService;
    @Autowired private ProgramService programService;
    @Autowired private OrganizationService organizationService;
    @Autowired private ChallengeService challengeService;
    @Autowired private BossFightService bossFightService;
    @Autowired private OpenAPI openAPI;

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

    // ------------------------------------------------------------------ C1: GDPR Server-Side Wellness Consent Gate

    @Test
    void gdprWellnessConsentStrictlyGatesDossierRosterAndRecoveryTelemetry() throws Exception {
        JsonNode owner = register("gdprowner", "Director GDPR");
        String ownerToken = owner.get("accessToken").asText();
        JsonNode client = register("gdprclient", "Atleta Privado");
        String clientToken = client.get("accessToken").asText();
        long clientId = client.get("userId").asLong();

        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Privacy First Studio",
                "orgType", "STUDIO",
                "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        call(post("/api/organizations/join"), clientToken, Map.of("inviteCode", org.get("inviteCode").asText()), 200);

        // Client logs LOW-readiness sensitive daily wellness data WITHOUT granting shareWellnessAggregate consent
        // (sleep=3h, energy=1, stress=5, soreness=5 -> readiness = 17/100, which would normally alter RecoveryService!)
        call(put("/api/wellness/metrics"), clientToken, Map.of(
                "sleepHours", 3.0,
                "energyLevel", 1,
                "stressLevel", 5,
                "sorenessLevel", 5,
                "bodyWeightKg", 74.2,
                "steps", 9200), 200);

        // Dossier MUST report wellnessConsentGranted=false and leak ZERO wellness telemetry in recentWellness7d OR recovery!
        JsonNode dossierNoConsent = call(get("/api/organizations/" + orgId + "/coaching/clients/" + clientId),
                ownerToken, null, 200);
        assertThat(dossierNoConsent.get("wellnessConsentGranted").asBoolean()).isFalse();
        assertThat(dossierNoConsent.get("recentWellness7d").isArray()).isTrue();
        assertThat(dossierNoConsent.get("recentWellness7d").size()).isZero();

        JsonNode suggestionNoConsent = dossierNoConsent.get("recovery").get("suggestion");
        assertThat(suggestionNoConsent.get("readiness").asInt()).isEqualTo(100);
        assertThat(suggestionNoConsent.get("title").asText()).doesNotContain("Volumen moderado");
        assertThat(suggestionNoConsent.get("reason").asText())
                .doesNotContain("Readiness de bienestar")
                .doesNotContain("17/100");

        // Roster MUST also redact latestReadinessScore when consent is not granted!
        JsonNode rosterNoConsent = call(get("/api/organizations/" + orgId + "/coaching/roster"),
                ownerToken, null, 200);
        assertThat(rosterNoConsent.get("clients").size()).isEqualTo(1);
        assertThat(rosterNoConsent.get("clients").get(0).get("latestReadinessScore").isNull()).isTrue();

        // Client explicitly grants wellness sharing consent
        call(put("/api/organizations/" + orgId + "/my-membership"), clientToken,
                Map.of("shareWellnessAggregate", true), 200);

        JsonNode dossierConsented = call(get("/api/organizations/" + orgId + "/coaching/clients/" + clientId),
                ownerToken, null, 200);
        assertThat(dossierConsented.get("wellnessConsentGranted").asBoolean()).isTrue();
        assertThat(dossierConsented.get("recentWellness7d").size()).isEqualTo(1);
        assertThat(dossierConsented.get("recentWellness7d").get(0).get("sleepHours").asDouble()).isEqualTo(3.0);
        assertThat(dossierConsented.get("recentWellness7d").get(0).get("bodyWeightKg").asDouble()).isEqualTo(74.2);
        int expectedReadiness = dossierConsented.get("recentWellness7d").get(0).get("readinessScore").asInt();
        assertThat(expectedReadiness).isLessThan(30);

        JsonNode suggestionConsented = dossierConsented.get("recovery").get("suggestion");
        assertThat(suggestionConsented.get("readiness").asInt()).isLessThan(100);
        assertThat(suggestionConsented.get("reason").asText()).contains(expectedReadiness + "/100");

        JsonNode rosterConsented = call(get("/api/organizations/" + orgId + "/coaching/roster"),
                ownerToken, null, 200);
        assertThat(rosterConsented.get("clients").get(0).get("latestReadinessScore").asInt())
                .isEqualTo(expectedReadiness);

        // Client revokes consent -> telemetry immediately disappears again from BOTH recentWellness7d AND recovery!
        call(put("/api/organizations/" + orgId + "/my-membership"), clientToken,
                Map.of("shareWellnessAggregate", false), 200);
        JsonNode dossierRevoked = call(get("/api/organizations/" + orgId + "/coaching/clients/" + clientId),
                ownerToken, null, 200);
        assertThat(dossierRevoked.get("wellnessConsentGranted").asBoolean()).isFalse();
        assertThat(dossierRevoked.get("recentWellness7d").size()).isZero();
        assertThat(dossierRevoked.get("recovery").get("suggestion").get("readiness").asInt()).isEqualTo(100);
        assertThat(dossierRevoked.get("recovery").get("suggestion").get("reason").asText())
                .doesNotContain("Readiness de bienestar")
                .doesNotContain(expectedReadiness + "/100");
    }

    // ------------------------------------------------------------------ H5: Real ISO/IEC 18004 QR Code on A4 Wall Poster

    @Test
    void qrPosterEmbedsGenuineScannableIso18004QrCodeDecodedByZxing() throws Exception {
        JsonNode owner = register("qrowner", "Club QR Owner");
        String ownerToken = owner.get("accessToken").asText();

        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Iron Pulse Athletics",
                "orgType", "GYM",
                "brandColor", "#7C5CFF",
                "secondaryColor", "#00D9FF",
                "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        String inviteCode = org.get("inviteCode").asText();

        assertPosterQrDecodesTo(orgId, ownerToken, "CGJOIN:" + inviteCode);

        // Also verify UTF-8 & longer invite code payloads decode identically via ISO/IEC 18004 QR (UTF-8, Level H)
        Organization orgEntity = organizationRepository.findById(orgId).orElseThrow();
        orgEntity.setInviteCode("ESPAÑA-2026-PRO");
        organizationRepository.saveAndFlush(orgEntity);

        assertPosterQrDecodesTo(orgId, ownerToken, "CGJOIN:ESPAÑA-2026-PRO");
    }

    private void assertPosterQrDecodesTo(long orgId, String ownerToken, String expectedPayload) throws Exception {
        MvcResult posterRes = mvc.perform(get("/api/organizations/" + orgId + "/export/qr-poster.html")
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isOk())
                .andReturn();
        String html = posterRes.getResponse().getContentAsString(StandardCharsets.UTF_8);

        Matcher svgMatcher = Pattern.compile("<svg[^>]*viewBox=\"0 0 (\\d+) (\\d+)\"[^>]*>(.*?)</svg>", Pattern.DOTALL)
                .matcher(html);
        assertThat(svgMatcher.find()).as("Poster HTML must embed an SVG with numeric viewBox").isTrue();

        int totalW = Integer.parseInt(svgMatcher.group(1));
        int totalH = Integer.parseInt(svgMatcher.group(2));
        String svgBody = svgMatcher.group(3);
        assertThat(totalW).isEqualTo(totalH);
        assertThat(totalW).isGreaterThanOrEqualTo(29); // min QR v1 (21) + 8 quiet-zone modules = 29

        boolean[][] grid = new boolean[totalH][totalW];
        int darkCount = 0;
        Matcher rectMatcher = Pattern.compile(
                "<rect x=\"(\\d+)\" y=\"(\\d+)\" width=\"1\" height=\"1\" fill=\"#0f172a\"/>").matcher(svgBody);
        while (rectMatcher.find()) {
            int x = Integer.parseInt(rectMatcher.group(1));
            int y = Integer.parseInt(rectMatcher.group(2));
            assertThat(x).isBetween(4, totalW - 5);
            assertThat(y).isBetween(4, totalH - 5);
            grid[y][x] = true;
            darkCount++;
        }
        assertThat(darkCount).isGreaterThan(100);

        int scale = 6;
        int imgW = totalW * scale;
        int imgH = totalH * scale;
        int[] pixels = new int[imgW * imgH];
        for (int y = 0; y < imgH; y++) {
            int my = y / scale;
            for (int x = 0; x < imgW; x++) {
                int mx = x / scale;
                pixels[y * imgW + x] = grid[my][mx] ? 0xFF000000 : 0xFFFFFFFF;
            }
        }
        BinaryBitmap bitmap = new BinaryBitmap(new HybridBinarizer(new RGBLuminanceSource(imgW, imgH, pixels)));
        Result decoded = new QRCodeReader().decode(bitmap);

        assertThat(decoded.getBarcodeFormat()).isEqualTo(BarcodeFormat.QR_CODE);
        assertThat(decoded.getText()).isEqualTo(expectedPayload);
        assertThat(decoded.getResultMetadata().get(ResultMetadataType.ERROR_CORRECTION_LEVEL)).isEqualTo("H");
    }

    // ------------------------------------------------------------------ H7: Deadlock-Safe Mesocycle Auto-Completion on Workout Finish

    @Test
    void workoutFinishAutoCompletesMatchingMesocycleDayAwardsXpIdempotentlyAndSerializesConcurrently() throws Exception {
        JsonNode auth = register("automeso", "Atleta Meso");
        String token = auth.get("accessToken").asText();
        long userId = auth.get("userId").asLong();
        User user = userRepository.findById(userId).orElseThrow();
        Exercise squat = exerciseRepository.findByNameIgnoreCase("Sentadilla").orElseThrow();

        // Generate 4-week, 3-day mesocycle (12 days)
        JsonNode prog = call(post("/api/programs/generate"), token, Map.of(
                "name", "Mesociclo AutoTest",
                "goal", "STRENGTH",
                "durationWeeks", 4,
                "daysPerWeek", 3,
                "includeDeloadWeek", true), 201);
        long progId = prog.get("id").asLong();
        long day1Id = prog.get("days").get(0).get("id").asLong();
        long day1RoutineId = prog.get("days").get(0).get("routineId").asLong();
        String day1RoutineName = prog.get("days").get(0).get("routineName").asText();
        long day2Id = prog.get("days").get(1).get("id").asLong();
        long day2RoutineId = prog.get("days").get(1).get("routineId").asLong();

        // 1. Start & finish workout using Day 1's routine -> auto-completes Day 1 + awards +30 XP in xpAward!
        JsonNode w1 = call(post("/api/workouts"), token, Map.of("routineId", day1RoutineId), 201);
        long w1Id = w1.get("id").asLong();
        call(post("/api/workouts/" + w1Id + "/sets"), token, Map.of(
                "exerciseId", squat.getId(), "weight", 100.0, "reps", 5), 201);
        JsonNode w1Done = call(put("/api/workouts/" + w1Id + "/finish"), token, Map.of(), 200);

        assertThat(w1Done.get("routineName").asText()).isEqualTo(day1RoutineName);
        List<String> xpLabels = w1Done.get("xpAward").get("items").findValuesAsText("label");
        assertThat(xpLabels).contains("Sesión de mesociclo completada");
        long xpAfterW1 = w1Done.get("xpAward").get("level").get("totalXp").asLong();
        assertThat(call(get("/api/progress/me"), token, null, 200).get("level").get("totalXp").asLong())
                .isEqualTo(xpAfterW1);

        JsonNode activeAfterW1 = call(get("/api/programs/active"), token, null, 200);
        assertThat(activeAfterW1.get("completedDays").asInt()).isEqualTo(1);
        assertThat(activeAfterW1.get("days").get(0).get("completed").asBoolean()).isTrue();
        assertThat(activeAfterW1.get("days").get(0).get("completedWorkoutId").asLong()).isEqualTo(w1Id);
        assertThat(activeAfterW1.get("nextDay").get("dayNumber").asInt()).isEqualTo(2);

        // 2. Subsequent manual complete on already auto-completed Day 1 MUST be strictly idempotent (0 XP!)
        JsonNode manualRepeat = call(post("/api/programs/" + progId + "/days/" + day1Id + "/complete"),
                token, null, 200);
        assertThat(manualRepeat.get("xpAwarded").asInt()).isEqualTo(0);
        assertThat(manualRepeat.get("completedDays").asInt()).isEqualTo(1);
        assertThat(call(get("/api/progress/me"), token, null, 200).get("level").get("totalXp").asLong())
                .isEqualTo(xpAfterW1);

        // 3. Pre-linked workout guard: manually linking wPre to Day 2 before finishing wPre MUST NOT auto-complete Week 2 Day 2!
        long wPreId = call(post("/api/workouts"), token, Map.of("routineId", day2RoutineId), 201).get("id").asLong();
        call(post("/api/workouts/" + wPreId + "/sets"), token, Map.of(
                "exerciseId", squat.getId(), "weight", 95.0, "reps", 5), 201);
        call(post("/api/programs/" + progId + "/days/" + day2Id + "/complete"), token,
                Map.of("workoutId", wPreId), 200);
        JsonNode wPreDone = call(put("/api/workouts/" + wPreId + "/finish"), token, Map.of(), 200);
        assertThat(wPreDone.get("xpAward").get("items").findValuesAsText("label"))
                .doesNotContain("Sesión de mesociclo completada");
        assertThat(call(get("/api/programs/active"), token, null, 200).get("completedDays").asInt()).isEqualTo(2);

        // 4. Freestyle workout (no routineId) must NOT auto-complete any program day
        JsonNode freeW = call(post("/api/workouts"), token, Map.of("notes", "Libre"), 201);
        long freeWId = freeW.get("id").asLong();
        call(post("/api/workouts/" + freeWId + "/sets"), token, Map.of(
                "exerciseId", squat.getId(), "weight", 80.0, "reps", 5), 201);
        JsonNode freeDone = call(put("/api/workouts/" + freeWId + "/finish"), token, Map.of(), 200);
        assertThat(freeDone.get("xpAward").get("items").findValuesAsText("label"))
                .doesNotContain("Sesión de mesociclo completada");
        assertThat(call(get("/api/programs/active"), token, null, 200).get("completedDays").asInt()).isEqualTo(2);

        // 5. Complete days 3..9 via real finished workouts (>= 75% threshold) and days 10..11 manually,
        //    weaken weekly boss to 100 HP, then finish Day 12 -> mesocycle + boss XP fold cleanly!
        for (int i = 2; i < 9; i++) {
            long dId = prog.get("days").get(i).get("id").asLong();
            long wId = call(post("/api/workouts"), token, Map.of("notes", "Day " + (i + 1)), 201).get("id").asLong();
            call(post("/api/workouts/" + wId + "/sets"), token, Map.of(
                    "exerciseId", squat.getId(), "weight", 80.0, "reps", 5), 201);
            call(put("/api/workouts/" + wId + "/finish"), token, Map.of(), 200);
            call(post("/api/programs/" + progId + "/days/" + dId + "/complete"), token,
                    Map.of("workoutId", wId), 200);
        }
        for (int i = 9; i < 11; i++) {
            long dId = prog.get("days").get(i).get("id").asLong();
            call(post("/api/programs/" + progId + "/days/" + dId + "/complete"), token, null, 200);
        }
        bossFightService.getCurrentBoss(userId);
        BossFight currentBoss = bossFightRepository.findTop10ByOrderByWeekStartDesc().get(0);
        currentBoss.setCurrentHp(100.0);
        currentBoss.setDefeated(false);
        bossFightRepository.saveAndFlush(currentBoss);

        long lastRoutineId = prog.get("days").get(11).get("routineId").asLong();
        JsonNode wLast = call(post("/api/workouts"), token, Map.of("routineId", lastRoutineId), 201);
        long wLastId = wLast.get("id").asLong();
        call(post("/api/workouts/" + wLastId + "/sets"), token, Map.of(
                "exerciseId", squat.getId(), "weight", 110.0, "reps", 5), 201);
        JsonNode wLastDone = call(put("/api/workouts/" + wLastId + "/finish"), token, Map.of(), 200);

        List<String> finalLabels = wLastDone.get("xpAward").get("items").findValuesAsText("label");
        assertThat(finalLabels).contains(
                "Sesión de mesociclo completada",
                "Mesociclo completado",
                "Boss semanal derrotado");
        assertThat(call(get("/api/progress/me"), token, null, 200).get("level").get("totalXp").asLong())
                .isEqualTo(wLastDone.get("xpAward").get("level").get("totalXp").asLong());

        JsonNode finishedProg = call(get("/api/programs/" + progId), token, null, 200);
        assertThat(finishedProg.get("completedDays").asInt()).isEqualTo(12);
        assertThat(finishedProg.get("adherencePct").asDouble()).isEqualTo(100.0);
        assertThat(finishedProg.get("completedAt").isNull()).isFalse();
        assertThat(finishedProg.get("nextDay").isNull()).isTrue();

        // 6. Concurrency deadlock check: race finishWorkout + completeProgramDay(with workoutId!) + org challenge recompute!
        JsonNode org = call(post("/api/organizations"), token, Map.of(
                "name", "Lock Order Club", "orgType", "GYM", "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        JsonNode orgCh = call(post("/api/organizations/" + orgId + "/challenges"), token, Map.of(
                "title", "Reto Volumen Concurrente",
                "description", "100 kg total",
                "targetMetric", "total_volume",
                "teamMode", "INDIVIDUAL",
                "targetValue", 100.0,
                "rewardXp", 50), 201);
        Challenge challengeEntity = challengeRepository.findById(orgCh.get("id").asLong()).orElseThrow();

        JsonNode prog2 = call(post("/api/programs/generate"), token, Map.of(
                "name", "Mesociclo Concurrente",
                "goal", "HYPERTROPHY",
                "durationWeeks", 4,
                "daysPerWeek", 3), 201);
        long prog2Id = prog2.get("id").asLong();
        long prog2Day1Id = prog2.get("days").get(0).get("id").asLong();
        long prog2Day1RoutineId = prog2.get("days").get(0).get("routineId").asLong();

        JsonNode raceW = call(post("/api/workouts"), token, Map.of("routineId", prog2Day1RoutineId), 201);
        long raceWId = raceW.get("id").asLong();
        call(post("/api/workouts/" + raceWId + "/sets"), token, Map.of(
                "exerciseId", squat.getId(), "weight", 90.0, "reps", 8), 201);

        CompleteProgramDayRequest linkReq = new CompleteProgramDayRequest();
        linkReq.setWorkoutId(raceWId);

        ExecutorService pool = Executors.newFixedThreadPool(3);
        CountDownLatch gate = new CountDownLatch(1);
        try {
            Future<?> finishFuture = pool.submit(() -> {
                awaitQuietly(gate);
                return workoutService.finishWorkout(raceWId, user);
            });
            Future<?> manualFuture = pool.submit(() -> {
                awaitQuietly(gate);
                return programService.completeProgramDay(user, prog2Id, prog2Day1Id, linkReq);
            });
            Future<?> challengeFuture = pool.submit(() -> {
                awaitQuietly(gate);
                challengeService.recomputeOrganizationChallenge(challengeEntity);
                return null;
            });
            gate.countDown();
            finishFuture.get(15, TimeUnit.SECONDS);
            manualFuture.get(15, TimeUnit.SECONDS);
            challengeFuture.get(15, TimeUnit.SECONDS);
        } finally {
            pool.shutdownNow();
        }

        // Strict lock order Workout -> TrainingProgram -> ChallengeParticipant -> UserProgress -> BossFight:
        // zero deadlock, Day 1 completed & linked to raceWId, and Week 2 Day 1 was NOT double-completed!
        JsonNode prog2After = call(get("/api/programs/" + prog2Id), token, null, 200);
        assertThat(prog2After.get("completedDays").asInt()).isEqualTo(1);
        assertThat(prog2After.get("days").get(0).get("completed").asBoolean()).isTrue();
        assertThat(prog2After.get("days").get(0).get("completedWorkoutId").asLong()).isEqualTo(raceWId);
    }

    // ------------------------------------------------------------------ H3, H2 & M5: Body Measurements Partial Update, Cross-Midnight & Validation Parity

    @Test
    void bodyMeasurementPartialUpdatePreservesWellnessWeightSupportsCrossMidnightSyncAndBoundsParity() throws Exception {
        JsonNode auth = register("measfix", "Atleta Medidas");
        String token = auth.get("accessToken").asText();
        long userId = auth.get("userId").asLong();

        // 1. Log today's measurement with weight 80.0 + note -> syncs to today's DailyWellnessLog
        call(post("/api/wellness/measurements"), token, Map.of(
                "measuredOn", LocalDate.now().toString(),
                "weightKg", 80.0,
                "notes", "Peso en ayunas"), 200);
        assertThat(call(get("/api/wellness/today"), token, null, 200)
                .get("today").get("bodyWeightKg").asDouble()).isEqualTo(80.0);

        // 2. Update today's DailyWellnessLog weight directly to 78.5 + notes
        call(put("/api/wellness/metrics"), token, Map.of(
                "bodyWeightKg", 78.5,
                "notes", "Buen entreno"), 200);
        JsonNode todayAfterMetrics = call(get("/api/wellness/today"), token, null, 200).get("today");
        assertThat(todayAfterMetrics.get("bodyWeightKg").asDouble()).isEqualTo(78.5);
        assertThat(todayAfterMetrics.get("notes").asText()).isEqualTo("Buen entreno");

        // 3. Partial body measurement update { chestCm: 105.0, notes: "" } (null weightKg!)
        //    MUST NOT overwrite DailyWellnessLog.bodyWeightKg (78.5) with stale measurement weight (80.0),
        //    and MUST clear stored measurement notes!
        JsonNode afterPartial = call(post("/api/wellness/measurements"), token, Map.of(
                "measuredOn", LocalDate.now().toString(),
                "chestCm", 105.0,
                "notes", ""), 200);
        assertThat(afterPartial.get("latest").get("chestCm").asDouble()).isEqualTo(105.0);
        assertThat(afterPartial.get("latest").get("weightKg").asDouble()).isEqualTo(80.0);
        assertThat(afterPartial.get("latest").get("notes").isNull()).isTrue();

        JsonNode todayAfterPartial = call(get("/api/wellness/today"), token, null, 200).get("today");
        assertThat(todayAfterPartial.get("bodyWeightKg").asDouble()).isEqualTo(78.5);
        assertThat(todayAfterPartial.get("notes").asText()).isEqualTo("Buen entreno");

        // Wellness metrics notes: omitted preserves existing notes; "" clears to null
        call(put("/api/wellness/metrics"), token, Map.of("steps", 5000), 200);
        assertThat(call(get("/api/wellness/today"), token, null, 200)
                .get("today").get("notes").asText()).isEqualTo("Buen entreno");
        call(put("/api/wellness/metrics"), token, Map.of("notes", ""), 200);
        assertThat(call(get("/api/wellness/today"), token, null, 200)
                .get("today").get("notes").isNull()).isTrue();

        // 4. M5 Cross-midnight timezone drift: BOTH yesterday (today-1) AND tomorrow (today+1) sync to matching DailyWellnessLog!
        LocalDate yesterday = LocalDate.now().minusDays(1);
        call(post("/api/wellness/measurements"), token, Map.of(
                "measuredOn", yesterday.toString(),
                "weightKg", 81.2), 200);
        JsonNode yesterdayWellness = call(get("/api/wellness/today").param("date", yesterday.toString()),
                token, null, 200);
        assertThat(yesterdayWellness.get("today").get("bodyWeightKg").asDouble()).isEqualTo(81.2);

        LocalDate tomorrow = LocalDate.now().plusDays(1);
        call(post("/api/wellness/measurements"), token, Map.of(
                "measuredOn", tomorrow.toString(),
                "weightKg", 82.4), 200);
        assertThat(call(get("/api/wellness/today").param("date", tomorrow.toString()), token, null, 200)
                .get("today").get("bodyWeightKg").asDouble()).isEqualTo(82.4);
        assertThat(call(get("/api/stats/strength-standards"), token, null, 200)
                .get("bodyWeightKg").asDouble()).isEqualTo(82.4);

        // Editing tomorrow's wellness weight takes precedence in StatsService and survives partial measurement update
        call(put("/api/wellness/metrics"), token, Map.of(
                "date", tomorrow.toString(),
                "bodyWeightKg", 81.9), 200);
        call(post("/api/wellness/measurements"), token, Map.of(
                "measuredOn", tomorrow.toString(),
                "waistCm", 80.0), 200);
        assertThat(call(get("/api/wellness/today").param("date", tomorrow.toString()), token, null, 200)
                .get("today").get("bodyWeightKg").asDouble()).isEqualTo(81.9);
        assertThat(call(get("/api/stats/strength-standards"), token, null, 200)
                .get("bodyWeightKg").asDouble()).isEqualTo(81.9);

        // Outside +/- 1 day window (today - 2) must NOT create/sync a DailyWellnessLog row
        LocalDate twoDaysAgo = LocalDate.now().minusDays(2);
        call(post("/api/wellness/measurements"), token, Map.of(
                "measuredOn", twoDaysAgo.toString(),
                "weightKg", 85.0), 200);
        assertThat(wellnessLogRepository.findByUserIdAndLogDate(userId, twoDaysAgo)).isEmpty();

        // 5. H2 Validation parity: exact boundary bounds 25.0..350.0 matching UpsertBodyMeasurementRequest
        call(put("/api/wellness/metrics"), token, Map.of("bodyWeightKg", 25.0), 200);
        call(put("/api/wellness/metrics"), token, Map.of("bodyWeightKg", 350.0), 200);
        call(put("/api/wellness/metrics"), token, Map.of("bodyWeightKg", 24.9), 400);
        call(put("/api/wellness/metrics"), token, Map.of("bodyWeightKg", 350.1), 400);
    }

    // ------------------------------------------------------------------ M7: Weighted Pull-Ups in Big-6 Strength Standards

    @Test
    void bigSixWeightedPullUpScoresHigherThanBodyweightPullUpAtSameReps() throws Exception {
        JsonNode auth = register("pulluppro", "Calistenia Pro");
        String token = auth.get("accessToken").asText();
        Exercise pullup = exerciseRepository.findByNameIgnoreCase("Dominadas").orElseThrow();

        // Set body weight = 80.0 kg
        call(post("/api/wellness/measurements"), token, Map.of("weightKg", 80.0), 200);

        // 1. Unweighted bodyweight pull-up: weight = 0.0, reps = 8 -> 80 * (1 + 8/30) = 101.3 kg
        long w1 = call(post("/api/workouts"), token, Map.of(), 201).get("id").asLong();
        call(post("/api/workouts/" + w1 + "/sets"), token, Map.of(
                "exerciseId", pullup.getId(), "weight", 0.0, "reps", 8), 201);
        call(put("/api/workouts/" + w1 + "/finish"), token, Map.of(), 200);

        double bw1Rm = findLift(call(get("/api/stats/strength-standards"), token, null, 200), "PULL_UP")
                .get("best1RmKg").asDouble();
        assertThat(bw1Rm).isEqualTo(101.3);

        // 2. Weighted dip-belt pull-up: weight = +20.0 kg, reps = 8 -> (80 + 20) * (1 + 8/30) = 126.7 kg (> 115 kg & > bw1Rm!)
        long w2 = call(post("/api/workouts"), token, Map.of(), 201).get("id").asLong();
        call(post("/api/workouts/" + w2 + "/sets"), token, Map.of(
                "exerciseId", pullup.getId(), "weight", 20.0, "reps", 8), 201);
        call(put("/api/workouts/" + w2 + "/finish"), token, Map.of(), 200);

        double weighted1Rm = findLift(call(get("/api/stats/strength-standards"), token, null, 200), "PULL_UP")
                .get("best1RmKg").asDouble();
        assertThat(weighted1Rm).isEqualTo(126.7);
        assertThat(weighted1Rm).isGreaterThan(115.0);
        assertThat(weighted1Rm).isGreaterThan(bw1Rm);

        // 3. Backwards compatibility: total-load entry >= BW (weight = 140.0, reps = 1 -> 140.0 kg)
        long w3 = call(post("/api/workouts"), token, Map.of(), 201).get("id").asLong();
        call(post("/api/workouts/" + w3 + "/sets"), token, Map.of(
                "exerciseId", pullup.getId(), "weight", 140.0, "reps", 1), 201);
        call(put("/api/workouts/" + w3 + "/finish"), token, Map.of(), 200);

        double totalLoad1Rm = findLift(call(get("/api/stats/strength-standards"), token, null, 200), "PULL_UP")
                .get("best1RmKg").asDouble();
        assertThat(totalLoad1Rm).isEqualTo(140.0);
    }

    // ------------------------------------------------------------------ M8 & M13: Zero-N+1 routineName + Equal-Timestamp Tie-Breaker Pagination

    @Test
    void workoutHistoryHasZeroRoutineNPlusOneAndEqualTimestampPaginationIsDeterministic() throws Exception {
        JsonNode owner = register("histowner", "Coach Hist");
        String ownerToken = owner.get("accessToken").asText();
        JsonNode athlete = register("histath", "Atleta Hist");
        String athleteToken = athlete.get("accessToken").asText();
        long athleteId = athlete.get("userId").asLong();

        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "History Studio", "orgType", "STUDIO", "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        call(post("/api/organizations/join"), athleteToken, Map.of("inviteCode", org.get("inviteCode").asText()), 200);

        Exercise bench = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow();

        // Create 10 distinct routines + 10 completed workouts (1 per routine) + 1 freestyle workout
        Map<Long, String> expectedRoutineByWorkout = new LinkedHashMap<>();
        List<Long> routineWorkoutIds = new ArrayList<>();
        for (int i = 1; i <= 10; i++) {
            String rName = "Rutina Única " + i;
            long rId = call(post("/api/routines"), athleteToken, Map.of(
                    "name", rName,
                    "description", "Desc " + i,
                    "exercises", List.of(Map.of("exerciseId", bench.getId(), "targetSets", 3, "targetReps", "8-10", "restSeconds", 90))), 201)
                    .get("id").asLong();
            long wId = call(post("/api/workouts"), athleteToken, Map.of("routineId", rId), 201).get("id").asLong();
            call(post("/api/workouts/" + wId + "/sets"), athleteToken, Map.of(
                    "exerciseId", bench.getId(), "weight", 80.0, "reps", 8), 201);
            call(put("/api/workouts/" + wId + "/finish"), athleteToken, Map.of(), 200);
            expectedRoutineByWorkout.put(wId, rName);
            routineWorkoutIds.add(wId);
        }

        long wFree = call(post("/api/workouts"), athleteToken, Map.of("notes", "Libre"), 201).get("id").asLong();
        call(post("/api/workouts/" + wFree + "/sets"), athleteToken, Map.of(
                "exerciseId", bench.getId(), "weight", 70.0, "reps", 10), 201);
        call(put("/api/workouts/" + wFree + "/finish"), athleteToken, Map.of(), 200);

        // M8 Deep SQL Verification: capture exact SQL statements during GET /api/workouts?page=0&size=11
        SqlCaptureInspector.start();
        JsonNode allHist;
        List<String> executedSql;
        try {
            allHist = call(get("/api/workouts?page=0&size=11"), athleteToken, null, 200);
        } finally {
            executedSql = SqlCaptureInspector.stop();
        }

        long standaloneRoutineSelects = executedSql.stream()
                .map(s -> s.toLowerCase(Locale.ROOT))
                .filter(s -> s.contains("from routines"))
                .count();
        long joinedWorkoutRoutineSelects = executedSql.stream()
                .map(s -> s.toLowerCase(Locale.ROOT))
                .filter(s -> s.contains("from workouts") && s.contains("join routines"))
                .count();
        assertThat(joinedWorkoutRoutineSelects)
                .as("findCompletedByUserId must eager-join routines in a single query")
                .isEqualTo(1L);
        assertThat(standaloneRoutineSelects)
                .as("Zero N+1 standalone SELECT ... FROM routines queries allowed")
                .isZero();

        Map<Long, JsonNode> byId = new HashMap<>();
        for (JsonNode item : allHist.get("content")) {
            byId.put(item.get("id").asLong(), item);
        }
        for (Map.Entry<Long, String> entry : expectedRoutineByWorkout.entrySet()) {
            assertThat(byId.get(entry.getKey()).get("routineName").asText()).isEqualTo(entry.getValue());
        }
        assertThat(byId.get(wFree).get("routineName").isNull()).isTrue();

        // Single workout detail DTO & Coaching dossier recentWorkouts also serialize routineName
        long sampleWId = routineWorkoutIds.get(9);
        assertThat(call(get("/api/workouts/" + sampleWId), athleteToken, null, 200)
                .get("routineName").asText()).isEqualTo("Rutina Única 10");

        JsonNode dossier = call(get("/api/organizations/" + orgId + "/coaching/clients/" + athleteId),
                ownerToken, null, 200);
        boolean foundInDossier = false;
        for (JsonNode rw : dossier.get("recentWorkouts")) {
            if (rw.get("id").asLong() == sampleWId) {
                assertThat(rw.get("routineName").asText()).isEqualTo("Rutina Única 10");
                foundInDossier = true;
            }
        }
        assertThat(foundInDossier).isTrue();

        // M13 Equal-Timestamp Tie-Breaker Verification: force IDENTICAL timestamps at SQL level!
        Timestamp tiedTs = Timestamp.valueOf(LocalDateTime.of(2026, 6, 15, 12, 0, 0));
        long wA = routineWorkoutIds.get(0);
        long wB = routineWorkoutIds.get(1);
        long wC = routineWorkoutIds.get(2);
        jdbcTemplate.update("UPDATE workouts SET started_at = ? WHERE id IN (?, ?, ?)", tiedTs, wA, wB, wC);
        // Move other workouts older so wC, wB, wA occupy the first 3 pages
        Timestamp olderTs = Timestamp.valueOf(LocalDateTime.of(2025, 1, 1, 12, 0, 0));
        jdbcTemplate.update("UPDATE workouts SET started_at = ? WHERE id NOT IN (?, ?, ?)", olderTs, wA, wB, wC);

        long wp0 = call(get("/api/workouts?page=0&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        long wp1 = call(get("/api/workouts?page=1&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        long wp2 = call(get("/api/workouts?page=2&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        assertThat(List.of(wp0, wp1, wp2)).containsExactly(wC, wB, wA); // strict w.id DESC tie-breaker!

        // Equal-timestamp Posts & Comments tie-breakers
        long pA = call(post("/api/social/posts/text"), athleteToken, Map.of("content", "Post A", "visibility", "PUBLIC"), 201).get("id").asLong();
        long pB = call(post("/api/social/posts/text"), athleteToken, Map.of("content", "Post B", "visibility", "PUBLIC"), 201).get("id").asLong();
        long pC = call(post("/api/social/posts/text"), athleteToken, Map.of("content", "Post C", "visibility", "PUBLIC"), 201).get("id").asLong();
        jdbcTemplate.update("UPDATE posts SET created_at = ? WHERE id IN (?, ?, ?)", tiedTs, pA, pB, pC);

        long fp0 = call(get("/api/social/feed?page=0&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        long fp1 = call(get("/api/social/feed?page=1&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        long fp2 = call(get("/api/social/feed?page=2&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        assertThat(List.of(fp0, fp1, fp2)).containsExactly(pC, pB, pA); // strict p.id DESC tie-breaker!

        long ffp0 = call(get("/api/social/feed/friends?page=0&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        long ffp1 = call(get("/api/social/feed/friends?page=1&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        long ffp2 = call(get("/api/social/feed/friends?page=2&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        assertThat(List.of(ffp0, ffp1, ffp2)).containsExactly(pC, pB, pA);

        long cA = call(post("/api/social/posts/" + pA + "/comments"), athleteToken, Map.of("content", "C1"), 201).get("id").asLong();
        long cB = call(post("/api/social/posts/" + pA + "/comments"), athleteToken, Map.of("content", "C2"), 201).get("id").asLong();
        long cC = call(post("/api/social/posts/" + pA + "/comments"), athleteToken, Map.of("content", "C3"), 201).get("id").asLong();
        jdbcTemplate.update("UPDATE comments SET created_at = ? WHERE id IN (?, ?, ?)", tiedTs, cA, cB, cC);

        long cp0 = call(get("/api/social/posts/" + pA + "/comments?page=0&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        long cp1 = call(get("/api/social/posts/" + pA + "/comments?page=1&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        long cp2 = call(get("/api/social/posts/" + pA + "/comments?page=2&size=1"), athleteToken, null, 200).get("content").get(0).get("id").asLong();
        assertThat(List.of(cp0, cp1, cp2)).containsExactly(cA, cB, cC); // strict id ASC tie-breaker!
    }

    // ------------------------------------------------------------------ M9, M12 & Swagger 3.0.0

    @Test
    void activeClassLookbackConcurrentRemoveMemberWaitlistPromotionAndSwagger300() throws Exception {
        // Verify OpenAPI version sync -> 4.0.0 both on bean AND over real HTTP /api-docs endpoint
        assertThat(openAPI.getInfo().getVersion()).isEqualTo("4.0.0");
        JsonNode apiDocs = call(get("/api-docs"), null, null, 200);
        assertThat(apiDocs.get("info").get("version").asText()).isEqualTo("4.0.0");

        JsonNode owner = register("clsowner", "Director Clases");
        String ownerToken = owner.get("accessToken").asText();
        User ownerUser = userRepository.findById(owner.get("userId").asLong()).orElseThrow();
        JsonNode m1 = register("clsm1", "Socio 1");
        String m1Token = m1.get("accessToken").asText();
        long m1Id = m1.get("userId").asLong();
        JsonNode m2 = register("clsm2", "Socio 2");
        String m2Token = m2.get("accessToken").asText();
        long m2Id = m2.get("userId").asLong();
        JsonNode m3 = register("clsm3", "Socio 3");
        String m3Token = m3.get("accessToken").asText();
        long m3Id = m3.get("userId").asLong();

        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Class Window Gym", "orgType", "GYM", "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        String invite = org.get("inviteCode").asText();
        call(post("/api/organizations/join"), m1Token, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), m2Token, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), m3Token, Map.of("inviteCode", invite), 200);

        // Create two classes and shift their start times to 2h ago (inside 4h lookback) and 5h ago (outside 4h lookback)
        JsonNode cRecent = call(post("/api/organizations/" + orgId + "/classes"), ownerToken, Map.of(
                "title", "HIIT Hace 2 Horas", "category", "HIIT", "coachName", "Director",
                "startTime", LocalDateTime.now().plusHours(1).toString(), "durationMinutes", 60, "capacity", 10), 201);
        long cRecentId = cRecent.get("id").asLong();
        call(post("/api/organizations/" + orgId + "/classes/" + cRecentId + "/book"), m1Token, null, 200);

        JsonNode cOld = call(post("/api/organizations/" + orgId + "/classes"), ownerToken, Map.of(
                "title", "HIIT Hace 5 Horas", "category", "HIIT", "coachName", "Director",
                "startTime", LocalDateTime.now().plusHours(2).toString(), "durationMinutes", 60, "capacity", 10), 201);
        long cOldId = cOld.get("id").asLong();

        GymClass recentEntity = gymClassRepository.findById(cRecentId).orElseThrow();
        recentEntity.setStartTime(LocalDateTime.now().minusHours(2));
        gymClassRepository.saveAndFlush(recentEntity);

        GymClass oldEntity = gymClassRepository.findById(cOldId).orElseThrow();
        oldEntity.setStartTime(LocalDateTime.now().minusHours(5));
        gymClassRepository.saveAndFlush(oldEntity);

        // M9: Class that started 2 hours ago MUST still appear in GET /api/organizations/{orgId}
        JsonNode detail = call(get("/api/organizations/" + orgId), ownerToken, null, 200);
        List<Long> visibleIds = new ArrayList<>();
        for (JsonNode c : detail.get("upcomingClasses")) {
            visibleIds.add(c.get("id").asLong());
        }
        assertThat(visibleIds).contains(cRecentId);
        assertThat(visibleIds).doesNotContain(cOldId);

        // Staff CAN mark attendance on the 2-hour-old class, while new member booking is STILL rejected (>15 min cutoff)!
        JsonNode roster = call(put("/api/organizations/" + orgId + "/classes/" + cRecentId + "/attendance"),
                ownerToken, Map.of("userId", m1Id, "attended", true), 200);
        assertThat(roster.get("attendedCount").asLong()).isEqualTo(1L);
        call(post("/api/organizations/" + orgId + "/classes/" + cRecentId + "/book"), m2Token, null, 400);

        // M12: True concurrent cancelFutureBookingsForMember via removeMember (which does NOT lock Organization!)
        // Class f1 (cap 10), f2 (cap 10), and fCap1 (cap 1: m1=CONFIRMED, m2=WAITLISTED, m3=WAITLISTED)
        long f1 = call(post("/api/organizations/" + orgId + "/classes"), ownerToken, Map.of(
                "title", "Clase Futura A", "category", "STRENGTH", "coachName", "Director",
                "startTime", LocalDateTime.now().plusHours(5).toString(), "durationMinutes", 60, "capacity", 10), 201).get("id").asLong();
        long f2 = call(post("/api/organizations/" + orgId + "/classes"), ownerToken, Map.of(
                "title", "Clase Futura B", "category", "STRENGTH", "coachName", "Director",
                "startTime", LocalDateTime.now().plusHours(6).toString(), "durationMinutes", 60, "capacity", 10), 201).get("id").asLong();
        long fCap1 = call(post("/api/organizations/" + orgId + "/classes"), ownerToken, Map.of(
                "title", "Clase Cap 1 Waitlist", "category", "STRENGTH", "coachName", "Director",
                "startTime", LocalDateTime.now().plusHours(7).toString(), "durationMinutes", 60, "capacity", 1), 201).get("id").asLong();

        // Book f1 & f2 in opposite order (m1: f1->f2, m2: f2->f1), and fCap1 with m1=CONFIRMED, m2=WAITLISTED, m3=WAITLISTED
        call(post("/api/organizations/" + orgId + "/classes/" + f1 + "/book"), m1Token, null, 200);
        call(post("/api/organizations/" + orgId + "/classes/" + f2 + "/book"), m1Token, null, 200);
        call(post("/api/organizations/" + orgId + "/classes/" + f2 + "/book"), m2Token, null, 200);
        call(post("/api/organizations/" + orgId + "/classes/" + f1 + "/book"), m2Token, null, 200);

        assertThat(call(post("/api/organizations/" + orgId + "/classes/" + fCap1 + "/book"), m1Token, null, 200)
                .get("myBookingStatus").asText()).isEqualTo("CONFIRMED");
        assertThat(call(post("/api/organizations/" + orgId + "/classes/" + fCap1 + "/book"), m2Token, null, 200)
                .get("myBookingStatus").asText()).isEqualTo("WAITLISTED");
        assertThat(call(post("/api/organizations/" + orgId + "/classes/" + fCap1 + "/book"), m3Token, null, 200)
                .get("myBookingStatus").asText()).isEqualTo("WAITLISTED");

        ExecutorService pool = Executors.newFixedThreadPool(2);
        CountDownLatch gate = new CountDownLatch(1);
        try {
            Future<?> remove1 = pool.submit(() -> {
                awaitQuietly(gate);
                organizationService.removeMember(ownerUser, orgId, m1Id);
            });
            Future<?> remove2 = pool.submit(() -> {
                awaitQuietly(gate);
                organizationService.removeMember(ownerUser, orgId, m2Id);
            });
            gate.countDown();
            remove1.get(15, TimeUnit.SECONDS);
            remove2.get(15, TimeUnit.SECONDS);
        } finally {
            pool.shutdownNow();
        }

        // Zero deadlock on f1/f2 (0 confirmed) AND m3 MUST be promoted to CONFIRMED on fCap1 (zero orphaned slot)!
        assertThat(call(get("/api/organizations/" + orgId + "/classes/" + f1 + "/roster"), ownerToken, null, 200)
                .get("confirmedCount").asLong()).isZero();
        assertThat(call(get("/api/organizations/" + orgId + "/classes/" + f2 + "/roster"), ownerToken, null, 200)
                .get("confirmedCount").asLong()).isZero();
        JsonNode cap1Roster = call(get("/api/organizations/" + orgId + "/classes/" + fCap1 + "/roster"),
                ownerToken, null, 200);
        assertThat(cap1Roster.get("confirmedCount").asLong()).isEqualTo(1L);
        assertThat(cap1Roster.get("waitlistCount").asLong()).isZero();
        boolean m3Confirmed = false;
        for (JsonNode b : cap1Roster.get("attendees")) {
            if (b.get("userId").asLong() == m3Id && "CONFIRMED".equals(b.get("status").asText())) {
                m3Confirmed = true;
            }
        }
        assertThat(m3Confirmed).isTrue();
    }

    private static JsonNode findLift(JsonNode standards, String liftKey) {
        for (JsonNode lift : standards.get("lifts")) {
            if (liftKey.equals(lift.get("liftKey").asText())) {
                return lift;
            }
        }
        throw new AssertionError("Lift not found: " + liftKey);
    }

    private static void awaitQuietly(CountDownLatch latch) {
        try {
            latch.await(5, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
