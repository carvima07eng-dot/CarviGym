package com.carvigym.api;

import com.carvigym.api.coach.CoachUnavailableException;
import com.carvigym.api.coach.client.AiChatClient;
import com.carvigym.api.coach.service.SpotterLocalCoach;
import com.carvigym.api.organization.dto.OrgLiveEventDTO;
import com.carvigym.api.organization.entity.MembershipStatus;
import com.carvigym.api.organization.entity.OrganizationMember;
import com.carvigym.api.organization.entity.PtSessionPack;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.organization.repository.PtSessionPackRepository;
import com.carvigym.api.organization.service.RetentionService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.repository.MealPresetRepository;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.SpyBean;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/**
 * Comprehensive Wave 9B Integration Test Suite covering:
 * 1. B2B Security, Privacy & Revenue Closures (C-1..C-5, H-2, P0-5, P0-7, M-2, M-3)
 * 2. All 5 B2B Enterprise v4.0 Commercial Features (Waiver/PAR-Q+, PT Packs & 90d Analytics,
 *    Retention Playbooks & WIN-XXXXX Offers, Immutable Audit Log, Broadcast Announcements v2)
 * 3. AI Coach v4.0 (LocalAthleteCoach zero-config brain, SSE /messages/stream, mesocycle action,
 *    conversation rename/search, Spotter negated Spanish pain & weight/cues)
 * 4. Wellness Meal Presets, Mifflin-St Jeor TDEE Calculator & Null-Sleep Readiness Rescaling
 * 5. Social Safety (Bidirectional BlockService, Reports, DM Privacy, Rich Emoji Reactions, Comment Moderation)
 */
@SpringBootTest(properties = {
        "carvigym.coach.key-file=target/no-coach-key.txt",
        "upload.dir=target/test-uploads-wave9b"
})
@AutoConfigureMockMvc
@ActiveProfiles("h2")
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_EACH_TEST_METHOD)
class Wave9BEnterpriseCoachSocialWellnessIntegrationTest {

    @Autowired private MockMvc mvc;
    @Autowired private ObjectMapper json;
    @Autowired private OrganizationMemberRepository memberRepository;
    @Autowired private PtSessionPackRepository ptSessionPackRepository;
    @Autowired private RetentionService retentionService;
    @Autowired private UserRepository userRepository;
    @Autowired private WorkoutRepository workoutRepository;
    @Autowired private MealPresetRepository mealPresetRepository;
    @SpyBean private SimpMessagingTemplate messagingTemplate;

    private JsonNode call(MockHttpServletRequestBuilder req, String token, Object body, int expectedStatus) throws Exception {
        if (token != null) req.header(HttpHeaders.AUTHORIZATION, "Bearer " + token);
        if (body != null) req.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(body));
        MvcResult res = mvc.perform(req).andExpect(status().is(expectedStatus)).andReturn();
        String raw = res.getResponse().getContentAsString(StandardCharsets.UTF_8);
        return raw.isBlank() ? null : json.readTree(raw);
    }

    private JsonNode register(String username, String displayName) throws Exception {
        return call(post("/api/auth/register"), null, Map.of(
                "username", username,
                "email", username + "@wave9b.test",
                "password", "Secret123!",
                "displayName", displayName), 201);
    }

    @Test
    void b2bSecurityClosuresC1ToC5AndP0FixesHold() throws Exception {
        JsonNode owner = register("w9owner", "Owner Principal");
        String ownerTok = owner.get("accessToken").asText();
        long ownerId = owner.get("userId").asLong();

        JsonNode admin = register("w9admin", "Admin Club");
        String adminTok = admin.get("accessToken").asText();
        long adminId = admin.get("userId").asLong();

        JsonNode coach = register("w9coach", "Coach Club");
        String coachTok = coach.get("accessToken").asText();
        long coachId = coach.get("userId").asLong();

        // Display name with Unicode NBSP + formula payload for M-3 CSV hardening check
        JsonNode member = register("w9member", "\u00A0=CMD|' /C calc'!A0");
        String memberTok = member.get("accessToken").asText();
        long memberId = member.get("userId").asLong();

        JsonNode pendingUser = register("w9pending", "Pendiente Aprobacion");
        String pendingTok = pendingUser.get("accessToken").asText();

        JsonNode outsider = register("w9outsider", "Otro Socio");
        String outsiderTok = outsider.get("accessToken").asText();
        long outsiderId = outsider.get("userId").asLong();

        // C-2: STARTER plan includes baseline features in GET /plans
        JsonNode plans = call(get("/api/organizations/plans"), ownerTok, null, 200);
        List<String> starterFeatures = new ArrayList<>();
        plans.get(0).get("features").forEach(f -> starterFeatures.add(f.asText()));
        assertThat(starterFeatures).contains(
                "QR_ACCESS_PASS", "CLASS_BOOKING_WAITLIST", "DIGITAL_WAIVER_BASIC", "CLUB_ANNOUNCEMENTS");

        // C-2: STARTER creation with custom branding (tagline/brandColor) MUST be blocked (403 PLAN_UPGRADE_REQUIRED)
        call(post("/api/organizations"), ownerTok, Map.of(
                "name", "Starter Custom Brand",
                "orgType", "GYM",
                "subscriptionTier", "STARTER",
                "tagline", "Custom Tagline"), 403);

        // Create clean STARTER org with approval required
        JsonNode starterOrg = call(post("/api/organizations"), ownerTok, Map.of(
                "name", "Club Seguridad V4",
                "orgType", "GYM",
                "subscriptionTier", "STARTER",
                "monthlyFeeEur", 60.0,
                "requireJoinApproval", true), 201);
        long orgId = starterOrg.get("id").asLong();
        String invite = starterOrg.get("inviteCode").asText();
        // C-3: 8-char random suffix after prefix- (40-bit entropy)
        assertThat(invite).matches("^GYM-[A-Z2-9]{8}$");

        // C-3: PENDING join -> myQrPayload & myPassToken null, GET /{orgId} redacts classes/announcements/leaderboard/plan!
        JsonNode pendingJoined = call(post("/api/organizations/join"), pendingTok, Map.of("inviteCode", invite), 200);
        assertThat(pendingJoined.get("myMembershipStatus").asText()).isEqualTo("PENDING");
        assertThat(pendingJoined.get("myQrPayload").isNull()).isTrue();
        assertThat(pendingJoined.get("myPassToken").isNull()).isTrue();

        JsonNode pendingDetail = call(get("/api/organizations/" + orgId), pendingTok, null, 200);
        assertThat(pendingDetail.get("upcomingClasses").size()).isZero();
        assertThat(pendingDetail.get("announcements").size()).isZero();
        assertThat(pendingDetail.get("leaderboard").size()).isZero();
        assertThat(pendingDetail.get("myCoachingPlan").isNull()).isTrue();

        // Approve admin, coach, member, outsider
        for (String tok : List.of(adminTok, coachTok, memberTok, outsiderTok)) {
            call(post("/api/organizations/join"), tok, Map.of("inviteCode", invite), 200);
        }
        call(put("/api/organizations/" + orgId + "/members/" + adminId), ownerTok,
                Map.of("membershipStatus", "ACTIVE", "role", "ADMIN"), 200);
        call(put("/api/organizations/" + orgId + "/members/" + coachId), ownerTok,
                Map.of("membershipStatus", "ACTIVE", "role", "COACH"), 200);
        call(put("/api/organizations/" + orgId + "/members/" + memberId), ownerTok,
                Map.of("membershipStatus", "ACTIVE", "monthlyPriceEur", 60.0), 200);
        call(put("/api/organizations/" + orgId + "/members/" + outsiderId), ownerTok,
                Map.of("membershipStatus", "EXPIRED", "monthlyPriceEur", 60.0), 200);

        // C-3: Approved member's myQrPayload uses orgId (NEVER inviteCode!)
        JsonNode memberDetail = call(get("/api/organizations/" + orgId), memberTok, null, 200);
        String memberQr = memberDetail.get("organization").get("myQrPayload").asText();
        assertThat(memberQr).startsWith("CGPASS:" + orgId + ":");
        assertThat(memberQr).doesNotContain(invite);

        // C-2: STARTER dashboard redacts CHURN_RADAR (atRiskMembers empty, atRiskCount=0, mrrAtRiskEur=null) & outreach returns 403
        JsonNode starterDash = call(get("/api/organizations/" + orgId + "/b2b-dashboard"), ownerTok, null, 200);
        assertThat(starterDash.get("atRiskCount").asLong()).isZero();
        assertThat(starterDash.get("atRiskMembers").size()).isZero();
        assertThat(starterDash.get("mrrAtRiskEur").isNull()).isTrue();
        assertThat(starterDash.get("recoverableExpiredMrrEur").asDouble()).isEqualTo(60.0);
        assertThat(starterDash.get("estimatedMrrEur").asDouble()).isEqualTo(60.0);
        call(post("/api/organizations/" + orgId + "/members/" + memberId + "/outreach"), ownerTok,
                Map.of("message", "Te echamos de menos"), 403);

        // C-2: ADMIN MUST be blocked from billing/trial endpoints (OWNER-only!)
        call(put("/api/organizations/" + orgId + "/subscription"), adminTok, Map.of("subscriptionTier", "PRO"), 403);
        call(post("/api/organizations/" + orgId + "/subscription/start-trial"), adminTok, Map.of("trialTier", "PRO"), 403);

        // Upgrade to ENTERPRISE as OWNER -> verify MRR split & coaching RBAC & exports
        call(put("/api/organizations/" + orgId + "/subscription"), ownerTok, Map.of(
                "subscriptionTier", "ENTERPRISE",
                "allowSelfCheckIn", false,
                "billingEmail", "billing@clubv4.es"), 200);

        // Verify billingEmail exposed to OWNER/ADMIN, NOT to regular member
        assertThat(call(get("/api/organizations/" + orgId), ownerTok, null, 200)
                .get("organization").get("billingEmail").asText()).isEqualTo("billing@clubv4.es");
        assertThat(call(get("/api/organizations/" + orgId), memberTok, null, 200)
                .get("organization").get("billingEmail").isNull()).isTrue();

        // P0-7: allowSelfCheckIn=false blocks SELF check-in with 403
        call(post("/api/organizations/" + orgId + "/check-in"), memberTok, null, 403);
        // Staff QR check-in still works, and immediate check-out -> re-check-in farming is blocked!
        JsonNode staffCi = call(post("/api/organizations/" + orgId + "/check-in"), ownerTok,
                Map.of("passCode", memberQr), 200);
        assertThat(staffCi.get("action").asText()).isEqualTo("CHECK_IN");
        call(post("/api/organizations/" + orgId + "/check-out"), memberTok, null, 200);
        JsonNode antiFarm = call(post("/api/organizations/" + orgId + "/check-in"), ownerTok,
                Map.of("passCode", memberQr), 200);
        assertThat(antiFarm.get("action").asText()).isEqualTo("ALREADY_CHECKED_IN");

        // Verify mrrAtRiskEur <= estimatedMrrEur (EXPIRED outsider counted ONLY in recoverableExpiredMrrEur!)
        JsonNode entDash = call(get("/api/organizations/" + orgId + "/b2b-dashboard"), ownerTok, null, 200);
        assertThat(entDash.get("mrrAtRiskEur").asDouble()).isLessThanOrEqualTo(entDash.get("estimatedMrrEur").asDouble());
        assertThat(entDash.get("recoverableExpiredMrrEur").asDouble()).isEqualTo(60.0);
        // C-1: Staff member list MUST strip shareWellnessAggregate (null!)
        for (JsonNode m : entDash.get("members")) {
            assertThat(m.get("shareWellnessAggregate").isNull()).isTrue();
        }

        // C-1: COACH blocked from OWNER dossier/goals/program & from unassigned client dossier; ADMIN blocked from editing OWNER coach profile
        call(get("/api/organizations/" + orgId + "/coaching/clients/" + ownerId), coachTok, null, 403);
        call(put("/api/organizations/" + orgId + "/coaching/clients/" + ownerId + "/goals"), coachTok,
                Map.of("targetWorkoutsPerWeek", 5), 403);
        call(post("/api/organizations/" + orgId + "/coaching/clients/" + ownerId + "/assign-program"), coachTok,
                Map.of("name", "Hack Program", "goal", "STRENGTH", "durationWeeks", 4, "daysPerWeek", 3), 403);
        call(get("/api/organizations/" + orgId + "/coaching/clients/" + memberId), coachTok, null, 403);
        call(put("/api/organizations/" + orgId + "/coaching/coaches/" + ownerId + "/profile"), adminTok,
                Map.of("coachSpecialty", "Hijacked"), 403);

        // Assign coach -> clearFields works cleanly on updateClientGoals
        call(put("/api/organizations/" + orgId + "/coaching/clients/" + memberId + "/coach"), ownerTok,
                Map.of("coachUserId", coachId), 200);
        call(put("/api/organizations/" + orgId + "/coaching/clients/" + memberId + "/goals"), coachTok,
                Map.of("targetCalories", 2400, "targetWeightKg", 75.0), 200);
        JsonNode clearedDossier = call(put("/api/organizations/" + orgId + "/coaching/clients/" + memberId + "/goals"), coachTok,
                Map.of("clearFields", List.of("targetCalories", "targetWeightKg")), 200);
        assertThat(clearedDossier.get("targetCalories").isNull()).isTrue();
        assertThat(clearedDossier.get("targetWeightKg").isNull()).isTrue();

        // M-2 & M-3: qr-poster.html uses nonced CSP (NO inline onclick!), security headers, and kpi.csv neutralizes \u00A0=CMD|...
        MvcResult posterRes = mvc.perform(get("/api/organizations/" + orgId + "/export/qr-poster.html")
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + ownerTok))
                .andExpect(status().isOk())
                .andExpect(header().string(HttpHeaders.CACHE_CONTROL, "no-store"))
                .andExpect(header().string("X-Content-Type-Options", "nosniff"))
                .andExpect(header().string("Referrer-Policy", "no-referrer"))
                .andReturn();
        String csp = posterRes.getResponse().getHeader("Content-Security-Policy");
        String posterHtml = posterRes.getResponse().getContentAsString(StandardCharsets.UTF_8);
        assertThat(csp).contains("script-src 'nonce-");
        assertThat(posterHtml).doesNotContain("onclick=");
        assertThat(posterHtml).contains("<script nonce=\"", "window.print()");

        MvcResult csvRes = mvc.perform(get("/api/organizations/" + orgId + "/export/kpi.csv")
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + ownerTok))
                .andExpect(status().isOk())
                .andExpect(header().string(HttpHeaders.CACHE_CONTROL, "no-store"))
                .andExpect(header().string("X-Content-Type-Options", "nosniff"))
                .andReturn();
        String csvContent = csvRes.getResponse().getContentAsString(StandardCharsets.UTF_8);
        assertThat(csvContent).contains("\"'=CMD|' /C calc'!A0\"");

        // C-4 & H-2: Member sets near expiry, leaves -> staff CANNOT force LEFT->ACTIVE (400); rejoin preserves renewalDate & TRIAL status!
        LocalDate nearExpiry = LocalDate.now().plusDays(3);
        call(put("/api/organizations/" + orgId + "/members/" + memberId), ownerTok,
                Map.of("membershipStatus", "TRIAL", "renewalDate", nearExpiry.toString()), 200);
        call(put("/api/organizations/" + orgId + "/subscription"), ownerTok,
                Map.of("requireJoinApproval", false), 200);

        call(delete("/api/organizations/" + orgId + "/leave"), memberTok, null, 204);
        // Staff MUST NOT directly transition LEFT -> ACTIVE!
        call(put("/api/organizations/" + orgId + "/members/" + memberId), ownerTok,
                Map.of("membershipStatus", "ACTIVE"), 400);
        // Member voluntarily rejoins -> stays TRIAL and renewalDate is NOT extended beyond nearExpiry!
        call(post("/api/organizations/join"), memberTok, Map.of("inviteCode", invite), 200);
        OrganizationMember rejoined = memberRepository.findByOrganizationIdAndUserId(orgId, memberId).orElseThrow();
        assertThat(rejoined.getMembershipStatus()).isEqualTo(MembershipStatus.TRIAL);
        assertThat(rejoined.getRenewalDate()).isEqualTo(nearExpiry);

        // Multi-site grandchild nesting forbidden
        JsonNode childSite = call(post("/api/organizations/" + orgId + "/sites"), ownerTok,
                Map.of("name", "Sede Hija", "siteLabel", "Sur"), 201);
        call(post("/api/organizations/" + childSite.get("id").asLong() + "/sites"), ownerTok,
                Map.of("name", "Sede Nieta", "siteLabel", "Sub"), 400);

        // C-5: Demo sandbox cap (max 2) + zero rewardXp + blocked from invite-code join
        JsonNode demo1 = call(post("/api/organizations/demo-sandbox?type=GYM"), ownerTok, null, 201);
        call(post("/api/organizations/demo-sandbox?type=STUDIO"), ownerTok, null, 201);
        call(post("/api/organizations/demo-sandbox?type=CORPORATE"), ownerTok, null, 400);
        call(post("/api/organizations/join"), memberTok, Map.of("inviteCode", demo1.get("inviteCode").asText()), 403);
        JsonNode demoChallenges = call(get("/api/organizations/" + demo1.get("id").asLong() + "/challenges"), ownerTok, null, 200);
        assertThat(demoChallenges.get(0).get("rewardXp").asInt()).isZero();

        // C-1: Corporate HR NEVER leaks unconsented member steps!
        JsonNode corp = call(post("/api/organizations"), ownerTok, Map.of(
                "name", "Privacy HR Corp", "orgType", "CORPORATE", "subscriptionTier", "ENTERPRISE"), 201);
        long corpId = corp.get("id").asLong();
        String corpInvite = corp.get("inviteCode").asText();
        // 5 opted-in members with 1000 steps each (= 5000) + 1 NON-consented member with 50,000 steps!
        for (int i = 0; i < 5; i++) {
            String t = register("hrcons" + i, "Cons " + i).get("accessToken").asText();
            call(post("/api/organizations/join"), t, Map.of("inviteCode", corpInvite, "department", "Ops"), 200);
            call(put("/api/organizations/" + corpId + "/my-membership"), t,
                    Map.of("department", "Ops", "shareWellnessAggregate", true), 200);
            call(put("/api/wellness/metrics"), t, Map.of("sleepHours", 7.5, "energyLevel", 4, "stressLevel", 2, "steps", 1000), 200);
        }
        String noConsentTok = register("hrnocons", "No Consent").get("accessToken").asText();
        call(post("/api/organizations/join"), noConsentTok, Map.of("inviteCode", corpInvite, "department", "Ops"), 200);
        call(put("/api/wellness/metrics"), noConsentTok, Map.of("steps", 50000), 200);

        JsonNode hrDash = call(get("/api/organizations/" + corpId + "/hr-dashboard"), ownerTok, null, 200);
        assertThat(hrDash.get("totalSteps30d").asLong()).isEqualTo(5000L);
    }

    @Test
    void b2bEnterpriseV4CommercialFeaturesEndToEnd() throws Exception {
        JsonNode owner = register("entowner", "Director Enterprise");
        String ownerTok = owner.get("accessToken").asText();

        JsonNode client = register("entclient", "Marta Atleta");
        String clientTok = client.get("accessToken").asText();
        long clientId = client.get("userId").asLong();

        JsonNode peer = register("entpeer", "Pedro Ventas");
        String peerTok = peer.get("accessToken").asText();

        JsonNode org = call(post("/api/organizations"), ownerTok, Map.of(
                "name", "CarviClub Enterprise V4",
                "orgType", "GYM",
                "subscriptionTier", "ENTERPRISE",
                "monthlyFeeEur", 75.0), 201);
        long orgId = org.get("id").asLong();
        String invite = org.get("inviteCode").asText();

        call(post("/api/organizations/join"), clientTok, Map.of("inviteCode", invite, "department", "Fuerza"), 200);
        call(post("/api/organizations/join"), peerTok, Map.of("inviteCode", invite, "department", "Cardio"), 200);
        call(put("/api/organizations/" + orgId + "/subscription"), ownerTok, Map.of("requireWaiverForAccess", true), 200);

        // ---- Feature #1: Digital Waiver, PAR-Q+ & ICE + Kiosk Gate ----
        JsonNode currentWaiver = call(get("/api/organizations/" + orgId + "/waiver/current"), clientTok, null, 200);
        assertThat(currentWaiver.get("versionNumber").asInt()).isEqualTo(1);
        assertThat(currentWaiver.get("parqQuestions").size()).isEqualTo(7);
        assertThat(currentWaiver.get("mySignedCurrentVersion").asBoolean()).isFalse();

        // Unsigned member is blocked at Kiosk with WAIVER_REQUIRED
        String clientQr = call(get("/api/organizations/" + orgId), clientTok, null, 200)
                .get("organization").get("myQrPayload").asText();
        JsonNode blockedCi = call(post("/api/organizations/" + orgId + "/check-in"), ownerTok,
                Map.of("passCode", clientQr), 200);
        assertThat(blockedCi.get("accessGranted").asBoolean()).isFalse();
        assertThat(blockedCi.get("action").asText()).isEqualTo("WAIVER_REQUIRED");
        assertThat(blockedCi.get("waiverRequired").asBoolean()).isTrue();

        // Member signs with PAR-Q+ risk flag q1=true -> MEDICAL_REVIEW_REQUIRED (still blocked until admin clearance!)
        JsonNode signedFlagged = call(post("/api/organizations/" + orgId + "/waiver/accept"), clientTok, Map.of(
                "signedFullName", "Marta Atleta",
                "parqAnswers", Map.of("q1", true, "q2", false, "q3", false, "q4", false, "q5", false, "q6", false, "q7", false),
                "emergencyContactName", "Luis Atleta",
                "emergencyContactPhone", "+34600111222",
                "emergencyContactRelation", "Hermano"), 200);
        assertThat(signedFlagged.get("parqFlagged").asBoolean()).isTrue();
        assertThat(signedFlagged.get("clearanceStatus").asText()).isEqualTo("MEDICAL_REVIEW_REQUIRED");
        assertThat(signedFlagged.get("legalBodySha256").asText()).hasSize(64);

        JsonNode stillBlocked = call(post("/api/organizations/" + orgId + "/check-in"), ownerTok,
                Map.of("passCode", clientQr), 200);
        assertThat(stillBlocked.get("action").asText()).isEqualTo("WAIVER_REQUIRED");

        // Admin grants medical clearance -> Kiosk grants access!
        call(put("/api/organizations/" + orgId + "/waiver/members/" + clientId + "/clearance"), ownerTok,
                Map.of("clearanceStatus", "CLEARED", "note", "Certificado médico verificado"), 200);
        JsonNode grantedCi = call(post("/api/organizations/" + orgId + "/check-in"), ownerTok,
                Map.of("passCode", clientQr), 200);
        assertThat(grantedCi.get("accessGranted").asBoolean()).isTrue();
        assertThat(grantedCi.get("action").asText()).isEqualTo("CHECK_IN");

        // Staff audited override for unsigned peer
        String peerQr = call(get("/api/organizations/" + orgId), peerTok, null, 200)
                .get("organization").get("myQrPayload").asText();
        JsonNode overriddenCi = call(post("/api/organizations/" + orgId + "/check-in"), ownerTok,
                Map.of("passCode", peerQr, "overrideWaiver", true), 200);
        assertThat(overriddenCi.get("accessGranted").asBoolean()).isTrue();

        JsonNode compliance = call(get("/api/organizations/" + orgId + "/waiver/compliance"), ownerTok, null, 200);
        assertThat(compliance.get("signedCurrentCount").asLong()).isEqualTo(1L);

        // ---- Feature #2: PT Session Packs, Credit Ledger, Revenue Forecast & 90d Analytics ----
        JsonNode pack = call(post("/api/organizations/" + orgId + "/pt-packs"), ownerTok, Map.of(
                "userId", clientId,
                "packName", "Bono 10 Sesiones Fuerza",
                "totalCredits", 10,
                "priceEur", 500.0), 201);
        long packId = pack.get("id").asLong();
        assertThat(pack.get("remainingCredits").asInt()).isEqualTo(10);

        JsonNode afterConsume = call(post("/api/organizations/" + orgId + "/pt-packs/" + packId + "/consume"),
                ownerTok, Map.of("credits", 2, "reason", "Sesión sentadilla VBT"), 200);
        assertThat(afterConsume.get("remainingCredits").asInt()).isEqualTo(8);

        // Over-consuming > remainingCredits MUST fail with 400 (never negative!)
        call(post("/api/organizations/" + orgId + "/pt-packs/" + packId + "/consume"),
                ownerTok, Map.of("credits", 9), 400);

        JsonNode afterAdjust = call(post("/api/organizations/" + orgId + "/pt-packs/" + packId + "/adjust"),
                ownerTok, Map.of("deltaCredits", -6, "reason", "Migración parcial"), 200);
        assertThat(afterAdjust.get("remainingCredits").asInt()).isEqualTo(2);

        JsonNode myPacks = call(get("/api/organizations/" + orgId + "/pt-packs/my"), clientTok, null, 200);
        assertThat(myPacks.get("totalRemainingCredits").asInt()).isEqualTo(2);
        assertThat(myPacks.get("recentTransactions").size()).isEqualTo(3);

        JsonNode forecast = call(get("/api/organizations/" + orgId + "/pt-packs/revenue-forecast"), ownerTok, null, 200);
        assertThat(forecast.get("deferredRevenueEur").asDouble()).isEqualTo(100.0);
        assertThat(forecast.get("recognizedRevenue30dEur").asDouble()).isEqualTo(100.0);
        assertThat(forecast.get("lowBalanceUpsellCandidates").size()).isEqualTo(1);

        JsonNode analytics90d = call(get("/api/organizations/" + orgId + "/members/" + clientId + "/check-in-analytics"),
                ownerTok, null, 200);
        assertThat(analytics90d.get("totalCheckIns90d").asLong()).isEqualTo(1L);
        assertThat(analytics90d.get("weeklyTrend8w").size()).isEqualTo(8);

        // Enriched Client 360° Dossier includes waiver/ICE, PT credits, body measurements (consent-gated!), activeProgram, checkInAnalytics
        call(put("/api/organizations/" + orgId + "/my-membership"), clientTok, Map.of("shareWellnessWithCoach", true), 200);
        call(post("/api/wellness/measurements"), clientTok, Map.of("weightKg", 64.0, "waistCm", 68.0), 200);
        call(post("/api/programs/generate"), clientTok, Map.of(
                "name", "Fuerza Marta", "goal", "STRENGTH", "durationWeeks", 4, "daysPerWeek", 3), 201);
        JsonNode dossier = call(get("/api/organizations/" + orgId + "/coaching/clients/" + clientId), ownerTok, null, 200);
        assertThat(dossier.get("waiverStatus").asText()).isEqualTo("CLEARED");
        assertThat(dossier.get("emergencyContactName").asText()).isEqualTo("Luis Atleta");
        assertThat(dossier.get("ptCreditsRemaining").asInt()).isEqualTo(2);
        assertThat(dossier.get("activePtPacks").size()).isEqualTo(1);
        assertThat(dossier.get("activeProgram").get("name").asText()).isEqualTo("Fuerza Marta");
        assertThat(dossier.get("bodyMeasurements").get("latest").get("weightKg").asDouble()).isEqualTo(64.0);
        assertThat(dossier.get("checkInAnalytics").get("totalCheckIns90d").asLong()).isEqualTo(1L);

        // ---- Feature #3: Automated Retention Playbooks & Claimable WIN-XXXXX Offers ----
        JsonNode pb = call(put("/api/organizations/" + orgId + "/retention/playbooks/INACTIVE_14D"), ownerTok, Map.of(
                "name", "Rescate 14d",
                "inactivityDays", 14,
                "channel", "WINBACK_OFFER",
                "messageTemplate", "¡Hola {nombre}! Vuelve a {club} con 1 sesión PT gratis.",
                "active", true), 200);
        assertThat(pb.get("active").asBoolean()).isTrue();

        JsonNode offer = call(post("/api/organizations/" + orgId + "/retention/members/" + clientId + "/offer"), ownerTok, Map.of(
                "offerType", "EXTENSION_7D",
                "message", "Te regalamos 7 días extra por tu fidelidad",
                "validDays", 14), 201);
        String offerCode = offer.get("offerCode").asText();
        assertThat(offerCode).startsWith("WIN-");

        // 72h anti-spam cooldown returns 429 Too Many Requests!
        call(post("/api/organizations/" + orgId + "/retention/members/" + clientId + "/offer"), ownerTok, Map.of(
                "offerType", "FREE_PT_SESSION",
                "message", "Otra oferta inmediata"), 429);

        // Client redeems offer -> status becomes RESCUED & summary reflects recoveredMrr30dEur
        JsonNode redeemed = call(post("/api/organizations/" + orgId + "/retention/offers/" + offerCode + "/redeem"),
                clientTok, null, 200);
        assertThat(redeemed.get("status").asText()).isEqualTo("RESCUED");
        JsonNode retSummary = call(get("/api/organizations/" + orgId + "/retention/summary"), ownerTok, null, 200);
        assertThat(retSummary.get("membersRescued30d").asLong()).isEqualTo(1L);
        assertThat(retSummary.get("recoveredMrr30dEur").asDouble()).isEqualTo(75.0);

        // ---- Feature #5: Broadcast Announcements v2 (Targeting, Priority, Read Receipts, Edit/Delete) ----
        JsonNode ann = call(post("/api/organizations/" + orgId + "/announcements"), ownerTok, Map.of(
                "title", "Nuevo Rack Olímpico",
                "content", "Disponible en zona Fuerza desde mañana.",
                "audienceScope", "DEPARTMENT",
                "targetDepartment", "Fuerza",
                "priority", "URGENT",
                "pinned", true,
                "expiresAt", LocalDateTime.now().plusDays(7).withNano(0).toString()), 201);
        long annId = ann.get("id").asLong();

        // Fuerza member sees it; Cardio peer does NOT!
        JsonNode clientAnns = call(get("/api/organizations/" + orgId + "/announcements"), clientTok, null, 200);
        assertThat(clientAnns.toString()).contains("Nuevo Rack Olímpico");
        JsonNode peerAnns = call(get("/api/organizations/" + orgId + "/announcements"), peerTok, null, 200);
        assertThat(peerAnns.toString()).doesNotContain("Nuevo Rack Olímpico");

        // Idempotent read receipt increments readCount for staff
        call(post("/api/organizations/" + orgId + "/announcements/" + annId + "/read"), clientTok, null, 200);
        call(post("/api/organizations/" + orgId + "/announcements/" + annId + "/read"), clientTok, null, 200);
        JsonNode staffAnns = call(get("/api/organizations/" + orgId + "/announcements"), ownerTok, null, 200);
        assertThat(staffAnns.get(0).get("readCount").asLong()).isEqualTo(1L);
        assertThat(staffAnns.get(0).get("readRatePct").asDouble()).isPositive();

        // Update & Delete announcement
        JsonNode updatedAnn = call(put("/api/organizations/" + orgId + "/announcements/" + annId), ownerTok,
                Map.of("title", "Rack Olímpico Instalado"), 200);
        assertThat(updatedAnn.get("title").asText()).isEqualTo("Rack Olímpico Instalado");
        call(delete("/api/organizations/" + orgId + "/announcements/" + annId), ownerTok, null, 204);

        // ---- Feature #4: Immutable Staff Audit Log + Self-Audited CSV Export ----
        JsonNode auditPage = call(get("/api/organizations/" + orgId + "/audit-logs?page=0&size=50"), ownerTok, null, 200);
        assertThat(auditPage.get("totalElements").asLong()).isGreaterThanOrEqualTo(6L);
        assertThat(auditPage.get("retentionDays").asInt()).isEqualTo(365);

        MvcResult auditCsvRes = mvc.perform(get("/api/organizations/" + orgId + "/audit-logs/export?format=csv")
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + ownerTok))
                .andExpect(status().isOk())
                .andExpect(header().string(HttpHeaders.CACHE_CONTROL, "no-store"))
                .andExpect(header().string("X-Content-Type-Options", "nosniff"))
                .andExpect(header().string("Referrer-Policy", "no-referrer"))
                .andReturn();
        String auditCsv = auditCsvRes.getResponse().getContentAsString(StandardCharsets.UTF_8);
        assertThat(auditCsv).startsWith("\uFEFF").contains("AUDIT_LOG_EXPORTED", "KIOSK_WAIVER_OVERRIDDEN", "PT_PACK_CREATED");

        // Clean dismantle with ALL V11 tables populated (after non-owners leave) succeeds with zero FK errors!
        call(delete("/api/organizations/" + orgId + "/leave"), clientTok, null, 204);
        call(delete("/api/organizations/" + orgId + "/leave"), peerTok, null, 204);
        call(delete("/api/organizations/" + orgId + "/leave"), ownerTok, null, 204);
    }

    @Test
    void aiCoachV4LocalBrainSseStreamingMesocycleSpotterAndConversations() throws Exception {
        org.junit.jupiter.api.Assumptions.assumeTrue(
                System.getenv("GROQ_API_KEY") == null && System.getenv("CARVIGYM_AI_KEY") == null,
                "testing zero-config LocalAthleteCoach mode");

        JsonNode athlete = register("coachv4", "Elena Fuerza");
        String tok = athlete.get("accessToken").asText();

        // Populate Mesocycle + Workout + Body Measurements + Wellness so LocalAthleteCoach brain has rich context
        call(post("/api/programs/generate"), tok, Map.of(
                "name", "Mesociclo Hipertrofia Elena", "goal", "HYPERTROPHY", "durationWeeks", 4, "daysPerWeek", 4), 201);
        call(post("/api/wellness/measurements"), tok, Map.of("weightKg", 62.0, "waistCm", 67.0, "bicepLeftCm", 31.0, "bicepRightCm", 31.5), 200);
        call(put("/api/wellness/metrics"), tok, Map.of("sleepHours", 8.0, "energyLevel", 4, "stressLevel", 2), 200);

        // 1. Zero-config LocalAthleteCoach chat returns 200 + LOCAL_ATHLETE_ENGINE + action cards
        JsonNode reply = call(post("/api/coach/messages"), tok, Map.of(
                "content", "¿Qué me toca entrenar hoy en mi mesociclo?"), 200);
        assertThat(reply.get("source").asText()).isEqualTo("LOCAL_ATHLETE_ENGINE");
        assertThat(reply.get("content").asText()).contains("Mesociclo Hipertrofia Elena");
        assertThat(reply.get("actions").size()).isGreaterThanOrEqualTo(1);
        long convId = reply.get("conversationId").asLong();

        // 2. Rename conversation + search conversations
        JsonNode renamed = call(patch("/api/coach/conversations/" + convId), tok,
                Map.of("title", "Planificación Primavera"), 200);
        assertThat(renamed.get("title").asText()).isEqualTo("Planificación Primavera");
        JsonNode searched = call(get("/api/coach/conversations").param("q", "Primavera"), tok, null, 200);
        assertThat(searched.size()).isEqualTo(1);
        assertThat(searched.get(0).get("id").asLong()).isEqualTo(convId);

        // 3. Real-time SSE streaming endpoint emits meta, delta, done events directly without async Security dispatch failure!
        MvcResult sseFinal = mvc.perform(post("/api/coach/messages/stream")
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + tok)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of(
                                "conversationId", convId,
                                "content", "¿Cuántas calorías y proteínas necesito hoy?"))))
                .andExpect(status().isOk())
                .andReturn();
        String sseBody = sseFinal.getResponse().getContentAsString(StandardCharsets.UTF_8);
        assertThat(sseBody).contains("event:meta", "event:delta", "event:done", "LOCAL_ATHLETE_ENGINE");

        // 4. Direct mesocycle generation action via Coach API
        JsonNode coachMeso = call(post("/api/coach/mesocycle"), tok, Map.of(
                "name", "Fuerza Coach V4",
                "goal", "STRENGTH",
                "durationWeeks", 4,
                "daysPerWeek", 3), 201);
        assertThat(coachMeso.get("name").asText()).isEqualTo("Fuerza Coach V4");
        assertThat(coachMeso.get("active").asBoolean()).isTrue();

        // 5. Spotter negated Spanish pain MUST NOT force PAUSE, while real pain MUST force PAUSE + weight/cues accepted!
        JsonNode negatedPain = call(post("/api/coach/spotter-chat"), tok, Map.of(
                "question", "Todo perfecto, sin dolor de rodilla ni molestias",
                "exerciseName", "Sentadilla",
                "profile", "SQUAT",
                "weight", 80.0,
                "exerciseCues", List.of("Rodillas alineadas", "Pecho arriba"),
                "reps", 6,
                "formScore", 92), 200);
        assertThat(negatedPain.get("suggestedAction").asText()).isNotEqualTo("PAUSE");

        JsonNode realPain = call(post("/api/coach/spotter-chat"), tok, Map.of(
                "question", "Siento un pinchazo y dolor agudo en el hombro izquierdo",
                "exerciseName", "Press Banca",
                "profile", "BENCH",
                "weight", 70.0), 200);
        assertThat(realPain.get("suggestedAction").asText()).isEqualTo("PAUSE");
    }

    @Test
    void wellnessMealPresetsMifflinStJeorTdeeAndReadinessNullSleep() throws Exception {
        JsonNode user = register("wellv4", "Carlos Nutricion");
        String tok = user.get("accessToken").asText();

        // 1. 6 global Spanish meal presets seeded on startup
        assertThat(mealPresetRepository.findByUserIsNull().size()).isGreaterThanOrEqualTo(6);
        JsonNode presets = call(get("/api/wellness/meal-presets"), tok, null, 200);
        assertThat(presets.size()).isGreaterThanOrEqualTo(6);

        // Create custom preset & 1-tap log it
        JsonNode customPreset = call(post("/api/wellness/meal-presets"), tok, Map.of(
                "name", "Tortilla 4 Claras + Avena",
                "mealType", "BREAKFAST",
                "calories", 520,
                "proteinG", 42,
                "carbsG", 58,
                "fatG", 11,
                "servingLabel", "1 plato"), 201);
        long presetId = customPreset.get("id").asLong();
        JsonNode loggedOverview = call(post("/api/wellness/meal-presets/" + presetId + "/log"), tok, null, 201);
        assertThat(loggedOverview.get("today").get("caloriesConsumed").asInt()).isEqualTo(520);
        assertThat(loggedOverview.get("today").get("proteinG").asInt()).isEqualTo(42);
        call(delete("/api/wellness/meal-presets/" + presetId), tok, null, 204);

        // 2. Mifflin-St Jeor TDEE Calculator persists custom targets on User & survives bodyWeightKg updates!
        JsonNode tdee = call(post("/api/wellness/tdee-calculator"), tok, Map.of(
                "biologicalSex", "MALE",
                "age", 28,
                "weightKg", 80.0,
                "heightCm", 180.0,
                "activityLevel", "MODERATE",
                "goal", "HYPERTROPHY",
                "applyToProfile", true), 200);
        // 10*80 + 6.25*180 - 5*28 + 5 = 1790
        assertThat(tdee.get("bmr").asInt()).isEqualTo(1790);
        int targetCal = tdee.get("targetCalories").asInt();
        int targetProt = tdee.get("proteinG").asInt();
        assertThat(targetCal).isGreaterThan(2500);
        assertThat(tdee.get("appliedToProfile").asBoolean()).isTrue();

        // Updating body weight MUST NOT wipe the persisted custom TDEE targets!
        JsonNode afterWeight = call(put("/api/wellness/metrics"), tok, Map.of(
                "bodyWeightKg", 81.2,
                "energyLevel", 5,
                "stressLevel", 1,
                "sorenessLevel", 1), 200);
        assertThat(afterWeight.get("today").get("caloriesTarget").asInt()).isEqualTo(targetCal);
        assertThat(afterWeight.get("today").get("proteinTargetG").asInt()).isEqualTo(targetProt);

        // 3. Readiness rescaling when sleepHours == null (energy=5, stress=1, soreness=1 -> 100, NOT penalized by missing sleep!)
        int nullSleepReadiness = com.carvigym.api.wellness.service.WellnessService.computeReadinessScore(
                com.carvigym.api.wellness.entity.DailyWellnessLog.builder()
                        .wellbeingCheckInLogged(true)
                        .sleepHours(null)
                        .energyLevel(5)
                        .stressLevel(1)
                        .sorenessLevel(1)
                        .build());
        assertThat(nullSleepReadiness).isEqualTo(100);
    }

    @Test
    void socialSafetyBlockServiceReportsEmojiReactionsAndDmPrivacy() throws Exception {
        JsonNode alice = register("soc_alice", "Alice");
        String aliceTok = alice.get("accessToken").asText();
        long aliceId = alice.get("userId").asLong();

        JsonNode bob = register("soc_bob", "Bob");
        String bobTok = bob.get("accessToken").asText();
        long bobId = bob.get("userId").asLong();

        JsonNode carol = register("soc_carol", "Carol");
        String carolTok = carol.get("accessToken").asText();

        // Alice creates a PUBLIC post; Bob reacts with FIRE, switches to MUSCLE, and comments
        long alicePostId = call(post("/api/social/posts/text"), aliceTok, Map.of(
                "postType", "GENERAL", "content", "PR en sentadilla 120 kg!", "visibility", "PUBLIC"), 201)
                .get("id").asLong();

        JsonNode reactFire = call(post("/api/social/posts/" + alicePostId + "/react").param("type", "FIRE"),
                bobTok, null, 200);
        assertThat(reactFire.get("myReaction").asText()).isEqualTo("FIRE");
        assertThat(reactFire.get("likesCount").asInt()).isEqualTo(1);
        assertThat(reactFire.get("reactionCounts").get("FIRE").asLong()).isEqualTo(1L);

        // Switching FIRE -> MUSCLE keeps likesCount == 1
        JsonNode reactMuscle = call(post("/api/social/posts/" + alicePostId + "/react").param("type", "MUSCLE"),
                bobTok, null, 200);
        assertThat(reactMuscle.get("myReaction").asText()).isEqualTo("MUSCLE");
        assertThat(reactMuscle.get("likesCount").asInt()).isEqualTo(1);
        assertThat(reactMuscle.get("reactionCounts").get("MUSCLE").asLong()).isEqualTo(1L);

        // Toggling MUSCLE again removes reaction
        JsonNode reactOff = call(post("/api/social/posts/" + alicePostId + "/react").param("type", "MUSCLE"),
                bobTok, null, 200);
        assertThat(reactOff.get("myReaction").isNull()).isTrue();
        assertThat(reactOff.get("likesCount").asInt()).isZero();

        // Post author (Alice) can moderate & delete Bob's comment on her post!
        long bobCommentId = call(post("/api/social/posts/" + alicePostId + "/comments"), bobTok,
                Map.of("content", "Comentario moderable"), 201).get("id").asLong();
        call(delete("/api/social/comments/" + bobCommentId), aliceTok, null, 204);

        // Carol posts, Bob comments -> later when Alice blocks Bob, Bob's comment disappears for Alice!
        long carolPostId = call(post("/api/social/posts/text"), carolTok, Map.of(
                "postType", "GENERAL", "content", "Entreno de hoy", "visibility", "PUBLIC"), 201)
                .get("id").asLong();
        call(post("/api/social/posts/" + carolPostId + "/comments"), bobTok,
                Map.of("content", "Buen entreno Carol!"), 201);

        // Content report + duplicate report guard (409 Conflict)
        JsonNode report = call(post("/api/safety/reports"), aliceTok, Map.of(
                "targetType", "POST",
                "targetId", carolPostId,
                "reason", "SPAM",
                "details", "Prueba de reporte"), 201);
        assertThat(report.get("status").asText()).isEqualTo("OPEN");
        call(post("/api/safety/reports"), aliceTok, Map.of(
                "targetType", "POST", "targetId", carolPostId, "reason", "SPAM"), 409);

        // DM Privacy: Bob sets allowDmsFrom = NONE -> Alice blocked with 403; NONE -> EVERYONE restores 201
        call(put("/api/users/me"), bobTok, Map.of("allowDmsFrom", "NONE"), 200);
        call(post("/api/chat/messages/" + bobId), aliceTok, Map.of("content", "Hola?"), 403);
        call(put("/api/users/me"), bobTok, Map.of("allowDmsFrom", "EVERYONE"), 200);
        call(post("/api/chat/messages/" + bobId), aliceTok, Map.of("content", "Ahora sí"), 201);

        // Bidirectional BlockService: Alice blocks Bob -> blocks DMs, posts, reactions, comments, friend requests, hides comments!
        call(post("/api/social/follow/" + bobId), aliceTok, null, 204);
        call(post("/api/safety/blocks/" + bobId), aliceTok, null, 201);
        assertThat(call(get("/api/safety/blocks"), aliceTok, null, 200).size()).isEqualTo(1);

        call(post("/api/chat/messages/" + bobId), aliceTok, Map.of("content", "Bloqueado"), 403);
        call(post("/api/chat/messages/" + aliceId), bobTok, Map.of("content", "Bloqueado"), 403);
        call(get("/api/social/posts/" + alicePostId), bobTok, null, 403);
        call(post("/api/social/posts/" + alicePostId + "/react").param("type", "FIRE"), bobTok, null, 403);
        call(post("/api/social/posts/" + alicePostId + "/comments"), bobTok, Map.of("content", "Bloqueado"), 403);
        call(post("/api/friends/request/" + aliceId), bobTok, null, 403);
        call(post("/api/social/follow/" + aliceId), bobTok, null, 403);

        // Bob's comment on Carol's post is hidden from Alice!
        JsonNode carolCommentsForAlice = call(get("/api/social/posts/" + carolPostId + "/comments"), aliceTok, null, 200);
        assertThat(carolCommentsForAlice.get("content").size()).isZero();

        // Unblocking restores visibility
        call(delete("/api/safety/blocks/" + bobId), aliceTok, null, 204);
        assertThat(call(get("/api/safety/blocks"), aliceTok, null, 200).size()).isZero();
        call(get("/api/social/posts/" + alicePostId), bobTok, null, 200);
    }

    @Test
    void reviewRegressionHardeningAnnouncementsIdorAtRiskHrSuppressionAndCoachScope() throws Exception {
        JsonNode owner = register("rev_owner", "Owner Review");
        String ownerTok = owner.get("accessToken").asText();
        long ownerId = owner.get("userId").asLong();

        JsonNode coachA = register("rev_coacha", "Coach A");
        String coachATok = coachA.get("accessToken").asText();
        long coachAId = coachA.get("userId").asLong();

        JsonNode coachB = register("rev_coachb", "Coach B");
        String coachBTok = coachB.get("accessToken").asText();
        long coachBId = coachB.get("userId").asLong();

        JsonNode clientA = register("rev_clienta", "Client A");
        String clientATok = clientA.get("accessToken").asText();
        long clientAId = clientA.get("userId").asLong();

        JsonNode peerCardio = register("rev_peer", "Peer Cardio");
        String peerTok = peerCardio.get("accessToken").asText();

        JsonNode org = call(post("/api/organizations"), ownerTok, Map.of(
                "name", "Review Club V4",
                "orgType", "GYM",
                "subscriptionTier", "ENTERPRISE",
                "monthlyFeeEur", 70.0), 201);
        long orgId = org.get("id").asLong();
        String invite = org.get("inviteCode").asText();

        call(post("/api/organizations/join"), coachATok, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), coachBTok, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), clientATok, Map.of("inviteCode", invite, "department", "Fuerza"), 200);
        call(post("/api/organizations/join"), peerTok, Map.of("inviteCode", invite, "department", "Cardio"), 200);

        call(put("/api/organizations/" + orgId + "/members/" + coachAId), ownerTok, Map.of("role", "COACH"), 200);
        call(put("/api/organizations/" + orgId + "/members/" + coachBId), ownerTok, Map.of("role", "COACH"), 200);
        call(put("/api/organizations/" + orgId + "/coaching/clients/" + clientAId + "/coach"), ownerTok,
                Map.of("coachUserId", coachAId), 200);

        // 1. Announcement markRead IDOR blocked (Cardio peer MUST NOT read Fuerza-only announcement!)
        JsonNode deptAnn = call(post("/api/organizations/" + orgId + "/announcements"), ownerTok, Map.of(
                "title", "Secreto Fuerza",
                "content", "Código taquilla 9999",
                "audienceScope", "DEPARTMENT",
                "targetDepartment", "Fuerza",
                "priority", "URGENT"), 201);
        long deptAnnId = deptAnn.get("id").asLong();
        call(post("/api/organizations/" + orgId + "/announcements/" + deptAnnId + "/read"), peerTok, null, 403);
        call(post("/api/organizations/" + orgId + "/announcements/" + deptAnnId + "/read"), clientATok, null, 200);

        // 2. AT_RISK announcement MUST NOT leak to loyal active member (joined 20d ago, 4 workouts this month!)
        OrganizationMember clientMember = memberRepository.findByOrganizationIdAndUserId(orgId, clientAId).orElseThrow();
        clientMember.setJoinedAt(LocalDateTime.now().minusDays(20));
        memberRepository.saveAndFlush(clientMember);
        User clientUser = userRepository.findById(clientAId).orElseThrow();
        for (int i = 1; i <= 4; i++) {
            workoutRepository.saveAndFlush(Workout.builder()
                    .user(clientUser)
                    .startedAt(LocalDateTime.now().minusDays(i).minusHours(1))
                    .finishedAt(LocalDateTime.now().minusDays(i))
                    .durationMinutes(45)
                    .totalVolume(4000.0)
                    .isLive(false)
                    .build());
        }
        JsonNode atRiskAnn = call(post("/api/organizations/" + orgId + "/announcements"), ownerTok, Map.of(
                "title", "Solo en riesgo",
                "content", "Te echamos de menos",
                "audienceScope", "AT_RISK",
                "priority", "NORMAL"), 201);
        JsonNode clientAnns = call(get("/api/organizations/" + orgId + "/announcements"), clientATok, null, 200);
        assertThat(clientAnns.toString()).doesNotContain("Solo en riesgo");
        call(post("/api/organizations/" + orgId + "/announcements/" + atRiskAnn.get("id").asLong() + "/read"),
                clientATok, null, 403);

        // 3. Coach B MUST be blocked from consuming Coach A's client's pack (even when pack.coach == null!),
        //    and from sending retention offers / outreach / routines to OWNER or Coach A's client!
        JsonNode pack = call(post("/api/organizations/" + orgId + "/pt-packs"), ownerTok, Map.of(
                "userId", clientAId,
                "packName", "Bono 5 PT",
                "totalCredits", 5,
                "priceEur", 250.0), 201);
        long packId = pack.get("id").asLong();
        PtSessionPack entityPack = ptSessionPackRepository.findById(packId).orElseThrow();
        entityPack.setCoach(null);
        ptSessionPackRepository.saveAndFlush(entityPack);

        call(post("/api/organizations/" + orgId + "/pt-packs/" + packId + "/consume"), coachBTok,
                Map.of("credits", 1), 403);
        call(post("/api/organizations/" + orgId + "/pt-packs/" + packId + "/consume"), coachATok,
                Map.of("credits", 1), 200);

        call(post("/api/organizations/" + orgId + "/retention/members/" + ownerId + "/offer"), coachBTok,
                Map.of("offerType", "EXTENSION_7D", "message", "Hack"), 403);
        call(post("/api/organizations/" + orgId + "/retention/members/" + clientAId + "/offer"), coachBTok,
                Map.of("offerType", "EXTENSION_7D", "message", "Hack"), 403);
        call(post("/api/organizations/" + orgId + "/members/" + ownerId + "/outreach"), coachBTok,
                Map.of("message", "Hack"), 403);
        call(post("/api/organizations/" + orgId + "/members/" + clientAId + "/outreach"), coachBTok,
                Map.of("message", "Hack"), 403);

        // Expired PT pack excluded from OrganizationMember.ptCreditsRemaining on sync
        PtSessionPack expiredPack = ptSessionPackRepository.saveAndFlush(PtSessionPack.builder()
                .organization(entityPack.getOrganization())
                .user(clientUser)
                .packName("Bono Caducado")
                .totalCredits(10)
                .remainingCredits(10)
                .priceEur(300.0)
                .expiresAt(LocalDate.now().minusDays(1))
                .status("ACTIVE")
                .createdAt(LocalDateTime.now().minusDays(30))
                .updatedAt(LocalDateTime.now().minusDays(30))
                .build());
        assertThat(expiredPack.getId()).isNotNull();
        call(post("/api/organizations/" + orgId + "/pt-packs/" + packId + "/consume"), coachATok,
                Map.of("credits", 1), 200);
        // Pack has 3 remaining (5 - 2); expired 10-credit pack MUST NOT be counted!
        assertThat(memberRepository.findByOrganizationIdAndUserId(orgId, clientAId).orElseThrow()
                .getPtCreditsRemaining()).isEqualTo(3);

        // 4. Coaching clearFields reverts today's existing DailyWellnessLog back to user's target!
        call(put("/api/wellness/metrics"), clientATok, Map.of("caloriesTarget", 2200, "proteinTargetG", 140), 200);
        call(put("/api/organizations/" + orgId + "/coaching/clients/" + clientAId + "/goals"), coachATok,
                Map.of("targetCalories", 2950, "targetProteinG", 195), 200);
        assertThat(call(get("/api/wellness/today"), clientATok, null, 200)
                .get("today").get("caloriesTarget").asInt()).isEqualTo(2950);
        call(put("/api/organizations/" + orgId + "/coaching/clients/" + clientAId + "/goals"), coachATok,
                Map.of("clearFields", List.of("targetCalories", "targetProteinG")), 200);
        assertThat(call(get("/api/wellness/today"), clientATok, null, 200)
                .get("today").get("caloriesTarget").asInt()).isEqualTo(2200);

        // 5. GET /retention/playbooks/{triggerType} works & Audit Log typed filters work!
        JsonNode singlePb = call(get("/api/organizations/" + orgId + "/retention/playbooks/INACTIVE_14D"),
                ownerTok, null, 200);
        assertThat(singlePb.get("triggerType").asText()).isEqualTo("INACTIVE_14D");
        JsonNode filteredAudit = call(get("/api/organizations/" + orgId + "/audit-logs")
                .param("action", "PT_PACK_CREATED").param("actorUserId", String.valueOf(ownerId)),
                ownerTok, null, 200);
        assertThat(filteredAudit.get("totalElements").asLong()).isEqualTo(1L);

        // 6. HR Complementary Suppression: 3-dept org {Dirección(0), Ingeniería(6), Producto(5)} keeps Ingeniería VISIBLE
        //    AND steps-only 1-user dept cannot leak via subtraction!
        JsonNode corp = call(post("/api/organizations"), ownerTok, Map.of(
                "name", "Complementary Corp", "orgType", "CORPORATE", "subscriptionTier", "ENTERPRISE"), 201);
        long corpId = corp.get("id").asLong();
        String corpInvite = corp.get("inviteCode").asText();
        for (int i = 0; i < 6; i++) {
            String t = register("cing" + i, "Ing " + i).get("accessToken").asText();
            call(post("/api/organizations/join"), t, Map.of("inviteCode", corpInvite, "department", "Ingeniería"), 200);
            call(put("/api/organizations/" + corpId + "/my-membership"), t,
                    Map.of("department", "Ingeniería", "shareWellnessAggregate", true), 200);
            call(put("/api/wellness/metrics"), t, Map.of("sleepHours", 7.5, "energyLevel", 4, "stressLevel", 2, "steps", 4000), 200);
        }
        for (int i = 0; i < 5; i++) {
            String t = register("cprod" + i, "Prod " + i).get("accessToken").asText();
            call(post("/api/organizations/join"), t, Map.of("inviteCode", corpInvite, "department", "Producto"), 200);
            call(put("/api/organizations/" + corpId + "/my-membership"), t,
                    Map.of("department", "Producto", "shareWellnessAggregate", true), 200);
            call(put("/api/wellness/metrics"), t, Map.of("sleepHours", 7.5, "energyLevel", 4, "stressLevel", 2, "steps", 3000), 200);
        }
        JsonNode hr1 = call(get("/api/organizations/" + corpId + "/hr-dashboard"), ownerTok, null, 200);
        Map<String, JsonNode> hrDepts1 = new HashMap<>();
        hr1.get("departments").forEach(d -> hrDepts1.put(d.get("department").asText(), d));
        assertThat(hrDepts1.get("Ingeniería").get("suppressed").asBoolean()).isFalse();
        assertThat(hrDepts1.get("Producto").get("suppressed").asBoolean()).isTrue();
        assertThat(hrDepts1.get("Producto").get("suppressionReason").asText()).isEqualTo("COMPLEMENTARY_K_ANONYMITY");
        assertThat(hrDepts1.get("Dirección").get("suppressed").asBoolean()).isTrue();

        // Add 1 opted-in user in Legal with steps-only (no wellbeing check-in) -> Producto stays suppressed so Legal's 12,345 steps NEVER leak!
        String legalTok = register("clegal0", "Legal 0").get("accessToken").asText();
        call(post("/api/organizations/join"), legalTok, Map.of("inviteCode", corpInvite, "department", "Legal"), 200);
        call(put("/api/organizations/" + corpId + "/my-membership"), legalTok,
                Map.of("department", "Legal", "shareWellnessAggregate", true), 200);
        call(put("/api/wellness/metrics"), legalTok, Map.of("steps", 12345), 200);
        JsonNode hr2 = call(get("/api/organizations/" + corpId + "/hr-dashboard"), ownerTok, null, 200);
        Map<String, JsonNode> hrDepts2 = new HashMap<>();
        hr2.get("departments").forEach(d -> hrDepts2.put(d.get("department").asText(), d));
        assertThat(hrDepts2.get("Legal").get("suppressed").asBoolean()).isTrue();
        assertThat(hrDepts2.get("Legal").get("totalSteps30d").asLong()).isZero();
        assertThat(hrDepts2.get("Producto").get("suppressed").asBoolean()).isTrue();
        assertThat(hrDepts2.get("Ingeniería").get("suppressed").asBoolean()).isFalse();
    }

    @Test
    void concurrentPtPackConsumeRetentionRedeemAndDailyCronAttribution() throws Exception {
        JsonNode owner = register("conc_owner", "Owner Conc");
        String ownerTok = owner.get("accessToken").asText();

        JsonNode client = register("conc_client", "Client Conc");
        String clientTok = client.get("accessToken").asText();
        long clientId = client.get("userId").asLong();

        JsonNode inactive = register("conc_inactive", "Inactive Member");
        String inactiveTok = inactive.get("accessToken").asText();
        long inactiveId = inactive.get("userId").asLong();

        JsonNode activeWorkoutOnly = register("conc_activew", "Active Workout Only");
        String activeWTok = activeWorkoutOnly.get("accessToken").asText();
        long activeWId = activeWorkoutOnly.get("userId").asLong();

        JsonNode org = call(post("/api/organizations"), ownerTok, Map.of(
                "name", "Concurrency Club V4", "orgType", "GYM", "subscriptionTier", "ENTERPRISE"), 201);
        long orgId = org.get("id").asLong();
        String invite = org.get("inviteCode").asText();

        call(post("/api/organizations/join"), clientTok, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), inactiveTok, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), activeWTok, Map.of("inviteCode", invite), 200);

        // 1. Concurrent PT pack consumption: 8 threads x 1 credit on a 3-credit pack -> strictly 3 succeed, 5 fail, 0 remaining!
        JsonNode pack = call(post("/api/organizations/" + orgId + "/pt-packs"), ownerTok, Map.of(
                "userId", clientId, "packName", "Bono 3 Conc", "totalCredits", 3, "priceEur", 150.0), 201);
        long packId = pack.get("id").asLong();

        ExecutorService pool = Executors.newFixedThreadPool(8);
        try {
            CountDownLatch startGate = new CountDownLatch(1);
            AtomicInteger okCount = new AtomicInteger();
            AtomicInteger failCount = new AtomicInteger();
            List<Future<?>> futures = new ArrayList<>();
            for (int i = 0; i < 8; i++) {
                futures.add(pool.submit(() -> {
                    try {
                        startGate.await();
                        int status = mvc.perform(post("/api/organizations/" + orgId + "/pt-packs/" + packId + "/consume")
                                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + ownerTok)
                                        .contentType(MediaType.APPLICATION_JSON)
                                        .content("{\"credits\":1}"))
                                .andReturn().getResponse().getStatus();
                        if (status == 200) okCount.incrementAndGet();
                        else if (status == 400 || status == 409) failCount.incrementAndGet();
                    } catch (Exception ignored) {
                        failCount.incrementAndGet();
                    }
                }));
            }
            startGate.countDown();
            for (Future<?> f : futures) f.get(15, TimeUnit.SECONDS);

            assertThat(okCount.get()).isEqualTo(3);
            assertThat(failCount.get()).isEqualTo(5);
            PtSessionPack finalPack = ptSessionPackRepository.findById(packId).orElseThrow();
            assertThat(finalPack.getRemainingCredits()).isZero();
            assertThat(finalPack.getStatus()).isEqualTo("DEPLETED");
            assertThat(memberRepository.findByOrganizationIdAndUserId(orgId, clientId).orElseThrow()
                    .getPtCreditsRemaining()).isZero();

            // 2. Concurrent EXTENSION_7D win-back offer redeem: 6 threads -> strictly 1 succeeds, renewalDate += 7d ONCE!
            LocalDate baseRenewal = LocalDate.now().plusDays(10);
            call(put("/api/organizations/" + orgId + "/members/" + clientId), ownerTok,
                    Map.of("renewalDate", baseRenewal.toString()), 200);
            JsonNode offer = call(post("/api/organizations/" + orgId + "/retention/members/" + clientId + "/offer"),
                    ownerTok, Map.of("offerType", "EXTENSION_7D", "message", "+7d para ti"), 201);
            String code = offer.get("offerCode").asText();

            CountDownLatch redeemGate = new CountDownLatch(1);
            AtomicInteger redeemOk = new AtomicInteger();
            AtomicInteger redeemFail = new AtomicInteger();
            List<Future<?>> redeemFutures = new ArrayList<>();
            for (int i = 0; i < 6; i++) {
                redeemFutures.add(pool.submit(() -> {
                    try {
                        redeemGate.await();
                        int status = mvc.perform(post("/api/organizations/" + orgId + "/retention/offers/" + code + "/redeem")
                                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + clientTok))
                                .andReturn().getResponse().getStatus();
                        if (status == 200) redeemOk.incrementAndGet();
                        else if (status == 400 || status == 409) redeemFail.incrementAndGet();
                    } catch (Exception ignored) {
                        redeemFail.incrementAndGet();
                    }
                }));
            }
            redeemGate.countDown();
            for (Future<?> f : redeemFutures) f.get(15, TimeUnit.SECONDS);

            assertThat(redeemOk.get()).isEqualTo(1);
            assertThat(redeemFail.get()).isEqualTo(5);
            assertThat(memberRepository.findByOrganizationIdAndUserId(orgId, clientId).orElseThrow()
                    .getRenewalDate()).isEqualTo(baseRenewal.plusDays(7));
        } finally {
            pool.shutdownNow();
        }

        // 3. RetentionService.runDailyPlaybooksAndAttribution() Phase 1 (attribution) + Phase 2 (workout-aware playbook!)
        call(put("/api/organizations/" + orgId + "/retention/playbooks/INACTIVE_14D"), ownerTok, Map.of(
                "name", "Auto 14d", "inactivityDays", 14, "channel", "WINBACK_OFFER",
                "messageTemplate", "Hola {nombre}, vuelve a {club}", "active", true), 200);

        OrganizationMember inactiveM = memberRepository.findByOrganizationIdAndUserId(orgId, inactiveId).orElseThrow();
        inactiveM.setJoinedAt(LocalDateTime.now().minusDays(20));
        memberRepository.saveAndFlush(inactiveM);

        OrganizationMember activeWM = memberRepository.findByOrganizationIdAndUserId(orgId, activeWId).orElseThrow();
        activeWM.setJoinedAt(LocalDateTime.now().minusDays(20));
        memberRepository.saveAndFlush(activeWM);
        workoutRepository.saveAndFlush(Workout.builder()
                .user(userRepository.findById(activeWId).orElseThrow())
                .startedAt(LocalDateTime.now().minusDays(1).minusHours(1))
                .finishedAt(LocalDateTime.now().minusDays(1))
                .durationMinutes(50).totalVolume(3500.0).isLive(false).build());

        retentionService.runDailyPlaybooksAndAttribution();

        // Inactive member receives automated playbook offer; workout-active member is NOT spammed!
        JsonNode summaryAfterPlaybook = call(get("/api/organizations/" + orgId + "/retention/summary"), ownerTok, null, 200);
        List<Long> targetedIds = new ArrayList<>();
        summaryAfterPlaybook.get("recentInterventions").forEach(n -> targetedIds.add(n.get("userId").asLong()));
        assertThat(targetedIds).contains(inactiveId).doesNotContain(activeWId);

        // Inactive member returns & finishes a workout -> next daily attribution run marks intervention RESCUED!
        workoutRepository.saveAndFlush(Workout.builder()
                .user(userRepository.findById(inactiveId).orElseThrow())
                .startedAt(LocalDateTime.now().plusSeconds(1))
                .finishedAt(LocalDateTime.now().plusSeconds(5))
                .durationMinutes(40).totalVolume(2500.0).isLive(false).build());
        retentionService.runDailyPlaybooksAndAttribution();

        JsonNode summaryAfterReturn = call(get("/api/organizations/" + orgId + "/retention/summary"), ownerTok, null, 200);
        assertThat(summaryAfterReturn.get("membersRescued30d").asLong()).isGreaterThanOrEqualTo(2L);
    }

    @Test
    void coachSseErrorNegotiationRealUpstreamSseParsingSpotterNegationAndSocialPrivacy() throws Exception {
        // 1. Coach /messages/stream returns clean JSON 404/400 (NEVER 406!)
        JsonNode u1 = register("sse_u1", "SSE User 1");
        String tok1 = u1.get("accessToken").asText();
        long u1Id = u1.get("userId").asLong();

        JsonNode u2 = register("sse_u2", "SSE User 2");
        String tok2 = u2.get("accessToken").asText();
        long u2Id = u2.get("userId").asLong();

        JsonNode u3 = register("sse_u3", "SSE Outsider");
        String tok3 = u3.get("accessToken").asText();

        call(post("/api/coach/messages/stream"), tok1, Map.of("conversationId", 999999L, "content", "Hola"), 404);
        call(post("/api/coach/messages/stream"), tok1, Map.of("content", "   "), 400);

        // 2. Real upstream HTTP SSE server test for AiChatClient.streamComplete (200 SSE + 429 error)
        Path tempKey = Files.createTempFile("carvigym-sse-key-", ".txt");
        Files.writeString(tempKey, "gsk_test_dummy_key_12345", StandardCharsets.UTF_8);
        HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        AtomicInteger callNum = new AtomicInteger();
        server.createContext("/v1/chat/completions", ex -> {
            int n = callNum.incrementAndGet();
            if (n == 1) {
                byte[] body = ("data: {\"choices\":[{\"delta\":{\"content\":\"Hola \"}}]}\n\n"
                        + "data: {\"choices\":[{\"delta\":{\"content\":\"atleta!\"}}]}\n\n"
                        + "data: [DONE]\n\n").getBytes(StandardCharsets.UTF_8);
                ex.getResponseHeaders().add("Content-Type", "text/event-stream; charset=UTF-8");
                ex.sendResponseHeaders(200, body.length);
                ex.getResponseBody().write(body);
                ex.close();
            } else {
                byte[] err = "{\"error\":\"rate_limited\"}".getBytes(StandardCharsets.UTF_8);
                ex.getResponseHeaders().add("Content-Type", "application/json");
                ex.sendResponseHeaders(429, err.length);
                ex.getResponseBody().write(err);
                ex.close();
            }
        });
        server.start();
        try {
            String baseUrl = "http://127.0.0.1:" + server.getAddress().getPort() + "/v1";
            AiChatClient sseClient = new AiChatClient(baseUrl, "test-model", "test-spotter", tempKey.toString());
            List<String> tokens = new ArrayList<>();
            String assembled = sseClient.streamComplete(
                    List.of(new AiChatClient.ChatMessage("user", "Hola")), 128, tokens::add);
            assertThat(tokens).containsExactly("Hola ", "atleta!");
            assertThat(assembled).isEqualTo("Hola atleta!");

            assertThatThrownBy(() -> sseClient.streamComplete(
                    List.of(new AiChatClient.ChatMessage("user", "Hola")), 128, tokens::add))
                    .isInstanceOf(CoachUnavailableException.class);
        } finally {
            server.stop(0);
            Files.deleteIfExists(tempKey);
        }

        // 3. SpotterLocalCoach negated/preventative pain edge cases (singular & plural!)
        assertThat(SpotterLocalCoach.hasPainSignal("Sin dolor ni molestia en la rodilla")).isFalse();
        assertThat(SpotterLocalCoach.hasPainSignal("No tengo ningún dolor ni pinchazo")).isFalse();
        assertThat(SpotterLocalCoach.hasPainSignal("No siento ninguna molestia")).isFalse();
        assertThat(SpotterLocalCoach.hasPainSignal("Cero dolor, todo bien")).isFalse();
        assertThat(SpotterLocalCoach.hasPainSignal("Tengo molestias fuertes en el hombro")).isTrue();

        // 4. Social Safety: Outsider cannot report private DM or FRIENDS_ONLY post; blocked user cannot view followers!
        JsonNode dm = call(post("/api/chat/messages/" + u2Id), tok1, Map.of("content", "Mensaje privado"), 201);
        long dmId = dm.get("id").asLong();
        call(post("/api/safety/reports"), tok3, Map.of(
                "targetType", "CHAT_MESSAGE", "targetId", dmId, "reason", "SPAM"), 404);
        call(post("/api/safety/reports"), tok2, Map.of(
                "targetType", "CHAT_MESSAGE", "targetId", dmId, "reason", "HARASSMENT"), 201);

        long friendsPostId = call(post("/api/social/posts/text"), tok1, Map.of(
                "postType", "GENERAL", "content", "Solo amigos", "visibility", "FRIENDS_ONLY"), 201)
                .get("id").asLong();
        call(post("/api/safety/reports"), tok3, Map.of(
                "targetType", "POST", "targetId", friendsPostId, "reason", "SPAM"), 404);

        call(post("/api/safety/blocks/" + u2Id), tok1, null, 201);
        call(get("/api/social/" + u1Id + "/followers"), tok2, null, 403);
        call(get("/api/social/" + u1Id + "/following"), tok2, null, 403);

        // 5. PENDING org member MUST NOT bypass coach's allowDmsFrom=NONE, while ACTIVE member CAN!
        call(put("/api/users/me"), tok1, Map.of("allowDmsFrom", "NONE"), 200);
        JsonNode gatedClub = call(post("/api/organizations"), tok1, Map.of(
                "name", "DM Gated Club", "orgType", "GYM", "subscriptionTier", "PRO", "requireJoinApproval", true), 201);
        long gatedOrgId = gatedClub.get("id").asLong();
        call(post("/api/organizations/join"), tok3, Map.of("inviteCode", gatedClub.get("inviteCode").asText()), 200);
        // u3 is PENDING -> MUST get 403 DMing owner u1!
        call(post("/api/chat/messages/" + u1Id), tok3, Map.of("content", "Soy pending"), 403);
        // Approve u3 -> ACTIVE member CAN DM club coach/owner u1!
        call(put("/api/organizations/" + gatedOrgId + "/members/" + u3.get("userId").asLong()), tok1,
                Map.of("membershipStatus", "ACTIVE"), 200);
        call(post("/api/chat/messages/" + u1Id), tok3, Map.of("content", "Ya soy activo"), 201);

        // 6. STOMP verification: check-in routes named CHECK_IN strictly to /staff and anonymous OCCUPANCY_UPDATED to /public,
        //    and PUT /api/chat/messages/{senderId}/read emits READ_RECEIPT to /user/{senderId}/queue/messages!
        org.mockito.Mockito.reset(messagingTemplate);
        call(post("/api/organizations/" + gatedOrgId + "/check-in"), tok3, null, 200);

        ArgumentCaptor<String> destCap = ArgumentCaptor.forClass(String.class);
        ArgumentCaptor<Object> payloadCap = ArgumentCaptor.forClass(Object.class);
        org.mockito.Mockito.verify(messagingTemplate, org.mockito.Mockito.atLeast(2))
                .convertAndSend(destCap.capture(), payloadCap.capture());

        boolean sawStaffCheckIn = false;
        boolean sawPublicAnonOccupancy = false;
        for (int i = 0; i < destCap.getAllValues().size(); i++) {
            String d = destCap.getAllValues().get(i);
            Object p = payloadCap.getAllValues().get(i);
            if (("/topic/org/" + gatedOrgId + "/staff").equals(d) && p instanceof OrgLiveEventDTO ev
                    && "CHECK_IN".equals(ev.getEventType())) {
                sawStaffCheckIn = true;
            }
            if (("/topic/org/" + gatedOrgId + "/public").equals(d) && p instanceof OrgLiveEventDTO ev
                    && "OCCUPANCY_UPDATED".equals(ev.getEventType())) {
                assertThat(ev.getActorUserId()).isNull();
                assertThat(ev.getSummary()).doesNotContain("SSE Outsider");
                sawPublicAnonOccupancy = true;
            }
        }
        assertThat(sawStaffCheckIn).isTrue();
        assertThat(sawPublicAnonOccupancy).isTrue();

        org.mockito.Mockito.reset(messagingTemplate);
        call(put("/api/chat/messages/" + u3.get("userId").asLong() + "/read"), tok1, null, 204);
        ArgumentCaptor<String> userCap = ArgumentCaptor.forClass(String.class);
        ArgumentCaptor<String> queueCap = ArgumentCaptor.forClass(String.class);
        ArgumentCaptor<Object> receiptCap = ArgumentCaptor.forClass(Object.class);
        org.mockito.Mockito.verify(messagingTemplate, org.mockito.Mockito.atLeastOnce())
                .convertAndSendToUser(userCap.capture(), queueCap.capture(), receiptCap.capture());
        assertThat(userCap.getValue()).isEqualTo(String.valueOf(u3.get("userId").asLong()));
        assertThat(queueCap.getValue()).isEqualTo("/queue/messages");
        assertThat(receiptCap.getValue().toString()).contains("READ_RECEIPT");
    }
}
