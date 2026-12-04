package com.carvigym.api.upload.controller;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.Resource;
import org.springframework.core.io.UrlResource;
import org.springframework.http.CacheControl;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.TimeUnit;

@RestController
@RequestMapping("/uploads")
public class UploadController {

    private static final Set<String> SAFE_IMAGE_TYPES = Set.of(
            "image/jpeg", "image/png", "image/gif", "image/webp"
    );

    @Value("${upload.dir}")
    private String uploadDir;

    @GetMapping("/{subdirectory}/{filename}")
    public ResponseEntity<Resource> serveFile(@PathVariable String subdirectory,
                                               @PathVariable String filename) {
        try {
            Path root = Paths.get(uploadDir).toAbsolutePath().normalize();
            Path filePath = root.resolve(subdirectory).resolve(filename).normalize();
            if (!filePath.startsWith(root) || !Files.isRegularFile(filePath)) {
                return ResponseEntity.notFound().build();
            }
            Resource resource = new UrlResource(filePath.toUri());
            if (resource.exists() && resource.isReadable()) {
                MediaType mediaType = resolveMediaType(filename, filePath);
                return ResponseEntity.ok()
                        .header("X-Content-Type-Options", "nosniff")
                        .cacheControl(CacheControl.maxAge(1, TimeUnit.DAYS).cachePublic())
                        .contentType(mediaType)
                        .body(resource);
            }
            return ResponseEntity.notFound().build();
        } catch (IOException e) {
            return ResponseEntity.notFound().build();
        }
    }

    private static MediaType resolveMediaType(String filename, Path filePath) throws IOException {
        String lower = filename.toLowerCase(Locale.ROOT);
        if (lower.endsWith(".jpg") || lower.endsWith(".jpeg")) return MediaType.IMAGE_JPEG;
        if (lower.endsWith(".png")) return MediaType.IMAGE_PNG;
        if (lower.endsWith(".gif")) return MediaType.IMAGE_GIF;
        if (lower.endsWith(".webp")) return MediaType.parseMediaType("image/webp");
        String probed = Files.probeContentType(filePath);
        if (probed != null && SAFE_IMAGE_TYPES.contains(probed)) {
            return MediaType.parseMediaType(probed);
        }
        return MediaType.APPLICATION_OCTET_STREAM;
    }
}
