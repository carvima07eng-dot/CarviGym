package com.carvigym.api;

import com.carvigym.api.boss.entity.BossFight;
import com.carvigym.api.boss.repository.BossDamageLogRepository;
import com.carvigym.api.boss.repository.BossFightRepository;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import java.nio.charset.StandardCharsets;
import java.util.*;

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
class EnterpriseB2bCrmAndSecurityIntegrationTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper json;

    @Autowired
    private BossFightRepository bossFightRepository;

    @Autowired
    private BossDamageLogRepository bossDamageLogRepository;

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
    void multiTenantIsolationRbacMatrixSuspensionBypassBlockHealthAndKeyWriteGate() throws Exception {
        // 1. Public health endpoint works without token
        JsonNode health = call(get("/api/health"), null, null, 200);
        assertThat(health.get("status").asText()).isEqualTo("UP");

        JsonNode ownerA = register("ownera", "Owner A");
        String tokenA = ownerA.get("accessToken").asText();
        long ownerAId = ownerA.get("userId").asLong();

        // 2. PUT /api/coach/key MUST be blocked by default (allow-local-key-write=false) even from loopback
        call(put("/api/coach/key"), tokenA, Map.of("key", "gsk_test123"), 403);

        JsonNode coachA = register("coacha", "Coach A");
        String coachAToken = coachA.get("accessToken").asText();
        long coachAId = coachA.get("userId").asLong();

        JsonNode adminA = register("admina", "Admin A");
        String adminAToken = adminA.get("accessToken").asText();
        long adminAId = adminA.get("userId").asLong();

        JsonNode memberA = register("membera", "=SUM(1+1) Member");
        String memberAToken = memberA.get("accessToken").asText();
        long memberAId = memberA.get("userId").asLong();

        JsonNode ownerB = register("ownerb", "Owner B");
        String tokenB = ownerB.get("accessToken").asText();

        // 3. Very long 115-char gym name MUST succeed (welcome title clamped <= 120 chars, no 409)
        String longName = "CarviGym Ultra Performance Elite Strength Conditioning & Biomechanics Hub Center Madrid Norte Flagship 2026 Edition";
        assertThat(longName.length()).isBetween(105, 120);
        JsonNode orgA = call(post("/api/organizations"), tokenA, Map.of(
                "name", longName,
                "orgType", "GYM",
                "subscriptionTier", "PRO",
                "monthlyFeeEur", 65.0), 201);
        long orgAId = orgA.get("id").asLong();
        String inviteA = orgA.get("inviteCode").asText();

        // Org B created by Owner B
        JsonNode orgB = call(post("/api/organizations"), tokenB, Map.of(
                "name", "Rival Gym B",
                "orgType", "GYM",
                "subscriptionTier", "PRO"), 201);
        long orgBId = orgB.get("id").asLong();

        // 4. Public directory MUST hide private inviteCode, and public join works without inviteCode
        JsonNode dir = call(get("/api/organizations/directory"), memberAToken, null, 200);
        boolean foundOrgAInDir = false;
        for (JsonNode entry : dir) {
            assertThat(entry.path("inviteCode").isNull() || entry.path("inviteCode").asText().isEmpty()).isTrue();
            if (entry.get("id").asLong() == orgAId) foundOrgAInDir = true;
        }
        assertThat(foundOrgAInDir).isTrue();

        JsonNode joinedA = call(post("/api/organizations/" + orgAId + "/join-public"), memberAToken,
                Map.of("department", "Fuerza"), 200);
        assertThat(joinedA.path("inviteCode").isNull()).isTrue();
        assertThat(joinedA.get("myPassToken").asText()).isNotBlank();

        call(post("/api/organizations/join"), coachAToken, Map.of("inviteCode", inviteA), 200);
        call(post("/api/organizations/join"), adminAToken, Map.of("inviteCode", inviteA), 200);
        call(put("/api/organizations/" + orgAId + "/members/" + coachAId), tokenA, Map.of("role", "COACH"), 200);
        call(put("/api/organizations/" + orgAId + "/members/" + adminAId), tokenA, Map.of("role", "ADMIN"), 200);

        // 5. Cross-tenant isolation: Owner B blocked from Org A endpoints
        call(get("/api/organizations/" + orgAId + "/b2b-dashboard"), tokenB, null, 403);
        call(get("/api/organizations/" + orgAId + "/wallboard"), tokenB, null, 403);
        call(get("/api/organizations/" + orgAId + "/coaching/roster"), tokenB, null, 403);
        call(get("/api/organizations/" + orgAId + "/export/kpi.csv"), tokenB, null, 403);
        // Owner B cannot inspect Org A's member inside Org B's coaching dossier
        call(get("/api/organizations/" + orgBId + "/coaching/clients/" + memberAId), tokenB, null, 404);

        // 6. COACH RBAC & financial redaction:
        // COACH cannot modify member billing/status/role
        call(put("/api/organizations/" + orgAId + "/members/" + memberAId), coachAToken,
                Map.of("monthlyPriceEur", 1.0), 403);
        call(put("/api/organizations/" + orgAId + "/members/" + memberAId), coachAToken,
                Map.of("membershipStatus", "EXPIRED"), 403);
        // COACH dashboard redacts MRR and monthlyPriceEur, and passToken is NEVER exposed in member list
        JsonNode coachDash = call(get("/api/organizations/" + orgAId + "/b2b-dashboard"), coachAToken, null, 200);
        assertThat(coachDash.get("estimatedMrrEur").isNull()).isTrue();
        assertThat(coachDash.get("mrrAtRiskEur").isNull()).isTrue();
        assertThat(coachDash.get("saasPlanMonthlyEur").isNull()).isTrue();
        for (JsonNode m : coachDash.get("members")) {
            assertThat(m.has("passToken")).isFalse();
            assertThat(m.get("monthlyPriceEur").isNull()).isTrue();
        }

        // 7. ADMIN self-edit and ADMIN-promotion blocks
        call(put("/api/organizations/" + orgAId + "/members/" + adminAId), adminAToken,
                Map.of("role", "COACH"), 403);
        call(put("/api/organizations/" + orgAId + "/members/" + coachAId), adminAToken,
                Map.of("role", "ADMIN"), 403);

        // 8. Suspended (EXPIRED) COACH loses staff operational privileges
        call(put("/api/organizations/" + orgAId + "/members/" + coachAId), tokenA,
                Map.of("membershipStatus", "EXPIRED"), 200);
        call(get("/api/organizations/" + orgAId + "/b2b-dashboard"), coachAToken, null, 403);
        call(post("/api/organizations/" + orgAId + "/check-in"), coachAToken,
                Map.of("memberUserId", memberAId), 403);

        // 9. /leave + /join suspension bypass MUST be blocked!
        call(put("/api/organizations/" + orgAId + "/members/" + memberAId), tokenA,
                Map.of("membershipStatus", "EXPIRED"), 200);
        call(delete("/api/organizations/" + orgAId + "/leave"), memberAToken, null, 204);
        // After leaving while EXPIRED, self-rejoining via inviteCode or join-public MUST be forbidden (403)!
        call(post("/api/organizations/join"), memberAToken, Map.of("inviteCode", inviteA), 403);
        call(post("/api/organizations/" + orgAId + "/join-public"), memberAToken, null, 403);

        // 10. Admin member removal & ownership transfer
        call(delete("/api/organizations/" + orgAId + "/members/" + coachAId), tokenA, null, 204);
        call(post("/api/organizations/join"), coachAToken, Map.of("inviteCode", inviteA), 403);

        JsonNode transferred = call(post("/api/organizations/" + orgAId + "/transfer-ownership"), tokenA,
                Map.of("newOwnerUserId", adminAId), 200);
        assertThat(transferred.get("myRole").asText()).isEqualTo("ADMIN");
        JsonNode newOwnerMine = call(get("/api/organizations/mine"), adminAToken, null, 200);
        assertThat(newOwnerMine.get(0).get("myRole").asText()).isEqualTo("OWNER");
        // Former owner can no longer transfer ownership
        call(post("/api/organizations/" + orgAId + "/transfer-ownership"), tokenA,
                Map.of("newOwnerUserId", ownerAId), 403);
    }

    @Test
    void saasTierGatingTrialKioskAntiPassbackCheckOutWallboardExportsAndDemoIsolation() throws Exception {
        JsonNode owner = register("saasowner", "SaaS Owner");
        String ownerToken = owner.get("accessToken").asText();
        JsonNode member = register("formulauser", "=CMD|calc");
        String memberToken = member.get("accessToken").asText();

        // 1. Create STARTER gym -> PRO/ENTERPRISE features return 403 PLAN_UPGRADE_REQUIRED JSON (including CSV/HTML routes!)
        JsonNode starterOrg = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Starter Club",
                "orgType", "GYM",
                "subscriptionTier", "STARTER",
                "maxCapacity", 20), 201);
        long orgId = starterOrg.get("id").asLong();
        String inviteCode = starterOrg.get("inviteCode").asText();

        for (String gatedPath : List.of(
                "/api/organizations/" + orgId + "/wallboard",
                "/api/organizations/" + orgId + "/export/kpi.csv",
                "/api/organizations/" + orgId + "/export/executive-report.html",
                "/api/organizations/" + orgId + "/coaching/roster",
                "/api/organizations/" + orgId + "/hr-dashboard")) {
            JsonNode err = call(get(gatedPath), ownerToken, null, 403);
            assertThat(err.get("code").asText()).isEqualTo("PLAN_UPGRADE_REQUIRED");
            assertThat(err.get("requiredTier").asText()).isEqualTo("PRO");
        }
        // Multi-location requires ENTERPRISE
        JsonNode multiErr = call(post("/api/organizations/" + orgId + "/sites"), ownerToken,
                Map.of("name", "Sede 2", "siteLabel", "Norte"), 403);
        assertThat(multiErr.get("code").asText()).isEqualTo("PLAN_UPGRADE_REQUIRED");
        assertThat(multiErr.get("requiredTier").asText()).isEqualTo("ENTERPRISE");

        // 2. Start 14-day PRO trial -> unlocks PRO features immediately
        JsonNode trialing = call(post("/api/organizations/" + orgId + "/subscription/start-trial"), ownerToken,
                Map.of("trialTier", "PRO"), 200);
        assertThat(trialing.get("effectiveSubscriptionTier").asText()).isEqualTo("PRO");
        assertThat(trialing.get("trialEndsAt").asText()).isNotBlank();

        // Plans & Quotes
        JsonNode plans = call(get("/api/organizations/plans"), ownerToken, null, 200);
        assertThat(plans.size()).isEqualTo(3);

        JsonNode quote = call(post("/api/organizations/quotes"), ownerToken, Map.of(
                "organizationId", orgId,
                "orgType", "CHAIN",
                "requestedTier", "ENTERPRISE",
                "billingCycle", "ANNUAL",
                "estimatedSeats", 1200,
                "locationsCount", 4,
                "companyName", "FitChain S.L.",
                "contactName", "Ana CEO",
                "contactEmail", "ana@fitchain.es"), 201);
        assertThat(quote.get("estimatedMonthlyEur").asDouble()).isPositive();
        assertThat(call(get("/api/organizations/" + orgId + "/quotes"), ownerToken, null, 200).size()).isEqualTo(1);

        // Logo upload with real encoded PNG image
        java.io.ByteArrayOutputStream logoOut = new java.io.ByteArrayOutputStream();
        javax.imageio.ImageIO.write(
                new java.awt.image.BufferedImage(2, 2, java.awt.image.BufferedImage.TYPE_INT_ARGB), "png", logoOut);
        byte[] validPng = logoOut.toByteArray();
        MockMultipartFile logo = new MockMultipartFile("file", "logo.png", "image/png", validPng);
        MvcResult logoRes = mvc.perform(multipart("/api/organizations/" + orgId + "/logo")
                        .file(logo).header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isOk()).andReturn();
        assertThat(json.readTree(logoRes.getResponse().getContentAsString()).get("logoUrl").asText()).contains("/uploads/org-logos/");

        // 3. Kiosk check-in with Spanish scanner delimiter (ñ), 5-min anti-passback, self method lock, and check-out
        JsonNode joined = call(post("/api/organizations/join"), memberToken, Map.of("inviteCode", inviteCode), 200);
        String spanishScannerPayload = "CGPASSñ" + inviteCode + "ñ" + joined.get("myPassToken").asText().toLowerCase(Locale.ROOT);

        JsonNode ci1 = call(post("/api/organizations/" + orgId + "/check-in"), ownerToken,
                Map.of("passCode", spanishScannerPayload), 200);
        assertThat(ci1.get("accessGranted").asBoolean()).isTrue();
        assertThat(ci1.get("action").asText()).isEqualTo("CHECK_IN");
        assertThat(ci1.get("currentOccupancy").asLong()).isEqualTo(1L);

        // Duplicate scan within 5 min -> anti-passback (no duplicate occupancy/row)
        JsonNode ciDup = call(post("/api/organizations/" + orgId + "/check-in"), ownerToken,
                Map.of("passCode", spanishScannerPayload), 200);
        assertThat(ciDup.get("alreadyCheckedIn").asBoolean()).isTrue();
        assertThat(ciDup.get("action").asText()).isEqualTo("ALREADY_CHECKED_IN");
        assertThat(ciDup.get("currentOccupancy").asLong()).isEqualTo(1L);

        // Check-out closes all open check-ins and drops occupancy to 0
        JsonNode co = call(post("/api/organizations/" + orgId + "/check-out"), memberToken, null, 200);
        assertThat(co.get("action").asText()).isEqualTo("CHECK_OUT");
        assertThat(co.get("currentOccupancy").asLong()).isEqualTo(0L);

        // P0-7: Immediate check-out -> check-in farming is blocked by 5-min anti-passback regardless of checkedOutAt!
        JsonNode antiFarmCi = call(post("/api/organizations/" + orgId + "/check-in"), memberToken,
                Map.of("method", "KIOSK"), 200);
        assertThat(antiFarmCi.get("alreadyCheckedIn").asBoolean()).isTrue();
        assertThat(antiFarmCi.get("action").asText()).isEqualTo("ALREADY_CHECKED_IN");

        // Fresh member self check-in enforces server-controlled method = "SELF" (and hides churnRiskLevel!)
        String selfMemberToken = register("selfcheck01", "Self Checker").get("accessToken").asText();
        call(post("/api/organizations/join"), selfMemberToken, Map.of("inviteCode", inviteCode), 200);
        JsonNode selfCi = call(post("/api/organizations/" + orgId + "/check-in"), selfMemberToken,
                Map.of("method", "KIOSK"), 200);
        assertThat(selfCi.get("method").asText()).isEqualTo("SELF");
        assertThat(selfCi.get("churnRiskLevel").isNull()).isTrue();

        // 4. Wallboard has joinQrPayload and ZERO financial/churn PII
        JsonNode wallboard = call(get("/api/organizations/" + orgId + "/wallboard"), ownerToken, null, 200);
        assertThat(wallboard.get("joinQrPayload").asText()).isEqualTo("CGJOIN:" + inviteCode);
        assertThat(wallboard.has("estimatedMrrEur")).isFalse();
        assertThat(wallboard.has("atRiskMembers")).isFalse();

        // 5. CSV export has UTF-8 BOM and OWASP formula neutralization + HTML report is branded & escaped
        byte[] csvBytes = mvc.perform(get("/api/organizations/" + orgId + "/export/kpi.csv")
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsByteArray();
        String csvText = new String(csvBytes, StandardCharsets.UTF_8);
        assertThat(csvText).startsWith("\uFEFF");
        assertThat(csvText).contains("'=CMD|calc");

        String htmlText = mvc.perform(get("/api/organizations/" + orgId + "/export/executive-report.html")
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8);
        assertThat(htmlText).contains("<!DOCTYPE html>", "Starter Club", "Radar Prioritario");

        // 6. Upgrade to ENTERPRISE -> multi-site creation succeeds
        call(put("/api/organizations/" + orgId + "/subscription"), ownerToken,
                Map.of("subscriptionTier", "ENTERPRISE"), 200);
        JsonNode site = call(post("/api/organizations/" + orgId + "/sites"), ownerToken,
                Map.of("name", "Starter Club Norte", "siteLabel", "Sede Norte", "city", "Madrid"), 201);
        assertThat(site.get("parentOrganizationId").asLong()).isEqualTo(orgId);
        assertThat(call(get("/api/organizations/" + orgId + "/sites"), ownerToken, null, 200).size()).isEqualTo(1);

        // 7. Populated Demo Sandbox: 10 synthetic demo users, 5 live check-ins, isolated from search & leagues!
        JsonNode demoGym = call(post("/api/organizations/demo-sandbox?type=GYM"), ownerToken, null, 201);
        long demoId = demoGym.get("id").asLong();
        JsonNode demoDash = call(get("/api/organizations/" + demoId + "/b2b-dashboard"), ownerToken, null, 200);
        assertThat(demoDash.get("totalMembers").asLong()).isEqualTo(11L);
        assertThat(demoDash.get("liveOccupancy").asLong()).isEqualTo(5L);
        assertThat(demoDash.get("atRiskCount").asLong()).isEqualTo(demoDash.get("atRiskMembers").size());
        assertThat(demoDash.get("peakHours").size()).isEqualTo(7);
        long nonEmptyPeakBuckets = 0;
        for (JsonNode ph : demoDash.get("peakHours")) {
            if (ph.get("checkIns").asLong() > 0) nonEmptyPeakBuckets++;
        }
        assertThat(nonEmptyPeakBuckets).isEqualTo(7L);

        // Demo users MUST NOT leak into public user search or global weekly leagues!
        JsonNode searchRes = call(get("/api/users/search").param("q", "demo_"), ownerToken, null, 200);
        assertThat(searchRes.get("content").size()).isZero();
        JsonNode league = call(get("/api/progress/league"), ownerToken, null, 200);
        for (JsonNode st : league.get("standings")) {
            assertThat(st.get("username").asText()).doesNotStartWith("demo_");
        }
        // Clean demo dismantle succeeds even with 11 members + notes + challenges + boss hits
        call(delete("/api/organizations/" + demoId + "/leave"), ownerToken, null, 204);
    }

    @Test
    void personalTrainerCoachingCrmFlowTemplatesGoalsRoutineAdherenceNotesNudgesAndAnalytics() throws Exception {
        JsonNode owner = register("ptowner", "Director PT");
        String ownerToken = owner.get("accessToken").asText();
        JsonNode coach = register("ptcoach", "Coach Carlos");
        String coachToken = coach.get("accessToken").asText();
        long coachId = coach.get("userId").asLong();
        JsonNode client = register("ptclient", "Laura Cliente");
        String clientToken = client.get("accessToken").asText();
        long clientId = client.get("userId").asLong();

        JsonNode studio = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Apex Boutique PT",
                "orgType", "STUDIO",
                "subscriptionTier", "PRO"), 201);
        long orgId = studio.get("id").asLong();
        String invite = studio.get("inviteCode").asText();

        call(post("/api/organizations/join"), coachToken, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), clientToken, Map.of("inviteCode", invite), 200);
        call(put("/api/organizations/" + orgId + "/members/" + coachId), ownerToken, Map.of("role", "COACH"), 200);

        // Coach profile & assignment
        JsonNode coachProf = call(put("/api/organizations/" + orgId + "/coaching/coaches/" + coachId + "/profile"),
                coachToken, Map.of("coachSpecialty", "Fuerza & Hipertrofia", "coachingCapacity", 15), 200);
        assertThat(coachProf.get("specialty").asText()).isEqualTo("Fuerza & Hipertrofia");

        call(put("/api/organizations/" + orgId + "/coaching/clients/" + clientId + "/coach"),
                ownerToken, Map.of("coachUserId", coachId), 200);

        // Update goals -> syncs weeklyGoal & inherits coach macro targets on future wellness overview WITHOUT creating empty log
        call(put("/api/organizations/" + orgId + "/coaching/clients/" + clientId + "/goals"), coachToken, Map.of(
                "targetWorkoutsPerWeek", 4,
                "targetWeightKg", 63.5,
                "targetCalories", 2150,
                "targetProteinG", 145,
                "bodyGoalSummary", "Recomposición y primer pull-up estricto"), 200);

        JsonNode clientProfile = call(get("/api/users/me"), clientToken, null, 200);
        assertThat(clientProfile.get("weeklyGoal").asInt()).isEqualTo(4);
        JsonNode clientWellness = call(get("/api/wellness/today"), clientToken, null, 200);
        assertThat(clientWellness.get("today").get("caloriesTarget").asInt()).isEqualTo(2150);
        assertThat(clientWellness.get("today").get("proteinTargetG").asInt()).isEqualTo(145);
        assertThat(clientWellness.get("today").get("wellbeingCheckInLogged").asBoolean()).isFalse();

        // Notes: 1 STAFF_ONLY + 1 SHARED_WITH_CLIENT
        call(post("/api/organizations/" + orgId + "/coaching/notes"), coachToken, Map.of(
                "clientUserId", clientId,
                "category", "INJURY",
                "visibility", "STAFF_ONLY",
                "content", "Nota interna staff: vigilar movilidad de tobillo derecho",
                "pinned", true), 201);
        JsonNode sharedNote = call(post("/api/organizations/" + orgId + "/coaching/notes"), coachToken, Map.of(
                "clientUserId", clientId,
                "category", "TECHNIQUE",
                "visibility", "SHARED_WITH_CLIENT",
                "content", "Controla la excéntrica en 3 segundos esta semana",
                "pinned", true), 201);
        call(put("/api/organizations/" + orgId + "/coaching/notes/" + sharedNote.get("id").asLong()), coachToken,
                Map.of("content", "Controla la excéntrica en 3 segundos y pausa abajo"), 200);

        // Nudge delivers real chat message via ChatService
        JsonNode nudge = call(post("/api/organizations/" + orgId + "/coaching/clients/" + clientId + "/nudge"),
                coachToken, Map.of("nudgeType", "PRAISE", "message", "¡Brutal constancia esta semana!"), 201);
        assertThat(nudge.get("chatMessageId").asLong()).isPositive();
        JsonNode convs = call(get("/api/chat/conversations"), clientToken, null, 200);
        assertThat(convs.get(0).get("lastMessage").asText()).contains("¡Brutal constancia esta semana!");

        // Shared club template -> excluded from coach's personal routines, assignable with long description
        JsonNode exercises = call(get("/api/exercises"), coachToken, null, 200);
        long exId = exercises.get(0).get("id").asLong();
        String longDesc = "Programa estructurado de fuerza base con progresión lineal y control biomecánico por velocidad de barra durante 8 semanas completas con énfasis en estabilidad de core y técnica limpia.";
        JsonNode tpl = call(post("/api/organizations/" + orgId + "/coaching/templates"), coachToken, Map.of(
                "name", "Plantilla Fuerza Club",
                "description", longDesc,
                "exercises", List.of(Map.of("exerciseId", exId, "targetSets", 4, "targetReps", "6-8", "restSeconds", 120))), 201);
        assertThat(tpl.get("isClubTemplate").asBoolean()).isTrue();
        // Excluded from personal /api/routines
        JsonNode coachPersonalRoutines = call(get("/api/routines"), coachToken, null, 200);
        assertThat(coachPersonalRoutines.get("content").size()).isZero();
        // Visible in club templates & GET /api/routines/{id} for club staff
        assertThat(call(get("/api/organizations/" + orgId + "/coaching/templates"), ownerToken, null, 200).size()).isEqualTo(1);
        call(get("/api/routines/" + tpl.get("id").asLong()), ownerToken, null, 200);

        // Assign club template to client with targetDaysPerWeek=3
        JsonNode assigned = call(post("/api/organizations/" + orgId + "/members/" + clientId + "/assign-routine"),
                coachToken, Map.of(
                        "routineId", tpl.get("id").asLong(),
                        "coachNote", "Mantén RIR 2 en todas las series principales de esta semana",
                        "targetDaysPerWeek", 3,
                        "notifyViaChat", true), 201);
        long assignedRoutineId = assigned.get("id").asLong();
        assertThat(assigned.get("targetDaysPerWeek").asInt()).isEqualTo(3);
        assertThat(assigned.get("assignedByOrgId").asLong()).isEqualTo(orgId);

        // Client completes 1 workout linked to routineId -> adherence becomes 1/3 (33%)
        long wId = call(post("/api/workouts"), clientToken,
                Map.of("isLive", false, "routineId", assignedRoutineId), 201).get("id").asLong();
        call(post("/api/workouts/" + wId + "/sets"), clientToken,
                Map.of("exerciseId", exId, "weight", 60.0, "reps", 8, "formScore", 90), 201);
        JsonNode finished = call(put("/api/workouts/" + wId + "/finish"), clientToken, null, 200);
        assertThat(finished.get("routineId").asLong()).isEqualTo(assignedRoutineId);

        // Client 360° Dossier sees both notes, adherence 33%, workouts, PRs, recovery
        JsonNode dossier = call(get("/api/organizations/" + orgId + "/coaching/clients/" + clientId), coachToken, null, 200);
        assertThat(dossier.get("notes").size()).isEqualTo(2);
        assertThat(dossier.get("recentNudges").size()).isEqualTo(1);
        assertThat(dossier.get("assignedRoutines").get(0).get("completedThisWeek").asLong()).isEqualTo(1L);
        assertThat(dossier.get("assignedRoutines").get(0).get("weeklyAdherencePct").asInt()).isEqualTo(33);

        // Client's /my-plan and OrganizationDetail.myCoachingPlan ONLY see SHARED_WITH_CLIENT note (NEVER STAFF_ONLY!)
        JsonNode myPlan = call(get("/api/organizations/" + orgId + "/coaching/my-plan"), clientToken, null, 200);
        assertThat(myPlan.get("sharedNotes").size()).isEqualTo(1);
        assertThat(myPlan.get("sharedNotes").get(0).get("content").asText()).doesNotContain("Nota interna staff");
        JsonNode detail = call(get("/api/organizations/" + orgId), clientToken, null, 200);
        assertThat(detail.get("myCoachingPlan").get("coachUserId").asLong()).isEqualTo(coachId);

        // Roster & Trainer Analytics
        JsonNode roster = call(get("/api/organizations/" + orgId + "/coaching/roster?filter=MY_CLIENTS"), coachToken, null, 200);
        assertThat(roster.get("clients").size()).isEqualTo(1);
        JsonNode analytics = call(get("/api/organizations/" + orgId + "/coaching/analytics"), ownerToken, null, 200);
        assertThat(analytics.get("coachedMemberCount").asLong()).isEqualTo(1L);
    }

    @Test
    void corporateHrComplementaryKAnonymitySuppressionWaterOnlyBurnoutGuardAndOrgChallenges() throws Exception {
        JsonNode hrOwner = register("hrowner", "HR Director");
        String hrToken = hrOwner.get("accessToken").asText();
        JsonNode outsider = register("outsider99", "Outsider");
        String outsiderToken = outsider.get("accessToken").asText();

        JsonNode corp = call(post("/api/organizations"), hrToken, Map.of(
                "name", "TechCorp España",
                "orgType", "CORPORATE",
                "subscriptionTier", "ENTERPRISE"), 201);
        long orgId = corp.get("id").asLong();
        String invite = corp.get("inviteCode").asText();

        // Build exact 10 + 8 + 1 opted-in wellbeing distribution + 3 water-only employees in Ventas!
        List<String> ingTokens = createCorpMembers(invite, orgId, "ing", "Ingeniería", 10, true, true);
        createCorpMembers(invite, orgId, "prod", "Producto", 8, true, true);
        createCorpMembers(invite, orgId, "leg", "Legal", 1, true, true);
        // 3 employees in Ventas who opt-in and ONLY log water (no sleep/energy/stress check-in)
        createCorpMembers(invite, orgId, "ven", "Ventas", 3, true, false);

        JsonNode hr = call(get("/api/organizations/" + orgId + "/hr-dashboard"), hrToken, null, 200);
        assertThat(hr.get("orgWellbeingSuppressed").asBoolean()).isFalse();
        assertThat(hr.get("optedInWithWellbeingLogs30d").asLong()).isEqualTo(19L); // Water-only NOT counted!
        assertThat(hr.get("burnoutRiskPct").asDouble()).isEqualTo(0.0); // All 19 logged healthy 7.5h sleep, water-only did NOT trigger burnout!

        Map<String, JsonNode> depts = new HashMap<>();
        for (JsonNode d : hr.get("departments")) {
            depts.put(d.get("department").asText(), d);
        }
        // Ingeniería (n=10): visible!
        assertThat(depts.get("Ingeniería").get("suppressed").asBoolean()).isFalse();
        assertThat(depts.get("Ingeniería").get("avgSleepHours").asDouble()).isCloseTo(7.5, org.assertj.core.data.Offset.offset(0.1));
        assertThat(depts.get("Ingeniería").get("burnoutRiskPct").asDouble()).isEqualTo(0.0);

        // Legal (n=1): PRIMARY_K_ANONYMITY suppressed!
        assertThat(depts.get("Legal").get("suppressed").asBoolean()).isTrue();
        assertThat(depts.get("Legal").get("suppressionReason").asText()).isEqualTo("PRIMARY_K_ANONYMITY");
        assertThat(depts.get("Legal").get("avgSleepHours").isNull()).isTrue();
        assertThat(depts.get("Legal").get("burnoutRiskPct").isNull()).isTrue();

        // Producto (n=8): COMPLEMENTARY_K_ANONYMITY suppressed to prevent 19 - (10 + 8) = 1 difference attack!
        assertThat(depts.get("Producto").get("suppressed").asBoolean()).isTrue();
        assertThat(depts.get("Producto").get("suppressionReason").asText()).isEqualTo("COMPLEMENTARY_K_ANONYMITY");
        assertThat(depts.get("Producto").get("avgSleepHours").isNull()).isTrue();
        assertThat(depts.get("Producto").get("burnoutRiskPct").isNull()).isTrue();

        // Ventas (water-only): zero wellbeing samples, zero false burnout
        assertThat(depts.get("Ventas").get("suppressed").asBoolean()).isTrue();
        assertThat(depts.get("Ventas").get("burnoutRiskPct").isNull()).isTrue();

        // HR settings update & ROI calculation + CSV/JSON exports
        JsonNode updatedHr = call(put("/api/organizations/" + orgId + "/hr-settings"), hrToken,
                Map.of("hrDailyAbsenteeismCostEur", 220.0, "hrBaselineAbsenteeismDays", 11.0), 200);
        assertThat(updatedHr.get("roi").get("dailyAbsenteeismCostEur").asDouble()).isEqualTo(220.0);
        String hrCsv = mvc.perform(get("/api/organizations/" + orgId + "/hr-report/export?format=csv")
                        .header("Authorization", "Bearer " + hrToken))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8);
        assertThat(hrCsv).startsWith("\uFEFF").contains("COMPLEMENTARY_K_ANONYMITY", "SUPRIMIDO");

        // Org Challenge: strict tenant isolation + deterministic total_steps scoring + idempotent XP payout
        JsonNode orgChallenge = call(post("/api/organizations/" + orgId + "/challenges"), hrToken, Map.of(
                "title", "Reto 5000 Pasos Corporativos",
                "description", "Camina 5000 pasos hoy",
                "targetMetric", "total_steps",
                "teamMode", "DEPARTMENT",
                "targetValue", 5000.0,
                "rewardXp", 150,
                "autoEnrollActiveMembers", true), 201);
        long challengeId = orgChallenge.get("id").asLong();

        // Outsider MUST be blocked from org challenge detail, join, and leaderboard
        call(get("/api/gamification/challenges/" + challengeId), outsiderToken, null, 403);
        call(post("/api/gamification/challenges/" + challengeId + "/join"), outsiderToken, null, 403);
        call(get("/api/gamification/challenges/" + challengeId + "/leaderboard"), outsiderToken, null, 403);

        // Ingeniería member logs 6500 steps -> deterministic recomputation & idempotent +150 XP reward!
        String ing0Token = ingTokens.get(0);
        long xpBefore = call(get("/api/progress/me"), ing0Token, null, 200).get("level").get("totalXp").asLong();
        call(put("/api/wellness/metrics"), ing0Token, Map.of("steps", 6500), 200);

        JsonNode chDetail = call(get("/api/gamification/challenges/" + challengeId), ing0Token, null, 200);
        assertThat(chDetail.get("myProgress").asDouble()).isEqualTo(6500.0);
        assertThat(chDetail.get("rewardClaimed").asBoolean()).isTrue();
        long xpAfterFirst = call(get("/api/progress/me"), ing0Token, null, 200).get("level").get("totalXp").asLong();
        assertThat(xpAfterFirst).isEqualTo(xpBefore + 150L);

        // Calling leaderboard again MUST NOT double-award XP!
        JsonNode deptLb = call(get("/api/organizations/" + orgId + "/challenges/" + challengeId + "/department-leaderboard"),
                ing0Token, null, 200);
        assertThat(deptLb.size()).isGreaterThanOrEqualTo(1);
        long xpAfterSecond = call(get("/api/progress/me"), ing0Token, null, 200).get("level").get("totalXp").asLong();
        assertThat(xpAfterSecond).isEqualTo(xpAfterFirst);
    }

    @Test
    void wellnessCappedDailyXpBossReadinessBuffKillingBlowRewardAndNoCorpseHits() throws Exception {
        JsonNode u1 = register("bosskiller", "Killer");
        String t1 = u1.get("accessToken").asText();
        JsonNode u2 = register("bosshelper", "Helper");
        String t2 = u2.get("accessToken").asText();
        JsonNode u3 = register("corpsehitter", "Late");
        String t3 = u3.get("accessToken").asText();

        // 1. Wellness XP: check-in (+15) + hydration (+20) + protein (+25) = capped +60 XP idempotently
        JsonNode w1 = call(put("/api/wellness/metrics"), t1, Map.of(
                "sleepHours", 8.0, "energyLevel", 5, "stressLevel", 1, "waterMl", 3000), 200);
        assertThat(w1.get("today").get("readinessScore").asInt()).isGreaterThanOrEqualTo(80);
        assertThat(w1.get("today").get("wellnessXpEarnedToday").asInt()).isEqualTo(35);

        JsonNode w2 = call(post("/api/wellness/meals"), t1, Map.of(
                "mealType", "DINNER", "name", "Salmón doble proteína",
                "calories", 1200, "proteinG", 170, "carbsG", 60, "fatG", 30), 201);
        assertThat(w2.get("today").get("wellnessXpEarnedToday").asInt()).isEqualTo(60);
        long mealId = w2.get("meals").get(0).get("id").asLong();

        // Deleting & re-adding meal MUST NOT exceed 60 XP/day!
        call(delete("/api/wellness/meals/" + mealId), t1, null, 200);
        call(post("/api/wellness/meals"), t1, Map.of(
                "mealType", "DINNER", "name", "Salmón doble proteína",
                "calories", 1200, "proteinG", 170, "carbsG", 60, "fatG", 30), 201);
        long xpAfterWellness = call(get("/api/progress/me"), t1, null, 200).get("level").get("totalXp").asLong();
        assertThat(xpAfterWellness).isEqualTo(60L);

        // 2. Boss Readiness Buff (+10%) + Killing Blow rewards BOTH killer and earlier contributor + no corpse hits
        long benchId = call(get("/api/exercises").param("muscleGroup", "CHEST"), t1, null, 200).get(0).get("id").asLong();

        // Helper hits Boss first
        long wHelper = call(post("/api/workouts"), t2, Map.of("isLive", false), 201).get("id").asLong();
        call(post("/api/workouts/" + wHelper + "/sets"), t2, Map.of("exerciseId", benchId, "weight", 100.0, "reps", 5), 201);
        call(put("/api/workouts/" + wHelper + "/finish"), t2, null, 200);
        long helperXpBeforeKill = call(get("/api/progress/me"), t2, null, 200).get("level").get("totalXp").asLong();

        // Lower boss current HP to 900 so Killer's +10% readiness-buffed hit (100*10*1.10 = 1100) deals the killing blow!
        BossFight boss = bossFightRepository.findAll().get(0);
        boss.setCurrentHp(900.0);
        bossFightRepository.save(boss);

        long wKiller = call(post("/api/workouts"), t1, Map.of("isLive", false), 201).get("id").asLong();
        call(post("/api/workouts/" + wKiller + "/sets"), t1, Map.of("exerciseId", benchId, "weight", 100.0, "reps", 10), 201);
        JsonNode killFinish = call(put("/api/workouts/" + wKiller + "/finish"), t1, null, 200);

        JsonNode bossHit = killFinish.get("bossHit");
        assertThat(bossHit.get("readinessBuff").asBoolean()).isTrue();
        assertThat(bossHit.get("damage").asDouble()).isEqualTo(1100.0);
        assertThat(bossHit.get("justDefeated").asBoolean()).isTrue();
        assertThat(bossHit.get("rewardXp").asInt()).isEqualTo(250);
        assertThat(killFinish.get("xpAward").get("items").findValuesAsText("label")).contains("Boss semanal derrotado");

        // Earlier contributor ALSO received +250 XP after commit (deadlock-free)!
        long helperXpAfterKill = call(get("/api/progress/me"), t2, null, 200).get("level").get("totalXp").asLong();
        assertThat(helperXpAfterKill).isEqualTo(helperXpBeforeKill + 250L);

        long logsBeforeCorpse = bossDamageLogRepository.count();

        // Third user finishes workout after Boss is defeated -> damage == 0 and NO corpse BossDamageLog inserted!
        long wLate = call(post("/api/workouts"), t3, Map.of("isLive", false), 201).get("id").asLong();
        call(post("/api/workouts/" + wLate + "/sets"), t3, Map.of("exerciseId", benchId, "weight", 100.0, "reps", 5), 201);
        JsonNode lateFinish = call(put("/api/workouts/" + wLate + "/finish"), t3, null, 200);
        assertThat(lateFinish.get("bossHit").get("damage").asDouble()).isEqualTo(0.0);
        assertThat(lateFinish.get("bossHit").get("bossDefeated").asBoolean()).isTrue();
        assertThat(lateFinish.get("bossHit").get("justDefeated").asBoolean()).isFalse();
        assertThat(bossDamageLogRepository.count()).isEqualTo(logsBeforeCorpse);
    }

    private List<String> createCorpMembers(String inviteCode, long orgId, String prefix, String department,
                                           int count, boolean optIn, boolean logWellbeing) throws Exception {
        List<String> tokens = new ArrayList<>();
        for (int i = 0; i < count; i++) {
            String tok = register(prefix + i, prefix.toUpperCase() + " " + i).get("accessToken").asText();
            call(post("/api/organizations/join"), tok, Map.of("inviteCode", inviteCode, "department", department), 200);
            call(put("/api/organizations/" + orgId + "/my-membership"), tok,
                    Map.of("department", department, "shareWellnessAggregate", optIn), 200);
            if (logWellbeing) {
                call(put("/api/wellness/metrics"), tok, Map.of(
                        "sleepHours", 7.5, "energyLevel", 4, "stressLevel", 2, "steps", 4000), 200);
            } else {
                // Water-only log: MUST NOT mark wellbeingCheckInLogged or trigger burnout!
                call(put("/api/wellness/metrics"), tok, Map.of("addWaterMl", 500), 200);
            }
            tokens.add(tok);
        }
        return tokens;
    }
}
