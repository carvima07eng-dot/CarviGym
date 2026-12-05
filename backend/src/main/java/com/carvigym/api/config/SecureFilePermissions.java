package com.carvigym.api.config;

import lombok.extern.slf4j.Slf4j;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.nio.file.attribute.*;
import java.util.ArrayList;
import java.util.EnumSet;
import java.util.List;
import java.util.Set;

/**
 * Applies owner-only filesystem permissions across both POSIX (chmod 600/700)
 * and Windows NTFS (explicit ACL granting full control only to owner + NT AUTHORITY\SYSTEM,
 * replacing inherited entries).
 */
@Slf4j
public final class SecureFilePermissions {

    private static final Set<AclEntryPermission> ALL_ACL_PERMS = EnumSet.allOf(AclEntryPermission.class);

    private SecureFilePermissions() {
    }

    public static void restrictToOwner(Path path) {
        if (path == null || !Files.exists(path)) {
            return;
        }
        try {
            PosixFileAttributeView posix = Files.getFileAttributeView(path, PosixFileAttributeView.class);
            if (posix != null) {
                String mode = Files.isDirectory(path) ? "rwx------" : "rw-------";
                posix.setPermissions(PosixFilePermissions.fromString(mode));
                return;
            }
        } catch (UnsupportedOperationException | IOException e) {
            log.debug("POSIX permissions unavailable for {}: {}", path, e.getMessage());
        }

        try {
            AclFileAttributeView aclView = Files.getFileAttributeView(path, AclFileAttributeView.class);
            if (aclView != null) {
                UserPrincipal owner = aclView.getOwner();
                List<AclEntry> entries = new ArrayList<>(2);
                entries.add(buildOwnerEntry(owner, Files.isDirectory(path)));

                try {
                    UserPrincipal system = path.getFileSystem()
                            .getUserPrincipalLookupService()
                            .lookupPrincipalByName("NT AUTHORITY\\SYSTEM");
                    if (system != null && !system.equals(owner)) {
                        entries.add(buildOwnerEntry(system, Files.isDirectory(path)));
                    }
                } catch (IOException ignored) {
                    // SYSTEM account lookup not available on non-English or sandboxed environments; owner ACE is sufficient.
                }

                // Replacing the ACL with explicit ACEs (no INHERITED flags) removes world/Users read access.
                aclView.setAcl(entries);
            }
        } catch (UnsupportedOperationException | IOException e) {
            log.warn("No se pudieron restringir permisos ACL en {}: {}", path, e.getMessage());
        }
    }

    public static void writeRestrictedAtomically(Path target, String content) throws IOException {
        Path parent = target.toAbsolutePath().normalize().getParent();
        if (parent != null) {
            boolean existed = Files.exists(parent);
            Files.createDirectories(parent);
            if (!existed) {
                restrictToOwner(parent);
            }
        }
        Path tmp = Files.createTempFile(parent, target.getFileName().toString() + ".", ".tmp");
        try {
            Files.writeString(tmp, content, StandardCharsets.UTF_8,
                    StandardOpenOption.WRITE, StandardOpenOption.TRUNCATE_EXISTING);
            restrictToOwner(tmp);
            try {
                Files.move(tmp, target, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
            } catch (AtomicMoveNotSupportedException e) {
                Files.move(tmp, target, StandardCopyOption.REPLACE_EXISTING);
            }
            restrictToOwner(target);
        } catch (IOException | RuntimeException e) {
            try {
                Files.deleteIfExists(tmp);
            } catch (IOException ignored) {
            }
            throw e;
        }
    }

    private static AclEntry buildOwnerEntry(UserPrincipal principal, boolean isDir) {
        AclEntry.Builder builder = AclEntry.newBuilder()
                .setType(AclEntryType.ALLOW)
                .setPrincipal(principal)
                .setPermissions(ALL_ACL_PERMS);
        if (isDir) {
            builder.setFlags(AclEntryFlag.FILE_INHERIT, AclEntryFlag.DIRECTORY_INHERIT);
        }
        return builder.build();
    }
}
