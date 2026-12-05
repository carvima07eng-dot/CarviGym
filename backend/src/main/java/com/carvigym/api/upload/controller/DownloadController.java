package com.carvigym.api.upload.controller;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.core.io.FileSystemResource;
import org.springframework.core.io.Resource;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;

/**
 * Lets phones on the same network install the Android app straight from the desktop server.
 * Enabled only under {@code carvigym.apk-download.enabled=true} (active in {@code local} profile).
 */
@RestController
@RequestMapping("/download")
@ConditionalOnProperty(name = "carvigym.apk-download.enabled", havingValue = "true", matchIfMissing = false)
public class DownloadController {

    private static final MediaType APK = MediaType.parseMediaType("application/vnd.android.package-archive");

    @Value("${carvigym.apk-path:carvigym.apk}")
    private String apkPath;

    @GetMapping("/android")
    public ResponseEntity<Resource> android() {
        Path apk = Path.of(apkPath).toAbsolutePath().normalize();
        if (!Files.isRegularFile(apk)) {
            return ResponseEntity.notFound().build();
        }
        try {
            long size = Files.size(apk);
            long lastModified = Files.getLastModifiedTime(apk).toMillis();
            String eTag = "\"carvigym-apk-" + size + "-" + lastModified + "\"";
            return ResponseEntity.ok()
                    .contentType(APK)
                    .contentLength(size)
                    .lastModified(lastModified)
                    .eTag(eTag)
                    .cacheControl(CacheControl.noCache())
                    .header("X-Content-Type-Options", "nosniff")
                    .header(HttpHeaders.CONTENT_DISPOSITION, "attachment; filename=\"CarviGym.apk\"")
                    .body(new FileSystemResource(apk));
        } catch (IOException e) {
            return ResponseEntity.notFound().build();
        }
    }
}
