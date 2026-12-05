package com.carvigym.api;

import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.boot.builder.SpringApplicationBuilder;
import org.springframework.context.ConfigurableApplicationContext;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.Statement;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Verifies an on-disk H2 database populated at Flyway V9 upgrades cleanly to V10
 * and boots CarviGymApplication with Hibernate ddl-auto=validate intact, plus checks
 * strict H2 vs PostgreSQL V10 SQL parity.
 */
class V10StagedMigrationUpgradeTest {

    @Test
    void stagedOnDiskH2UpgradeFromV9ToV10ValidatesWithHibernate(@TempDir Path tempDir) throws Exception {
        Path dbBase = tempDir.resolve("carvigym-upgrade-test");
        String jdbcUrl = "jdbc:h2:file:" + dbBase.toAbsolutePath().toString().replace("\\", "/") + ";WRITE_DELAY=0";

        // 1. Migrate an isolated disk H2 database strictly up to V9
        Flyway v9Flyway = Flyway.configure()
                .dataSource(jdbcUrl, "sa", "")
                .locations("classpath:db/migration/h2")
                .target("9")
                .load();
        v9Flyway.migrate();

        // 2. Populate realistic pre-V10 rows across users, organizations, gym_classes & gym_class_bookings
        try (Connection conn = DriverManager.getConnection(jdbcUrl, "sa", "");
             Statement st = conn.createStatement()) {
            st.execute("""
                    INSERT INTO users (username, email, password_hash, display_name, weekly_goal, onboarding_completed, is_online, is_demo)
                    VALUES ('legacy_owner', 'legacy@carvigym.test', '$2a$10$abcdefghijklmnopqrstuv', 'Legacy Owner', 3, true, false, false)
                    """);
            st.execute("""
                    INSERT INTO organizations (name, slug, org_type, invite_code, owner_id, created_at, updated_at)
                    VALUES ('Legacy Gym', 'legacy-gym', 'GYM', 'GYM-LEG99', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO gym_classes (organization_id, title, category, coach_name, start_time, created_by_user_id, created_at)
                    VALUES (1, 'Legacy Strength', 'STRENGTH', 'Legacy Owner', DATEADD('DAY', 1, CURRENT_TIMESTAMP), 1, CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO gym_class_bookings (gym_class_id, user_id, status, booked_at)
                    VALUES (1, 1, 'CONFIRMED', CURRENT_TIMESTAMP)
                    """);
        }

        // 3. Boot full Spring Boot application against this V9 file DB with ddl-auto=validate -> runs V10 + validates schema!
        // Pass CLI args so they have highest Spring Boot PropertySource precedence over application.yml / application-h2.yml.
        try (ConfigurableApplicationContext ctx = new SpringApplicationBuilder(CarviGymApplication.class)
                .run(
                        "--spring.profiles.active=h2",
                        "--spring.datasource.url=" + jdbcUrl,
                        "--spring.datasource.username=sa",
                        "--spring.datasource.password=",
                        "--spring.jpa.hibernate.ddl-auto=validate",
                        "--spring.flyway.out-of-order=true",
                        "--server.port=0",
                        "--carvigym.discovery.enabled=false",
                        "--carvigym.coach.key-file=" + tempDir.resolve("no-key.txt").toAbsolutePath(),
                        "--upload.dir=" + tempDir.resolve("uploads").toAbsolutePath()
                )) {
            assertThat(ctx.isActive()).isTrue();
        }

        // 4. Verify Flyway reached V10 and legacy rows survived with nullable new V10 columns
        try (Connection conn = DriverManager.getConnection(jdbcUrl, "sa", "");
             Statement st = conn.createStatement()) {
            try (ResultSet rs = st.executeQuery("SELECT MAX(CAST(\"version\" AS INT)) FROM \"flyway_schema_history\" WHERE \"success\" = TRUE")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getInt(1)).isGreaterThanOrEqualTo(10);
            }
            try (ResultSet rs = st.executeQuery("SELECT title, recurrence_group_id FROM gym_classes WHERE id = 1")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getString(1)).isEqualTo("Legacy Strength");
                assertThat(rs.getString(2)).isNull();
            }
            try (ResultSet rs = st.executeQuery("SELECT status, attendance_marked_at, attendance_marked_by_user_id FROM gym_class_bookings WHERE id = 1")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getString(1)).isEqualTo("CONFIRMED");
                assertThat(rs.getTimestamp(2)).isNull();
                assertThat(rs.getObject(3)).isNull();
            }
        }
    }

    @Test
    void h2AndPostgresqlV10MigrationsHaveStrictStructuralParity() throws Exception {
        String h2 = Files.readString(Path.of("src/main/resources/db/migration/h2/V10__programs_measurements_b2b_pro.sql"), StandardCharsets.UTF_8);
        String pg = Files.readString(Path.of("src/main/resources/db/migration/postgresql/V10__programs_measurements_b2b_pro.sql"), StandardCharsets.UTF_8);

        assertThat(h2).contains("bigint generated by default as identity");
        assertThat(pg).contains("bigserial not null");

        String normalizedH2 = h2
                .replace("(H2)", "(DB)")
                .replace("bigint generated by default as identity", "ID_TYPE");
        String normalizedPg = pg
                .replace("(PostgreSQL)", "(DB)")
                .replace("bigserial not null", "ID_TYPE");

        assertThat(normalizedH2).isEqualTo(normalizedPg);
    }

    @Test
    void desktopLocalProfileUpgradeFromLegacyV7ThroughV8V9V10ValidatesWithHibernate(@TempDir Path tempDir) throws Exception {
        Path dbBase = tempDir.resolve("carvigym-legacy-v7-upgrade");
        String jdbcUrl = "jdbc:h2:file:" + dbBase.toAbsolutePath().toString().replace("\\", "/") + ";WRITE_DELAY=0";

        // 1. Migrate up to V5, then record a historical V7 migration row (mirroring older desktop local DBs)
        Flyway v5Flyway = Flyway.configure()
                .dataSource(jdbcUrl, "sa", "")
                .locations("classpath:db/migration/h2")
                .target("5")
                .load();
        v5Flyway.migrate();

        try (Connection conn = DriverManager.getConnection(jdbcUrl, "sa", "");
             Statement st = conn.createStatement()) {
            st.execute("""
                    INSERT INTO "flyway_schema_history"
                    ("installed_rank", "version", "description", "type", "script", "checksum", "installed_by", "installed_on", "execution_time", "success")
                    VALUES (6, '7', 'legacy desktop feature', 'SQL', 'V7__legacy_desktop.sql', 123456, 'SA', CURRENT_TIMESTAMP, 12, TRUE)
                    """);
        }

        // 2. Boot Spring Boot with desktop local Flyway settings (out-of-order + ignore missing/future + ddl-auto=validate)
        try (ConfigurableApplicationContext ctx = new SpringApplicationBuilder(CarviGymApplication.class)
                .run(
                        "--spring.profiles.active=h2",
                        "--spring.datasource.url=" + jdbcUrl,
                        "--spring.datasource.username=sa",
                        "--spring.datasource.password=",
                        "--spring.jpa.hibernate.ddl-auto=validate",
                        "--spring.flyway.out-of-order=true",
                        "--spring.flyway.ignore-migration-patterns=*:missing,*:future",
                        "--server.port=0",
                        "--carvigym.discovery.enabled=false",
                        "--carvigym.coach.key-file=" + tempDir.resolve("no-key.txt").toAbsolutePath(),
                        "--upload.dir=" + tempDir.resolve("uploads").toAbsolutePath()
                )) {
            assertThat(ctx.isActive()).isTrue();
        }

        try (Connection conn = DriverManager.getConnection(jdbcUrl, "sa", "");
             Statement st = conn.createStatement();
             ResultSet rs = st.executeQuery("SELECT MAX(CAST(\"version\" AS INT)) FROM \"flyway_schema_history\" WHERE \"success\" = TRUE")) {
            assertThat(rs.next()).isTrue();
            assertThat(rs.getInt(1)).isGreaterThanOrEqualTo(10);
        }
    }

    @Test
    void postgresqlV10MigrationSqlExecutesCleanlyInH2PostgreSqlMode(@TempDir Path tempDir) throws Exception {
        Path dbBase = tempDir.resolve("carvigym-pg-mode-v10");
        String jdbcUrl = "jdbc:h2:file:" + dbBase.toAbsolutePath().toString().replace("\\", "/")
                + ";MODE=PostgreSQL;DATABASE_TO_LOWER=TRUE;DEFAULT_NULL_ORDERING=HIGH";

        // Build V1..V9 baseline schema, then execute the exact postgresql/V10__programs_measurements_b2b_pro.sql script
        Flyway v9Flyway = Flyway.configure()
                .dataSource(jdbcUrl, "sa", "")
                .locations("classpath:db/migration/h2")
                .target("9")
                .load();
        v9Flyway.migrate();

        String pgV10Sql = Files.readString(
                Path.of("src/main/resources/db/migration/postgresql/V10__programs_measurements_b2b_pro.sql"),
                StandardCharsets.UTF_8);

        try (Connection conn = DriverManager.getConnection(jdbcUrl, "sa", "");
             Statement st = conn.createStatement()) {
            for (String stmt : pgV10Sql.split(";")) {
                String trimmed = stmt.replaceAll("(?m)^--.*$", "").trim();
                if (!trimmed.isEmpty()) {
                    st.execute(trimmed);
                }
            }
            // Verify all 3 new tables and altered columns accept writes cleanly in PostgreSQL mode
            st.execute("""
                    INSERT INTO users (username, email, password_hash, display_name, weekly_goal, onboarding_completed, is_online, is_demo)
                    VALUES ('pg_user', 'pg@carvigym.test', '$2a$10$abcdefghijklmnopqrstuv', 'PG User', 3, true, false, false)
                    """);
            st.execute("""
                    INSERT INTO training_programs (user_id, name, goal, duration_weeks, days_per_week, started_at, created_at)
                    VALUES (1, 'PG Program', 'HYPERTROPHY', 4, 3, CURRENT_DATE, CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO program_days (program_id, week_number, day_number, title)
                    VALUES (1, 1, 1, 'Full Body A')
                    """);
            st.execute("""
                    INSERT INTO body_measurements (user_id, measured_on, weight_kg, created_at)
                    VALUES (1, CURRENT_DATE, 80.5, CURRENT_TIMESTAMP)
                    """);
            try (ResultSet rs = st.executeQuery("SELECT COUNT(*) FROM program_days WHERE is_deload = FALSE")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getInt(1)).isEqualTo(1);
            }
        }
    }
}
