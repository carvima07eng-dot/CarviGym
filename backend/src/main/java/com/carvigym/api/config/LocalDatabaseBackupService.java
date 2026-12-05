package com.carvigym.api.config;

import lombok.extern.slf4j.Slf4j;
import org.flywaydb.core.api.MigrationInfoService;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.flyway.FlywayMigrationStrategy;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Profile;
import org.springframework.context.event.EventListener;
import org.springframework.scheduling.annotation.Scheduled;

import javax.sql.DataSource;
import java.io.IOException;
import java.nio.file.*;
import java.sql.Connection;
import java.sql.SQLException;
import java.sql.Statement;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.Comparator;
import java.util.List;
import java.util.UUID;
import java.util.stream.Stream;

/**
 * Automatic rolling online H2 database backups for desktop ({@code local}) installations:
 * <ul>
 *   <li>Takes an automatic pre-migration snapshot ONLY when an existing DB has pending Flyway migrations.</li>
 *   <li>Takes daily rolling backups (plus on startup if today's daily archive does not yet exist).</li>
 *   <li>Retains the 7 most recent daily backups and 3 most recent pre-migration backups with owner-only ACLs.</li>
 * </ul>
 */
@Slf4j
@Configuration
@Profile("local")
public class LocalDatabaseBackupService {

    private static final int KEEP_DAILY = 7;
    private static final int KEEP_PRE_MIGRATION = 3;
    private static final DateTimeFormatter TS_FORMAT = DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss-SSS");
    private static final DateTimeFormatter DAY_FORMAT = DateTimeFormatter.ofPattern("yyyyMMdd");

    private final DataSource dataSource;
    private final Path backupDir;

    public LocalDatabaseBackupService(
            DataSource dataSource,
            @Value("${carvigym.backup.dir:${user.home}/.carvigym/backups}") String backupDirPath) {
        this.dataSource = dataSource;
        this.backupDir = Path.of(backupDirPath).toAbsolutePath().normalize();
    }

    @Bean
    public FlywayMigrationStrategy localPreMigrationBackupStrategy() {
        return flyway -> {
            MigrationInfoService info = flyway.info();
            if (info.applied().length > 0 && info.pending().length > 0) {
                log.info("Detectadas {} migraciones Flyway pendientes sobre una base de datos existente; creando copia de seguridad previa...",
                        info.pending().length);
                backupFromDataSource(flyway.getConfiguration().getDataSource(), "pre-migration");
            }
            flyway.migrate();
        };
    }

    @EventListener(ApplicationReadyEvent.class)
    public void ensureDailyBackupOnStartup() {
        String todayPrefix = "daily-" + LocalDate.now().format(DAY_FORMAT);
        try {
            if (Files.isDirectory(backupDir)) {
                try (Stream<Path> stream = Files.list(backupDir)) {
                    boolean hasToday = stream.anyMatch(p -> p.getFileName().toString().startsWith(todayPrefix)
                            && p.getFileName().toString().endsWith(".zip"));
                    if (hasToday) {
                        return;
                    }
                }
            }
            backupFromDataSource(dataSource, "daily");
        } catch (Exception e) {
            log.warn("No se pudo comprobar o crear la copia de seguridad diaria al arrancar: {}", e.getMessage());
        }
    }

    @Scheduled(cron = "0 30 3 * * *")
    public void scheduledDailyBackup() {
        backupFromDataSource(dataSource, "daily");
    }

    public Path backupNow(String prefix) {
        return backupFromDataSource(dataSource, prefix);
    }

    public Path backupFromDataSource(DataSource ds, String prefix) {
        if (ds == null) {
            return null;
        }
        String safePrefix = "pre-migration".equals(prefix) ? "pre-migration" : "daily";
        Path tmpFile = null;
        try (Connection conn = ds.getConnection()) {
            String url = conn.getMetaData().getURL();
            if (url == null || !url.startsWith("jdbc:h2:") || url.contains(":mem:")) {
                return null;
            }

            boolean previousAutoCommit = conn.getAutoCommit();
            if (!previousAutoCommit) {
                conn.setAutoCommit(true);
            }
            try {
                Files.createDirectories(backupDir);
                SecureFilePermissions.restrictToOwner(backupDir);

                String timestamp = LocalDateTime.now().format(TS_FORMAT);
                String nonce = UUID.randomUUID().toString().substring(0, 8);
                Path finalFile = backupDir.resolve(safePrefix + "-" + timestamp + ".zip");
                tmpFile = backupDir.resolve(safePrefix + "-" + timestamp + "-" + nonce + ".zip.tmp");

                String escapedTmp = tmpFile.toAbsolutePath().normalize().toString().replace("'", "''");
                try (Statement st = conn.createStatement()) {
                    st.execute("BACKUP TO '" + escapedTmp + "'");
                }

                SecureFilePermissions.restrictToOwner(tmpFile);
                try {
                    Files.move(tmpFile, finalFile, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
                } catch (AtomicMoveNotSupportedException e) {
                    Files.move(tmpFile, finalFile, StandardCopyOption.REPLACE_EXISTING);
                }
                SecureFilePermissions.restrictToOwner(finalFile);
                tmpFile = null;

                pruneOldBackups(safePrefix, "pre-migration".equals(safePrefix) ? KEEP_PRE_MIGRATION : KEEP_DAILY);
                log.info("Copia de seguridad H2 creada en {}", finalFile);
                return finalFile;
            } finally {
                if (!previousAutoCommit) {
                    try {
                        conn.setAutoCommit(false);
                    } catch (SQLException ignored) {
                    }
                }
            }
        } catch (Exception e) {
            log.warn("Error al crear copia de seguridad H2 ({}): {}", safePrefix, e.getMessage());
            if (tmpFile != null) {
                try {
                    Files.deleteIfExists(tmpFile);
                } catch (IOException ignored) {
                }
            }
            return null;
        }
    }

    private void pruneOldBackups(String prefix, int keepCount) {
        try (Stream<Path> stream = Files.list(backupDir)) {
            List<Path> matching = stream
                    .filter(Files::isRegularFile)
                    .filter(p -> {
                        String name = p.getFileName().toString();
                        return name.startsWith(prefix + "-") && name.endsWith(".zip");
                    })
                    .sorted(Comparator.comparing((Path p) -> p.getFileName().toString()).reversed())
                    .toList();
            for (int i = keepCount; i < matching.size(); i++) {
                Files.deleteIfExists(matching.get(i));
            }
        } catch (IOException e) {
            log.debug("No se pudieron purgar copias de seguridad antiguas en {}: {}", backupDir, e.getMessage());
        }
    }
}
