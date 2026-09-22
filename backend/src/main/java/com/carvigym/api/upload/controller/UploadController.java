package com.carvigym.api.upload.controller;

import com.carvigym.api.upload.service.FileStorageService;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.Resource;
import org.springframework.core.io.UrlResource;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.net.MalformedURLException;
import java.nio.file.Path;
import java.nio.file.Paths;

@RestController
@RequestMapping("/uploads")
@RequiredArgsConstructor
public class UploadController {

    @Value("${upload.dir}")
    private String uploadDir;

    @GetMapping("/{subdirectory}/{filename}")
    public ResponseEntity<Resource> serveFile(@PathVariable String subdirectory,
                                               @PathVariable String filename) {
        try {
            Path filePath = Paths.get(uploadDir).resolve(subdirectory).resolve(filename);
            Resource resource = new UrlResource(filePath.toUri());
            if (resource.exists() && resource.isReadable()) {
                return ResponseEntity.ok()
                        .contentType(MediaType.IMAGE_JPEG)
                        .body(resource);
            }
            return ResponseEntity.notFound().build();
        } catch (MalformedURLException e) {
            return ResponseEntity.notFound().build();
        }
    }
}
