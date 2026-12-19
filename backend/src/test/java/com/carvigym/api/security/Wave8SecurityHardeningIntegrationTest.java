package com.carvigym.api.security;

import com.carvigym.api.auth.jwt.JwtKeyProvider;
import com.carvigym.api.auth.jwt.JwtProvider;
import com.carvigym.api.config.RateLimitFilter;
import com.carvigym.api.config.SecureFilePermissions;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import io.jsonwebtoken.Claims;
import org.hamcrest.Matchers;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.env.MockEnvironment;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import javax.imageio.ImageIO;
import java.awt.*;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

/**
 * End-to-end Wave 8A security verification suite covering:
 * - Refresh token rotation & stolen-token reuse family revocation
 * - 15m HS256 JWT hardening (iss, aud, jti, ver), /logout immediate jti denylist, /logout-all & /change-password
 * - Password policy (min 8, letter+digit, <=72 UTF-8 bytes) & case-insensitive non-enumerating registration
 * - RateLimitFilter 429 + Retry-After + CORS preservation + untrusted X-Forwarded-For spoofing resistance
 * - HTTP security headers (CSP, X-Frame-Options, Referrer-Policy, Permissions-Policy, COOP, CORP, ETag)
 * - Private FRIENDS_ONLY post photo access control & symlink escape rejection
 * - GDPR Art. 20 export & Art. 17 password-confirmed account erasure (sole-owner 409 block + clean FK cascade)
 * - JwtKeyProvider fail-fast & SecureFilePermissions
 */
@SpringBootTest(properties = {
        "carvigym.coach.key-file=target/no-coach-key.txt",
        "carvigym.rate-limit.enabled=true",
        "upload.dir=target/test-uploads-wave8"
})
@AutoConfigureMockMvc
@ActiveProfiles("h2")
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_EACH_TEST_METHOD)
class Wave8SecurityHardeningIntegrationTest {

    @Autowired private MockMvc mvc;
    @Autowired private ObjectMapper json;
    @Autowired private JwtProvider jwtProvider;
    @Autowired private RateLimitFilter rateLimitFilter;
    @Autowired private JdbcTemplate jdbcTemplate;

    @BeforeEach
    void resetRateLimits() {
        rateLimitFilter.reset();
    }

    private JsonNode call(MockHttpServletRequestBuilder request, String token, Object body, int expectedStatus)
            throws Exception {
        if (token != null) request.header(HttpHeaders.AUTHORIZATION, "Bearer " + token);
        if (body != null) request.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(body));
        String response = mvc.perform(request).andExpect(status().is(expectedStatus))
                .andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8);
        return response.isEmpty() ? null : json.readTree(response);
    }

    private JsonNode register(String username) throws Exception {
        rateLimitFilter.reset();
        return call(post("/api/auth/register"), null, Map.of(
                "username", username,
                "email", username.toLowerCase() + "@sec.test",
                "password", "Secret123!",
                "displayName", username), 201);
    }

    private static byte[] realPngBytes() throws Exception {
        BufferedImage img = new BufferedImage(4, 4, BufferedImage.TYPE_INT_ARGB);
        Graphics2D g = img.createGraphics();
        g.setColor(Color.GREEN);
        g.fillRect(0, 0, 4, 4);
        g.dispose();
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        ImageIO.write(img, "png", out);
        return out.toByteArray();
    }

    @Test
    void refreshRotationAndStolenTokenReuseRevokesEntireFamilyWithoutAffectingOtherDevice() throws Exception {
        JsonNode dev1 = register("rotuser");
        String dev1Refresh1 = dev1.get("refreshToken").asText();
        String dev1Access1 = dev1.get("accessToken").asText();

        // Verify hardened JWT claims: 15 min TTL, iss, aud, jti, ver=0
        Claims accessClaims = jwtProvider.parseClaims(dev1Access1).orElseThrow();
        assertThat(accessClaims.getIssuer()).isEqualTo(JwtProvider.ISSUER);
        assertThat(accessClaims.getAudience()).contains(JwtProvider.AUDIENCE);
        assertThat(accessClaims.getId()).isNotBlank();
        assertThat(jwtProvider.extractTokenVersion(accessClaims)).isZero();
        long ttlSeconds = (accessClaims.getExpiration().getTime() - accessClaims.getIssuedAt().getTime()) / 1000L;
        assertThat(ttlSeconds).isEqualTo(900L);

        // Device 2 logs in -> separate independent family
        String dev2Refresh1 = call(post("/api/auth/login"), null,
                Map.of("username", "ROTUSER", "password", "Secret123!"), 200).get("refreshToken").asText();

        // Legitimate rotation on device 1: R1 -> R2
        JsonNode rotated = call(post("/api/auth/refresh"), null, Map.of("refreshToken", dev1Refresh1), 200);
        String dev1Refresh2 = rotated.get("refreshToken").asText();
        assertThat(dev1Refresh2).isNotEqualTo(dev1Refresh1);

        // Attacker replays stolen R1 -> 401 AND revokes the ENTIRE device-1 family (including R2!)
        call(post("/api/auth/refresh"), null, Map.of("refreshToken", dev1Refresh1), 401);
        call(post("/api/auth/refresh"), null, Map.of("refreshToken", dev1Refresh2), 401);

        // Device 2's independent family MUST still rotate cleanly!
        String dev2Refresh2 = call(post("/api/auth/refresh"), null, Map.of("refreshToken", dev2Refresh1), 200)
                .get("refreshToken").asText();
        assertThat(dev2Refresh2).isNotEqualTo(dev2Refresh1);
    }

    @Test
    void logoutDenylistsAccessTokenAndLogoutAllAndChangePasswordRevokeAllSessions() throws Exception {
        JsonNode dev1 = register("revuser");
        String access1 = dev1.get("accessToken").asText();
        String refresh1 = dev1.get("refreshToken").asText();

        JsonNode dev2 = call(post("/api/auth/login"), null,
                Map.of("username", "revuser", "password", "Secret123!"), 200);
        String access2 = dev2.get("accessToken").asText();
        String refresh2 = dev2.get("refreshToken").asText();

        // Single-device logout with Bearer header immediately denylists access1 AND revokes family1
        mvc.perform(post("/api/auth/logout")
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + access1)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of("refreshToken", refresh1))))
                .andExpect(status().isNoContent());

        call(get("/api/users/me"), access1, null, 401);
        call(post("/api/auth/refresh"), null, Map.of("refreshToken", refresh1), 401);
        // Device 2 is still alive
        call(get("/api/users/me"), access2, null, 200);

        // /logout-all increments tokenVersion and immediately invalidates access2 + refresh2
        call(post("/api/auth/logout-all"), access2, null, 204);
        call(get("/api/users/me"), access2, null, 401);
        call(post("/api/auth/refresh"), null, Map.of("refreshToken", refresh2), 401);

        // Login again and exercise /change-password
        JsonNode dev3 = call(post("/api/auth/login"), null,
                Map.of("username", "revuser", "password", "Secret123!"), 200);
        String access3 = dev3.get("accessToken").asText();
        String refresh3 = dev3.get("refreshToken").asText();

        // Wrong current password -> 401; weak new password -> 400; >72 UTF-8 bytes -> 400; same password -> 400
        call(post("/api/auth/change-password"), access3,
                Map.of("currentPassword", "WrongPass1!", "newPassword", "NewSecret456!"), 401);
        call(post("/api/auth/change-password"), access3,
                Map.of("currentPassword", "Secret123!", "newPassword", "onlyletters"), 400);
        call(post("/api/auth/change-password"), access3,
                Map.of("currentPassword", "Secret123!", "newPassword", "A1" + "é".repeat(40)), 400);
        call(post("/api/auth/change-password"), access3,
                Map.of("currentPassword", "Secret123!", "newPassword", "Secret123!"), 400);

        // Valid change-password -> 204, old access & refresh tokens immediately rejected!
        call(post("/api/auth/change-password"), access3,
                Map.of("currentPassword", "Secret123!", "newPassword", "NewSecret456!"), 204);
        call(get("/api/users/me"), access3, null, 401);
        call(post("/api/auth/refresh"), null, Map.of("refreshToken", refresh3), 401);

        // Old password fails; new password succeeds
        call(post("/api/auth/login"), null, Map.of("username", "revuser", "password", "Secret123!"), 401);
        JsonNode afterChange = call(post("/api/auth/login"), null,
                Map.of("username", "revuser", "password", "NewSecret456!"), 200);
        assertThat(afterChange.get("accessToken").asText()).isNotBlank();
    }

    @Test
    void caseInsensitiveUsernameAndNonEnumeratingRegistrationConflictAndPasswordPolicy() throws Exception {
        register("MixedCaseUser");

        // Duplicate differing only by case -> 400 with unified message
        JsonNode dupUser = call(post("/api/auth/register"), null, Map.of(
                "username", "mixedcaseuser",
                "email", "other@sec.test",
                "password", "Secret123!"), 400);
        rateLimitFilter.reset();
        // Duplicate email -> SAME unified non-enumerating error message
        JsonNode dupEmail = call(post("/api/auth/register"), null, Map.of(
                "username", "brandnewuser",
                "email", "mixedcaseuser@sec.test",
                "password", "Secret123!"), 400);
        assertThat(dupUser.get("error").asText()).isEqualTo(dupEmail.get("error").asText());

        // Weak password (short / no digit / >72 UTF-8 bytes) rejected
        rateLimitFilter.reset();
        call(post("/api/auth/register"), null, Map.of(
                "username", "weak1", "email", "weak1@sec.test", "password", "Ab1"), 400);
        call(post("/api/auth/register"), null, Map.of(
                "username", "weak2", "email", "weak2@sec.test", "password", "NoDigitsHere"), 400);
        call(post("/api/auth/register"), null, Map.of(
                "username", "weak3", "email", "weak3@sec.test", "password", "A1" + "ñ".repeat(40)), 400);

        // Unicode-letter password (8 chars, <=72 bytes, letter+digit) accepted
        rateLimitFilter.reset();
        call(post("/api/auth/register"), null, Map.of(
                "username", "unipass", "email", "unipass@sec.test", "password", "ñññññññ1"), 201);

        // BCrypt 72-byte silent-truncation guard: registering exact 72-byte password must reject 72+suffix login!
        rateLimitFilter.reset();
        String exact72 = "A1" + "x".repeat(70);
        call(post("/api/auth/register"), null, Map.of(
                "username", "exact72user", "email", "exact72@sec.test", "password", exact72), 201);
        call(post("/api/auth/login"), null, Map.of(
                "username", "exact72user", "password", exact72), 200);
        call(post("/api/auth/login"), null, Map.of(
                "username", "exact72user", "password", exact72 + "EXTRA_SUFFIX"), 401);
    }

    @Test
    void rateLimitReturns429WithRetryAfterAndCorsHeadersAndIgnoresSpoofedXff() throws Exception {
        register("ratetarget");
        rateLimitFilter.reset();

        // Exhaust /api/auth/register burst (3/min) while spoofing different X-Forwarded-For values:
        // untrusted remote IP MUST still be bucketed together and hit 429 on 4th attempt!
        for (int i = 1; i <= 3; i++) {
            mvc.perform(post("/api/auth/register")
                            .header("Origin", "http://localhost:5173")
                            .header("X-Forwarded-For", "198.51.100." + i)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(json.writeValueAsString(Map.of(
                                    "username", "rluser" + i,
                                    "email", "rluser" + i + "@sec.test",
                                    "password", "Secret123!"))))
                    .andExpect(status().isCreated());
        }

        mvc.perform(post("/api/auth/register")
                        .header("Origin", "http://localhost:5173")
                        .header("X-Forwarded-For", "203.0.113.99")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of(
                                "username", "rluser4",
                                "email", "rluser4@sec.test",
                                "password", "Secret123!"))))
                .andExpect(status().isTooManyRequests())
                .andExpect(header().exists(HttpHeaders.RETRY_AFTER))
                .andExpect(header().string("Access-Control-Allow-Origin", "http://localhost:5173"))
                .andExpect(jsonPath("$.status").value(429))
                .andExpect(jsonPath("$.retryAfterSeconds").isNumber());

        // Also test composite (IP, identifier) progressive lockout on /api/auth/login (5 failures -> 429)
        rateLimitFilter.reset();
        for (int i = 0; i < 5; i++) {
            call(post("/api/auth/login"), null,
                    Map.of("username", "ratetarget", "password", "WrongPass99!"), 401);
        }
        mvc.perform(post("/api/auth/login")
                        .header("Origin", "http://localhost:5173")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of("username", "ratetarget", "password", "Secret123!"))))
                .andExpect(status().isTooManyRequests())
                .andExpect(header().exists(HttpHeaders.RETRY_AFTER))
                .andExpect(header().string("Access-Control-Allow-Origin", "http://localhost:5173"));

        // Also verify path normalization prevents /api/auth/login/ or ;matrix bypasses
        rateLimitFilter.reset();
        assertThat(RateLimitFilter.normalizePath("/api/auth/login;jsessionid=1")).isEqualTo("/api/auth/login");
        assertThat(RateLimitFilter.normalizePath("//api/auth/login/")).isEqualTo("/api/auth/login");
        for (int i = 0; i < 10; i++) {
            String variant = (i % 2 == 0) ? "/api/auth/login" : "/api/auth/login/";
            mvc.perform(post(variant)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(json.writeValueAsString(Map.of("username", "other" + i, "password", "WrongPass99!"))))
                    .andExpect(status().isUnauthorized());
        }
        mvc.perform(post("/api/auth/login")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of("username", "other11", "password", "WrongPass99!"))))
                .andExpect(status().isTooManyRequests())
                .andExpect(header().exists(HttpHeaders.RETRY_AFTER));
    }

    @Test
    void securityHeadersHealthEndpointPrivatePostPhotosAndSymlinkProtectionWork(@TempDir Path outsideDir) throws Exception {
        // 1. Health endpoint v4.0.0 + instanceId + strict HTTP security headers
        MvcResult healthRes = mvc.perform(get("/api/health"))
                .andExpect(status().isOk())
                .andExpect(header().string("X-Frame-Options", "DENY"))
                .andExpect(header().string("X-Content-Type-Options", "nosniff"))
                .andExpect(header().string("Referrer-Policy", "no-referrer"))
                .andExpect(header().string("Cross-Origin-Opener-Policy", "same-origin"))
                .andExpect(header().string("Cross-Origin-Resource-Policy", "same-origin"))
                .andExpect(header().string("Content-Security-Policy",
                        "default-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"))
                .andReturn();
        JsonNode healthJson = json.readTree(healthRes.getResponse().getContentAsString());
        assertThat(healthJson.get("status").asText()).isEqualTo("UP");
        assertThat(healthJson.get("service").asText()).isEqualTo("carvigym");
        assertThat(healthJson.get("version").asText()).isEqualTo("4.0.0");
        assertThat(UUID.fromString(healthJson.get("instanceId").asText())).isNotNull();

        // 2. Private FRIENDS_ONLY post photo access control
        JsonNode author = register("photoauthor");
        JsonNode friend = register("photofriend");
        JsonNode stranger = register("photostranger");
        String authorToken = author.get("accessToken").asText();
        String friendToken = friend.get("accessToken").asText();
        String strangerToken = stranger.get("accessToken").asText();
        long authorId = author.get("userId").asLong();

        // Make author & friend real friends
        call(post("/api/friends/request/" + authorId), friendToken, null, 201);
        long reqId = call(get("/api/friends/requests"), authorToken, null, 200).get(0).get("id").asLong();
        call(post("/api/friends/requests/" + reqId + "/accept"), authorToken, null, 204);

        // Author creates FRIENDS_ONLY post with real PNG image
        MockMultipartFile postData = new MockMultipartFile("data", "", MediaType.APPLICATION_JSON_VALUE,
                json.writeValueAsBytes(Map.of(
                        "content", "Foto privada de progreso",
                        "postType", "GENERAL",
                        "visibility", "FRIENDS_ONLY")));
        MockMultipartFile postImage = new MockMultipartFile("image", "private.png", "image/png", realPngBytes());
        String postResp = mvc.perform(multipart("/api/social/posts")
                        .file(postData)
                        .file(postImage)
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + authorToken))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8);
        String imageUrl = json.readTree(postResp).get("imageUrl").asText();
        assertThat(imageUrl).startsWith("/uploads/posts/");

        // Anonymous & non-friend stranger MUST receive 403 Forbidden WITH strict CSP & Cache-Control: no-store!
        mvc.perform(get(imageUrl))
                .andExpect(status().isForbidden())
                .andExpect(header().exists("Content-Security-Policy"))
                .andExpect(header().string(HttpHeaders.CACHE_CONTROL, Matchers.containsString("no-store")));
        mvc.perform(get(imageUrl).header(HttpHeaders.AUTHORIZATION, "Bearer " + strangerToken))
                .andExpect(status().isForbidden());

        // Case-insensitive NTFS/APFS bypass attempt (UPPERCASE UUID) MUST NEVER bypass FRIENDS_ONLY privacy!
        String filenamePart = imageUrl.substring("/uploads/posts/".length());
        String upperUrl = "/uploads/posts/" + filenamePart.substring(0, filenamePart.lastIndexOf('.')).toUpperCase()
                + filenamePart.substring(filenamePart.lastIndexOf('.'));
        mvc.perform(get(upperUrl))
                .andExpect(status().isNotFound())
                .andExpect(header().exists("Content-Security-Policy"));

        // Author & friend MUST receive 200 OK with Cache-Control: private, no-store + sandbox CSP
        mvc.perform(get(imageUrl).header(HttpHeaders.AUTHORIZATION, "Bearer " + authorToken))
                .andExpect(status().isOk())
                .andExpect(header().string("Content-Security-Policy", "default-src 'none'; sandbox"))
                .andExpect(header().string("Cross-Origin-Resource-Policy", "cross-origin"))
                .andExpect(header().string("Cache-Control", org.hamcrest.Matchers.containsString("no-store")));
        mvc.perform(get(imageUrl).header(HttpHeaders.AUTHORIZATION, "Bearer " + friendToken))
                .andExpect(status().isOk())
                .andExpect(header().string("Cache-Control", org.hamcrest.Matchers.containsString("no-store")));

        // Public avatar serves with immutable Cache-Control + ETag + 304 Not Modified
        MockMultipartFile avatar = new MockMultipartFile("file", "ava.png", "image/png", realPngBytes());
        String avaResp = mvc.perform(multipart("/api/users/me/avatar").file(avatar)
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + authorToken))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8);
        String avatarUrl = json.readTree(avaResp).get("profileImageUrl").asText();
        MvcResult avaGet = mvc.perform(get(avatarUrl))
                .andExpect(status().isOk())
                .andExpect(header().string("Content-Security-Policy", "default-src 'none'; sandbox"))
                .andExpect(header().string("Cross-Origin-Resource-Policy", "cross-origin"))
                .andExpect(header().string("Cache-Control", org.hamcrest.Matchers.containsString("immutable")))
                .andExpect(header().exists(HttpHeaders.ETAG))
                .andReturn();
        String etag = avaGet.getResponse().getHeader(HttpHeaders.ETAG);
        mvc.perform(get(avatarUrl).header(HttpHeaders.IF_NONE_MATCH, etag))
                .andExpect(status().isNotModified());

        // Symlink escape inside uploads/avatars pointing outside uploads root MUST be blocked (404)
        Path secretOutside = outsideDir.resolve("host-secret.txt");
        Files.writeString(secretOutside, "TOP_SECRET_DATA");
        Path avatarsDir = Path.of("target/test-uploads-wave8/avatars").toAbsolutePath().normalize();
        Files.createDirectories(avatarsDir);
        Path symlinkPath = avatarsDir.resolve(UUID.randomUUID() + ".png");
        try {
            Files.createSymbolicLink(symlinkPath, secretOutside);
            mvc.perform(get("/uploads/avatars/" + symlinkPath.getFileName()))
                    .andExpect(status().isNotFound());
        } catch (UnsupportedOperationException | java.nio.file.FileSystemException ignored) {
            // Windows without Developer Mode / SeCreateSymbolicLinkPrivilege skips symlink creation cleanly
        } finally {
            Files.deleteIfExists(symlinkPath);
        }
    }

    @Test
    void gdprExportReturnsFullUserDataWithoutLeakingOthersAndDeleteCascadesCleanlyWithSoleOwnerGuard() throws Exception {
        JsonNode owner = register("gdprdel");
        JsonNode peer = register("gdprpeer");
        String ownerToken = owner.get("accessToken").asText();
        String peerToken = peer.get("accessToken").asText();
        long ownerId = owner.get("userId").asLong();
        long peerId = peer.get("userId").asLong();

        // Populate rich relational data across ALL major tables for gdprdel!
        call(put("/api/users/me"), ownerToken, Map.of(
                "displayName", "GDPR Athlete",
                "profileVisibility", "FRIENDS_ONLY",
                "allowDmsFrom", "FRIENDS_ONLY",
                "avatarMorphology", "POWER",
                "customCaloriesTarget", 2700), 200);

        MockMultipartFile avatar = new MockMultipartFile("file", "me.png", "image/png", realPngBytes());
        String avatarUrl = json.readTree(mvc.perform(multipart("/api/users/me/avatar").file(avatar)
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + ownerToken))
                .andExpect(status().isOk()).andReturn().getResponse().getContentAsString()).get("profileImageUrl").asText();
        Path avatarPath = Path.of("target/test-uploads-wave8").resolve(avatarUrl.substring("/uploads/".length()));
        assertThat(Files.exists(avatarPath)).isTrue();

        long benchId = call(get("/api/exercises").param("muscleGroup", "CHEST"), ownerToken, null, 200)
                .get(0).get("id").asLong();
        long routineId = call(post("/api/routines"), ownerToken, Map.of(
                "name", "Rutina GDPR", "description", "Test", "isPublic", false,
                "exercises", List.of(Map.of("exerciseId", benchId, "targetSets", 3, "targetReps", "8",
                        "restSeconds", 90, "supersetGroup", "A"))), 201)
                .get("id").asLong();
        long workoutId = call(post("/api/workouts"), ownerToken, Map.of("routineId", routineId), 201).get("id").asLong();
        call(post("/api/workouts/" + workoutId + "/sets"), ownerToken,
                Map.of("exerciseId", benchId, "weight", 40.0, "reps", 8, "setType", "WARMUP"), 201);
        call(post("/api/workouts/" + workoutId + "/sets"), ownerToken,
                Map.of("exerciseId", benchId, "weight", 100.0, "reps", 5, "rpe", 8.5,
                        "supersetGroup", "A", "notes", "Con pausa", "formScore", 90,
                        "avgVelocity", 0.6, "formFeedback", "Estable"), 201);
        call(put("/api/workouts/" + workoutId + "/finish"), ownerToken, Map.of("notes", "Hecho"), 200);

        call(put("/api/wellness/metrics"), ownerToken, Map.of("sleepHours", 8.0, "bodyWeightKg", 79.5), 200);
        call(post("/api/wellness/measurements"), ownerToken, Map.of("weightKg", 79.5, "chestCm", 104.0), 200);
        call(post("/api/programs/generate"), ownerToken, Map.of(
                "name", "Meso GDPR", "goal", "STRENGTH", "durationWeeks", 4, "daysPerWeek", 3), 201);

        // Post with photo + peer likes/comments + chat + follow + friend request
        MockMultipartFile gdprPostData = new MockMultipartFile("data", "", MediaType.APPLICATION_JSON_VALUE,
                json.writeValueAsBytes(Map.of(
                        "content", "Mi post GDPR",
                        "postType", "GENERAL",
                        "visibility", "PUBLIC")));
        MockMultipartFile postPhoto = new MockMultipartFile("image", "post.png", "image/png", realPngBytes());
        JsonNode createdPost = json.readTree(mvc.perform(multipart("/api/social/posts")
                        .file(gdprPostData)
                        .file(postPhoto)
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + ownerToken))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8));
        long postId = createdPost.get("id").asLong();
        String postPhotoUrl = createdPost.get("imageUrl").asText();
        Path postPhotoPath = Path.of("target/test-uploads-wave8").resolve(postPhotoUrl.substring("/uploads/".length()));
        assertThat(Files.exists(postPhotoPath)).isTrue();

        call(post("/api/social/posts/" + postId + "/like"), peerToken, null, 204);
        call(post("/api/social/posts/" + postId + "/comments"), peerToken, Map.of("content", "Buena!"), 201);
        call(post("/api/social/follow/" + peerId), ownerToken, null, 204);
        call(post("/api/chat/messages/" + peerId), ownerToken, Map.of("content", "Hola peer"), 201);
        // allowDmsFrom = FRIENDS_ONLY blocks non-friend strangers from DMing owner until they share a club/coach or become friends
        call(post("/api/chat/messages/" + ownerId), peerToken, Map.of("content", "Hola owner"), 403);

        // Organization with peer member -> sole OWNER deletion MUST be blocked with 409 Conflict!
        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Club GDPR", "orgType", "GYM", "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        call(post("/api/organizations/join"), peerToken, Map.of("inviteCode", org.get("inviteCode").asText()), 200);
        // Once peer joins owner's club, member -> active club owner/coach DM is permitted
        call(post("/api/chat/messages/" + ownerId), peerToken, Map.of("content", "Hola owner"), 201);

        // 1. GDPR Art. 20 Export
        MvcResult exportRes = mvc.perform(get("/api/users/me/export")
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + ownerToken))
                .andExpect(status().isOk())
                .andExpect(header().string(HttpHeaders.CACHE_CONTROL, Matchers.containsString("no-store")))
                .andReturn();
        String exportRaw = exportRes.getResponse().getContentAsString(StandardCharsets.UTF_8);
        JsonNode exportJson = json.readTree(exportRaw);

        assertThat(exportJson.get("schemaVersion").asText()).isEqualTo("4.0.0");
        assertThat(exportJson.get("profile").get("username").asText()).isEqualTo("gdprdel");
        assertThat(exportJson.get("profile").get("avatarMorphology").asText()).isEqualTo("POWER");
        assertThat(exportJson.get("profile").has("passwordHash")).isFalse();
        assertThat(exportRaw).doesNotContain("gdprpeer@sec.test");
        assertThat(exportJson.get("workouts").size()).isEqualTo(1);
        JsonNode sets = exportJson.at("/workouts/0/sets");
        assertThat(sets.size()).isEqualTo(2);
        assertThat(sets.get(0).get("setType").asText()).isEqualTo("WARMUP");
        JsonNode working = sets.get(1);
        assertThat(working.get("rpe").asDouble()).isEqualTo(8.5);
        assertThat(working.get("supersetGroup").asText()).isEqualTo("A");
        assertThat(working.get("notes").asText()).isEqualTo("Con pausa");
        assertThat(working.get("formScore").asInt()).isEqualTo(90);
        assertThat(working.get("verified").asBoolean()).isTrue();
        assertThat(working.get("avgVelocity").asDouble()).isEqualTo(0.6);
        assertThat(working.get("formFeedback").asText()).isEqualTo("Estable");
        assertThat(exportJson.get("routines").size()).isGreaterThanOrEqualTo(1);
        JsonNode exportedRoutine = null;
        for (JsonNode r : exportJson.get("routines")) {
            if ("Rutina GDPR".equals(r.path("name").asText())) { exportedRoutine = r; break; }
        }
        assertThat(exportedRoutine).as("Rutina GDPR exportada").isNotNull();
        assertThat(exportedRoutine.at("/exercises/0/supersetGroup").asText()).isEqualTo("A");
        assertThat(exportJson.get("wellnessLogs").size()).isEqualTo(1);
        assertThat(exportJson.get("bodyMeasurements").size()).isEqualTo(1);
        assertThat(exportJson.get("trainingPrograms").size()).isEqualTo(1);
        assertThat(exportJson.get("social").get("posts").size()).isEqualTo(1);
        assertThat(exportJson.get("organizations").size()).isEqualTo(1);
        assertThat(exportJson.get("chatMessages").size()).isEqualTo(2);

        // 2. GDPR Art. 17 Delete guards
        // Wrong password -> 401
        call(delete("/api/users/me"), ownerToken, Map.of("password", "WrongPass1!"), 401);
        // Sole OWNER of multi-member org -> 409 Conflict
        call(delete("/api/users/me"), ownerToken, Map.of("password", "Secret123!"), 409);

        // Peer leaves org -> now owner is solo member -> DELETE /api/users/me cascades cleanly across ALL tables -> 204!
        call(delete("/api/organizations/" + orgId + "/leave"), peerToken, null, 204);
        call(delete("/api/users/me"), ownerToken, Map.of("password", "Secret123!"), 204);

        // Verify uploaded files were removed, old token is 401, login is 401, and peer's account is completely intact!
        assertThat(Files.exists(avatarPath)).isFalse();
        assertThat(Files.exists(postPhotoPath)).isFalse();
        call(get("/api/users/me"), ownerToken, null, 401);
        rateLimitFilter.reset();
        call(post("/api/auth/login"), null, Map.of("username", "gdprdel", "password", "Secret123!"), 401);
        assertThat(call(get("/api/users/me"), peerToken, null, 200).get("username").asText()).isEqualTo("gdprpeer");
    }

    @Test
    void jwtKeyProviderFailsFastOutsideDevProfilesAndSecureFilePermissionsRestrictsFiles(@TempDir Path tempDir) throws Exception {
        MockEnvironment prodEnv = new MockEnvironment();
        prodEnv.setActiveProfiles("prod");
        assertThatThrownBy(() -> new JwtKeyProvider("", prodEnv))
                .isInstanceOf(IllegalStateException.class);
        assertThatThrownBy(() -> new JwtKeyProvider("short-secret", prodEnv))
                .isInstanceOf(IllegalStateException.class);
        assertThatThrownBy(() -> new JwtKeyProvider("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", prodEnv))
                .isInstanceOf(IllegalStateException.class);

        JwtKeyProvider strong = new JwtKeyProvider("CarviGym_Prod_Secret_Key_9f8e7d6c5b4a3210_XYZ!", prodEnv);
        assertThat(strong.key()).isNotNull();

        Path secretFile = tempDir.resolve("nested/secret.key");
        SecureFilePermissions.writeRestrictedAtomically(secretFile, "super-secret-token");
        assertThat(Files.readString(secretFile)).isEqualTo("super-secret-token");

        // CorsConfig rejects '*' and scheme wildcards like 'https://*' outside local/h2/test
        assertThatThrownBy(() -> new com.carvigym.api.config.CorsConfig(List.of("*"), prodEnv))
                .isInstanceOf(IllegalStateException.class);
        assertThatThrownBy(() -> new com.carvigym.api.config.CorsConfig(List.of("https://*"), prodEnv))
                .isInstanceOf(IllegalStateException.class);

        // ClientIpResolver ignores spoofed X-Forwarded-For by default and honors trusted proxy CIDR when configured
        com.carvigym.api.config.ClientIpResolver untrusted = new com.carvigym.api.config.ClientIpResolver(List.of());
        org.springframework.mock.web.MockHttpServletRequest spoofReq = new org.springframework.mock.web.MockHttpServletRequest();
        spoofReq.setRemoteAddr("198.51.100.10");
        spoofReq.addHeader("X-Forwarded-For", "1.2.3.4");
        assertThat(untrusted.resolve(spoofReq)).isEqualTo("198.51.100.10");

        com.carvigym.api.config.ClientIpResolver trustedProxy = new com.carvigym.api.config.ClientIpResolver(List.of("10.0.0.0/8"));
        org.springframework.mock.web.MockHttpServletRequest proxyReq = new org.springframework.mock.web.MockHttpServletRequest();
        proxyReq.setRemoteAddr("10.0.0.5");
        proxyReq.addHeader("X-Forwarded-For", "203.0.113.7, 10.0.0.2");
        assertThat(trustedProxy.resolve(proxyReq)).isEqualTo("203.0.113.7");

        // WebSocketSessionRegistry enforces max 5 sessions/user & closes revoked/expired sessions with 4401
        com.carvigym.api.auth.jwt.TokenRevocationService revSvc = new com.carvigym.api.auth.jwt.TokenRevocationService();
        com.carvigym.api.config.WebSocketSessionRegistry wsReg = new com.carvigym.api.config.WebSocketSessionRegistry(revSvc);
        java.util.List<org.springframework.web.socket.WebSocketSession> mocks = new java.util.ArrayList<>();
        for (int i = 0; i < 6; i++) {
            org.springframework.web.socket.WebSocketSession s = org.mockito.Mockito.mock(org.springframework.web.socket.WebSocketSession.class);
            org.mockito.Mockito.when(s.getId()).thenReturn("ws-" + i);
            org.mockito.Mockito.when(s.isOpen()).thenReturn(true);
            mocks.add(s);
            wsReg.registerTransportSession(s);
            wsReg.bindAuthenticatedSession("ws-" + i, 77L, java.time.Instant.now().plusSeconds(600), "jti-" + i, 0);
        }
        // 6th session evicts the oldest (ws-0) with 4401!
        org.mockito.Mockito.verify(mocks.get(0)).close(com.carvigym.api.config.WebSocketSessionRegistry.CLOSE_SESSION_LIMIT);
        // Revoking jti-1 and sweeping closes ws-1 with 4401!
        revSvc.revoke("jti-1", java.time.Instant.now().plusSeconds(600));
        wsReg.sweepExpiredSessions();
        org.mockito.Mockito.verify(mocks.get(1)).close(com.carvigym.api.config.WebSocketSessionRegistry.CLOSE_UNAUTHORIZED);
        // closeUserSessions closes remaining open sessions with 4401!
        wsReg.closeUserSessions(77L);
        org.mockito.Mockito.verify(mocks.get(5)).close(com.carvigym.api.config.WebSocketSessionRegistry.CLOSE_UNAUTHORIZED);

        // InternalShutdownController: rejects proxied requests, non-loopback IPs, missing & wrong tokens
        org.springframework.context.ConfigurableApplicationContext mockCtx =
                org.mockito.Mockito.mock(org.springframework.context.ConfigurableApplicationContext.class);
        com.carvigym.api.config.InternalShutdownController shutdownCtrl =
                new com.carvigym.api.config.InternalShutdownController(mockCtx, untrusted);
        org.springframework.test.util.ReflectionTestUtils.setField(shutdownCtrl, "configuredToken", "s3cr3t-shUtD0wn-tok");

        org.springframework.mock.web.MockHttpServletRequest proxiedShutdown = new org.springframework.mock.web.MockHttpServletRequest();
        proxiedShutdown.setRemoteAddr("127.0.0.1");
        proxiedShutdown.addHeader("X-Forwarded-For", "127.0.0.1");
        assertThat(shutdownCtrl.shutdown(proxiedShutdown, "s3cr3t-shUtD0wn-tok").getStatusCode().value()).isEqualTo(403);

        org.springframework.mock.web.MockHttpServletRequest remoteShutdown = new org.springframework.mock.web.MockHttpServletRequest();
        remoteShutdown.setRemoteAddr("192.168.1.55");
        assertThat(shutdownCtrl.shutdown(remoteShutdown, "s3cr3t-shUtD0wn-tok").getStatusCode().value()).isEqualTo(403);

        org.springframework.mock.web.MockHttpServletRequest loopbackShutdown = new org.springframework.mock.web.MockHttpServletRequest();
        loopbackShutdown.setRemoteAddr("127.0.0.1");
        assertThat(shutdownCtrl.shutdown(loopbackShutdown, "wrong-token").getStatusCode().value()).isEqualTo(403);
        assertThat(shutdownCtrl.shutdown(loopbackShutdown, null).getStatusCode().value()).isEqualTo(403);
    }

    @Test
    void gdprDeleteCascadesCleanlyAcrossAllV11TablesCoOwnerTransferAndCrossUserPostCounters() throws Exception {
        JsonNode owner = register("v11owner");
        JsonNode coOwner = register("v11coown");
        String ownerToken = owner.get("accessToken").asText();
        String coOwnerToken = coOwner.get("accessToken").asText();
        long ownerId = owner.get("userId").asLong();
        long coOwnerId = coOwner.get("userId").asLong();

        // Create organization & promote coOwner to OWNER so owner can delete cleanly with automatic ownership transfer
        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Club V11 Cascade", "orgType", "GYM", "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        call(post("/api/organizations/join"), coOwnerToken, Map.of("inviteCode", org.get("inviteCode").asText()), 200);
        jdbcTemplate.update(
                "UPDATE organization_members SET role = 'OWNER', membership_status = 'ACTIVE' WHERE organization_id = ? AND user_id = ?",
                orgId, coOwnerId);

        // Create a gym class created by owner, plus a club announcement authored by owner and read by coOwner
        jdbcTemplate.update(
                "INSERT INTO gym_classes (organization_id, title, category, coach_name, start_time, created_by_user_id, created_at) " +
                        "VALUES (?, 'HIIT Pro', 'HIIT', 'Owner', CURRENT_TIMESTAMP, ?, CURRENT_TIMESTAMP)",
                orgId, ownerId);
        jdbcTemplate.update(
                "INSERT INTO club_announcements (organization_id, author_id, target_coach_user_id, title, content, created_at) " +
                        "VALUES (?, ?, ?, 'Aviso', 'Contenido', CURRENT_TIMESTAMP)",
                orgId, ownerId, ownerId);
        Long annId = jdbcTemplate.queryForObject("SELECT MAX(id) FROM club_announcements", Long.class);
        jdbcTemplate.update(
                "INSERT INTO club_announcement_reads (announcement_id, user_id, read_at) VALUES (?, ?, CURRENT_TIMESTAMP)",
                annId, coOwnerId);

        // Seed EVERY V11 table referencing ownerId!
        jdbcTemplate.update("INSERT INTO content_reports (reporter_id, target_type, target_id, reason, created_at) " +
                "VALUES (?, 'POST', 1, 'SPAM', CURRENT_TIMESTAMP)", ownerId);
        jdbcTemplate.update("INSERT INTO meal_presets (user_id, name, calories, created_at) VALUES (?, 'Batido', 350, CURRENT_TIMESTAMP)",
                ownerId);
        jdbcTemplate.update("INSERT INTO organization_audit_logs (organization_id, actor_user_id, action, summary, created_at) " +
                "VALUES (?, ?, 'TEST', 'Audit', CURRENT_TIMESTAMP)", orgId, ownerId);
        jdbcTemplate.update("INSERT INTO club_waiver_templates (organization_id, title, legal_body, created_by_user_id, created_at, updated_at) " +
                "VALUES (?, 'Waiver V11', 'Texto legal', ?, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)", orgId, ownerId);
        Long waiverTplId = jdbcTemplate.queryForObject("SELECT MAX(id) FROM club_waiver_templates", Long.class);
        jdbcTemplate.update("INSERT INTO member_waiver_acceptances (organization_id, waiver_template_id, user_id, template_version, signed_full_name, accepted_at) " +
                "VALUES (?, ?, ?, 1, 'Owner Name', CURRENT_TIMESTAMP)", orgId, waiverTplId, ownerId);
        jdbcTemplate.update("INSERT INTO pt_session_packs (organization_id, user_id, coach_user_id, pack_name, total_credits, remaining_credits, created_by_user_id, created_at, updated_at) " +
                "VALUES (?, ?, ?, 'Pack 10', 10, 8, ?, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)", orgId, ownerId, ownerId, ownerId);
        Long packId = jdbcTemplate.queryForObject("SELECT MAX(id) FROM pt_session_packs", Long.class);
        jdbcTemplate.update("INSERT INTO pt_credit_transactions (organization_id, pack_id, user_id, delta_credits, balance_after, transaction_type, actor_user_id, created_at) " +
                "VALUES (?, ?, ?, -2, 8, 'REDEEM', ?, CURRENT_TIMESTAMP)", orgId, packId, coOwnerId, ownerId);
        jdbcTemplate.update("INSERT INTO retention_playbooks (organization_id, name, trigger_type, message_template, created_by_user_id, created_at, updated_at) " +
                "VALUES (?, 'Playbook 1', 'INACTIVITY', 'Vuelve!', ?, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)", orgId, ownerId);
        Long pbId = jdbcTemplate.queryForObject("SELECT MAX(id) FROM retention_playbooks", Long.class);
        jdbcTemplate.update("INSERT INTO retention_interventions (organization_id, playbook_id, user_id, assigned_staff_user_id, risk_score, triggered_at) " +
                "VALUES (?, ?, ?, ?, 0.9, CURRENT_TIMESTAMP)", orgId, pbId, ownerId, ownerId);

        // Owner likes & comments twice on coOwner's post -> deleting owner MUST decrement coOwner's post counters to 0!
        MockMultipartFile peerPostData = new MockMultipartFile("data", "", MediaType.APPLICATION_JSON_VALUE,
                json.writeValueAsBytes(Map.of("content", "Post del co-owner", "postType", "GENERAL", "visibility", "PUBLIC")));
        long peerPostId = json.readTree(mvc.perform(multipart("/api/social/posts").file(peerPostData)
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + coOwnerToken))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8))
                .get("id").asLong();
        call(post("/api/social/posts/" + peerPostId + "/like"), ownerToken, null, 204);
        call(post("/api/social/posts/" + peerPostId + "/comments"), ownerToken, Map.of("content", "Comentario 1"), 201);
        call(post("/api/social/posts/" + peerPostId + "/comments"), ownerToken, Map.of("content", "Comentario 2"), 201);

        // Seed user_blocks AFTER social interactions (since Wave 9B enforces bidirectional blocking on likes/comments!)
        jdbcTemplate.update("INSERT INTO user_blocks (blocker_id, blocked_id, created_at) VALUES (?, ?, CURRENT_TIMESTAMP)",
                ownerId, coOwnerId);

        // Verify GDPR export includes new V11 data sections cleanly
        JsonNode exported = call(get("/api/users/me/export"), ownerToken, null, 200);
        assertThat(exported.get("waiverAcceptances").size()).isEqualTo(1);
        assertThat(exported.get("ptSessionPacks").size()).isEqualTo(1);

        // Execute DELETE /api/users/me -> 204 with ZERO FK errors!
        call(delete("/api/users/me"), ownerToken, Map.of("password", "Secret123!"), 204);

        // Verify co-owner inherited org & gym_class ownership, and peer post counters cleanly decremented to 0
        Long newOrgOwner = jdbcTemplate.queryForObject("SELECT owner_id FROM organizations WHERE id = ?", Long.class, orgId);
        assertThat(newOrgOwner).isEqualTo(coOwnerId);
        Long newClassCreator = jdbcTemplate.queryForObject("SELECT created_by_user_id FROM gym_classes WHERE organization_id = ?", Long.class, orgId);
        assertThat(newClassCreator).isEqualTo(coOwnerId);
        Integer likesCount = jdbcTemplate.queryForObject("SELECT likes_count FROM posts WHERE id = ?", Integer.class, peerPostId);
        Integer commentsCount = jdbcTemplate.queryForObject("SELECT comments_count FROM posts WHERE id = ?", Integer.class, peerPostId);
        assertThat(likesCount).isZero();
        assertThat(commentsCount).isZero();
    }

    @Test
    void liveStomp12WebSocketLogoutAllCloses4401AndLocalProfileBootsWithBackupShutdownAndLanDiscovery(@TempDir Path tempDir) throws Exception {
        Path dbBase = tempDir.resolve("local-live-db");
        Path backupDir = tempDir.resolve("local-backups");
        Path instanceIdFile = tempDir.resolve("instance-id");
        String jdbcUrl = "jdbc:h2:file:" + dbBase.toAbsolutePath().toString().replace("\\", "/") + ";WRITE_DELAY=0";
        int udpPort;
        try (java.net.DatagramSocket probeSock = new java.net.DatagramSocket(0)) {
            udpPort = probeSock.getLocalPort();
        }

        try (org.springframework.context.ConfigurableApplicationContext ctx =
                     new org.springframework.boot.builder.SpringApplicationBuilder(com.carvigym.api.CarviGymApplication.class)
                             .run(
                                     "--spring.profiles.active=local",
                                     "--spring.datasource.url=" + jdbcUrl,
                                     "--spring.datasource.username=sa",
                                     "--spring.datasource.password=",
                                     "--spring.jpa.hibernate.ddl-auto=validate",
                                     "--server.port=0",
                                     "--jwt.secret=CarviGym_Live_Local_Test_Secret_9f8e7d6c5b4a3210!",
                                     "--carvigym.security.bcrypt-strength=4",
                                     "--carvigym.rate-limit.enabled=false",
                                     "--carvigym.backup.dir=" + backupDir.toAbsolutePath(),
                                     "--carvigym.instance-id-file=" + instanceIdFile.toAbsolutePath(),
                                     "--carvigym.discovery.enabled=true",
                                     "--carvigym.discovery.port=" + udpPort,
                                     "--carvigym.shutdown-token=LiveLocalShutdownToken#42",
                                     "--carvigym.coach.key-file=" + tempDir.resolve("no-key.txt").toAbsolutePath(),
                                     "--upload.dir=" + tempDir.resolve("uploads").toAbsolutePath()
                             )) {
            int port = Integer.parseInt(ctx.getEnvironment().getProperty("local.server.port"));
            java.net.http.HttpClient http = java.net.http.HttpClient.newHttpClient();

            // 1. Verify persistent instance-id + /api/health
            assertThat(Files.isRegularFile(instanceIdFile)).isTrue();
            String persistedId = Files.readString(instanceIdFile, StandardCharsets.UTF_8).trim();
            var healthResp = http.send(
                    java.net.http.HttpRequest.newBuilder(java.net.URI.create("http://127.0.0.1:" + port + "/api/health")).GET().build(),
                    java.net.http.HttpResponse.BodyHandlers.ofString());
            assertThat(healthResp.statusCode()).isEqualTo(200);
            assertThat(json.readTree(healthResp.body()).get("instanceId").asText()).isEqualTo(persistedId);

            // 2. Verify LocalDatabaseBackupService created today's rolling daily backup zip automatically on startup!
            try (var files = Files.list(backupDir)) {
                List<Path> dailyZips = files.filter(p -> p.getFileName().toString().startsWith("daily-")
                        && p.getFileName().toString().endsWith(".zip")).toList();
                assertThat(dailyZips).hasSize(1);
            }

            // 3. Verify InternalShutdownController rejects bad token with 403 over real HTTP
            var badShutdown = http.send(
                    java.net.http.HttpRequest.newBuilder(java.net.URI.create("http://127.0.0.1:" + port + "/internal/shutdown"))
                            .header("X-Shutdown-Token", "wrong-token")
                            .POST(java.net.http.HttpRequest.BodyPublishers.noBody()).build(),
                    java.net.http.HttpResponse.BodyHandlers.ofString());
            assertThat(badShutdown.statusCode()).isEqualTo(403);

            // 4. Verify live LanDiscoveryResponder replies "CARVIGYM:<serverPort>:<instanceId>" over UDP loopback
            try (java.net.DatagramSocket client = new java.net.DatagramSocket()) {
                client.setSoTimeout(3000);
                byte[] probe = "CARVIGYM?".getBytes(StandardCharsets.UTF_8);
                client.send(new java.net.DatagramPacket(probe, probe.length,
                        java.net.InetAddress.getLoopbackAddress(), udpPort));
                byte[] buf = new byte[128];
                java.net.DatagramPacket reply = new java.net.DatagramPacket(buf, buf.length);
                client.receive(reply);
                String replyText = new String(reply.getData(), 0, reply.getLength(), StandardCharsets.UTF_8);
                assertThat(replyText).startsWith("CARVIGYM:").endsWith(":" + persistedId);
            }

            // 5. Live TCP WebSocket STOMP 1.2 handshake + /api/auth/logout-all forced 4401 disconnect!
            var regResp = http.send(
                    java.net.http.HttpRequest.newBuilder(java.net.URI.create("http://127.0.0.1:" + port + "/api/auth/register"))
                            .header("Content-Type", "application/json")
                            .POST(java.net.http.HttpRequest.BodyPublishers.ofString(json.writeValueAsString(Map.of(
                                    "username", "wslotest", "email", "wslo@local.test", "password", "Secret123!"))))
                            .build(),
                    java.net.http.HttpResponse.BodyHandlers.ofString());
            assertThat(regResp.statusCode()).isEqualTo(201);
            String accessToken = json.readTree(regResp.body()).get("accessToken").asText();

            java.util.concurrent.CompletableFuture<String> connectedFrame = new java.util.concurrent.CompletableFuture<>();
            java.util.concurrent.CompletableFuture<Integer> closeCodeFuture = new java.util.concurrent.CompletableFuture<>();

            java.net.http.WebSocket ws = http.newWebSocketBuilder()
                    .buildAsync(java.net.URI.create("ws://127.0.0.1:" + port + "/ws"), new java.net.http.WebSocket.Listener() {
                        private final StringBuilder sb = new StringBuilder();
                        @Override
                        public java.util.concurrent.CompletionStage<?> onText(java.net.http.WebSocket webSocket, CharSequence data, boolean last) {
                            sb.append(data);
                            if (last) {
                                String frame = sb.toString();
                                sb.setLength(0);
                                if (frame.startsWith("CONNECTED")) {
                                    connectedFrame.complete(frame);
                                }
                            }
                            webSocket.request(1);
                            return null;
                        }
                        @Override
                        public java.util.concurrent.CompletionStage<?> onClose(java.net.http.WebSocket webSocket, int statusCode, String reason) {
                            closeCodeFuture.complete(statusCode);
                            return null;
                        }
                    }).get(5, java.util.concurrent.TimeUnit.SECONDS);

            // Send STOMP 1.2 STOMP frame with Bearer access token
            String stompFrame = "STOMP\naccept-version:1.2\nhost:localhost\nAuthorization:Bearer " + accessToken + "\n\n\u0000";
            ws.sendText(stompFrame, true).get(5, java.util.concurrent.TimeUnit.SECONDS);
            String connected = connectedFrame.get(5, java.util.concurrent.TimeUnit.SECONDS);
            assertThat(connected).startsWith("CONNECTED");

            // Calling POST /api/auth/logout-all MUST forcibly close the live WebSocket with status 4401!
            var logoutAllResp = http.send(
                    java.net.http.HttpRequest.newBuilder(java.net.URI.create("http://127.0.0.1:" + port + "/api/auth/logout-all"))
                            .header("Authorization", "Bearer " + accessToken)
                            .POST(java.net.http.HttpRequest.BodyPublishers.noBody()).build(),
                    java.net.http.HttpResponse.BodyHandlers.ofString());
            assertThat(logoutAllResp.statusCode()).isEqualTo(204);

            int closeCode = closeCodeFuture.get(5, java.util.concurrent.TimeUnit.SECONDS);
            assertThat(closeCode).isEqualTo(4401);
        }
    }

    @Test
    void gdprExportIncludesFavoritesBlocksLikesRemindersReportsAndFriendRequests() throws Exception {
        JsonNode owner = register("gdprextra");
        JsonNode friend = register("gdprfriend");
        JsonNode likerTargetAuthor = register("gdprposter");
        JsonNode blockedUser = register("gdprblocked");
        JsonNode reportedUser = register("gdprreported");
        JsonNode pendingRequester = register("gdprpending");

        String ownerToken = owner.get("accessToken").asText();
        String friendToken = friend.get("accessToken").asText();
        String posterToken = likerTargetAuthor.get("accessToken").asText();
        String pendingToken = pendingRequester.get("accessToken").asText();
        long ownerId = owner.get("userId").asLong();
        long friendId = friend.get("userId").asLong();
        long blockedId = blockedUser.get("userId").asLong();
        long reportedId = reportedUser.get("userId").asLong();
        long pendingId = pendingRequester.get("userId").asLong();

        call(post("/api/friends/request/" + ownerId), friendToken, null, 201);
        long friendReqId = call(get("/api/friends/requests"), ownerToken, null, 200).get(0).get("id").asLong();
        call(post("/api/friends/requests/" + friendReqId + "/accept"), ownerToken, null, 204);

        long benchId = call(get("/api/exercises").param("muscleGroup", "CHEST"), ownerToken, null, 200)
                .get(0).get("id").asLong();
        call(post("/api/exercises/" + benchId + "/favorite"), ownerToken, null, 200);

        MockMultipartFile postData = new MockMultipartFile("data", "", MediaType.APPLICATION_JSON_VALUE,
                json.writeValueAsBytes(Map.of(
                        "content", "Post para like GDPR",
                        "postType", "GENERAL",
                        "visibility", "PUBLIC")));
        JsonNode createdPost = json.readTree(mvc.perform(multipart("/api/social/posts").file(postData)
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + posterToken))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8));
        long postId = createdPost.get("id").asLong();
        call(post("/api/social/posts/" + postId + "/like"), ownerToken, null, 204);

        call(post("/api/friends/reminders"), ownerToken,
                Map.of("receiverId", friendId, "message", "Vamos a entrenar"), 201);
        call(post("/api/friends/reminders"), friendToken,
                Map.of("receiverId", ownerId, "message", "No te saltes pierna"), 201);

        call(post("/api/safety/blocks/" + blockedId), ownerToken, null, 201);
        call(post("/api/safety/reports"), ownerToken,
                Map.of("targetType", "USER", "targetId", reportedId, "reason", "SPAM"), 201);
        call(post("/api/friends/request/" + ownerId), pendingToken, null, 201);

        JsonNode export = call(get("/api/users/me/export"), ownerToken, null, 200);

        assertThat(export.get("favoriteExercises").isArray()).isTrue();
        assertThat(export.get("favoriteExercises").size()).isGreaterThanOrEqualTo(1);
        JsonNode fav = export.get("favoriteExercises").get(0);
        assertThat(fav.get("createdAt").asText()).isNotBlank();
        assertThat(fav.get("exerciseId").asLong()).isEqualTo(benchId);

        JsonNode reminders = export.get("reminders");
        assertThat(reminders.isArray()).isTrue();
        assertThat(reminders.size()).isGreaterThanOrEqualTo(2);
        boolean sawSent = false;
        boolean sawReceived = false;
        for (JsonNode r : reminders) {
            assertThat(r.get("createdAt").asText()).isNotBlank();
            assertThat(r.get("message").asText()).isNotBlank();
            String direction = r.get("direction").asText();
            if ("SENT".equals(direction)) sawSent = true;
            if ("RECEIVED".equals(direction)) sawReceived = true;
        }
        assertThat(sawSent).isTrue();
        assertThat(sawReceived).isTrue();

        JsonNode likedPostIds = export.get("social").get("likedPostIds");
        assertThat(likedPostIds.isArray()).isTrue();
        boolean containsPost = false;
        for (JsonNode idNode : likedPostIds) {
            if (idNode.asLong() == postId) containsPost = true;
        }
        assertThat(containsPost).isTrue();

        JsonNode blocks = export.get("blocks");
        assertThat(blocks.isArray()).isTrue();
        assertThat(blocks.size()).isGreaterThanOrEqualTo(1);
        JsonNode block = blocks.get(0);
        assertThat(block.get("createdAt").asText()).isNotBlank();
        assertThat(block.get("blockedId").asLong()).isEqualTo(blockedId);

        JsonNode contentReports = export.get("contentReports");
        assertThat(contentReports.isArray()).isTrue();
        assertThat(contentReports.size()).isGreaterThanOrEqualTo(1);
        JsonNode report = contentReports.get(0);
        assertThat(report.get("createdAt").asText()).isNotBlank();
        assertThat(report.get("reason").asText()).isEqualTo("SPAM");
        assertThat(report.get("status").asText()).isEqualTo("OPEN");

        JsonNode friendRequests = export.get("friendRequests");
        assertThat(friendRequests.isArray()).isTrue();
        assertThat(friendRequests.size()).isGreaterThanOrEqualTo(1);
        boolean foundPending = false;
        for (JsonNode fr : friendRequests) {
            assertThat(fr.get("createdAt").asText()).isNotBlank();
            if (fr.get("status").asText().equals("PENDING")) foundPending = true;
        }
        assertThat(foundPending).isTrue();
    }

    @Test
    void safetyReportRejectsInvalidReason() throws Exception {
        JsonNode reporter = register("reportbad");
        JsonNode target = register("reporttarget");
        String reporterToken = reporter.get("accessToken").asText();
        long targetId = target.get("userId").asLong();

        call(post("/api/safety/reports"), reporterToken,
                Map.of("targetType", "USER", "targetId", targetId, "reason", "BAD_REASON"), 400);
    }

    @Test
    void safetyReportEndpointIsRateLimited() throws Exception {
        JsonNode reporter = register("reportrl");
        String reporterToken = reporter.get("accessToken").asText();

        // register() resets the rate limiter; create targets first, then reset once before counting report requests.
        long[] targetIds = new long[11];
        for (int i = 1; i <= 11; i++) {
            targetIds[i - 1] = register("rltarget" + i).get("userId").asLong();
        }
        rateLimitFilter.reset();

        for (int i = 0; i < 10; i++) {
            call(post("/api/safety/reports"), reporterToken,
                    Map.of("targetType", "USER", "targetId", targetIds[i], "reason", "SPAM"), 201);
        }

        mvc.perform(post("/api/safety/reports")
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + reporterToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of(
                                "targetType", "USER",
                                "targetId", targetIds[10],
                                "reason", "SPAM"))))
                .andExpect(status().isTooManyRequests())
                .andExpect(header().exists(HttpHeaders.RETRY_AFTER))
                .andExpect(header().string(HttpHeaders.RETRY_AFTER, Matchers.matchesPattern("[1-9]\\d*")));
    }

    @Test
    void changePasswordEndpointIsRateLimited() throws Exception {
        JsonNode user = register("pwrluser");
        String token = user.get("accessToken").asText();

        for (int i = 0; i < 5; i++) {
            call(post("/api/auth/change-password"), token,
                    Map.of("currentPassword", "WrongPass1!", "newPassword", "NewSecret456!"), 401);
        }

        mvc.perform(post("/api/auth/change-password")
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of(
                                "currentPassword", "WrongPass1!",
                                "newPassword", "NewSecret456!"))))
                .andExpect(status().isTooManyRequests())
                .andExpect(header().exists(HttpHeaders.RETRY_AFTER))
                .andExpect(header().string(HttpHeaders.RETRY_AFTER, Matchers.matchesPattern("[1-9]\\d*")));
    }

    @Test
    void logoutAllEndpointIsRateLimited() throws Exception {
        JsonNode user = register("logoutallrl");
        String token = user.get("accessToken").asText();

        // First call succeeds and revokes the token; subsequent calls still consume the same IP rate-limit bucket.
        mvc.perform(post("/api/auth/logout-all")
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + token))
                .andExpect(status().isNoContent());
        for (int i = 1; i < 30; i++) {
            mvc.perform(post("/api/auth/logout-all")
                            .header(HttpHeaders.AUTHORIZATION, "Bearer " + token))
                    .andExpect(status().isUnauthorized());
        }

        mvc.perform(post("/api/auth/logout-all")
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + token))
                .andExpect(status().isTooManyRequests())
                .andExpect(header().exists(HttpHeaders.RETRY_AFTER))
                .andExpect(header().string(HttpHeaders.RETRY_AFTER, Matchers.matchesPattern("[1-9]\\d*")));
    }

    @Test
    void deleteMyAccountEndpointIsRateLimited() throws Exception {
        JsonNode user = register("delrluser");
        String token = user.get("accessToken").asText();

        for (int i = 0; i < 5; i++) {
            call(delete("/api/users/me"), token, Map.of("password", "WrongPass1!"), 401);
        }

        mvc.perform(delete("/api/users/me")
                        .header(HttpHeaders.AUTHORIZATION, "Bearer " + token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsString(Map.of("password", "WrongPass1!"))))
                .andExpect(status().isTooManyRequests())
                .andExpect(header().exists(HttpHeaders.RETRY_AFTER))
                .andExpect(header().string(HttpHeaders.RETRY_AFTER, Matchers.matchesPattern("[1-9]\\d*")));
    }

    @Test
    void contentReportCanBeRecreatedAfterPreviousReportResolved() throws Exception {
        JsonNode reporter = register("reportresolve");
        JsonNode target = register("resolvedtarget");
        String reporterToken = reporter.get("accessToken").asText();
        long targetId = target.get("userId").asLong();

        JsonNode first = call(post("/api/safety/reports"), reporterToken,
                Map.of("targetType", "USER", "targetId", targetId, "reason", "SPAM"), 201);
        long firstId = first.get("id").asLong();
        assertThat(first.get("status").asText()).isEqualTo("OPEN");

        int updated = jdbcTemplate.update("UPDATE content_reports SET status='RESOLVED' WHERE id=?", firstId);
        assertThat(updated).isEqualTo(1);

        JsonNode second = call(post("/api/safety/reports"), reporterToken,
                Map.of("targetType", "USER", "targetId", targetId, "reason", "SPAM"), 201);
        long secondId = second.get("id").asLong();
        assertThat(secondId).isNotEqualTo(firstId);
        assertThat(second.get("status").asText()).isEqualTo("OPEN");

        Integer count = jdbcTemplate.queryForObject(
                "SELECT COUNT(*) FROM content_reports WHERE reporter_id = ? AND target_type = 'USER' AND target_id = ?",
                Integer.class, reporter.get("userId").asLong(), targetId);
        assertThat(count).isEqualTo(2);

        List<String> statuses = jdbcTemplate.queryForList(
                "SELECT status FROM content_reports WHERE reporter_id = ? AND target_type = 'USER' AND target_id = ? ORDER BY id",
                String.class, reporter.get("userId").asLong(), targetId);
        assertThat(statuses).contains("RESOLVED", "OPEN");
    }
}