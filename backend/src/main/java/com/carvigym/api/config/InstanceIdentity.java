package com.carvigym.api.config;

import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.env.Environment;
import org.springframework.core.env.Profiles;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.UUID;

/**
 * Stable identifier for this CarviGym backend instance.
 * Persisted in ~/.carvigym/instance-id under the desktop {@code local} profile so LAN discovery
 * and health checks can uniquely distinguish this installation across restarts.
 */
@Slf4j
@Component
public class InstanceIdentity {

    private final String instanceId;
    private final Long parentPid;

    public InstanceIdentity(Environment environment,
                            @Value("${carvigym.parent-pid:}") String rawParentPid,
                            @Value("${carvigym.instance-id-file:${user.home}/.carvigym/instance-id}") String idFilePath) {
        this.parentPid = parseParentPid(rawParentPid);
        if (environment.acceptsProfiles(Profiles.of("local"))) {
            this.instanceId = loadOrCreateLocalId(Path.of(idFilePath));
        } else {
            this.instanceId = UUID.randomUUID().toString();
        }
    }

    public String getInstanceId() {
        return instanceId;
    }

    public Long getParentPid() {
        return parentPid;
    }

    private static String loadOrCreateLocalId(Path file) {
        try {
            if (Files.isRegularFile(file)) {
                String existing = Files.readString(file, StandardCharsets.UTF_8).trim();
                try {
                    UUID.fromString(existing);
                    return existing;
                } catch (IllegalArgumentException ignored) {
                    log.warn("instance-id corrupto en {}; se regenerará.", file);
                }
            }
            String generated = UUID.randomUUID().toString();
            SecureFilePermissions.writeRestrictedAtomically(file, generated + System.lineSeparator());
            return generated;
        } catch (IOException e) {
            log.warn("No se pudo persistir instance-id en {}: {}", file, e.getMessage());
            return UUID.randomUUID().toString();
        }
    }

    private static Long parseParentPid(String raw) {
        if (raw == null || raw.isBlank()) {
            return null;
        }
        try {
            long value = Long.parseLong(raw.trim());
            return value > 0 ? value : null;
        } catch (NumberFormatException e) {
            return null;
        }
    }
}
