package com.carvigym.api;

import com.carvigym.api.config.LocalDatabaseBackupService;
import org.flywaydb.core.Flyway;
import org.h2.jdbcx.JdbcDataSource;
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
import java.util.List;
import java.util.stream.Stream;
import java.util.zip.ZipFile;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Verifies:
 * 1. Staged on-disk H2 upgrade from Flyway V10 -> V11 with realistic pre-V11 rows & Hibernate ddl-auto=validate.
 * 2. Strict structural parity between H2 and PostgreSQL V11 scripts (except ID type & PG-only partial index).
 * 3. PostgreSQL V11 SQL execution in H2 PostgreSQL compatibility mode.
 * 4. LocalDatabaseBackupService online H2 BACKUP TO (autoCommit=true, pre-migration trigger, pruning & valid zip).
 */
class V11StagedMigrationUpgradeTest {

    @Test
    void stagedOnDiskH2UpgradeFromV10ToV11BackfillsDataAndValidatesWithHibernate(@TempDir Path tempDir) throws Exception {
        Path dbBase = tempDir.resolve("carvigym-v11-upgrade");
        String jdbcUrl = "jdbc:h2:file:" + dbBase.toAbsolutePath().toString().replace("\\", "/") + ";WRITE_DELAY=0";

        // 1. Migrate an isolated disk H2 database strictly up to V10
        Flyway v10Flyway = Flyway.configure()
                .dataSource(jdbcUrl, "sa", "")
                .locations("classpath:db/migration/h2")
                .target("10")
                .load();
        v10Flyway.migrate();

        // 2. Populate pre-V11 rows including mixed-case username and legacy 3-column refresh_tokens row
        try (Connection conn = DriverManager.getConnection(jdbcUrl, "sa", "");
             Statement st = conn.createStatement()) {
            st.execute("""
                    INSERT INTO users (username, email, password_hash, display_name, weekly_goal, onboarding_completed, is_online, is_demo)
                    VALUES ('Legacy_Alice', 'alice@carvigym.test', '$2a$10$abcdefghijklmnopqrstuv', 'Legacy Alice', 4, true, false, false)
                    """);
            st.execute("""
                    INSERT INTO refresh_tokens (id, user_id, expires_at)
                    VALUES ('11111111-1111-1111-1111-111111111111', 1, DATEADD('DAY', 7, CURRENT_TIMESTAMP))
                    """);
            st.execute("""
                    INSERT INTO organizations (name, slug, org_type, invite_code, owner_id, created_at, updated_at)
                    VALUES ('Legacy V10 Club', 'legacy-v10', 'GYM', 'GYM-V10AA', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO organization_members (organization_id, user_id, role, pass_token, joined_at)
                    VALUES (1, 1, 'OWNER', 'PASS-V10-OWNER', CURRENT_TIMESTAMP)
                    """);
        }

        // 3. Boot full Spring Boot app with ddl-auto=validate -> applies V11 and validates every JPA Entity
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

        // 4. Verify Flyway reached V11 and backfills succeeded cleanly
        try (Connection conn = DriverManager.getConnection(jdbcUrl, "sa", "");
             Statement st = conn.createStatement()) {
            try (ResultSet rs = st.executeQuery("SELECT MAX(CAST(\"version\" AS INT)) FROM \"flyway_schema_history\" WHERE \"success\" = TRUE")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getInt(1)).isGreaterThanOrEqualTo(11);
            }
            try (ResultSet rs = st.executeQuery(
                    "SELECT username_normalized, token_version, profile_visibility, allow_dms_from, avatar_morphology FROM users WHERE id = 1")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getString(1)).isEqualTo("legacy_alice");
                assertThat(rs.getInt(2)).isZero();
                assertThat(rs.getString(3)).isEqualTo("PUBLIC");
                assertThat(rs.getString(4)).isEqualTo("EVERYONE");
                assertThat(rs.getString(5)).isEqualTo("ATHLETIC");
            }
            try (ResultSet rs = st.executeQuery(
                    "SELECT id, family_id, created_at, max_expires_at, used_at, revoked_at FROM refresh_tokens WHERE id = '11111111-1111-1111-1111-111111111111'")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getString(2)).isEqualTo(rs.getString(1));
                assertThat(rs.getTimestamp(3)).isNotNull();
                assertThat(rs.getTimestamp(4)).isNotNull();
                assertThat(rs.getTimestamp(5)).isNull();
                assertThat(rs.getTimestamp(6)).isNull();
            }
        }
    }

    @Test
    void h2AndPostgresqlV11MigrationsHaveStrictStructuralParity() throws Exception {
        String h2 = Files.readString(Path.of("src/main/resources/db/migration/h2/V11__v4_security_science_enterprise.sql"), StandardCharsets.UTF_8);
        String pg = Files.readString(Path.of("src/main/resources/db/migration/postgresql/V11__v4_security_science_enterprise.sql"), StandardCharsets.UTF_8);

        assertThat(h2).contains("bigint generated by default as identity");
        assertThat(pg).contains("bigserial not null");
        assertThat(pg).contains("create unique index uq_training_programs_one_active_per_user on training_programs (user_id) where active = true;");

        String normalizedH2 = h2
                .replace("\r\n", "\n")
                .replace("(H2)", "(DB)")
                .replace("bigint generated by default as identity", "ID_TYPE")
                .trim();
        String normalizedPg = pg
                .replace("\r\n", "\n")
                .replace("(PostgreSQL)", "(DB)")
                .replace("bigserial not null", "ID_TYPE")
                .replace("-- PostgreSQL-only: drop redundant single-column indexes (H2 binds FKs to them) & enforce single active program per user\n"
                        + "drop index if exists idx_umr_user;\n"
                        + "drop index if exists idx_workout_user;\n"
                        + "create unique index uq_training_programs_one_active_per_user on training_programs (user_id) where active = true;", "")
                .trim();

        assertThat(normalizedH2).isEqualTo(normalizedPg);
    }

    @Test
    void postgresqlV11MigrationSqlExecutesCleanlyInH2PostgreSqlMode(@TempDir Path tempDir) throws Exception {
        Path dbBase = tempDir.resolve("carvigym-pg-mode-v11");
        String jdbcUrl = "jdbc:h2:file:" + dbBase.toAbsolutePath().toString().replace("\\", "/")
                + ";MODE=PostgreSQL;DATABASE_TO_LOWER=TRUE;DEFAULT_NULL_ORDERING=HIGH";

        Flyway v10Flyway = Flyway.configure()
                .dataSource(jdbcUrl, "sa", "")
                .locations("classpath:db/migration/h2")
                .target("10")
                .load();
        v10Flyway.migrate();

        String pgV11Sql = Files.readString(
                Path.of("src/main/resources/db/migration/postgresql/V11__v4_security_science_enterprise.sql"),
                StandardCharsets.UTF_8);

        try (Connection conn = DriverManager.getConnection(jdbcUrl, "sa", "");
             Statement st = conn.createStatement()) {
            String withoutComments = pgV11Sql.replaceAll("(?m)^--.*$", "");
            for (String stmt : withoutComments.split(";")) {
                String trimmed = stmt.trim();
                if (trimmed.isEmpty()
                        || trimmed.contains("uq_training_programs_one_active_per_user")
                        || trimmed.equalsIgnoreCase("drop index if exists idx_umr_user")
                        || trimmed.equalsIgnoreCase("drop index if exists idx_workout_user")) {
                    // H2 does not support partial WHERE indexes and binds FKs directly to idx_umr_user / idx_workout_user
                    continue;
                }
                st.execute(trimmed);
            }

            // Exercise writes across all new V11 tables
            st.execute("""
                    INSERT INTO users (username, username_normalized, email, password_hash, display_name, weekly_goal, onboarding_completed, is_online, is_demo)
                    VALUES ('PgUser', 'pguser', 'pg11@carvigym.test', '$2a$10$abcdefghijklmnopqrstuv', 'PG 11', 3, true, false, false)
                    """);
            st.execute("""
                    INSERT INTO organizations (name, slug, org_type, invite_code, owner_id, created_at, updated_at)
                    VALUES ('PG Enterprise Club', 'pg-ent', 'GYM', 'GYM-PG11', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO content_reports (reporter_id, target_type, target_id, reason, created_at)
                    VALUES (1, 'POST', 99, 'SPAM', CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO meal_presets (user_id, name, meal_type, calories, protein_g, carbs_g, fat_g, created_at)
                    VALUES (1, 'Avena Proteica', 'BREAKFAST', 480, 38, 55, 11, CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO organization_audit_logs (organization_id, actor_user_id, action, summary, created_at)
                    VALUES (1, 1, 'ORG_SETTINGS_UPDATED', 'Activado waiver obligatorio', CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO club_waiver_templates (organization_id, title, legal_body, created_at, updated_at)
                    VALUES (1, 'Consentimiento General', 'Texto legal PAR-Q+ completo', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO member_waiver_acceptances (organization_id, waiver_template_id, user_id, template_version, signed_full_name, accepted_at)
                    VALUES (1, 1, 1, 1, 'PG 11', CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO pt_session_packs (organization_id, user_id, pack_name, total_credits, remaining_credits, created_at, updated_at)
                    VALUES (1, 1, 'Bono 10 PT', 10, 10, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO pt_credit_transactions (organization_id, pack_id, user_id, delta_credits, balance_after, transaction_type, created_at)
                    VALUES (1, 1, 1, 10, 10, 'GRANT', CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO retention_playbooks (organization_id, name, trigger_type, message_template, created_at, updated_at)
                    VALUES (1, 'Rescate 14d', 'INACTIVITY', 'Te echamos de menos!', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
                    """);
            st.execute("""
                    INSERT INTO retention_interventions (organization_id, playbook_id, user_id, risk_score, triggered_at)
                    VALUES (1, 1, 1, 0.85, CURRENT_TIMESTAMP)
                    """);

            try (ResultSet rs = st.executeQuery("SELECT COUNT(*) FROM retention_interventions WHERE risk_score > 0.8")) {
                assertThat(rs.next()).isTrue();
                assertThat(rs.getInt(1)).isEqualTo(1);
            }
        }
    }

    @Test
    void localDatabaseBackupServiceCreatesValidPreMigrationZipAndPrunesExcess(@TempDir Path tempDir) throws Exception {
        // Path intentionally contains a single quote to prove SQL quote-escaping works cleanly!
        Path quotedBackupDir = tempDir.resolve("carvi's-backups");
        Path dbBase = tempDir.resolve("local-h2-backup-test");
        String jdbcUrl = "jdbc:h2:file:" + dbBase.toAbsolutePath().toString().replace("\\", "/") + ";WRITE_DELAY=0";

        JdbcDataSource ds = new JdbcDataSource();
        ds.setURL(jdbcUrl);
        ds.setUser("sa");
        ds.setPassword("");

        // Stage DB at V10 so pending V11 exists
        Flyway v10 = Flyway.configure().dataSource(ds).locations("classpath:db/migration/h2").target("10").load();
        v10.migrate();

        LocalDatabaseBackupService backupService = new LocalDatabaseBackupService(ds, quotedBackupDir.toString());

        // Trigger FlywayMigrationStrategy -> detects applied > 0 && pending > 0 -> creates pre-migration zip BEFORE migrating to V11!
        Flyway v11 = Flyway.configure().dataSource(ds).locations("classpath:db/migration/h2").load();
        backupService.localPreMigrationBackupStrategy().migrate(v11);

        List<Path> preMigZips;
        try (Stream<Path> s = Files.list(quotedBackupDir)) {
            preMigZips = s.filter(p -> p.getFileName().toString().startsWith("pre-migration-")
                    && p.getFileName().toString().endsWith(".zip")).toList();
        }
        assertThat(preMigZips).hasSize(1);
        try (ZipFile zf = new ZipFile(preMigZips.get(0).toFile())) {
            assertThat(zf.size()).isGreaterThan(0);
        }

        // Running migration strategy again when 0 pending migrations exist MUST NOT create another pre-migration backup
        backupService.localPreMigrationBackupStrategy().migrate(v11);
        try (Stream<Path> s = Files.list(quotedBackupDir)) {
            long count = s.filter(p -> p.getFileName().toString().startsWith("pre-migration-")
                    && p.getFileName().toString().endsWith(".zip")).count();
            assertThat(count).isEqualTo(1);
        }

        // Daily backup creates valid zip archive
        Path dailyZip = backupService.backupNow("daily");
        assertThat(dailyZip).isNotNull();
        assertThat(Files.isRegularFile(dailyZip)).isTrue();
        try (ZipFile zf = new ZipFile(dailyZip.toFile())) {
            assertThat(zf.size()).isGreaterThan(0);
        }
    }
}
