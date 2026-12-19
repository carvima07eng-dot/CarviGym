package com.carvigym.api;

import com.carvigym.api.boss.entity.BossDamageLog;
import com.carvigym.api.boss.repository.BossDamageLogRepository;
import com.carvigym.api.boss.service.BossFightService;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.exercise.service.ExerciseService;
import com.carvigym.api.program.dto.GenerateProgramRequest;
import com.carvigym.api.program.entity.ProgramGoal;
import com.carvigym.api.program.repository.TrainingProgramRepository;
import com.carvigym.api.program.service.ProgramService;
import com.carvigym.api.progress.entity.League;
import com.carvigym.api.progress.entity.UserProgress;
import com.carvigym.api.progress.repository.UserProgressRepository;
import com.carvigym.api.progress.service.ProgressService;
import com.carvigym.api.ranking.service.RankingService;
import com.carvigym.api.routine.repository.RoutineRepository;
import com.carvigym.api.stats.service.RecoveryService;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.workout.entity.SetType;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.flywaydb.core.Flyway;
import org.hibernate.resource.jdbc.spi.StatementInspector;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.boot.builder.SpringApplicationBuilder;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.messaging.Message;
import org.springframework.messaging.MessageChannel;
import org.springframework.messaging.simp.SimpMessageHeaderAccessor;
import org.springframework.messaging.support.AbstractSubscribableChannel;
import org.springframework.messaging.support.ChannelInterceptor;
import org.springframework.test.annotation.DirtiesContext;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.time.DayOfWeek;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.temporal.TemporalAdjusters;
import java.util.*;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.stream.Collectors;
import java.util.stream.IntStream;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest(properties = {
        "carvigym.coach.key-file=target/no-coach-key.txt",
        "upload.dir=target/test-uploads",
        "spring.jpa.properties.hibernate.session_factory.statement_inspector=com.carvigym.api.V12WorkoutScienceAndPerformanceIntegrationTest$V12SqlInspector"
})
@AutoConfigureMockMvc
@ActiveProfiles("h2")
@DirtiesContext(classMode = DirtiesContext.ClassMode.AFTER_EACH_TEST_METHOD)
class V12WorkoutScienceAndPerformanceIntegrationTest {

    public static class V12SqlInspector implements StatementInspector {
        private static final ThreadLocal<List<String>> CAPTURED = new ThreadLocal<>();

        public static void start() {
            CAPTURED.set(new ArrayList<>());
        }

        public static List<String> stop() {
            List<String> list = CAPTURED.get();
            CAPTURED.remove();
            return list != null ? list : List.of();
        }

        @Override
        public String inspect(String sql) {
            List<String> list = CAPTURED.get();
            if (list != null && sql != null) {
                list.add(sql);
            }
            return sql;
        }
    }

    @Autowired private MockMvc mvc;
    @Autowired private ObjectMapper json;
    @Autowired private JdbcTemplate jdbcTemplate;
    @Autowired private UserRepository userRepository;
    @Autowired private ExerciseRepository exerciseRepository;
    @Autowired private WorkoutRepository workoutRepository;
    @Autowired private RoutineRepository routineRepository;
    @Autowired private UserProgressRepository progressRepository;
    @Autowired private BossDamageLogRepository bossDamageLogRepository;
    @Autowired private TrainingProgramRepository trainingProgramRepository;
    @Autowired private ExerciseService exerciseService;
    @Autowired private ProgramService programService;
    @Autowired private ProgressService progressService;
    @Autowired private RankingService rankingService;
    @Autowired @Qualifier("brokerChannel") private AbstractSubscribableChannel brokerChannel;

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
    void setReplayAfterLostResponseIsIdempotentEvenAcrossConcurrentRequestsAndDeletion() throws Exception {
        String token = register("retry_sets", "Retry").get("accessToken").asText();
        long ex = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow().getId();
        long workout = call(post("/api/workouts"), token, null, 201).get("id").asLong();
        String path = "/api/workouts/" + workout;
        var payload = Map.of("exerciseId", ex, "reps", 10, "weight", 50,
                "operationId", "b44bcdfa4ea047e6b615088914f14367");
        long id;
        try (var pool = Executors.newFixedThreadPool(2)) {
            var first = pool.submit(() -> call(post(path + "/sets"), token, payload, 201));
            var replay = pool.submit(() -> call(post(path + "/sets"), token, payload, 201));
            id = first.get(10, TimeUnit.SECONDS).get("id").asLong();
            assertThat(replay.get(10, TimeUnit.SECONDS).get("id").asLong()).isEqualTo(id);
        }
        JsonNode active = call(get(path), token, null, 200);
        assertThat(active.get("sets").size()).isEqualTo(1);
        assertThat(active.get("totalVolume").asDouble()).isEqualTo(500);
        var changed = new HashMap<String, Object>(payload);
        changed.put("reps", 5);
        call(post(path + "/sets"), token, changed, 400);
        changed.put("operationId", "invalid");
        call(post(path + "/sets"), token, changed, 400);
        call(delete(path + "/sets/" + id), token, null, 204);
        call(post(path + "/sets"), token, payload, 400);
        changed.put("operationId", "a44bcdfa4ea047e6b615088914f14367");
        call(post(path + "/sets"), token, changed, 201);
        call(delete(path), token, null, 204);
        assertThat(jdbcTemplate.queryForObject("select count(*) from workout_set_operations where workout_id=?",
                Integer.class, workout)).isZero();
    }

    // ------------------------------------------------------------------ 1. V11 -> V12 Staged Upgrade + PG Parity

    @Test
    void stagedOnDiskH2UpgradeFromV11ToV12ReconcilesCatalogAndValidatesWithHibernate(@TempDir Path tempDir) throws Exception {
        Path dbBase = tempDir.resolve("carvigym-v12-upgrade");
        String jdbcUrl = "jdbc:h2:file:" + dbBase.toAbsolutePath().toString().replace("\\", "/") + ";WRITE_DELAY=0";

        // 1. Migrate an isolated on-disk H2 database strictly up to V11
        Flyway v11 = Flyway.configure()
                .dataSource(jdbcUrl, "sa", "")
                .locations("classpath:db/migration/h2")
                .target("11")
                .load();
        v11.migrate();

        // 2. Populate realistic pre-V12 rows (integer rpe=8, legacy descriptions, 2 NULL completed_workout_id program_days)
        try (Connection conn = DriverManager.getConnection(jdbcUrl, "sa", "");
             Statement st = conn.createStatement()) {
            st.execute("""
                    INSERT INTO users (username, username_normalized, email, password_hash, display_name, weekly_goal, onboarding_completed, is_online, is_demo)
                    VALUES ('V11_Lifter', 'v11_lifter', 'v11@carvigym.test', '$2a$10$abcdefghijklmnopqrstuv', 'V11 Lifter', 3, true, false, false)
                    """);
            st.execute("""
                    INSERT INTO exercises (name, muscle_group, category, description, is_default)
                    VALUES ('Press Banca', 'CHEST', 'COMPOUND', 'Press de banca con barra en banco plano', true)
                    """);
            st.execute("""
                    INSERT INTO exercises (name, muscle_group, category, description, is_default)
                    VALUES ('Encogimientos de Hombros', 'SHOULDERS', 'ISOLATION', 'Encogimientos con mancuernas', true)
                    """);
            st.execute("""
                    INSERT INTO exercises (name, muscle_group, category, description, is_default)
                    VALUES ('Elevación de Piernas', 'ABS', 'ISOLATION', 'Elevación de piernas colgado', true)
                    """);
            st.execute("""
                    INSERT INTO workouts (user_id, started_at, finished_at, is_live, total_volume, notes)
                    VALUES (1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, false, 800.0, 'Legacy note')
                    """);
            st.execute("""
                    INSERT INTO workout_sets (workout_id, exercise_id, set_number, weight, reps, rpe, estimated1rm, verified, completed_at)
                    VALUES (1, 1, 1, 100.0, 8, 8, 126.7, false, CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO training_programs (user_id, name, goal, duration_weeks, days_per_week, started_at, created_at)
                    VALUES (1, 'Legacy Meso', 'HYPERTROPHY', 4, 3, CURRENT_DATE, CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO program_days (program_id, week_number, day_number, title)
                    VALUES (1, 1, 1, 'Day 1'), (1, 1, 2, 'Day 2')
                    """);
        }

        // 3. Boot full Spring Boot app with ddl-auto=validate -> runs V12 + DataSeeder reconciliation + validates schema!
        try (ConfigurableApplicationContext ctx = new SpringApplicationBuilder(CarviGymApplication.class)
                .run(
                        "--spring.profiles.active=h2",
                        "--spring.datasource.url=" + jdbcUrl,
                        "--spring.datasource.username=sa",
                        "--spring.datasource.password=",
                        "--spring.jpa.hibernate.ddl-auto=validate",
                        "--server.port=0",
                        "--carvigym.discovery.enabled=false",
                        "--carvigym.coach.key-file=" + tempDir.resolve("no-key.txt").toAbsolutePath(),
                        "--upload.dir=" + tempDir.resolve("uploads").toAbsolutePath()
                )) {
            assertThat(ctx.isActive()).isTrue();
        }

        // 4. Verify V12 schema changes, preserved integer rpe -> double 8.0, DataSeeder reconciliation & unique constraints
        try (Connection conn = DriverManager.getConnection(jdbcUrl, "sa", "");
             Statement st = conn.createStatement()) {
            try (ResultSet rs = st.executeQuery("SELECT MAX(CAST(\"version\" AS INT)) FROM \"flyway_schema_history\" WHERE \"success\" = TRUE")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getInt(1)).isGreaterThanOrEqualTo(12);
            }
            try (ResultSet rs = st.executeQuery("SELECT rpe, set_type FROM workout_sets WHERE id = 1")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getDouble(1)).isEqualTo(8.0);
                assertThat(rs.getString(2)).isEqualTo("NORMAL");
            }
            // Verify decimal RPE 8.5 & 500-char workout notes persist cleanly
            st.execute("UPDATE workout_sets SET rpe = 8.5 WHERE id = 1");
            st.execute("UPDATE workouts SET notes = '" + "A".repeat(500) + "' WHERE id = 1");

            // Verify DataSeeder reconciled taxonomy & descriptions on pre-existing default rows
            try (ResultSet rs = st.executeQuery("SELECT equipment, difficulty, movement_pattern, default_rest_seconds FROM exercises WHERE name = 'Press Banca' AND is_default = TRUE")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getString(1)).isEqualTo("BARBELL");
                assertThat(rs.getString(2)).isEqualTo("INTERMEDIATE");
                assertThat(rs.getString(3)).isEqualTo("PUSH_HORIZONTAL");
                assertThat(rs.getInt(4)).isEqualTo(150);
            }
            try (ResultSet rs = st.executeQuery("SELECT description FROM exercises WHERE name = 'Encogimientos de Hombros' AND is_default = TRUE")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getString(1)).contains("escapular");
            }
            try (ResultSet rs = st.executeQuery("SELECT description FROM exercises WHERE name = 'Elevación de Piernas' AND is_default = TRUE")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getString(1)).contains("retroversión pélvica");
            }

            // Verify H2 unique index uq_program_days_completed_workout allows multiple NULLs but rejects duplicate non-null workout ID!
            st.execute("UPDATE program_days SET completed_workout_id = 1 WHERE week_number = 1 AND day_number = 1");
            assertThatThrownBy(() -> st.execute("UPDATE program_days SET completed_workout_id = 1 WHERE week_number = 1 AND day_number = 2"))
                    .isInstanceOf(SQLException.class);
        }

        // 5. Verify PostgreSQL V12 script structure & execute compatible DDL statements in H2 PostgreSQL mode
        String pgSql = Files.readString(Path.of("src/main/resources/db/migration/postgresql/V12__workout_science_pro.sql"), StandardCharsets.UTF_8);
        String h2Sql = Files.readString(Path.of("src/main/resources/db/migration/h2/V12__workout_science_pro.sql"), StandardCharsets.UTF_8);
        assertThat(pgSql)
                .contains("alter table workouts alter column notes set data type varchar(500)")
                .contains("and pg_table_is_visible(rel.oid)")
                .contains("and array_length(con.conkey, 1) = 1")
                .contains("alter table workout_sets alter column rpe type float(53) using rpe::double precision")
                .contains("create unique index uq_exercises_default_name on exercises (lower(name)) where is_default = true")
                .contains("create unique index uq_exercises_custom_owner_name on exercises (created_by_id, lower(name)) where is_default = false and archived = false and created_by_id is not null")
                .contains("create table user_favorite_exercises")
                .contains("create unique index uq_program_days_completed_workout on program_days (completed_workout_id) where completed_workout_id is not null");
        assertThat(h2Sql)
                .contains("bigint generated by default as identity")
                .contains("create table user_favorite_exercises")
                .contains("create unique index uq_program_days_completed_workout on program_days (completed_workout_id)");

        Path pgModeDb = tempDir.resolve("carvigym-pg-mode-v12");
        String pgJdbcUrl = "jdbc:h2:file:" + pgModeDb.toAbsolutePath().toString().replace("\\", "/")
                + ";MODE=PostgreSQL;DATABASE_TO_LOWER=TRUE;DEFAULT_NULL_ORDERING=HIGH";
        Flyway.configure()
                .dataSource(pgJdbcUrl, "sa", "")
                .locations("classpath:db/migration/h2")
                .target("11")
                .load()
                .migrate();
        // Strip PostgreSQL PL/pgSQL DO $$...$$ blocks and PG-only partial WHERE indexes / USING clauses that H2 doesn't parse
        String strippedPgSql = pgSql
                .replaceAll("(?s)do \\$\\$.*?end \\$\\$;", "")
                .replaceAll("(?m)^--.*$", "");
        try (Connection conn = DriverManager.getConnection(pgJdbcUrl, "sa", "");
             Statement st = conn.createStatement()) {
            for (String rawStmt : strippedPgSql.split(";")) {
                String stmt = rawStmt.trim();
                if (stmt.isEmpty()
                        || stmt.contains(" where ")
                        || stmt.contains(" using rpe::double precision")) {
                    continue;
                }
                st.execute(stmt);
            }
            st.execute("""
                    INSERT INTO users (username, username_normalized, email, password_hash, display_name, weekly_goal, onboarding_completed, is_online, is_demo)
                    VALUES ('PgV12', 'pgv12', 'pgv12@test.com', '$2a$10$abcdefghijklmnopqrstuv', 'PG V12', 3, true, false, false)
                    """);
            st.execute("""
                    INSERT INTO exercises (name, muscle_group, category, equipment, difficulty, movement_pattern, default_rest_seconds, archived, is_default)
                    VALUES ('PG Bench', 'CHEST', 'COMPOUND', 'BARBELL', 'INTERMEDIATE', 'PUSH_HORIZONTAL', 150, false, true)
                    """);
            st.execute("""
                    INSERT INTO user_favorite_exercises (user_id, exercise_id, created_at)
                    VALUES (1, 1, CURRENT_TIMESTAMP)
                    """);
            try (ResultSet rs = st.executeQuery("SELECT COUNT(*) FROM user_favorite_exercises")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getInt(1)).isEqualTo(1);
            }
        }
    }

    // ------------------------------------------------------------------ 2. SetTypes, Warmup Exclusion, Decimal RPE, Edit Set, Notes 500 & 80-Set Cap

    @Test
    void workoutScienceSetTypesWarmupExclusionDecimalRpeEditSetNotes500AndCap() throws Exception {
        JsonNode auth = register("sci_athlete", "Science Lifter");
        String token = auth.get("accessToken").asText();
        long benchId = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow().getId();

        long wId = call(post("/api/workouts"), token, Map.of("notes", "Inicio"), 201).get("id").asLong();

        // 1. Add WARMUP set -> excluded from totalVolume and estimated1RM
        JsonNode warmup = call(post("/api/workouts/" + wId + "/sets"), token, Map.of(
                "exerciseId", benchId, "weight", 60.0, "reps", 10, "rpe", 6.5,
                "setType", "WARMUP", "supersetGroup", "A", "notes", "Activación escapular"), 201);
        assertThat(warmup.get("setType").asText()).isEqualTo("WARMUP");
        assertThat(warmup.get("rpe").asDouble()).isEqualTo(6.5);
        assertThat(warmup.get("supersetGroup").asText()).isEqualTo("A");
        assertThat(warmup.get("notes").asText()).isEqualTo("Activación escapular");
        assertThat(warmup.get("estimated1RM").isNull()).isTrue();

        JsonNode activeAfterWarmup = call(get("/api/workouts/" + wId), token, null, 200);
        assertThat(activeAfterWarmup.get("totalVolume").asDouble()).isEqualTo(0.0);
        assertThat(activeAfterWarmup.get("workingSetsCount").asInt()).isEqualTo(0);
        assertThat(activeAfterWarmup.get("warmupSetsCount").asInt()).isEqualTo(1);

        // 2. Finishing a warmup-only workout MUST be rejected with 400!
        call(put("/api/workouts/" + wId + "/finish"), token, Map.of(), 400);

        // 3. Invalid decimal RPE / supersetGroup / notes rejected with 400
        call(post("/api/workouts/" + wId + "/sets"), token, Map.of(
                "exerciseId", benchId, "weight", 100.0, "reps", 5, "rpe", 8.3), 400);
        call(post("/api/workouts/" + wId + "/sets"), token, Map.of(
                "exerciseId", benchId, "weight", 100.0, "reps", 5, "supersetGroup", "ab"), 400);
        call(post("/api/workouts/" + wId + "/sets"), token, Map.of(
                "exerciseId", benchId, "weight", 100.0, "reps", 5, "supersetGroup", "a"), 400);
        call(post("/api/workouts/" + wId + "/sets"), token, Map.of(
                "exerciseId", benchId, "weight", 100.0, "reps", 5, "notes", "X".repeat(256)), 400);

        // 4. Add working sets (NORMAL + DROPSET + FAILURE) with decimal RPE 8.5 & 9.5
        JsonNode s2 = call(post("/api/workouts/" + wId + "/sets"), token, Map.of(
                "exerciseId", benchId, "weight", 100.0, "reps", 5, "rpe", 8.5,
                "setType", "NORMAL", "supersetGroup", "A", "notes", "Pausa 1s"), 201);
        long s2Id = s2.get("id").asLong();
        JsonNode s3 = call(post("/api/workouts/" + wId + "/sets"), token, Map.of(
                "exerciseId", benchId, "weight", 80.0, "reps", 8, "rpe", 9.5,
                "setType", "DROPSET"), 201);
        long s3Id = s3.get("id").asLong();

        // 5. PUT /api/workouts/{id}/sets/{setId} edits weight/reps/rpe/setType and recalculates 1RM & working volume
        JsonNode edited = call(put("/api/workouts/" + wId + "/sets/" + s2Id), token, Map.of(
                "weight", 110.0, "reps", 5, "rpe", 9.0, "setType", "FAILURE",
                "supersetGroup", "B", "notes", "Top set editado"), 200);
        assertThat(edited.get("weight").asDouble()).isEqualTo(110.0);
        assertThat(edited.get("rpe").asDouble()).isEqualTo(9.0);
        assertThat(edited.get("setType").asText()).isEqualTo("FAILURE");
        assertThat(edited.get("supersetGroup").asText()).isEqualTo("B");
        assertThat(edited.get("estimated1RM").asDouble()).isGreaterThan(125.0);

        // Delete s3 -> verify remaining sets renumbered 1, 2 cleanly & volume matches strictly s2 (110*5 = 550)
        call(delete("/api/workouts/" + wId + "/sets/" + s3Id), token, null, 204);
        JsonNode afterDel = call(get("/api/workouts/" + wId), token, null, 200);
        assertThat(afterDel.get("totalVolume").asDouble()).isEqualTo(550.0);
        assertThat(afterDel.get("sets").get(0).get("setNumber").asInt()).isEqualTo(1);
        assertThat(afterDel.get("sets").get(1).get("setNumber").asInt()).isEqualTo(2);

        // 6. Finish with 500-char notes -> 200 OK; verify warmup excluded from totalVolume, XP, Boss, PRs, Recovery, Wrapped!
        String longNotes = "N".repeat(500);
        JsonNode finished = call(put("/api/workouts/" + wId + "/finish"), token, Map.of("notes", longNotes), 200);
        assertThat(finished.get("notes").asText()).hasSize(500);
        assertThat(finished.get("totalVolume").asDouble()).isEqualTo(550.0);
        assertThat(finished.get("workingSetsCount").asInt()).isEqualTo(1);
        assertThat(finished.get("warmupSetsCount").asInt()).isEqualTo(1);
        // Boss damage strictly reflects working volume (550.0), NOT warmup (60*10=600)
        assertThat(finished.get("bossHit").get("damage").asDouble()).isEqualTo(550.0);
        // XP reflects 1 working set ("1 serie"), NOT 2 sets!
        assertThat(finished.get("xpAward").get("items").findValuesAsText("label")).contains("1 serie");

        // Workout history summary matches counts via batch aggregation
        JsonNode hist = call(get("/api/workouts"), token, null, 200).get("content").get(0);
        assertThat(hist.get("workingSetsCount").asInt()).isEqualTo(1);
        assertThat(hist.get("warmupSetsCount").asInt()).isEqualTo(1);
        assertThat(hist.get("totalSets").asInt()).isEqualTo(2);

        // Recovery recentSets counts only working sets (1, not 2)
        JsonNode recovery = call(get("/api/stats/recovery"), token, null, 200);
        JsonNode chestRec = findMuscle(recovery, "CHEST");
        assertThat(chestRec.get("recentSets").asInt()).isEqualTo(1);

        // Wrapped counts only working sets (1 set, 5 reps, 550 volume)
        JsonNode wrapped = call(get("/api/stats/wrapped"), token, null, 200);
        assertThat(wrapped.get("sets").asInt()).isEqualTo(1);
        assertThat(wrapped.get("reps").asInt()).isEqualTo(5);
        assertThat(wrapped.get("volume").asDouble()).isEqualTo(550.0);

        // 7. 80-set cap enforcement: 81st set rejected with 400
        long wCap = call(post("/api/workouts"), token, Map.of(), 201).get("id").asLong();
        for (int i = 0; i < 80; i++) {
            call(post("/api/workouts/" + wCap + "/sets"), token, Map.of(
                    "exerciseId", benchId, "weight", 40.0, "reps", 5), 201);
        }
        call(post("/api/workouts/" + wCap + "/sets"), token, Map.of(
                "exerciseId", benchId, "weight", 40.0, "reps", 5), 400);
        call(delete("/api/workouts/" + wCap), token, null, 204);
    }

    // ------------------------------------------------------------------ 3. Batch & Single 3-Session Exercise History

    @Test
    void batchAndSingleExerciseHistoryReturnsLatestSessionsAndExcludesWarmupsFromMetrics() throws Exception {
        JsonNode auth = register("hist3_user", "History Athlete");
        String token = auth.get("accessToken").asText();
        User user = userRepository.findById(auth.get("userId").asLong()).orElseThrow();
        Exercise bench = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow();
        Exercise squat = exerciseRepository.findByNameIgnoreCase("Sentadilla").orElseThrow();

        // Seed 4 finished workouts on different days for bench (with warmup + working set) and 2 for squat
        for (int day = 4; day >= 1; day--) {
            LocalDateTime finishedAt = LocalDateTime.now().minusDays(day);
            double workingWeight = 80.0 + (5 - day) * 5.0; // 85, 90, 95, 100
            Workout w = Workout.builder()
                    .user(user)
                    .startedAt(finishedAt.minusMinutes(40))
                    .finishedAt(finishedAt)
                    .durationMinutes(40)
                    .notes("Sesión -" + day + "d")
                    .totalVolume(workingWeight * 5.0)
                    .isLive(false)
                    .build();
            List<WorkoutSet> sets = new ArrayList<>();
            sets.add(WorkoutSet.builder()
                    .workout(w).exercise(bench).setNumber(1)
                    .weight(50.0).reps(10).rpe(6.0).setType(SetType.WARMUP)
                    .estimated1RM(null).notes("Warmup").completedAt(finishedAt.minusMinutes(20)).build());
            sets.add(WorkoutSet.builder()
                    .workout(w).exercise(bench).setNumber(2)
                    .weight(workingWeight).reps(5).rpe(8.5).setType(SetType.NORMAL)
                    .estimated1RM(Math.round(workingWeight * (1.0 + 5.0 / 30.0) * 10.0) / 10.0)
                    .notes("Top set").completedAt(finishedAt.minusMinutes(10)).build());
            if (day <= 2) {
                sets.add(WorkoutSet.builder()
                        .workout(w).exercise(squat).setNumber(1)
                        .weight(120.0).reps(5).rpe(8.0).setType(SetType.NORMAL)
                        .estimated1RM(140.0).completedAt(finishedAt.minusMinutes(5)).build());
            }
            w.setSets(sets);
            workoutRepository.saveAndFlush(w);
        }

        // Batch endpoint: GET /api/workouts/exercises/history?exerciseIds=...&sessions=3
        JsonNode batch = call(get("/api/workouts/exercises/history")
                .param("exerciseIds", bench.getId() + "," + squat.getId())
                .param("sessions", "3"), token, null, 200);

        JsonNode benchSessions = batch.get(String.valueOf(bench.getId()));
        assertThat(benchSessions.size()).isEqualTo(3);
        // Most recent first (100 kg, 95 kg, 90 kg)
        assertThat(benchSessions.get(0).get("workoutNotes").asText()).isEqualTo("Sesión -1d");
        assertThat(benchSessions.get(0).get("workingVolume").asDouble()).isEqualTo(500.0); // excludes 50*10 warmup!
        assertThat(benchSessions.get(0).get("sets").size()).isEqualTo(2); // includes both warmup & working set
        assertThat(benchSessions.get(0).get("sets").get(0).get("setType").asText()).isEqualTo("WARMUP");
        assertThat(benchSessions.get(0).get("sets").get(1).get("rpe").asDouble()).isEqualTo(8.5);
        assertThat(benchSessions.get(1).get("workingVolume").asDouble()).isEqualTo(475.0);
        assertThat(benchSessions.get(2).get("workingVolume").asDouble()).isEqualTo(450.0);

        JsonNode squatSessions = batch.get(String.valueOf(squat.getId()));
        assertThat(squatSessions.size()).isEqualTo(2);

        // Single exercise endpoint
        JsonNode single = call(get("/api/workouts/exercises/" + bench.getId() + "/history")
                .param("sessions", "2"), token, null, 200);
        assertThat(single.size()).isEqualTo(2);
    }

    @Test
    void historyRanksWorkoutsAcrossMidnightAndKeepsRecordsOutsideTheWindow() throws Exception {
        JsonNode auth = register("hist_midnight", "Night Athlete");
        String token = auth.get("accessToken").asText();
        User user = userRepository.findById(auth.get("userId").asLong()).orElseThrow();
        Exercise bench = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow();
        LocalDateTime midnight = LocalDateTime.of(2026, 1, 5, 0, 0);
        List<Long> workoutIds = new ArrayList<>();
        for (int i = 0; i < 4; i++) {
            LocalDateTime end = midnight.plusHours(Math.min(i, 2) * 3L).plusMinutes(10);
            Workout w = Workout.builder().user(user).startedAt(end.minusMinutes(30))
                    .finishedAt(end).durationMinutes(30).isLive(false).build();
            List<WorkoutSet> sets = new ArrayList<>();
            // Four workouts on the same finish date, with the last two tied on time.
            // First workout crosses midnight (2 x 400). Later workouts each total 600.
            for (int n = 1; n <= 2; n++) {
                boolean warmup = i > 0 && n == 1;
                sets.add(WorkoutSet.builder().workout(w).exercise(bench).setNumber(n)
                        .setType(warmup ? SetType.WARMUP : SetType.NORMAL)
                        .weight(i == 0 ? 80.0 : 120.0).reps(5)
                        .estimated1RM(warmup ? null : i == 0 ? 93.3 : 140.0)
                        .completedAt(end.minusMinutes(n == 1 ? 15 : 5)).build());
            }
            w.setSets(sets);
            workoutIds.add(workoutRepository.saveAndFlush(w).getId());
        }
        JsonNode sessions = call(get("/api/workouts/exercises/history")
                .param("exerciseIds", bench.getId().toString()).param("sessions", "3"),
                token, null, 200).get(bench.getId().toString());
        assertThat(sessions.size()).isEqualTo(3);
        assertThat(sessions.get(0).get("workoutId").asLong()).isEqualTo(workoutIds.get(3));
        assertThat(sessions.get(1).get("workoutId").asLong()).isEqualTo(workoutIds.get(2));
        assertThat(sessions.get(0).get("workingVolume").asDouble()).isEqualTo(600.0);
        JsonNode records = sessions.get(0).get("records");
        assertThat(records.get("ghostWorkoutId").asLong()).isEqualTo(workoutIds.getFirst());
        assertThat(records.get("ghostVolume").asDouble()).isEqualTo(800.0);
        assertThat(records.get("ghostBest1RM").asDouble()).isEqualTo(93.3);
        assertThat(records.get("best1RM").asDouble()).isEqualTo(140.0);
        assertThat(sessions.get(1).has("records")).isFalse();
    }

    // ------------------------------------------------------------------ 4. Custom Exercise CRUD, Soft-Archive, Scoped Uniqueness, Favorites & ETag 304

    @Test
    void customExerciseCrudSoftArchiveScopedUniquenessFavoritesWildcardEscapeAndETag304() throws Exception {
        JsonNode userA = register("ex_alice", "Alice");
        String tokenA = userA.get("accessToken").asText();
        JsonNode userB = register("ex_bob", "Bob");
        String tokenB = userB.get("accessToken").asText();

        // 1. ETag + Cache-Control + Vary + 304 Not Modified on GET /api/exercises
        MvcResult firstRes = mvc.perform(get("/api/exercises").header("Authorization", "Bearer " + tokenA))
                .andExpect(status().isOk())
                .andReturn();
        String etag1 = firstRes.getResponse().getHeader(HttpHeaders.ETAG);
        String cacheControl = firstRes.getResponse().getHeader(HttpHeaders.CACHE_CONTROL);
        List<String> varyHeaders = firstRes.getResponse().getHeaders(HttpHeaders.VARY);
        assertThat(etag1).isNotBlank();
        assertThat(cacheControl).contains("private").contains("max-age=600");
        assertThat(String.join(",", varyHeaders)).containsIgnoringCase("Authorization").containsIgnoringCase("Accept-Encoding");

        MvcResult notModifiedRes = mvc.perform(get("/api/exercises")
                        .header("Authorization", "Bearer " + tokenA)
                        .header(HttpHeaders.IF_NONE_MATCH, etag1))
                .andExpect(status().isNotModified())
                .andReturn();
        // Verify single non-duplicated ETag + Cache-Control + Vary on 304 Not Modified!
        assertThat(notModifiedRes.getResponse().getHeaders(HttpHeaders.ETAG)).containsExactly(etag1);
        assertThat(notModifiedRes.getResponse().getHeader(HttpHeaders.CACHE_CONTROL)).contains("private").contains("max-age=600");
        assertThat(String.join(",", notModifiedRes.getResponse().getHeaders(HttpHeaders.VARY)))
                .containsIgnoringCase("Authorization").containsIgnoringCase("Accept-Encoding");

        // 2. Wildcard escaping (% and _ must NOT match entire catalog!) & taxonomy filtering
        JsonNode pctSearch = call(get("/api/exercises").param("search", "%"), tokenA, null, 200);
        assertThat(pctSearch.size()).isZero();
        JsonNode underscoreSearch = call(get("/api/exercises").param("search", "_"), tokenA, null, 200);
        assertThat(underscoreSearch.size()).isZero();

        JsonNode barbellAdv = call(get("/api/exercises")
                .param("equipment", "BARBELL")
                .param("difficulty", "ADVANCED"), tokenA, null, 200);
        assertThat(barbellAdv.size()).isGreaterThanOrEqualTo(3);
        for (JsonNode e : barbellAdv) {
            assertThat(e.get("equipment").asText()).isEqualTo("BARBELL");
            assertThat(e.get("difficulty").asText()).isEqualTo("ADVANCED");
        }

        // 3. Scoped uniqueness: Alice & Bob can both create "Press Carvi Custom", Alice cannot duplicate her own or default "Press Banca"
        JsonNode customA = call(post("/api/exercises"), tokenA, Map.of(
                "name", "Press Carvi Custom",
                "muscleGroup", "CHEST",
                "category", "COMPOUND",
                "equipment", "DUMBBELL",
                "difficulty", "INTERMEDIATE",
                "movementPattern", "PUSH_HORIZONTAL",
                "defaultRestSeconds", 90), 201);
        long customAId = customA.get("id").asLong();
        assertThat(customA.get("equipment").asText()).isEqualTo("DUMBBELL");
        assertThat(customA.get("defaultRestSeconds").asInt()).isEqualTo(90);

        // Bob CAN create same name!
        call(post("/api/exercises"), tokenB, Map.of(
                "name", "Press Carvi Custom", "muscleGroup", "CHEST", "category", "COMPOUND"), 201);

        // Alice CANNOT duplicate her own active custom name (case-insensitive) or a default exercise name
        call(post("/api/exercises"), tokenA, Map.of(
                "name", "press carvi custom", "muscleGroup", "CHEST", "category", "COMPOUND"), 400);
        call(post("/api/exercises"), tokenA, Map.of(
                "name", "press banca", "muscleGroup", "CHEST", "category", "COMPOUND"), 400);

        // 4. PUT /api/exercises/{id}: owner succeeds, Bob gets 403, default exercise gets 403
        JsonNode updatedA = call(put("/api/exercises/" + customAId), tokenA, Map.of(
                "name", "Press Carvi Custom v2",
                "muscleGroup", "CHEST",
                "category", "COMPOUND",
                "equipment", "CABLE",
                "difficulty", "ADVANCED",
                "defaultRestSeconds", 120), 200);
        assertThat(updatedA.get("name").asText()).isEqualTo("Press Carvi Custom v2");
        assertThat(updatedA.get("equipment").asText()).isEqualTo("CABLE");

        call(put("/api/exercises/" + customAId), tokenB, Map.of(
                "name", "Hack", "muscleGroup", "CHEST", "category", "COMPOUND"), 403);
        long defaultBenchId = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow().getId();
        call(put("/api/exercises/" + defaultBenchId), tokenA, Map.of(
                "name", "Hack", "muscleGroup", "CHEST", "category", "COMPOUND"), 403);
        call(delete("/api/exercises/" + defaultBenchId), tokenA, null, 403);

        // 5. Favorites + ETag invalidation on favorite toggle
        JsonNode favRes = call(post("/api/exercises/" + customAId + "/favorite"), tokenA, null, 200);
        assertThat(favRes.get("isFavorite").asBoolean()).isTrue();
        JsonNode favsOnly = call(get("/api/exercises").param("favoritesOnly", "true"), tokenA, null, 200);
        assertThat(favsOnly.size()).isEqualTo(1);
        assertThat(favsOnly.get(0).get("id").asLong()).isEqualTo(customAId);

        // ETag changed after custom creation + favorite!
        MvcResult afterFavRes = mvc.perform(get("/api/exercises")
                        .header("Authorization", "Bearer " + tokenA)
                        .header(HttpHeaders.IF_NONE_MATCH, etag1))
                .andExpect(status().isOk())
                .andReturn();
        assertThat(afterFavRes.getResponse().getHeader(HttpHeaders.ETAG)).isNotEqualTo(etag1);

        call(delete("/api/exercises/" + customAId + "/favorite"), tokenA, null, 204);
        assertThat(call(get("/api/exercises").param("favoritesOnly", "true"), tokenA, null, 200).size()).isZero();

        // 6. Hard-delete unreferenced custom exercise vs Soft-archive referenced custom exercise (freeing the name!)
        long unusedId = call(post("/api/exercises"), tokenA, Map.of(
                "name", "Ejercicio Temporal", "muscleGroup", "BICEPS", "category", "ISOLATION"), 201).get("id").asLong();
        call(delete("/api/exercises/" + unusedId), tokenA, null, 204);
        call(get("/api/exercises/" + unusedId), tokenA, null, 404);

        // Reference customAId in a finished workout, then DELETE -> soft-archived, hidden from catalog, name freed!
        long wId = call(post("/api/workouts"), tokenA, Map.of(), 201).get("id").asLong();
        call(post("/api/workouts/" + wId + "/sets"), tokenA, Map.of(
                "exerciseId", customAId, "weight", 40.0, "reps", 10), 201);
        call(put("/api/workouts/" + wId + "/finish"), tokenA, Map.of(), 200);

        call(delete("/api/exercises/" + customAId), tokenA, null, 204);
        JsonNode onlyCustomAfterArchive = call(get("/api/exercises").param("onlyCustom", "true"), tokenA, null, 200);
        assertThat(onlyCustomAfterArchive.size()).isZero();
        // Historical workout stays intact!
        JsonNode histWorkout = call(get("/api/workouts/" + wId), tokenA, null, 200);
        assertThat(histWorkout.get("sets").get(0).get("exerciseName").asText()).isEqualTo("Press Carvi Custom v2");
        // Name is freed for re-creation by Alice!
        JsonNode recreated = call(post("/api/exercises"), tokenA, Map.of(
                "name", "Press Carvi Custom v2", "muscleGroup", "CHEST", "category", "COMPOUND"), 201);
        assertThat(recreated.get("id").asLong()).isNotEqualTo(customAId);
    }

    // ------------------------------------------------------------------ 5. Routines (Duplicate Reject, Supersets, Club Templates) & Program XP Exploit Fix

    @Test
    void routinesHardeningAndProgramFinishedWorkoutXpEnforcementAndCleanup() throws Exception {
        JsonNode owner = register("rt_owner", "Owner");
        String ownerToken = owner.get("accessToken").asText();
        JsonNode member = register("rt_member", "Member");
        String memberToken = member.get("accessToken").asText();
        JsonNode coach = register("rt_coach", "Coach");
        String coachToken = coach.get("accessToken").asText();
        long coachId = coach.get("userId").asLong();

        long benchId = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow().getId();
        long rowId = exerciseRepository.findByNameIgnoreCase("Remo con Barra").orElseThrow().getId();

        // 1. Duplicate exerciseId in routine rejected 400!
        call(post("/api/routines"), ownerToken, Map.of(
                "name", "Duplicada",
                "exercises", List.of(
                        Map.of("exerciseId", benchId, "targetSets", 3, "targetReps", "8"),
                        Map.of("exerciseId", benchId, "targetSets", 3, "targetReps", "10")
                )), 400);

        // 2. Superset group saved & copied on import; self-import does NOT inflate timesImported!
        JsonNode ssRoutine = call(post("/api/routines"), ownerToken, Map.of(
                "name", "Superserie Torso",
                "isPublic", true,
                "exercises", List.of(
                        Map.of("exerciseId", benchId, "targetSets", 3, "targetReps", "8", "supersetGroup", "A"),
                        Map.of("exerciseId", rowId, "targetSets", 3, "targetReps", "8", "supersetGroup", "A")
                )), 201);
        long ssRoutineId = ssRoutine.get("id").asLong();
        assertThat(ssRoutine.get("exercises").get(0).get("supersetGroup").asText()).isEqualTo("A");

        call(post("/api/routines/" + ssRoutineId + "/import"), ownerToken, null, 201);
        assertThat(call(get("/api/routines/" + ssRoutineId), ownerToken, null, 200).get("timesImported").asInt()).isZero();

        JsonNode importedByMember = call(post("/api/routines/" + ssRoutineId + "/import"), memberToken, null, 201);
        assertThat(importedByMember.get("exercises").get(0).get("supersetGroup").asText()).isEqualTo("A");
        assertThat(call(get("/api/routines/" + ssRoutineId), ownerToken, null, 200).get("timesImported").asInt()).isEqualTo(1);

        // Wildcard search on public routines must not match everything
        assertThat(call(get("/api/routines/public").param("search", "%"), ownerToken, null, 200).get("content").size()).isZero();

        // 3. Club template access: active member can read & import; fired LEFT coach cannot update/delete!
        JsonNode org = call(post("/api/organizations"), ownerToken, Map.of(
                "name", "Club Plantillas", "orgType", "GYM", "subscriptionTier", "PRO"), 201);
        long orgId = org.get("id").asLong();
        String invite = org.get("inviteCode").asText();
        call(post("/api/organizations/join"), memberToken, Map.of("inviteCode", invite), 200);
        call(post("/api/organizations/join"), coachToken, Map.of("inviteCode", invite), 200);
        call(put("/api/organizations/" + orgId + "/members/" + coachId), ownerToken, Map.of("role", "COACH"), 200);

        JsonNode tpl = call(post("/api/organizations/" + orgId + "/coaching/templates"), coachToken, Map.of(
                "name", "Plantilla Fuerza Club",
                "exercises", List.of(Map.of("exerciseId", benchId, "targetSets", 4, "targetReps", "5", "supersetGroup", "A"))
        ), 201);
        long tplId = tpl.get("id").asLong();

        // Active member CAN read and import club template
        JsonNode tplReadByMember = call(get("/api/routines/" + tplId), memberToken, null, 200);
        assertThat(tplReadByMember.get("name").asText()).isEqualTo("Plantilla Fuerza Club");
        JsonNode tplImported = call(post("/api/routines/" + tplId + "/import"), memberToken, null, 201);
        assertThat(tplImported.get("exercises").get(0).get("supersetGroup").asText()).isEqualTo("A");

        // Fire coach (remove from org -> LEFT) -> coach loses ALL access to the club template (GET, import, workout, PUT, DELETE)!
        call(delete("/api/organizations/" + orgId + "/members/" + coachId), ownerToken, null, 204);
        call(get("/api/routines/" + tplId), coachToken, null, 403);
        call(post("/api/routines/" + tplId + "/import"), coachToken, null, 403);
        call(post("/api/workouts"), coachToken, Map.of("routineId", tplId), 403);
        call(put("/api/routines/" + tplId), coachToken, Map.of(
                "name", "Sabotaje",
                "exercises", List.of(Map.of("exerciseId", benchId, "targetSets", 3, "targetReps", "8"))), 403);
        call(delete("/api/routines/" + tplId), coachToken, null, 403);
        // Active OWNER can still update it!
        call(put("/api/routines/" + tplId), ownerToken, Map.of(
                "name", "Plantilla Fuerza Club v2",
                "exercises", List.of(Map.of("exerciseId", benchId, "targetSets", 4, "targetReps", "6"))), 200);

        // 4. Program XP exploit fix: pre-linking an unfinished workout awards 0 XP and discarding it clears FK cleanly
        JsonNode progNoWorkouts = call(post("/api/programs/generate"), memberToken, Map.of(
                "goal", "HYPERTROPHY", "durationWeeks", 4, "daysPerWeek", 3), 201);
        long pNoWId = progNoWorkouts.get("id").asLong();
        long firstDayNoWId = progNoWorkouts.get("days").get(0).get("id").asLong();
        long unfinishedWId = call(post("/api/workouts"), memberToken, Map.of("notes", "Still active"), 201).get("id").asLong();
        JsonNode unfinishedRes = call(post("/api/programs/" + pNoWId + "/days/" + firstDayNoWId + "/complete"),
                memberToken, Map.of("workoutId", unfinishedWId), 200);
        assertThat(unfinishedRes.get("xpAwarded").asInt()).isZero();
        call(delete("/api/workouts/" + unfinishedWId), memberToken, null, 204);

        // Manual check-offs without finished workouts award 0 XP (even at 100% days!)
        for (JsonNode d : progNoWorkouts.get("days")) {
            JsonNode res = call(post("/api/programs/" + pNoWId + "/days/" + d.get("id").asLong() + "/complete"),
                    memberToken, null, 200);
            assertThat(res.get("xpAwarded").asInt()).isZero();
        }
        assertThat(call(get("/api/progress/me"), memberToken, null, 200).get("level").get("totalXp").asLong()).isZero();

        // 5. Program 75% threshold: 8/12 finished workouts (66.7%) -> NO +200 bonus; 9/12 (75%) -> +200 bonus!
        User memberEntity = userRepository.findById(member.get("userId").asLong()).orElseThrow();
        Exercise bench = exerciseRepository.findById(benchId).orElseThrow();

        JsonNode prog8 = call(post("/api/programs/generate"), memberToken, Map.of(
                "goal", "STRENGTH", "durationWeeks", 4, "daysPerWeek", 3), 201);
        long p8Id = prog8.get("id").asLong();
        long firstWorkoutId = -1L;
        for (int i = 0; i < 12; i++) {
            long dId = prog8.get("days").get(i).get("id").asLong();
            if (i < 8) {
                long wid = saveFinishedWorkout(memberEntity, bench, 90.0, 5, LocalDateTime.now().minusHours(20 - i));
                if (i == 0) firstWorkoutId = wid;
                JsonNode res = call(post("/api/programs/" + p8Id + "/days/" + dId + "/complete"),
                        memberToken, Map.of("workoutId", wid), 200);
                assertThat(res.get("xpAwarded").asInt()).isEqualTo(30);
            } else {
                JsonNode res = call(post("/api/programs/" + p8Id + "/days/" + dId + "/complete"),
                        memberToken, null, 200);
                assertThat(res.get("xpAwarded").asInt()).isZero(); // 8/12 < 75% -> NO +200 bonus!
            }
        }
        // Re-using an already linked workout on another program day is rejected 400!
        JsonNode prog9 = call(post("/api/programs/generate"), memberToken, Map.of(
                "goal", "STRENGTH", "durationWeeks", 4, "daysPerWeek", 3), 201);
        long p9Id = prog9.get("id").asLong();
        long p9Day0Id = prog9.get("days").get(0).get("id").asLong();
        call(post("/api/programs/" + p9Id + "/days/" + p9Day0Id + "/complete"),
                memberToken, Map.of("workoutId", firstWorkoutId), 400);

        // Complete 9/12 days with finished workouts + 3 manually -> earns +200 completion bonus on day 12!
        int p9TotalXp = 0;
        for (int i = 0; i < 12; i++) {
            long dId = prog9.get("days").get(i).get("id").asLong();
            if (i < 9) {
                long wid = saveFinishedWorkout(memberEntity, bench, 95.0, 5, LocalDateTime.now().minusMinutes(50 - i));
                p9TotalXp += call(post("/api/programs/" + p9Id + "/days/" + dId + "/complete"),
                        memberToken, Map.of("workoutId", wid), 200).get("xpAwarded").asInt();
            } else {
                p9TotalXp += call(post("/api/programs/" + p9Id + "/days/" + dId + "/complete"),
                        memberToken, null, 200).get("xpAwarded").asInt();
            }
        }
        assertThat(p9TotalXp).isEqualTo(9 * 30 + 200);

        // 6. Deleting an unused generated program cleans up its unused generated routines!
        JsonNode progDel = call(post("/api/programs/generate"), memberToken, Map.of(
                "goal", "ATHLETIC", "durationWeeks", 4, "daysPerWeek", 3), 201);
        long pDelId = progDel.get("id").asLong();
        long generatedRoutineId = progDel.get("days").get(0).get("routineId").asLong();
        assertThat(routineRepository.existsById(generatedRoutineId)).isTrue();
        call(delete("/api/programs/" + pDelId), memberToken, null, 204);
        assertThat(routineRepository.existsById(generatedRoutineId)).isFalse();
    }

    // ------------------------------------------------------------------ 6. Progress closeWeek Lost-Update Fix, O(1) Level, Boss Anti-Cheat/GDPR & Bulk Ranking

    @Test
    void progressCloseWeekPreservesConcurrentXpBossCapsAndPrivacyAndBulkRankingResistantToOutliers() throws Exception {
        // 1. O(1) levelOf negative & huge XP guards
        assertThat(ProgressService.levelOf(-500).getLevel()).isEqualTo(1);
        assertThat(ProgressService.levelOf(-500).getTotalXp()).isZero();
        assertThat(ProgressService.levelOf(1_000_000_000L).getLevel()).isGreaterThan(4000);

        JsonNode u1 = register("prog_conc1", "Lifter Uno");
        String t1 = u1.get("accessToken").asText();
        long u1Id = u1.get("userId").asLong();
        JsonNode u2 = register("prog_conc2", "Lifter Outlier");
        String t2 = u2.get("accessToken").asText();

        // Initialize progress row and earn XP so u1 is promoted when closing week
        call(get("/api/progress/me"), t1, null, 200);
        progressService.awardBonusXp(u1Id, 350, "Test weekly XP");

        // Simulate concurrent totalXp increment + closeWeek -> targeted UPDATE preserves totalXp cleanly & bumps @Version!
        long versionBeforeClose = progressRepository.findByUserId(u1Id).orElseThrow().getVersion();
        LocalDate thisWeek = LocalDate.now().with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
        jdbcTemplate.update("UPDATE user_progress SET total_xp = total_xp + 500 WHERE user_id = ?", u1Id);
        progressService.closeWeek(thisWeek);

        UserProgress afterClose = progressRepository.findByUserId(u1Id).orElseThrow();
        assertThat(afterClose.getLeague()).isEqualTo(League.SILVER);
        assertThat(afterClose.getLastResult()).isEqualTo("PROMOTED");
        assertThat(afterClose.getTotalXp()).isEqualTo(850L); // 350 + 500 strictly preserved!
        assertThat(afterClose.getVersion()).isEqualTo(versionBeforeClose + 1L);

        // 2. Boss GDPR privacy (no "Readiness +10%" in BossDamageLog.headline) + MAX_WORKOUT_DAMAGE 25000 cap!
        call(put("/api/wellness/metrics"), t1, Map.of(
                "sleepHours", 8.0, "energyLevel", 5, "stressLevel", 1, "sorenessLevel", 1), 200);
        long benchId = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow().getId();

        long wCap = call(post("/api/workouts"), t1, Map.of(), 201).get("id").asLong();
        // 600 kg x 100 reps = 60,000 kg volume -> must be capped at 25,000.0 boss damage!
        call(post("/api/workouts/" + wCap + "/sets"), t1, Map.of(
                "exerciseId", benchId, "weight", 600.0, "reps", 100), 201);
        JsonNode bossDone = call(put("/api/workouts/" + wCap + "/finish"), t1, Map.of(), 200);
        assertThat(bossDone.get("bossHit").get("readinessBuff").asBoolean()).isTrue();
        assertThat(bossDone.get("bossHit").get("damage").asDouble()).isEqualTo(25000.0);
        assertThat(bossDone.get("bossHit").get("headline").asText()).doesNotContain("Readiness");

        List<BossDamageLog> logs = bossDamageLogRepository.findAll();
        assertThat(logs).isNotEmpty();
        assertThat(logs.get(0).getHeadline()).doesNotContain("Readiness");

        // Boss history endpoint works cleanly with batch stats
        JsonNode bossHist = call(get("/api/boss/history"), t1, null, 200);
        assertThat(bossHist.size()).isGreaterThanOrEqualTo(1);

        // 3. RankingService bulk recalculateAllRanks + outlier P99 poisoning protection
        long wNormal = call(post("/api/workouts"), t2, Map.of(), 201).get("id").asLong();
        call(post("/api/workouts/" + wNormal + "/sets"), t2, Map.of(
                "exerciseId", benchId, "weight", 120.0, "reps", 5), 201);
        call(put("/api/workouts/" + wNormal + "/finish"), t2, Map.of(), 200);

        rankingService.recalculateAllRanks();
        JsonNode t2ChestRank = call(get("/api/rankings/me/CHEST"), t2, null, 200);
        // Even though u1 logged 600kg x 100 reps, CHEST ceiling is capped at 280kg -> t2 (~140kg 1RM) keeps solid rankPoints (> 200)!
        assertThat(t2ChestRank.get("rankPoints").asInt()).isGreaterThan(200);
    }

    // ------------------------------------------------------------------ 7. Recovery Rounding/Summary/RPE, PR Sparklines & Wrapped First Records/Monthly Streak

    @Test
    void recoveryRoundingFixSummaryRpeWeightingPrSparklinesPrivateProgressionGuardAndWrappedMonthlyStreak() throws Exception {
        // 1. Direct regression check for raw = 15.4 -> rounds to 85% FRESH -> hoursUntilFresh MUST be 0!
        assertThat(RecoveryService.consistentHoursUntilFresh(MuscleGroup.CHEST, 15.4, 85)).isZero();

        JsonNode alice = register("stat_alice", "Stats Alice");
        String tokenA = alice.get("accessToken").asText();
        User aliceUser = userRepository.findById(alice.get("userId").asLong()).orElseThrow();

        JsonNode bob = register("stat_bob", "Stats Bob");
        String tokenB = bob.get("accessToken").asText();

        // Private custom exercise progression guard (403 for Bob!)
        long privateExId = call(post("/api/exercises"), tokenA, Map.of(
                "name", "Secreto Alice", "muscleGroup", "BICEPS", "category", "ISOLATION"), 201).get("id").asLong();
        call(get("/api/stats/progression/" + privateExId), tokenB, null, 403);

        // 2. Seed 3 progressive training days on Press Banca (including a WARMUP set that must be ignored!)
        Exercise bench = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow();
        LocalDateTime now = LocalDateTime.now();
        saveWorkoutWithSets(aliceUser, now.minusDays(2), List.of(
                setOf(bench, 50.0, 10, 5.5, SetType.WARMUP, null),
                setOf(bench, 80.0, 5, 7.5, SetType.NORMAL, 93.3)
        ));
        saveWorkoutWithSets(aliceUser, now.minusDays(1), List.of(
                setOf(bench, 90.0, 5, 8.5, SetType.NORMAL, 105.0)
        ));
        saveWorkoutWithSets(aliceUser, now.minusHours(1), List.of(
                setOf(bench, 100.0, 5, 10.0, SetType.FAILURE, 116.7)
        ));

        // 3. Verify PR Sparklines & deltas on GET /api/stats/personal-records
        JsonNode prs = call(get("/api/stats/personal-records"), tokenA, null, 200);
        assertThat(prs.size()).isEqualTo(1);
        JsonNode benchPr = prs.get(0);
        assertThat(benchPr.get("best1RM").asDouble()).isEqualTo(116.7);
        assertThat(benchPr.get("previousBest1RM").asDouble()).isEqualTo(105.0);
        assertThat(benchPr.get("delta1RM").asDouble()).isEqualTo(11.7);
        assertThat(benchPr.get("deltaPercent").asDouble()).isGreaterThan(10.0);
        assertThat(benchPr.get("prCount").asInt()).isEqualTo(3);
        assertThat(benchPr.get("sparkline").size()).isEqualTo(3);
        assertThat(benchPr.get("sparkline").get(0).get("estimated1RM").asDouble()).isEqualTo(93.3);
        assertThat(benchPr.get("sparkline").get(2).get("estimated1RM").asDouble()).isEqualTo(116.7);

        // 4. Verify RecoveryDTO readinessSummary, hoursUntilFull, readyAtIso (UTC ISO-8601), RPE weighting & moderate wellness reason parity
        // Compare Bob doing 4 easy RPE 6.0 sets vs 4 FAILURE sets on different large muscles (QUADRICEPS vs HAMSTRINGS)
        User bobUser = userRepository.findById(bob.get("userId").asLong()).orElseThrow();
        Exercise squat = exerciseRepository.findByNameIgnoreCase("Sentadilla").orElseThrow();
        Exercise rdl = exerciseRepository.findByNameIgnoreCase("Peso Muerto Rumano").orElseThrow();
        saveWorkoutWithSets(bobUser, now.minusMinutes(10), List.of(
                setOf(squat, 100.0, 5, 6.0, SetType.NORMAL, 116.7),
                setOf(squat, 100.0, 5, 6.0, SetType.NORMAL, 116.7),
                setOf(squat, 100.0, 5, 6.0, SetType.NORMAL, 116.7),
                setOf(squat, 100.0, 5, 6.0, SetType.NORMAL, 116.7),
                setOf(rdl, 100.0, 5, 10.0, SetType.FAILURE, 116.7),
                setOf(rdl, 100.0, 5, 10.0, SetType.FAILURE, 116.7),
                setOf(rdl, 100.0, 5, 10.0, SetType.FAILURE, 116.7),
                setOf(rdl, 100.0, 5, 10.0, SetType.FAILURE, 116.7)
        ));
        JsonNode bobRec = call(get("/api/stats/recovery"), tokenB, null, 200);
        int quadRec = findMuscle(bobRec, "QUADRICEPS").get("recovery").asInt();
        int hamRec = findMuscle(bobRec, "HAMSTRINGS").get("recovery").asInt();
        assertThat(hamRec).as("FAILURE sets must cause more fatigue than RPE 6.0 sets").isLessThan(quadRec);

        call(put("/api/wellness/metrics"), tokenA, Map.of(
                "sleepHours", 6.0, "energyLevel", 3, "stressLevel", 3, "sorenessLevel", 3), 200);
        JsonNode rec = call(get("/api/stats/recovery"), tokenA, null, 200);
        JsonNode summary = rec.get("readinessSummary");
        assertThat(summary.get("readyMuscles").asInt()
                + summary.get("recoveringSoonMuscles").asInt()
                + summary.get("fatiguedMuscles").asInt()).isEqualTo(14);
        JsonNode chest = findMuscle(rec, "CHEST");
        assertThat(chest.get("hoursUntilFull").asInt()).isGreaterThanOrEqualTo(chest.get("hoursUntilFresh").asInt());
        assertThat(chest.get("readyAtIso").asText()).endsWith("Z");
        Instant.parse(chest.get("readyAtIso").asText()); // valid ISO-8601 UTC instant

        int effReadiness = rec.get("suggestion").get("readiness").asInt();
        assertThat(rec.get("suggestion").get("reason").asText()).contains(String.valueOf(effReadiness));

        // 5. Verify Wrapped: first-time exercise PR flagged isFirstRecord=true, WARMUP excluded, monthly streak accurate & 0 on empty month!
        JsonNode wrappedNow = call(get("/api/stats/wrapped"), tokenA, null, 200);
        assertThat(wrappedNow.get("sets").asInt()).isEqualTo(3); // excludes the WARMUP set!
        assertThat(wrappedNow.get("records").size()).isEqualTo(1);
        assertThat(wrappedNow.get("records").get(0).get("isFirstRecord").asBoolean()).isTrue();
        assertThat(wrappedNow.get("longestStreak").asInt()).isGreaterThanOrEqualTo(1);

        JsonNode wrappedEmpty = call(get("/api/stats/wrapped").param("year", "2020").param("month", "1"), tokenA, null, 200);
        assertThat(wrappedEmpty.get("workouts").asInt()).isZero();
        assertThat(wrappedEmpty.get("longestStreak").asInt()).isZero();
    }

    // ------------------------------------------------------------------ 8. Adversarial Edge Cases: Live Set Edit/Delete, Boss Club STOMP, Heatmap SQL, Concurrent Favorites & Programs, Overflow & Warmup Boss Damage

    @Test
    void adversarialRegressionSuiteLiveBroadcastsClubBossStompConcurrencyOverflowAndHeatmapSql() throws Exception {
        // 1. ProgressService.levelOf(Long.MAX_VALUE) returns immediately in O(1) without long overflow hang
        long t0 = System.nanoTime();
        var maxLvl = ProgressService.levelOf(Long.MAX_VALUE);
        assertThat(TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - t0)).isLessThan(1000L);
        assertThat(maxLvl.getLevel()).isGreaterThan(400_000_000);
        assertThat(maxLvl.getLevelXp()).isGreaterThanOrEqualTo(0L);
        assertThat(maxLvl.getLevelXpNeeded()).isPositive();

        // 2. BossFightService.computeWorkoutDamage: warmup-only workout deals 0.0 (not 150.0!); bodyweight working set deals 150.0!
        Exercise bench = exerciseRepository.findByNameIgnoreCase("Press Banca").orElseThrow();
        Workout warmupOnly = Workout.builder().sets(List.of(
                WorkoutSet.builder().exercise(bench).weight(60.0).reps(10).setType(SetType.WARMUP).build()
        )).build();
        assertThat(BossFightService.computeWorkoutDamage(warmupOnly, 0, false)).isZero();
        Workout bwWorking = Workout.builder().sets(List.of(
                WorkoutSet.builder().exercise(bench).weight(0.0).reps(15).setType(SetType.NORMAL).build()
        )).build();
        assertThat(BossFightService.computeWorkoutDamage(bwWorking, 0, false)).isEqualTo(150.0);

        // 3. Setup users + 2 clubs (orgA includes athlete; orgB does NOT)
        JsonNode athleteAuth = register("adv_athlete", "Adv Athlete");
        String athleteToken = athleteAuth.get("accessToken").asText();
        long athleteId = athleteAuth.get("userId").asLong();
        User athleteEntity = userRepository.findById(athleteId).orElseThrow();

        JsonNode otherAuth = register("adv_other", "Other User");
        String otherToken = otherAuth.get("accessToken").asText();

        JsonNode orgA = call(post("/api/organizations"), athleteToken, Map.of(
                "name", "Club Alpha", "orgType", "GYM", "subscriptionTier", "PRO"), 201);
        long orgAId = orgA.get("id").asLong();
        JsonNode orgB = call(post("/api/organizations"), otherToken, Map.of(
                "name", "Club Beta", "orgType", "GYM", "subscriptionTier", "PRO"), 201);
        long orgBId = orgB.get("id").asLong();

        // 4. Intercept STOMP brokerChannel to verify live SET_UPDATED / SET_DELETED + club-scoped BOSS_CLUB_HIT!
        List<Message<?>> capturedStomp = new CopyOnWriteArrayList<>();
        ChannelInterceptor interceptor = new ChannelInterceptor() {
            @Override
            public Message<?> preSend(Message<?> message, MessageChannel channel) {
                capturedStomp.add(message);
                return message;
            }
        };
        brokerChannel.addInterceptor(interceptor);
        try {
            // Enable readiness buff for athlete -> must appear in private HTTP response ONLY, NEVER in STOMP!
            call(put("/api/wellness/metrics"), athleteToken, Map.of(
                    "sleepHours", 8.5, "energyLevel", 5, "stressLevel", 1, "sorenessLevel", 1), 200);

            // Start LIVE workout, add 2 working sets, toggle set1 to WARMUP (SET_UPDATED), delete set2 (SET_DELETED), re-toggle set1 to NORMAL, finish!
            long liveWId = call(post("/api/workouts"), athleteToken, Map.of("isLive", true), 201).get("id").asLong();
            long s1Id = call(post("/api/workouts/" + liveWId + "/sets"), athleteToken, Map.of(
                    "exerciseId", bench.getId(), "weight", 100.0, "reps", 5, "setType", "NORMAL"), 201).get("id").asLong();
            long s2Id = call(post("/api/workouts/" + liveWId + "/sets"), athleteToken, Map.of(
                    "exerciseId", bench.getId(), "weight", 80.0, "reps", 5, "setType", "NORMAL"), 201).get("id").asLong();

            // Edit s1 -> WARMUP: working totalVolume drops from 900.0 to 400.0 and SET_UPDATED is broadcast!
            call(put("/api/workouts/" + liveWId + "/sets/" + s1Id), athleteToken, Map.of(
                    "weight", 100.0, "reps", 5, "setType", "WARMUP"), 200);
            // Delete s2 -> working totalVolume drops to 0.0 and SET_DELETED is broadcast!
            call(delete("/api/workouts/" + liveWId + "/sets/" + s2Id), athleteToken, null, 204);
            // Restore s1 to NORMAL so finish succeeds
            call(put("/api/workouts/" + liveWId + "/sets/" + s1Id), athleteToken, Map.of(
                    "weight", 100.0, "reps", 5, "setType", "NORMAL"), 200);
            JsonNode finished = call(put("/api/workouts/" + liveWId + "/finish"), athleteToken, Map.of(), 200);
            assertThat(finished.get("bossHit").get("readinessBuff").asBoolean()).isTrue();

            List<JsonNode> livePayloads = new ArrayList<>();
            List<JsonNode> bossPayloads = new ArrayList<>();
            List<JsonNode> clubAEvents = new ArrayList<>();
            List<JsonNode> clubBEvents = new ArrayList<>();
            for (Message<?> msg : capturedStomp) {
                String dest = SimpMessageHeaderAccessor.getDestination(msg.getHeaders());
                Object payload = msg.getPayload();
                JsonNode node = (payload instanceof byte[] bytes)
                        ? json.readTree(bytes)
                        : json.valueToTree(payload);
                if (("/topic/live/" + athleteId).equals(dest)) {
                    livePayloads.add(node);
                } else if ("/topic/boss".equals(dest)) {
                    bossPayloads.add(node);
                } else if (("/topic/org/" + orgAId + "/public").equals(dest)) {
                    clubAEvents.add(node);
                } else if (("/topic/org/" + orgBId + "/public").equals(dest)) {
                    clubBEvents.add(node);
                }
            }
            List<String> liveTypes = livePayloads.stream().map(n -> n.get("type").asText()).toList();
            assertThat(liveTypes).containsExactly(
                    "SET_ADDED", "SET_ADDED", "SET_UPDATED", "SET_DELETED", "SET_UPDATED", "WORKOUT_FINISHED");
            // Verify working volume updated cleanly across SET_UPDATED (NORMAL->WARMUP: 900->400) & SET_DELETED (400->0)!
            assertThat(livePayloads.get(2).get("setType").asText()).isEqualTo("WARMUP");
            assertThat(livePayloads.get(2).get("totalVolume").asDouble()).isEqualTo(400.0);
            assertThat(livePayloads.get(3).get("totalVolume").asDouble()).isEqualTo(0.0);
            assertThat(livePayloads.get(4).get("setType").asText()).isEqualTo("NORMAL");
            assertThat(livePayloads.get(4).get("totalVolume").asDouble()).isEqualTo(500.0);

            // Verify global /topic/boss & club-scoped /topic/org/{orgAId}/public NEVER leak readiness telemetry (GDPR) and isolate orgB!
            assertThat(bossPayloads).hasSize(1);
            assertThat(bossPayloads.get(0).get("readinessBuff").asBoolean()).isFalse();
            assertThat(bossPayloads.get(0).get("headline").asText()).doesNotContainIgnoringCase("Readiness");

            assertThat(clubAEvents).hasSize(1);
            assertThat(clubBEvents).isEmpty();
            assertThat(clubAEvents.get(0).get("eventType").asText()).isEqualTo("BOSS_CLUB_HIT");
            assertThat(clubAEvents.get(0).get("organizationId").asLong()).isEqualTo(orgAId);
            assertThat(clubAEvents.get(0).get("summary").asText()).doesNotContainIgnoringCase("Readiness");
            assertThat(clubAEvents.get(0).get("hit").get("readinessBuff").asBoolean()).isFalse();
            assertThat(clubAEvents.get(0).get("hit").get("headline").asText()).doesNotContainIgnoringCase("Readiness");
        } finally {
            brokerChannel.removeInterceptor(interceptor);
        }

        // 5. Batch history edge cases: >50 IDs rejected 400; another user's private custom exercise leaks nothing (returns [])
        String fiftyOneIds = IntStream.rangeClosed(1, 51).mapToObj(String::valueOf).collect(Collectors.joining(","));
        call(get("/api/workouts/exercises/history").param("exerciseIds", fiftyOneIds), athleteToken, null, 400);
        long otherPrivateExId = call(post("/api/exercises"), otherToken, Map.of(
                "name", "Secreto Privado Beta", "muscleGroup", "BICEPS", "category", "ISOLATION"), 201).get("id").asLong();
        JsonNode crossHistory = call(get("/api/workouts/exercises/history")
                .param("exerciseIds", String.valueOf(otherPrivateExId)), athleteToken, null, 200);
        assertThat(crossHistory.get(String.valueOf(otherPrivateExId)).size()).isZero();

        // 6. Heatmap SQL check: must NOT join/hydrate workout_sets rows via EntityGraph!
        V12SqlInspector.start();
        List<String> heatmapSql;
        try {
            call(get("/api/stats/heatmap").param("weeks", "16"), athleteToken, null, 200);
        } finally {
            heatmapSql = V12SqlInspector.stop();
        }
        long workoutEntityJoinOnSets = heatmapSql.stream()
                .map(s -> s.toLowerCase(Locale.ROOT))
                .filter(s -> s.contains("from workouts") && s.contains("join workout_sets"))
                .count();
        assertThat(workoutEntityJoinOnSets).as("Heatmap must use lightweight query without sets EntityGraph").isZero();

        // 7. Concurrent double-favorite & concurrent first-time program generation (zero 500s / UnexpectedRollback / duplicate active programs!)
        ExecutorService pool = Executors.newFixedThreadPool(4);
        try {
            CountDownLatch favGate = new CountDownLatch(1);
            Future<?> fav1 = pool.submit(() -> {
                awaitQuietly(favGate);
                return exerciseService.addFavorite(bench.getId(), athleteEntity);
            });
            Future<?> fav2 = pool.submit(() -> {
                awaitQuietly(favGate);
                return exerciseService.addFavorite(bench.getId(), athleteEntity);
            });
            favGate.countDown();
            assertThat(fav1.get(10, TimeUnit.SECONDS)).isNotNull();
            assertThat(fav2.get(10, TimeUnit.SECONDS)).isNotNull();

            GenerateProgramRequest genReq = new GenerateProgramRequest();
            genReq.setGoal(ProgramGoal.HYPERTROPHY);
            genReq.setDurationWeeks(4);
            genReq.setDaysPerWeek(3);
            CountDownLatch progGate = new CountDownLatch(1);
            Future<?> p1 = pool.submit(() -> {
                awaitQuietly(progGate);
                return programService.generateProgram(athleteEntity, genReq);
            });
            Future<?> p2 = pool.submit(() -> {
                awaitQuietly(progGate);
                return programService.generateProgram(athleteEntity, genReq);
            });
            progGate.countDown();
            assertThat(p1.get(15, TimeUnit.SECONDS)).isNotNull();
            assertThat(p2.get(15, TimeUnit.SECONDS)).isNotNull();
            assertThat(trainingProgramRepository.findByUserIdAndActiveTrue(athleteId)).hasSize(1);
        } finally {
            pool.shutdownNow();
        }
    }

    private static void awaitQuietly(CountDownLatch latch) {
        try {
            latch.await(5, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    private long saveFinishedWorkout(User user, Exercise ex, double weight, int reps, LocalDateTime finishedAt) {
        return saveWorkoutWithSets(user, finishedAt, List.of(
                setOf(ex, weight, reps, 8.0, SetType.NORMAL, Math.round(weight * (1.0 + reps / 30.0) * 10.0) / 10.0)));
    }

    private record RawSet(Exercise ex, double weight, int reps, Double rpe, SetType type, Double e1rm) {}

    private static RawSet setOf(Exercise ex, double weight, int reps, Double rpe, SetType type, Double e1rm) {
        return new RawSet(ex, weight, reps, rpe, type, e1rm);
    }

    private long saveWorkoutWithSets(User user, LocalDateTime finishedAt, List<RawSet> rawSets) {
        double workingVol = rawSets.stream()
                .filter(s -> s.type().isWorkingSet())
                .mapToDouble(s -> s.weight() * s.reps())
                .sum();
        Workout w = Workout.builder()
                .user(user)
                .startedAt(finishedAt.minusMinutes(30))
                .finishedAt(finishedAt)
                .durationMinutes(30)
                .totalVolume(workingVol)
                .isLive(false)
                .build();
        List<WorkoutSet> list = new ArrayList<>();
        int n = 1;
        for (RawSet rs : rawSets) {
            list.add(WorkoutSet.builder()
                    .workout(w)
                    .exercise(rs.ex())
                    .setNumber(n++)
                    .weight(rs.weight())
                    .reps(rs.reps())
                    .rpe(rs.rpe())
                    .setType(rs.type())
                    .estimated1RM(rs.e1rm())
                    .completedAt(finishedAt.minusMinutes(5))
                    .build());
        }
        w.setSets(list);
        return workoutRepository.saveAndFlush(w).getId();
    }

    private static JsonNode findMuscle(JsonNode recovery, String muscleGroup) {
        for (JsonNode m : recovery.get("muscles")) {
            if (muscleGroup.equals(m.get("muscleGroup").asText())) {
                return m;
            }
        }
        throw new AssertionError("Muscle not found: " + muscleGroup);
    }
}
