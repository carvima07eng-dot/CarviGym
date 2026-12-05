package com.carvigym.api;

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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

// A missing key file keeps the coach unconfigured whatever is on this machine
@SpringBootTest(properties = {
        "carvigym.coach.key-file=target/no-coach-key.txt",
        "upload.dir=target/test-uploads-apiflow"
})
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
                .andReturn().getResponse().getContentAsString(java.nio.charset.StandardCharsets.UTF_8);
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

        java.util.Set<String> unlocked = new java.util.HashSet<>();
        for (JsonNode b : call(get("/api/gamification/badges"), token, null, 200)) {
            if (b.get("unlocked").asBoolean()) unlocked.add(b.get("code").asText());
        }
        assertThat(unlocked).contains("primer_entrenamiento", "centurion", "rank_bronze");
        assertThat(unlocked).doesNotContain("doble_centurion");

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

    private JsonNode finishWorkoutWithSet(String token, long exerciseId, double weight, int reps) throws Exception {
        long workoutId = call(post("/api/workouts"), token, Map.of("isLive", false), 201).get("id").asLong();
        call(post("/api/workouts/" + workoutId + "/sets"), token,
                Map.of("exerciseId", exerciseId, "weight", weight, "reps", reps), 201);
        return call(put("/api/workouts/" + workoutId + "/finish"), token, null, 200).get("xpAward");
    }

    @Test
    void finishingWorkoutsEarnsXpAndRanksTheWeeklyLeague() throws Exception {
        String leader = register("xpuno").get("accessToken").asText();
        String rival = register("xpdos").get("accessToken").asText();
        long benchId = call(get("/api/exercises").param("muscleGroup", "CHEST"), leader, null, 200)
                .get(0).get("id").asLong();

        JsonNode first = finishWorkoutWithSet(leader, benchId, 100, 5);
        int itemsSum = 0;
        for (JsonNode item : first.get("items")) itemsSum += item.get("amount").asInt();
        assertThat(first.get("total").asInt()).isEqualTo(itemsSum).isGreaterThan(0);
        assertThat(first.get("items").get(0).get("label").asText()).isEqualTo("Entreno completado");

        JsonNode second = finishWorkoutWithSet(leader, benchId, 110, 5);
        assertThat(second.get("items").findValuesAsText("label")).contains("Récord personal");
        assertThat(second.get("levelAfter").asInt()).isGreaterThanOrEqualTo(second.get("levelBefore").asInt());

        finishWorkoutWithSet(rival, benchId, 40, 5);

        long earned = first.get("total").asLong() + second.get("total").asLong();
        JsonNode me = call(get("/api/progress/me"), leader, null, 200);
        assertThat(me.get("level").get("totalXp").asLong()).isEqualTo(earned);
        assertThat(me.get("weekXp").asLong()).isEqualTo(earned);
        assertThat(me.get("league").asText()).isEqualTo("BRONZE");
        assertThat(me.get("leaguePosition").asInt()).isEqualTo(1);
        assertThat(me.get("recentEvents").size()).isEqualTo(2);

        JsonNode league = call(get("/api/progress/league"), rival, null, 200);
        JsonNode standings = league.get("standings");
        assertThat(standings.size()).isEqualTo(2);
        assertThat(standings.get(0).get("username").asText()).isEqualTo("xpuno");
        assertThat(standings.get(0).get("zone").asText()).isEqualTo("PROMOTE");
        assertThat(standings.get(1).get("me").asBoolean()).isTrue();
        assertThat(standings.get(1).get("zone").asText()).isEqualTo("SAFE");
    }

    @Test
    void recoveryTracksTrainedMusclesAndSuggestsFreshOnes() throws Exception {
        String token = register("recup").get("accessToken").asText();
        long benchId = call(get("/api/exercises").param("muscleGroup", "CHEST"), token, null, 200)
                .get(0).get("id").asLong();

        long workoutId = call(post("/api/workouts"), token, Map.of("isLive", false), 201).get("id").asLong();
        for (int i = 0; i < 8; i++) {
            call(post("/api/workouts/" + workoutId + "/sets"), token,
                    Map.of("exerciseId", benchId, "weight", 60, "reps", 10), 201);
        }
        call(put("/api/workouts/" + workoutId + "/finish"), token, null, 200);

        JsonNode recovery = call(get("/api/stats/recovery"), token, null, 200);
        assertThat(recovery.get("muscles").size()).isEqualTo(14);
        for (JsonNode m : recovery.get("muscles")) {
            if ("CHEST".equals(m.get("muscleGroup").asText())) {
                assertThat(m.get("recovery").asInt()).isLessThan(5);
                assertThat(m.get("status").asText()).isEqualTo("FATIGUED");
                assertThat(m.get("recentSets").asInt()).isEqualTo(8);
                assertThat(m.get("hoursUntilFresh").asInt()).isGreaterThan(48);
            } else {
                assertThat(m.get("recovery").asInt()).isEqualTo(100);
            }
        }

        JsonNode suggestion = recovery.get("suggestion");
        assertThat(suggestion.get("type").asText()).isNotIn("PUSH", "REST");
        assertThat(suggestion.get("exercises").size()).isGreaterThanOrEqualTo(4);
        for (JsonNode e : suggestion.get("exercises")) {
            assertThat(suggestion.get("muscles").toString()).contains(e.get("muscleGroup").asText());
        }
    }

    @Test
    void wrappedSummarisesTheMonth() throws Exception {
        String token = register("wrap").get("accessToken").asText();
        String other = register("wrapdos").get("accessToken").asText();
        long benchId = call(get("/api/exercises").param("muscleGroup", "CHEST"), token, null, 200)
                .get(0).get("id").asLong();

        finishWorkoutWithSet(token, benchId, 100, 5);
        finishWorkoutWithSet(token, benchId, 100, 5);
        finishWorkoutWithSet(other, benchId, 20, 5);

        JsonNode wrapped = call(get("/api/stats/wrapped"), token, null, 200);
        assertThat(wrapped.get("workouts").asInt()).isEqualTo(2);
        assertThat(wrapped.get("sets").asInt()).isEqualTo(2);
        assertThat(wrapped.get("reps").asInt()).isEqualTo(10);
        assertThat(wrapped.get("volume").asDouble()).isEqualTo(1000.0);
        assertThat(wrapped.get("topExerciseId").asLong()).isEqualTo(benchId);
        assertThat(wrapped.get("topMuscles").get(0).get("muscleGroup").asText()).isEqualTo("CHEST");
        assertThat(wrapped.get("volumePercentile").asInt()).isEqualTo(100);
        assertThat(wrapped.get("xpEarned").asLong()).isPositive();
        assertThat(wrapped.get("archetype").asText()).isEqualTo("Bestia de fuerza");
        assertThat(wrapped.get("favoriteDay").asText()).isNotBlank();
        assertThat(wrapped.get("monthLabel").asText()).isNotBlank();

        JsonNode empty = call(get("/api/stats/wrapped").param("year", "2020").param("month", "1"), token, null, 200);
        assertThat(empty.get("workouts").asInt()).isZero();
        assertThat(empty.get("archetype").asText()).isEqualTo("En pausa");
        assertThat(empty.get("monthLabel").asText()).isEqualTo("enero 2020");
    }

    @Test
    void coachWithoutApiKeyExplainsHowToEnableIt() throws Exception {
        org.junit.jupiter.api.Assumptions.assumeTrue(
                System.getenv("GROQ_API_KEY") == null && System.getenv("CARVIGYM_AI_KEY") == null,
                "a real AI key is set in the environment");
        String token = register("sinclave").get("accessToken").asText();

        JsonNode status = call(get("/api/coach/status"), token, null, 200);
        assertThat(status.get("configured").asBoolean()).isFalse();
        assertThat(status.get("provider").asText()).isEqualTo("api.groq.com");

        // v4.0 zero-config LocalAthleteCoach answers chat immediately without cloud key; LLM routine still requires key
        JsonNode localReply = call(post("/api/coach/messages"), token, Map.of("content", "Hola"), 200);
        assertThat(localReply.get("source").asText()).isEqualTo("LOCAL_ATHLETE_ENGINE");
        assertThat(localReply.get("content").asText()).isNotBlank();
        call(post("/api/coach/routine"), token, Map.of("goal", "torso"), 503);
        assertThat(call(get("/api/coach/messages"), token, null, 200).size()).isEqualTo(2);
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
    void postsAppearInFeedAndCanBeLikedAndCommented() throws Exception {
        String author = register("laura").get("accessToken").asText();
        String reader = register("carlos").get("accessToken").asText();

        long postId = call(post("/api/social/posts/text"), author,
                Map.of("postType", "GENERAL", "content", "Nuevo PR!", "visibility", "PUBLIC"), 201)
                .get("id").asLong();
        call(post("/api/social/posts/text"), author, Map.of("postType", "TEXT", "content", "x"), 400);

        JsonNode feed = call(get("/api/social/feed"), reader, null, 200);
        assertThat(feed.get("content").get(0).get("id").asLong()).isEqualTo(postId);
        assertThat(feed.get("content").get(0).get("authorUsername").asText()).isEqualTo("laura");

        call(post("/api/social/posts/" + postId + "/like"), reader, null, 204);
        call(post("/api/social/posts/" + postId + "/comments"), reader, Map.of("content", "Crack!"), 201);

        JsonNode liked = call(get("/api/social/posts/" + postId), reader, null, 200);
        assertThat(liked.get("likedByMe").asBoolean()).isTrue();
        assertThat(liked.get("likesCount").asInt()).isEqualTo(1);
        assertThat(liked.get("commentsCount").asInt()).isEqualTo(1);
        JsonNode comments = call(get("/api/social/posts/" + postId + "/comments"), reader, null, 200);
        assertThat(comments.get("content").get(0).get("authorUsername").asText()).isEqualTo("carlos");
    }

    @Test
    void onboardingProfileFollowersActiveWorkoutAndDuel() throws Exception {
        JsonNode ana = register("ana");
        JsonNode bea = register("bea");
        String anaToken = ana.get("accessToken").asText();
        String beaToken = bea.get("accessToken").asText();
        long anaId = ana.get("userId").asLong();

        JsonNode fresh = call(get("/api/users/me"), anaToken, null, 200);
        assertThat(fresh.get("onboardingCompleted").asBoolean()).isFalse();
        assertThat(fresh.get("weeklyGoal").asInt()).isEqualTo(3);
        JsonNode updated = call(put("/api/users/me"), anaToken, Map.of("fitnessGoal", "STRENGTH",
                "experienceLevel", "INTERMEDIATE", "weeklyGoal", 4, "onboardingCompleted", true), 200);
        assertThat(updated.get("fitnessGoal").asText()).isEqualTo("STRENGTH");
        assertThat(updated.get("weeklyGoal").asInt()).isEqualTo(4);
        call(put("/api/users/me"), anaToken, Map.of("weeklyGoal", 9), 400);
        call(put("/api/users/me"), anaToken, Map.of("fitnessGoal", "FLY"), 400);

        call(post("/api/social/follow/" + anaId), beaToken, null, 204);
        JsonNode anaSeenByBea = call(get("/api/users/" + anaId), beaToken, null, 200);
        assertThat(anaSeenByBea.get("followersCount").asInt()).isEqualTo(1);
        assertThat(anaSeenByBea.get("followedByMe").asBoolean()).isTrue();

        mvc.perform(get("/api/workouts/active").header("Authorization", "Bearer " + anaToken))
                .andExpect(status().isNoContent());
        long empty = call(post("/api/workouts"), anaToken, Map.of("isLive", false), 201).get("id").asLong();
        assertThat(call(get("/api/workouts/active"), anaToken, null, 200).get("id").asLong()).isEqualTo(empty);
        call(put("/api/workouts/" + empty + "/finish"), anaToken, null, 400);
        call(delete("/api/workouts/" + empty), anaToken, null, 204);
        mvc.perform(get("/api/workouts/active").header("Authorization", "Bearer " + anaToken))
                .andExpect(status().isNoContent());

        long benchId = call(get("/api/exercises").param("muscleGroup", "CHEST"), anaToken, null, 200)
                .get(0).get("id").asLong();
        long w = call(post("/api/workouts"), anaToken, Map.of("isLive", false), 201).get("id").asLong();
        call(post("/api/workouts/" + w + "/sets"), anaToken, Map.of("exerciseId", benchId, "weight", 60, "reps", 8), 201);
        call(put("/api/workouts/" + w + "/finish"), anaToken, null, 200);

        JsonNode duel = call(get("/api/rankings/compare/" + anaId), beaToken, null, 200);
        assertThat(duel.size()).isEqualTo(1);
        assertThat(duel.get(0).get("muscleGroup").asText()).isEqualTo("CHEST");
    }

    @Test
    void logoutClosesOnlyThatDevice() throws Exception {
        String phone1 = register("ana").get("refreshToken").asText();
        String pc = call(post("/api/auth/login"), null,
                Map.of("username", "ana", "password", "Secret123!"), 200).get("refreshToken").asText();

        String phone2 = call(post("/api/auth/refresh"), null, Map.of("refreshToken", phone1), 200)
                .get("refreshToken").asText();
        assertThat(phone2).isNotEqualTo(phone1);
        String phone3 = call(post("/api/auth/refresh"), null, Map.of("refreshToken", phone2), 200)
                .get("refreshToken").asText();
        assertThat(phone3).isNotEqualTo(phone2);
        call(post("/api/auth/logout"), null, Map.of("refreshToken", phone3), 204);

        call(post("/api/auth/refresh"), null, Map.of("refreshToken", phone3), 401);
        call(post("/api/auth/refresh"), null, Map.of("refreshToken", pc), 200);
        call(post("/api/auth/logout"), null, null, 204);
    }

    @Test
    void liveWorkoutIsOnlyVisibleToFriends() throws Exception {
        JsonNode ana = register("ana");
        String anaToken = ana.get("accessToken").asText();
        long anaId = ana.get("userId").asLong();
        String beaToken = register("bea").get("accessToken").asText();

        long liveWorkoutId = call(post("/api/workouts"), anaToken, Map.of("isLive", true), 201).get("id").asLong();
        call(get("/api/live/" + anaId), beaToken, null, 403);

        call(post("/api/friends/request/" + anaId), beaToken, null, 201);
        long requestId = call(get("/api/friends/requests"), anaToken, null, 200).get(0).get("id").asLong();
        call(post("/api/friends/requests/" + requestId + "/accept"), anaToken, null, 204);

        assertThat(call(get("/api/live/" + anaId), beaToken, null, 200).get("userId").asLong()).isEqualTo(anaId);

        long benchId = call(get("/api/exercises").param("muscleGroup", "CHEST"), anaToken, null, 200)
                .get(0).get("id").asLong();
        call(post("/api/workouts/" + liveWorkoutId + "/sets"), anaToken,
                Map.of("exerciseId", benchId, "weight", 70, "reps", 8), 201);
        call(put("/api/workouts/" + liveWorkoutId + "/finish"), anaToken, null, 200);
    }

    @Test
    void avatarExtensionComesFromContentType() throws Exception {
        String token = register("ana").get("accessToken").asText();

        MockMultipartFile spoofed = new MockMultipartFile("file", "avatar.png", "image/png", new byte[]{1, 2, 3});
        mvc.perform(multipart("/api/users/me/avatar").file(spoofed)
                        .header("Authorization", "Bearer " + token))
                .andExpect(status().isBadRequest());

        java.io.ByteArrayOutputStream pngOut = new java.io.ByteArrayOutputStream();
        javax.imageio.ImageIO.write(
                new java.awt.image.BufferedImage(2, 2, java.awt.image.BufferedImage.TYPE_INT_ARGB), "png", pngOut);
        byte[] validPng = pngOut.toByteArray();
        MockMultipartFile file = new MockMultipartFile("file", "avatar.html", "image/png", validPng);

        String response = mvc.perform(multipart("/api/users/me/avatar").file(file)
                        .header("Authorization", "Bearer " + token))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();

        assertThat(json.readTree(response).get("profileImageUrl").asText()).endsWith(".png");
    }

    @Test
    void postPrivacyDeletionAndFriendEndpointsWorkProperly() throws Exception {
        JsonNode ana = register("ana");
        JsonNode bea = register("bea");
        JsonNode carlos = register("carlos");
        String anaToken = ana.get("accessToken").asText();
        String beaToken = bea.get("accessToken").asText();
        String carlosToken = carlos.get("accessToken").asText();
        long anaId = ana.get("userId").asLong();

        long friendsOnlyPostId = call(post("/api/social/posts/text"), anaToken,
                Map.of("postType", "GENERAL", "content", "Solo amigos", "visibility", "FRIENDS_ONLY"), 201)
                .get("id").asLong();

        // Unilateral follow must NOT grant access to FRIENDS_ONLY posts
        call(post("/api/social/follow/" + anaId), carlosToken, null, 204);
        assertThat(call(get("/api/social/feed"), carlosToken, null, 200).get("content").size()).isZero();
        call(get("/api/social/posts/" + friendsOnlyPostId), carlosToken, null, 403);
        call(post("/api/social/posts/" + friendsOnlyPostId + "/like"), carlosToken, null, 403);
        call(get("/api/social/posts/" + friendsOnlyPostId + "/comments"), carlosToken, null, 403);

        // Friend request reject -> cannot re-accept rejected -> 7-day anti-harassment cooldown (429) -> reverse invite -> accept
        call(post("/api/friends/request/" + anaId), beaToken, null, 201);
        long firstReqId = call(get("/api/friends/requests"), anaToken, null, 200).get(0).get("id").asLong();
        call(post("/api/friends/requests/" + firstReqId + "/reject"), anaToken, null, 204);
        call(post("/api/friends/requests/" + firstReqId + "/accept"), anaToken, null, 400);
        call(post("/api/friends/request/" + anaId), beaToken, null, 429);

        long beaId = bea.get("userId").asLong();
        call(post("/api/friends/request/" + beaId), anaToken, null, 201);
        long secondReqId = call(get("/api/friends/requests"), beaToken, null, 200).get(0).get("id").asLong();
        call(post("/api/friends/requests/" + secondReqId + "/accept"), beaToken, null, 204);

        // Now Bea is a real friend and sees the post in /feed/friends, likes and comments
        JsonNode friendsFeed = call(get("/api/social/feed/friends"), beaToken, null, 200);
        assertThat(friendsFeed.get("content").size()).isEqualTo(1);
        assertThat(friendsFeed.get("content").get(0).get("id").asLong()).isEqualTo(friendsOnlyPostId);
        call(post("/api/social/posts/" + friendsOnlyPostId + "/like"), beaToken, null, 204);
        call(post("/api/social/posts/" + friendsOnlyPostId + "/comments"), beaToken, Map.of("content", "Genial"), 201);

        // Deleting a post with existing likes and comments must succeed cleanly (no FK 500)
        call(delete("/api/social/posts/" + friendsOnlyPostId), anaToken, null, 204);
        call(get("/api/social/posts/" + friendsOnlyPostId), anaToken, null, 404);
    }

    @Test
    void privateRoutineChallengeScopeWorkoutNotesAndNonLiveWorkoutAreProtected() throws Exception {
        JsonNode ana = register("ana");
        JsonNode bea = register("bea");
        JsonNode carlos = register("carlos");
        String anaToken = ana.get("accessToken").asText();
        String beaToken = bea.get("accessToken").asText();
        String carlosToken = carlos.get("accessToken").asText();
        long anaId = ana.get("userId").asLong();

        // Make Ana and Bea friends
        call(post("/api/friends/request/" + anaId), beaToken, null, 201);
        long reqId = call(get("/api/friends/requests"), anaToken, null, 200).get(0).get("id").asLong();
        call(post("/api/friends/requests/" + reqId + "/accept"), anaToken, null, 204);

        long benchId = call(get("/api/exercises").param("muscleGroup", "CHEST"), anaToken, null, 200)
                .get(0).get("id").asLong();

        // Private routine is hidden from other users (IDOR check)
        long privateRoutineId = call(post("/api/routines"), anaToken, Map.of(
                "name", "Rutina secreta",
                "description", "Solo mía",
                "isPublic", false,
                "exercises", java.util.List.of(Map.of(
                        "exerciseId", benchId, "targetSets", 3, "targetReps", "8-10", "restSeconds", 90))
        ), 201).get("id").asLong();
        call(get("/api/routines/" + privateRoutineId), carlosToken, null, 403);
        call(post("/api/routines/" + privateRoutineId + "/import"), carlosToken, null, 403);

        // Friends-only challenge is accessible to friends but forbidden for strangers
        JsonNode createdChallenge = call(post("/api/gamification/challenges"), anaToken, Map.of(
                "title", "Reto de amigos",
                "description", "Solo para amigos",
                "type", "WEEKLY",
                "targetMetric", "total_workouts"
        ), 201);
        long challengeId = createdChallenge.get("id").asLong();
        assertThat(createdChallenge.get("participantCount").asInt()).isEqualTo(1);
        call(get("/api/gamification/challenges/" + challengeId), carlosToken, null, 403);
        call(post("/api/gamification/challenges/" + challengeId + "/join"), carlosToken, null, 403);
        call(post("/api/gamification/challenges/" + challengeId + "/join"), beaToken, null, 204);

        // Non-live active workout must NOT be visible to friends, and finish persists notes
        long workoutId = call(post("/api/workouts"), anaToken, Map.of("isLive", false), 201).get("id").asLong();
        call(get("/api/live/" + anaId), beaToken, null, 404);
        call(post("/api/workouts/" + workoutId + "/sets"), anaToken,
                Map.of("exerciseId", benchId, "weight", 80, "reps", 8), 201);
        JsonNode finished = call(put("/api/workouts/" + workoutId + "/finish"), anaToken,
                Map.of("notes", "Gran entreno de pecho"), 200);
        assertThat(finished.get("notes").asText()).isEqualTo("Gran entreno de pecho");

        // Friends leaderboard includes Ana for Bea
        JsonNode friendsLb = call(get("/api/rankings/leaderboard/CHEST/friends"), beaToken, null, 200);
        assertThat(friendsLb.size()).isEqualTo(1);
        assertThat(friendsLb.get(0).get("userId").asLong()).isEqualTo(anaId);
    }

    @Test
    void corsOnlyAcceptsLocalOrigins() throws Exception {
        mvc.perform(options("/api/exercises").header("Origin", "http://localhost:5173")
                        .header("Access-Control-Request-Method", "GET"))
                .andExpect(status().isOk());
        mvc.perform(options("/api/exercises").header("Origin", "https://otra-web.com")
                        .header("Access-Control-Request-Method", "GET"))
                .andExpect(status().isForbidden());
    }

    @Test
    void protectedEndpointsRequireToken() throws Exception {
        mvc.perform(get("/api/users/me")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/exercises")).andExpect(status().isOk());
    }

    @Test
    void edgeValidationRejectsBadUsernamesWrappedBoundsWildcardSearchAndUnknownRoutes() throws Exception {
        // Username containing '@' cannot hijack email logins
        call(post("/api/auth/register"), null, Map.of(
                "username", "victim@test.com", "email", "attacker@test.com",
                "password", "Secret123!", "displayName", "Attacker"), 400);

        String token = register("validador").get("accessToken").asText();

        // Wrapped rejects partial or out-of-range dates with 400 (not 500)
        call(get("/api/stats/wrapped").param("year", "2025"), token, null, 400);
        call(get("/api/stats/wrapped").param("year", "999999").param("month", "1"), token, null, 400);

        // User search escapes LIKE wildcards so '%' doesn't dump all accounts
        JsonNode wildcardSearch = call(get("/api/users/search").param("q", "%"), token, null, 200);
        assertThat(wildcardSearch.get("content").size()).isZero();

        // Unknown API route returns 404 (not 500)
        call(get("/api/route-that-does-not-exist"), token, null, 404);
    }
}
