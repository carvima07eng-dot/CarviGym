package com.carvigym.api;

import com.carvigym.api.auth.entity.RefreshToken;
import com.carvigym.api.auth.repository.RefreshTokenRepository;
import com.carvigym.api.boss.entity.BossFight;
import com.carvigym.api.boss.repository.BossDamageLogRepository;
import com.carvigym.api.boss.repository.BossFightRepository;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.config.MaintenanceScheduler;
import com.carvigym.api.gamification.service.ChallengeService;
import com.carvigym.api.organization.dto.CreateOrganizationRequest;
import com.carvigym.api.organization.dto.GymClassDTO;
import com.carvigym.api.organization.dto.OrganizationSummaryDTO;
import com.carvigym.api.organization.entity.BookingStatus;
import com.carvigym.api.organization.entity.MembershipStatus;
import com.carvigym.api.organization.entity.OrganizationMember;
import com.carvigym.api.organization.entity.OrganizationType;
import com.carvigym.api.organization.entity.SubscriptionTier;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.organization.service.OrganizationService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.dto.UpdateWellnessRequest;
import com.carvigym.api.wellness.service.WellnessService;
import com.carvigym.api.workout.dto.WorkoutDTO;
import com.carvigym.api.workout.service.WorkoutService;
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
import java.time.LocalDate;
import java.time.LocalDateTime;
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
class HardeningConcurrencyAndEdgeCasesIntegrationTest {

    @Autowired private MockMvc mvc;
    @Autowired private ObjectMapper json;
    @Autowired private UserRepository userRepository;
    @Autowired private OrganizationService organizationService;
    @Autowired private OrganizationMemberRepository memberRepository;
    @Autowired private WorkoutService workoutService;
    @Autowired private WellnessService wellnessService;
    @Autowired private ChallengeService challengeService;
    @Autowired private BossFightRepository bossFightRepository;
    @Autowired private BossDamageLogRepository bossDamageLogRepository;
    @Autowired private RefreshTokenRepository refreshTokenRepository;
    @Autowired private MaintenanceScheduler maintenanceScheduler;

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

    @Test
    void departmentAndChallengeLeaderboardsSortDescendingAndPerMetricSleepKAnonymityHolds() throws Exception {
        JsonNode owner = register("kowner", "HR Owner");
        String ownerToken = owner.get("accessToken").asText();

        JsonNode corp = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "K-Anon Corp",
                "orgType", "CORPORATE",
                "subscriptionTier", "ENTERPRISE"), 201);
        long orgId = corp.get("id").asLong();
        String invite = corp.get("inviteCode").asText();

        // Dept Alpha: 6 opted-in members, ALL 6 log sleep + 8000 steps + check-in -> highest participation & steps
        List<String> alphaTokens = new ArrayList<>();
        for (int i = 0; i < 6; i++) {
            String tok = register("alpha" + i, "Alpha " + i).get("accessToken").asText();
            call(post("/api/organizations/join"), tok, Map.of("inviteCode", invite, "department", "Alpha"), 200);
            call(put("/api/organizations/" + orgId + "/my-membership"), tok,
                    Map.of("department", "Alpha", "shareWellnessAggregate", true), 200);
            call(put("/api/wellness/metrics"), tok,
                    Map.of("sleepHours", 8.0, "energyLevel", 5, "stressLevel", 1, "steps", 8000), 200);
            call(post("/api/organizations/" + orgId + "/check-in"), tok, null, 200);
            alphaTokens.add(tok);
        }

        // Dept Beta: 5 opted-in members, ALL 5 log sleep + 2000 steps (no check-in -> 0% participation)
        for (int i = 0; i < 5; i++) {
            String tok = register("beta" + i, "Beta " + i).get("accessToken").asText();
            call(post("/api/organizations/join"), tok, Map.of("inviteCode", invite, "department", "Beta"), 200);
            call(put("/api/organizations/" + orgId + "/my-membership"), tok,
                    Map.of("department", "Beta", "shareWellnessAggregate", true), 200);
            call(put("/api/wellness/metrics"), tok,
                    Map.of("sleepHours", 7.0, "energyLevel", 4, "stressLevel", 2, "steps", 2000), 200);
        }

        // Dept Gamma: 5 opted-in members who log wellbeing (energy/stress), ONLY 1 logs sleepHours=4.5!
        for (int i = 0; i < 5; i++) {
            String tok = register("gamma" + i, "Gamma " + i).get("accessToken").asText();
            call(post("/api/organizations/join"), tok, Map.of("inviteCode", invite, "department", "Gamma"), 200);
            call(put("/api/organizations/" + orgId + "/my-membership"), tok,
                    Map.of("department", "Gamma", "shareWellnessAggregate", true), 200);
            Map<String, Object> metrics = i == 0
                    ? Map.of("sleepHours", 4.5, "energyLevel", 3, "stressLevel", 3, "steps", 500)
                    : Map.of("energyLevel", 4, "stressLevel", 2, "steps", 500);
            call(put("/api/wellness/metrics"), tok, metrics, 200);
        }

        // Dept Solo: 1 opted-in member -> primary suppressed AND optedInCount MUST be masked to 0!
        String soloTok = register("solo0", "Solo 0").get("accessToken").asText();
        call(post("/api/organizations/join"), soloTok, Map.of("inviteCode", invite, "department", "Solo"), 200);
        call(put("/api/organizations/" + orgId + "/my-membership"), soloTok,
                Map.of("department", "Solo", "shareWellnessAggregate", true), 200);
        call(put("/api/wellness/metrics"), soloTok, Map.of("energyLevel", 4, "stressLevel", 2), 200);

        // 1. Department leaderboard MUST rank Alpha (100% participation) FIRST, NOT last!
        JsonNode deptBoard = call(get("/api/organizations/" + orgId + "/departments/leaderboard"),
                alphaTokens.get(0), null, 200);
        assertThat(deptBoard.get(0).get("department").asText()).isEqualTo("Alpha");
        assertThat(deptBoard.get(0).get("participationPct").asDouble()).isEqualTo(100.0);

        // 2. Challenge department leaderboard MUST rank Alpha (8000 avg steps) #1, Beta (2000) #2, Gamma (500) #3!
        JsonNode challenge = call(post("/api/organizations/" + orgId + "/challenges"), ownerToken, Map.of(
                "title", "Pasos por Dept",
                "description", "Compite por pasos",
                "targetMetric", "total_steps",
                "teamMode", "DEPARTMENT",
                "targetValue", 10000.0,
                "rewardXp", 100,
                "autoEnrollActiveMembers", true), 201);
        JsonNode chDeptBoard = call(
                get("/api/organizations/" + orgId + "/challenges/" + challenge.get("id").asLong() + "/department-leaderboard"),
                alphaTokens.get(0), null, 200);
        assertThat(chDeptBoard.get(0).get("department").asText()).isEqualTo("Alpha");
        assertThat(chDeptBoard.get(0).get("position").asInt()).isEqualTo(1);
        assertThat(chDeptBoard.get(0).get("averageScorePerParticipant").asDouble()).isEqualTo(8000.0);
        assertThat(chDeptBoard.get(1).get("department").asText()).isEqualTo("Beta");
        assertThat(chDeptBoard.get(1).get("averageScorePerParticipant").asDouble()).isEqualTo(2000.0);

        // 3. HR Dashboard: Gamma's single 4.5h sleep user MUST NOT leak (avgSleepHours == null),
        //    Beta's sleep must also be suppressed complementarily (or full complementary) so 12 - 6 - 5 = 1 cannot be deduced,
        //    and Solo's optedInCount MUST be masked to 0!
        JsonNode hr = call(get("/api/organizations/" + orgId + "/hr-dashboard"), ownerToken, null, 200);
        Map<String, JsonNode> byDept = new HashMap<>();
        for (JsonNode d : hr.get("departments")) {
            byDept.put(d.get("department").asText(), d);
        }
        assertThat(byDept.get("Solo").get("suppressed").asBoolean()).isTrue();
        assertThat(byDept.get("Solo").get("optedInCount").asLong()).isZero();
        // Gamma has only 1 sleep reporter (<5) -> avgSleepHours MUST be null!
        assertThat(byDept.get("Gamma").get("avgSleepHours").isNull()).isTrue();
        // Because org sleep total is 12 (6+5+1) and Gamma (1) is suppressed, at least one other sleep dept (Beta)
        // must also hide avgSleepHours so Org(12) - Alpha(6) - Beta(5) cannot isolate Gamma's single 4.5h sleep!
        assertThat(byDept.get("Beta").get("avgSleepHours").isNull()).isTrue();
        assertThat(byDept.get("Alpha").get("avgSleepHours").asDouble()).isEqualTo(8.0);
    }

    @Test
    void rbacFuzzingPendingExpiredLeftBoundariesClubTemplatesLongDescriptionsAndCoachDemotion() throws Exception {
        JsonNode owner = register("fuzzowner", "Owner");
        String ownerToken = owner.get("accessToken").asText();
        JsonNode coach = register("fuzzcoach", "Coach");
        String coachToken = coach.get("accessToken").asText();
        long coachId = coach.get("userId").asLong();
        JsonNode pendingUser = register("fuzzpending", "Pending");
        String pendingToken = pendingUser.get("accessToken").asText();
        long pendingId = pendingUser.get("userId").asLong();
        JsonNode activeUser = register("fuzzactive", "Active");
        String activeToken = activeUser.get("accessToken").asText();
        long activeId = activeUser.get("userId").asLong();

        // Create STARTER org first to verify updateCoachProfile is gated on COACHING_CRM
        JsonNode starter = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Gate Starter",
                "orgType", "STUDIO",
                "subscriptionTier", "STARTER"), 201);
        long starterId = starter.get("id").asLong();
        JsonNode profileGateErr = call(
                put("/api/organizations/" + starterId + "/coaching/coaches/" + owner.get("userId").asLong() + "/profile"),
                ownerToken, Map.of("coachSpecialty", "Fuerza"), 403);
        assertThat(profileGateErr.get("code").asText()).isEqualTo("PLAN_UPGRADE_REQUIRED");
        assertThat(profileGateErr.get("feature").asText()).isEqualTo("COACHING_CRM");

        // Create ENTERPRISE org with requireJoinApproval = true
        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Fuzz Enterprise Club",
                "orgType", "GYM",
                "subscriptionTier", "ENTERPRISE",
                "requireJoinApproval", true), 201);
        long orgId = org.get("id").asLong();
        String invite = org.get("inviteCode").asText();

        // Join as PENDING (unapproved!) -> C-3: PENDING MUST receive null myQrPayload & myPassToken!
        JsonNode pendingJoined = call(post("/api/organizations/join"), pendingToken, Map.of("inviteCode", invite), 200);
        assertThat(pendingJoined.get("myMembershipStatus").asText()).isEqualTo("PENDING");
        assertThat(pendingJoined.get("myQrPayload").isNull()).isTrue();
        assertThat(pendingJoined.get("myPassToken").isNull()).isTrue();

        // PENDING member MUST NOT pass WebSocket/org-active membership check, org challenges, dept leaderboard, or class booking
        assertThat(memberRepository.existsByOrganizationIdAndUserId(orgId, pendingId)).isFalse();
        call(get("/api/organizations/" + orgId + "/challenges"), pendingToken, null, 403);
        call(get("/api/organizations/" + orgId + "/departments/leaderboard"), pendingToken, null, 403);

        // PENDING applicant MUST NOT pollute Churn Radar (atRiskCount == 0, churnRiskScore == 0)
        JsonNode dashWithPending = call(get("/api/organizations/" + orgId + "/b2b-dashboard"), ownerToken, null, 200);
        assertThat(dashWithPending.get("atRiskCount").asLong()).isZero();
        for (JsonNode m : dashWithPending.get("members")) {
            if (m.get("userId").asLong() == pendingId) {
                assertThat(m.get("churnRiskScore").asInt()).isZero();
                assertThat(m.get("churnRiskLevel").asText()).isEqualTo("PENDING");
            }
        }

        // Approve coach & activeUser
        call(post("/api/organizations/join"), coachToken, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), activeToken, Map.of("inviteCode", invite), 200);
        call(put("/api/organizations/" + orgId + "/members/" + coachId), ownerToken,
                Map.of("membershipStatus", "ACTIVE", "role", "COACH"), 200);
        call(put("/api/organizations/" + orgId + "/members/" + activeId), ownerToken,
                Map.of("membershipStatus", "ACTIVE"), 200);

        // COACH MUST get 403 on EVERY ADMIN/OWNER-only endpoint
        call(put("/api/organizations/" + orgId + "/subscription"), coachToken, Map.of("maxCapacity", 100), 403);
        call(post("/api/organizations/" + orgId + "/subscription/start-trial"), coachToken, Map.of("trialTier", "ENTERPRISE"), 403);
        call(get("/api/organizations/" + orgId + "/quotes"), coachToken, null, 403);
        call(get("/api/organizations/" + orgId + "/hr-dashboard"), coachToken, null, 403);
        call(put("/api/organizations/" + orgId + "/hr-settings"), coachToken, Map.of("hrDailyAbsenteeismCostEur", 200.0), 403);
        call(get("/api/organizations/" + orgId + "/hr-report/export?format=csv"), coachToken, null, 403);
        call(get("/api/organizations/" + orgId + "/export/kpi.csv"), coachToken, null, 403);
        call(get("/api/organizations/" + orgId + "/export/executive-report.html"), coachToken, null, 403);
        call(get("/api/organizations/" + orgId + "/coaching/analytics"), coachToken, null, 403);
        call(delete("/api/organizations/" + orgId + "/members/" + activeId), coachToken, null, 403);
        call(post("/api/organizations/" + orgId + "/transfer-ownership"), coachToken, Map.of("newOwnerUserId", coachId), 403);
        call(post("/api/organizations/" + orgId + "/sites"), coachToken, Map.of("name", "Sede Illegal", "siteLabel", "Norte"), 403);

        // Club template with 380-char description (>255, <=500) succeeds AND cannot be flipped public via PUT /api/routines/{id}
        long exId = call(get("/api/exercises"), coachToken, null, 200).get(0).get("id").asLong();
        String desc380 = "A".repeat(380);
        JsonNode tpl = call(post("/api/organizations/" + orgId + "/coaching/templates"), coachToken, Map.of(
                "name", "Club Private Template",
                "description", desc380,
                "exercises", List.of(Map.of("exerciseId", exId, "targetSets", 3, "targetReps", "8"))), 201);
        long tplId = tpl.get("id").asLong();
        assertThat(tpl.get("description").asText()).hasSize(380);

        call(put("/api/routines/" + tplId), coachToken, Map.of(
                "name", "Club Private Template",
                "description", desc380,
                "isPublic", true,
                "exercises", List.of(Map.of("exerciseId", exId, "targetSets", 3, "targetReps", "8"))), 200);
        JsonNode publicRoutines = call(get("/api/routines/public"), activeToken, null, 200);
        assertThat(publicRoutines.toString()).doesNotContain("Club Private Template");

        // Assign coach -> then demote coach to MEMBER -> assignedCoach cleared cleanly with zero detachment error
        call(put("/api/organizations/" + orgId + "/coaching/clients/" + activeId + "/coach"),
                ownerToken, Map.of("coachUserId", coachId), 200);
        JsonNode demoted = call(put("/api/organizations/" + orgId + "/members/" + coachId),
                ownerToken, Map.of("role", "MEMBER"), 200);
        assertThat(demoted.get("role").asText()).isEqualTo("MEMBER");
        JsonNode activeDossier = call(get("/api/organizations/" + orgId + "/coaching/clients/" + activeId),
                ownerToken, null, 200);
        assertThat(activeDossier.get("assignedCoachUserId").isNull()).isTrue();

        // Fetch activeUser's QR pass before removal -> after removal (LEFT), rotated/old QR pass MUST return 404 on BOTH check-in AND check-out!
        String activeQr = call(get("/api/organizations/" + orgId), activeToken, null, 200)
                .get("organization").get("myQrPayload").asText();
        assertThat(activeQr).startsWith("CGPASS:" + orgId + ":");
        call(delete("/api/organizations/" + orgId + "/members/" + activeId), ownerToken, null, 204);
        call(post("/api/organizations/" + orgId + "/check-in"), ownerToken, Map.of("passCode", activeQr), 404);
        call(post("/api/organizations/" + orgId + "/check-out"), ownerToken, Map.of("passCode", activeQr), 404);
    }

    @Test
    void multiThreadedConcurrencyDoubleFinishBossKillBookingWaitlistChallengesWellnessXpAndSlugCollision() throws Exception {
        JsonNode ownerNode = register("concowner", "Conc Owner");
        String ownerToken = ownerNode.get("accessToken").asText();
        User owner = userRepository.findById(ownerNode.get("userId").asLong()).orElseThrow();

        long exId = call(get("/api/exercises"), ownerToken, null, 200).get(0).get("id").asLong();

        // ---- 1. Concurrent double-finish workout (4 threads on same workout -> exactly 1 succeeds, XP once!) ----
        long wId = call(post("/api/workouts"), ownerToken, Map.of("isLive", false), 201).get("id").asLong();
        call(post("/api/workouts/" + wId + "/sets"), ownerToken, Map.of("exerciseId", exId, "weight", 80.0, "reps", 10), 201);

        ExecutorService pool = Executors.newFixedThreadPool(6);
        try {
            CountDownLatch startFinish = new CountDownLatch(1);
            List<Future<String>> finishFutures = new ArrayList<>();
            for (int i = 0; i < 4; i++) {
                finishFutures.add(pool.submit(() -> {
                    startFinish.await();
                    try {
                        workoutService.finishWorkout(wId, owner);
                        return "OK";
                    } catch (BadRequestException e) {
                        return "ALREADY_FINISHED";
                    }
                }));
            }
            startFinish.countDown();
            long finishOk = 0, finishRejected = 0;
            for (Future<String> f : finishFutures) {
                String res = f.get(15, TimeUnit.SECONDS);
                if ("OK".equals(res)) finishOk++;
                else if ("ALREADY_FINISHED".equals(res)) finishRejected++;
            }
            assertThat(finishOk).isEqualTo(1L);
            assertThat(finishRejected).isEqualTo(3L);
            assertThat(bossDamageLogRepository.count()).isEqualTo(1L);

            // ---- 2. Concurrent Boss Killing-Blow across 2 athletes (zero AB-BA deadlock, both get +250 XP!) ----
            JsonNode fighterA = register("fightera", "Fighter A");
            JsonNode fighterB = register("fighterb", "Fighter B");
            User userA = userRepository.findById(fighterA.get("userId").asLong()).orElseThrow();
            User userB = userRepository.findById(fighterB.get("userId").asLong()).orElseThrow();
            String tokenA = fighterA.get("accessToken").asText();
            String tokenB = fighterB.get("accessToken").asText();

            // Fighter B lands an initial hit first so B is an existing contributor
            long wB0 = call(post("/api/workouts"), tokenB, Map.of("isLive", false), 201).get("id").asLong();
            call(post("/api/workouts/" + wB0 + "/sets"), tokenB, Map.of("exerciseId", exId, "weight", 60.0, "reps", 5), 201);
            call(put("/api/workouts/" + wB0 + "/finish"), tokenB, null, 200);
            long xpBBeforeKill = call(get("/api/progress/me"), tokenB, null, 200).get("level").get("totalXp").asLong();

            // Set Boss HP to 400 so whichever thread enters first lands the killing blow!
            BossFight boss = bossFightRepository.findAll().get(0);
            boss.setCurrentHp(400.0);
            bossFightRepository.saveAndFlush(boss);

            long wA1 = call(post("/api/workouts"), tokenA, Map.of("isLive", false), 201).get("id").asLong();
            call(post("/api/workouts/" + wA1 + "/sets"), tokenA, Map.of("exerciseId", exId, "weight", 100.0, "reps", 10), 201);
            long wB1 = call(post("/api/workouts"), tokenB, Map.of("isLive", false), 201).get("id").asLong();
            call(post("/api/workouts/" + wB1 + "/sets"), tokenB, Map.of("exerciseId", exId, "weight", 100.0, "reps", 10), 201);

            CountDownLatch startKill = new CountDownLatch(1);
            Future<WorkoutDTO> futA = pool.submit(() -> {
                startKill.await();
                return workoutService.finishWorkout(wA1, userA);
            });
            Future<WorkoutDTO> futB = pool.submit(() -> {
                startKill.await();
                return workoutService.finishWorkout(wB1, userB);
            });
            startKill.countDown();
            WorkoutDTO dtoA = futA.get(15, TimeUnit.SECONDS);
            WorkoutDTO dtoB = futB.get(15, TimeUnit.SECONDS);

            // Exactly 1 thread landed justDefeated == true; zero deadlocks!
            int kills = (dtoA.getBossHit().isJustDefeated() ? 1 : 0) + (dtoB.getBossHit().isJustDefeated() ? 1 : 0);
            assertThat(kills).isEqualTo(1);
            assertThat(bossFightRepository.findAll().get(0).getDefeated()).isTrue();
            // Fighter B MUST have received their workout XP PLUS the +250 boss defeat bonus regardless of who landed the final hit!
            long xpBAfterKill = call(get("/api/progress/me"), tokenB, null, 200).get("level").get("totalXp").asLong();
            assertThat(xpBAfterKill).isGreaterThanOrEqualTo(xpBBeforeKill + 250L);

            // ---- 3. Concurrent bookClass on a 1-seat class (5 members -> exactly 1 CONFIRMED, 4 WAITLISTED!) ----
            JsonNode club = call(post("/api/organizations"), ownerToken, Map.of(
                    "name", "Conc Gym",
                    "orgType", "GYM",
                    "subscriptionTier", "PRO"), 201);
            long clubId = club.get("id").asLong();
            String clubInvite = club.get("inviteCode").asText();

            JsonNode cls = call(post("/api/organizations/" + clubId + "/classes"), ownerToken, Map.of(
                    "title", "1-Seat Sprint",
                    "category", "HIIT",
                    "coachName", "Coach",
                    "startTime", LocalDateTime.now().plusHours(4).withNano(0).toString(),
                    "durationMinutes", 45,
                    "capacity", 1), 201);
            long classId = cls.get("id").asLong();

            List<User> bookers = new ArrayList<>();
            for (int i = 0; i < 5; i++) {
                JsonNode u = register("booker" + i, "Booker " + i);
                call(post("/api/organizations/join"), u.get("accessToken").asText(), Map.of("inviteCode", clubInvite), 200);
                bookers.add(userRepository.findById(u.get("userId").asLong()).orElseThrow());
            }

            CountDownLatch startBook = new CountDownLatch(1);
            List<Future<GymClassDTO>> bookFutures = new ArrayList<>();
            for (User booker : bookers) {
                bookFutures.add(pool.submit(() -> {
                    startBook.await();
                    return organizationService.bookClass(booker, clubId, classId);
                }));
            }
            startBook.countDown();
            long confirmed = 0, waitlisted = 0;
            for (Future<GymClassDTO> f : bookFutures) {
                GymClassDTO res = f.get(15, TimeUnit.SECONDS);
                if (res.getMyBookingStatus() == BookingStatus.CONFIRMED) confirmed++;
                else if (res.getMyBookingStatus() == BookingStatus.WAITLISTED) waitlisted++;
            }
            assertThat(confirmed).isEqualTo(1L);
            assertThat(waitlisted).isEqualTo(4L);

            // ---- 4. Concurrent Org Challenge XP payout (4 threads reading simultaneously -> rewardXp paid ONCE!) ----
            JsonNode ch = call(post("/api/organizations/" + clubId + "/challenges"), ownerToken, Map.of(
                    "title", "Race Steps",
                    "description", "1000 pasos",
                    "targetMetric", "total_steps",
                    "teamMode", "INDIVIDUAL",
                    "targetValue", 1000.0,
                    "rewardXp", 150,
                    "autoEnrollActiveMembers", true), 201);
            assertThat(ch.get("id").asLong()).isPositive();

            JsonNode racerNode = register("racer0", "Racer 0");
            String racerToken = racerNode.get("accessToken").asText();
            User racerUser = userRepository.findById(racerNode.get("userId").asLong()).orElseThrow();
            call(post("/api/organizations/join"), racerToken, Map.of("inviteCode", clubInvite), 200);
            call(post("/api/gamification/challenges/" + ch.get("id").asLong() + "/join"), racerToken, null, 204);

            long racerXpBefore = call(get("/api/progress/me"), racerToken, null, 200).get("level").get("totalXp").asLong();
            call(put("/api/wellness/metrics"), racerToken, Map.of("steps", 2500), 200);

            CountDownLatch startCh = new CountDownLatch(1);
            List<Future<?>> chFutures = new ArrayList<>();
            for (int i = 0; i < 4; i++) {
                chFutures.add(pool.submit(() -> {
                    startCh.await();
                    challengeService.getOrganizationChallenges(clubId, racerUser.getId());
                    return null;
                }));
            }
            startCh.countDown();
            for (Future<?> f : chFutures) {
                f.get(15, TimeUnit.SECONDS);
            }
            long racerXpAfter = call(get("/api/progress/me"), racerToken, null, 200).get("level").get("totalXp").asLong();
            assertThat(racerXpAfter).isEqualTo(racerXpBefore + 150L);

            // ---- 5. Concurrent Daily Wellness XP (4 threads crossing hydration & check-in -> paid ONCE = 35 XP!) ----
            JsonNode wellNode = register("wellrace", "Well Race");
            String wellToken = wellNode.get("accessToken").asText();
            User wellUser = userRepository.findById(wellNode.get("userId").asLong()).orElseThrow();

            CountDownLatch startWell = new CountDownLatch(1);
            List<Future<?>> wellFutures = new ArrayList<>();
            for (int i = 0; i < 4; i++) {
                wellFutures.add(pool.submit(() -> {
                    startWell.await();
                    UpdateWellnessRequest req = new UpdateWellnessRequest();
                    req.setSleepHours(8.0);
                    req.setEnergyLevel(5);
                    req.setStressLevel(1);
                    req.setWaterMl(3200);
                    wellnessService.updateMetrics(wellUser, req);
                    return null;
                }));
            }
            startWell.countDown();
            for (Future<?> f : wellFutures) {
                f.get(15, TimeUnit.SECONDS);
            }
            long wellXp = call(get("/api/progress/me"), wellToken, null, 200).get("level").get("totalXp").asLong();
            assertThat(wellXp).isEqualTo(35L);

            // ---- 6. Concurrent createOrganization with identical name -> all 4 succeed with unique slugs! ----
            CountDownLatch startOrg = new CountDownLatch(1);
            List<Future<OrganizationSummaryDTO>> orgFutures = new ArrayList<>();
            AtomicInteger orgSuccess = new AtomicInteger();
            Set<String> slugs = ConcurrentHashMap.newKeySet();
            for (int i = 0; i < 4; i++) {
                orgFutures.add(pool.submit(() -> {
                    startOrg.await();
                    CreateOrganizationRequest req = new CreateOrganizationRequest();
                    req.setName("Twin Club Madrid");
                    req.setOrgType(OrganizationType.GYM);
                    req.setSubscriptionTier(SubscriptionTier.STARTER);
                    OrganizationSummaryDTO created = organizationService.createOrganization(owner, req);
                    orgSuccess.incrementAndGet();
                    slugs.add(created.getSlug());
                    return created;
                }));
            }
            startOrg.countDown();
            for (Future<OrganizationSummaryDTO> f : orgFutures) {
                f.get(15, TimeUnit.SECONDS);
            }
            assertThat(orgSuccess.get()).isEqualTo(4);
            assertThat(slugs).hasSize(4);
        } finally {
            pool.shutdownNow();
        }
    }

    @Test
    void staffSeatCapOnReactivationExpiredMemberWsIsolationAndMaintenanceSchedulerWorkCorrectly() throws Exception {
        JsonNode owner = register("capowner", "Cap Owner");
        String ownerToken = owner.get("accessToken").asText();
        User ownerEntity = userRepository.findById(owner.get("userId").asLong()).orElseThrow();

        // STARTER allows max 3 active staff seats (owner + 2 coaches)
        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Seat Cap Club",
                "orgType", "GYM",
                "subscriptionTier", "STARTER"), 201);
        long orgId = org.get("id").asLong();
        String invite = org.get("inviteCode").asText();

        JsonNode c1 = register("capc1", "Coach 1");
        JsonNode c2 = register("capc2", "Coach 2");
        JsonNode c3 = register("capc3", "Coach 3");
        JsonNode overdue = register("capoverdue", "Overdue Member");

        for (JsonNode u : List.of(c1, c2, c3, overdue)) {
            call(post("/api/organizations/join"), u.get("accessToken").asText(), Map.of("inviteCode", invite), 200);
        }
        // Promote c1 & c2 -> staff seats = 3/3
        call(put("/api/organizations/" + orgId + "/members/" + c1.get("userId").asLong()), ownerToken, Map.of("role", "COACH"), 200);
        call(put("/api/organizations/" + orgId + "/members/" + c2.get("userId").asLong()), ownerToken, Map.of("role", "COACH"), 200);
        // Promoting c3 MUST be rejected (3/3 staff cap)
        call(put("/api/organizations/" + orgId + "/members/" + c3.get("userId").asLong()), ownerToken, Map.of("role", "COACH"), 400);

        // Pause c2 (frees 1 active staff seat), promote c3 -> now 3/3 active staff seats again
        call(put("/api/organizations/" + orgId + "/members/" + c2.get("userId").asLong()), ownerToken, Map.of("membershipStatus", "PAUSED"), 200);
        call(put("/api/organizations/" + orgId + "/members/" + c3.get("userId").asLong()), ownerToken, Map.of("role", "COACH"), 200);
        // Reactivating PAUSED coach c2 -> ACTIVE MUST now be rejected (would exceed 3 active staff seats!)
        call(put("/api/organizations/" + orgId + "/members/" + c2.get("userId").asLong()), ownerToken, Map.of("membershipStatus", "ACTIVE"), 400);

        // MaintenanceScheduler: expires overdue member AND deletes expired refresh tokens!
        long overdueId = overdue.get("userId").asLong();
        OrganizationMember overdueMember = memberRepository.findByOrganizationIdAndUserId(orgId, overdueId).orElseThrow();
        overdueMember.setRenewalDate(LocalDate.now().minusDays(2));
        memberRepository.saveAndFlush(overdueMember);
        assertThat(memberRepository.existsByOrganizationIdAndUserId(orgId, overdueId)).isTrue();

        String expiredTokId = UUID.randomUUID().toString();
        refreshTokenRepository.saveAndFlush(RefreshToken.builder()
                .id(expiredTokId).user(ownerEntity).expiresAt(LocalDateTime.now().minusHours(2)).build());

        maintenanceScheduler.cleanupExpiredRefreshTokens();
        maintenanceScheduler.expireOverdueOrgMemberships();

        assertThat(refreshTokenRepository.findById(expiredTokId)).isEmpty();
        OrganizationMember reloaded = memberRepository.findByOrganizationIdAndUserId(orgId, overdueId).orElseThrow();
        assertThat(reloaded.getMembershipStatus()).isEqualTo(MembershipStatus.EXPIRED);
        // EXPIRED member is immediately blocked from /topic/org/{orgId} WebSocket & org challenges!
        assertThat(memberRepository.existsByOrganizationIdAndUserId(orgId, overdueId)).isFalse();
    }
}
