package com.carvigym.api.upload.service;

import com.carvigym.api.common.exception.BadRequestException;
import jakarta.annotation.PostConstruct;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;

import java.io.BufferedInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardCopyOption;
import java.util.Map;
import java.util.UUID;

@Slf4j
@Service
public class FileStorageService {

    private static final String UPLOADS_PREFIX = "/uploads/";

    private static final Map<String, String> ALLOWED_TYPES = Map.of(
            "image/jpeg", ".jpg",
            "image/png", ".png",
            "image/gif", ".gif",
            "image/webp", ".webp"
    );

    @Value("${upload.dir}")
    private String uploadDir;

    private Path uploadPath;

    @PostConstruct
    public void init() {
        uploadPath = Paths.get(uploadDir).toAbsolutePath().normalize();
        try {
            Files.createDirectories(uploadPath);
        } catch (IOException e) {
            throw new RuntimeException("No se pudo crear el directorio de uploads", e);
        }
    }

    public String storeFile(MultipartFile file, String subdirectory) {
        if (file == null || file.isEmpty()) {
            throw new BadRequestException("El archivo está vacío");
        }

        String normalizedType = normalizeContentType(file.getContentType());
        if (normalizedType != null
                && !"application/octet-stream".equals(normalizedType)
                && !ALLOWED_TYPES.containsKey(normalizedType)) {
            throw new BadRequestException("Tipo de archivo no permitido. Use JPEG, PNG, GIF o WebP");
        }
        if (subdirectory == null || !subdirectory.matches("[a-zA-Z0-9_-]+")) {
            throw new BadRequestException("Directorio de destino no válido");
        }

        try (InputStream raw = file.getInputStream();
             BufferedInputStream in = new BufferedInputStream(raw)) {
            in.mark(16);
            byte[] header = in.readNBytes(12);
            String detectedType = detectImageType(header);
            if (detectedType == null) {
                throw new BadRequestException("El contenido del archivo no corresponde a una imagen válida");
            }
            if (normalizedType != null
                    && !"application/octet-stream".equals(normalizedType)
                    && !normalizedType.equals(detectedType)) {
                throw new BadRequestException("El contenido del archivo no corresponde al tipo de imagen declarado");
            }
            in.reset();

            String filename = UUID.randomUUID() + ALLOWED_TYPES.get(detectedType);

            Path targetDir = uploadPath.resolve(subdirectory).normalize();
            if (!targetDir.startsWith(uploadPath)) {
                throw new BadRequestException("Ruta de destino no permitida");
            }
            Files.createDirectories(targetDir);
            Path targetPath = targetDir.resolve(filename).normalize();
            if (!targetPath.startsWith(targetDir)) {
                throw new BadRequestException("Ruta de archivo no permitida");
            }
            Files.copy(in, targetPath, StandardCopyOption.REPLACE_EXISTING);
            return UPLOADS_PREFIX + subdirectory + "/" + filename;
        } catch (BadRequestException e) {
            throw e;
        } catch (IOException e) {
            throw new RuntimeException("Error al guardar el archivo", e);
        }
    }

    public void deleteFile(String fileUrl) {
        if (fileUrl == null || !fileUrl.startsWith(UPLOADS_PREFIX)) return;
        try {
            String relativePath = fileUrl.substring(UPLOADS_PREFIX.length());
            if (relativePath.isEmpty()) return;
            Path filePath = uploadPath.resolve(relativePath).normalize();
            if (!filePath.startsWith(uploadPath) || !Files.isRegularFile(filePath)) {
                return;
            }
            Files.deleteIfExists(filePath);
        } catch (IOException e) {
            log.warn("No se pudo eliminar el archivo {}: {}", fileUrl, e.getMessage());
        }
    }

    private static String normalizeContentType(String contentType) {
        if (contentType == null) return null;
        int semi = contentType.indexOf(';');
        String base = (semi >= 0 ? contentType.substring(0, semi) : contentType)
                .trim()
                .toLowerCase(java.util.Locale.ROOT);
        if (base.isEmpty()) return null;
        return "image/jpg".equals(base) ? "image/jpeg" : base;
    }

    static String detectImageType(byte[] header) {
        if (header == null) return null;
        if (header.length >= 3
                && (header[0] & 0xFF) == 0xFF
                && (header[1] & 0xFF) == 0xD8
                && (header[2] & 0xFF) == 0xFF) {
            return "image/jpeg";
        }
        if (header.length >= 8
                && (header[0] & 0xFF) == 0x89
                && header[1] == 0x50 && header[2] == 0x4E && header[3] == 0x47
                && header[4] == 0x0D && header[5] == 0x0A && header[6] == 0x1A && header[7] == 0x0A) {
            return "image/png";
        }
        if (header.length >= 6
                && header[0] == 'G' && header[1] == 'I' && header[2] == 'F'
                && header[3] == '8' && (header[4] == '7' || header[4] == '9') && header[5] == 'a') {
            return "image/gif";
        }
        if (header.length >= 12
                && header[0] == 'R' && header[1] == 'I' && header[2] == 'F' && header[3] == 'F'
                && header[8] == 'W' && header[9] == 'E' && header[10] == 'B' && header[11] == 'P') {
            return "image/webp";
        }
        return null;
    }

    static boolean matchesMagicBytes(String contentType, byte[] header) {
        String normalized = normalizeContentType(contentType);
        return normalized != null && normalized.equals(detectImageType(header));
    }
}
