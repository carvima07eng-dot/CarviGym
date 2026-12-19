package com.carvigym.api.upload.controller;

import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.social.entity.PostVisibility;
import com.carvigym.api.upload.service.FileStorageService;
import com.carvigym.api.user.entity.User;
import jakarta.persistence.EntityManager;
import jakarta.persistence.PersistenceContext;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.Resource;
import org.springframework.core.io.UrlResource;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.TimeUnit;
import java.util.regex.Pattern;

@RestController
@RequestMapping("/uploads")
@RequiredArgsConstructor
public class UploadController {

    private static final Pattern SAFE_FILENAME_PATTERN = Pattern.compile(
            "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\.(jpg|jpeg|png|gif|webp)$");

    private static final String UPLOAD_CSP = "default-src 'none'; sandbox";

    private final FriendshipRepository friendshipRepository;

    @PersistenceContext
    private EntityManager entityManager;

    @Value("${upload.dir}")
    private String uploadDir;

    @GetMapping("/{subdirectory}/{filename}")
    public ResponseEntity<Resource> serveFile(
            @PathVariable String subdirectory,
            @PathVariable String filename,
            @AuthenticationPrincipal User viewer,
            @RequestHeader(value = HttpHeaders.IF_NONE_MATCH, required = false) String ifNoneMatch) {
        if (!FileStorageService.ALLOWED_SUBDIRECTORIES.contains(subdirectory)
                || !SAFE_FILENAME_PATTERN.matcher(filename).matches()) {
            return ResponseEntity.notFound().build();
        }

        try {
            Path root = Paths.get(uploadDir).toAbsolutePath().normalize();
            if (!Files.isDirectory(root)) {
                return ResponseEntity.notFound().build();
            }
            Path rootReal = root.toRealPath();
            Path subDir = rootReal.resolve(subdirectory).normalize();
            if (!subDir.startsWith(rootReal) || !Files.isDirectory(subDir, LinkOption.NOFOLLOW_LINKS)) {
                return ResponseEntity.notFound().build();
            }
            Path subDirReal = subDir.toRealPath();
            if (!subDirReal.startsWith(rootReal)) {
                return ResponseEntity.notFound().build();
            }

            Path candidate = subDirReal.resolve(filename).normalize();
            if (!candidate.startsWith(subDirReal)
                    || !Files.exists(candidate, LinkOption.NOFOLLOW_LINKS)
                    || Files.isSymbolicLink(candidate)) {
                return ResponseEntity.notFound().build();
            }
            // Symlink escape protection: real canonical target must remain strictly inside this subdirectory
            Path fileReal = candidate.toRealPath();
            if (!fileReal.startsWith(subDirReal) || !Files.isRegularFile(fileReal)) {
                return ResponseEntity.notFound().build();
            }

            boolean privateImage = false;
            if ("posts".equals(subdirectory)) {
                String canonicalName = fileReal.getFileName().toString().toLowerCase(Locale.ROOT);
                String imageUrlLower = "/uploads/posts/" + canonicalName;
                List<Object[]> rows = entityManager.createQuery(
                                "SELECT p.visibility, p.author.id FROM Post p WHERE LOWER(p.imageUrl) = :url",
                                Object[].class)
                        .setParameter("url", imageUrlLower)
                        .setMaxResults(1)
                        .getResultList();
                if (rows.isEmpty()) {
                    return ResponseEntity.notFound().build();
                }
                PostVisibility visibility = (PostVisibility) rows.get(0)[0];
                Long authorId = (Long) rows.get(0)[1];
                if (visibility != PostVisibility.PUBLIC) {
                    privateImage = true;
                    if (viewer == null || (!viewer.getId().equals(authorId)
                            && !friendshipRepository.areFriends(viewer.getId(), authorId))) {
                        return ResponseEntity.status(HttpStatus.FORBIDDEN)
                                .cacheControl(CacheControl.noStore().cachePrivate())
                                .build();
                    }
                }
            }

            Resource resource = new UrlResource(fileReal.toUri());
            if (!resource.exists() || !resource.isReadable()) {
                return ResponseEntity.notFound().build();
            }

            MediaType mediaType = resolveMediaType(filename);
            if (privateImage) {
                return ResponseEntity.ok()
                        .header("Content-Security-Policy", UPLOAD_CSP)
                        .header("Cross-Origin-Resource-Policy", "cross-origin")
                        .header("X-Content-Type-Options", "nosniff")
                        .cacheControl(CacheControl.noStore().cachePrivate())
                        .contentType(mediaType)
                        .contentLength(Files.size(fileReal))
                        .body(resource);
            }

            long size = Files.size(fileReal);
            long lastMod = Files.getLastModifiedTime(fileReal).toMillis();
            String eTag = "\"" + filename + "-" + size + "-" + lastMod + "\"";
            if (matchesETag(ifNoneMatch, eTag)) {
                return ResponseEntity.status(HttpStatus.NOT_MODIFIED)
                        .eTag(eTag)
                        .header("Content-Security-Policy", UPLOAD_CSP)
                        .header("Cross-Origin-Resource-Policy", "cross-origin")
                        .header("X-Content-Type-Options", "nosniff")
                        .cacheControl(CacheControl.maxAge(365, TimeUnit.DAYS).cachePublic().immutable())
                        .build();
            }

            return ResponseEntity.ok()
                    .eTag(eTag)
                    .header("Content-Security-Policy", UPLOAD_CSP)
                    .header("Cross-Origin-Resource-Policy", "cross-origin")
                    .header("X-Content-Type-Options", "nosniff")
                    .cacheControl(CacheControl.maxAge(365, TimeUnit.DAYS).cachePublic().immutable())
                    .contentType(mediaType)
                    .contentLength(size)
                    .body(resource);
        } catch (IOException e) {
            return ResponseEntity.notFound().build();
        }
    }

    private static boolean matchesETag(String ifNoneMatch, String currentETag) {
        if (ifNoneMatch == null || ifNoneMatch.isBlank()) {
            return false;
        }
        String trimmed = ifNoneMatch.trim();
        if ("*".equals(trimmed)) {
            return true;
        }
        for (String part : trimmed.split(",")) {
            String candidate = part.trim();
            if (candidate.startsWith("W/")) {
                candidate = candidate.substring(2).trim();
            }
            if (currentETag.equals(candidate)) {
                return true;
            }
        }
        return false;
    }

    private static MediaType resolveMediaType(String filename) {
        String lower = filename.toLowerCase(Locale.ROOT);
        if (lower.endsWith(".jpg") || lower.endsWith(".jpeg")) return MediaType.IMAGE_JPEG;
        if (lower.endsWith(".png")) return MediaType.IMAGE_PNG;
        if (lower.endsWith(".gif")) return MediaType.IMAGE_GIF;
        if (lower.endsWith(".webp")) return MediaType.parseMediaType("image/webp");
        return MediaType.APPLICATION_OCTET_STREAM;
    }
}
