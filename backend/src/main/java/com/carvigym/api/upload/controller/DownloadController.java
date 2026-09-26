package com.carvigym.api.upload.controller;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.FileSystemResource;
import org.springframework.core.io.Resource;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.nio.file.Files;
import java.nio.file.Path;

/** Lets phones on the same network install the Android app straight from the desktop server. */
@RestController
@RequestMapping("/download")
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
        return ResponseEntity.ok()
                .contentType(APK)
                .header(HttpHeaders.CONTENT_DISPOSITION, "attachment; filename=\"CarviGym.apk\"")
                .body(new FileSystemResource(apk));
    }
}
