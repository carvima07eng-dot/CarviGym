package com.carvigym.api.upload.service;

import com.carvigym.api.common.exception.BadRequestException;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.util.ReflectionTestUtils;

import java.nio.file.Files;
import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.*;

class FileStorageServiceTest {

    @TempDir
    Path tempDir;

    private FileStorageService service;

    @BeforeEach
    void setUp() {
        service = new FileStorageService();
        ReflectionTestUtils.setField(service, "uploadDir", tempDir.resolve("uploads").toString());
        service.init();
    }

    @Test
    void storeFileAcceptsValidMagicBytesForSupportedImageFormats() {
        byte[] png = new byte[]{(byte) 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00};
        byte[] jpeg = new byte[]{(byte) 0xFF, (byte) 0xD8, (byte) 0xFF, (byte) 0xE0};
        byte[] gif = new byte[]{'G', 'I', 'F', '8', '9', 'a', 0x01};
        byte[] webp = new byte[]{'R', 'I', 'F', 'F', 0x24, 0x00, 0x00, 0x00, 'W', 'E', 'B', 'P', 0x00};

        assertTrue(service.storeFile(new MockMultipartFile("f", "a.bin", "image/png", png), "avatars").endsWith(".png"));
        assertTrue(service.storeFile(new MockMultipartFile("f", "b.bin", "image/jpeg", jpeg), "avatars").endsWith(".jpg"));
        assertTrue(service.storeFile(new MockMultipartFile("f", "c.bin", "image/gif", gif), "posts").endsWith(".gif"));
        assertTrue(service.storeFile(new MockMultipartFile("f", "d.bin", "image/webp", webp), "posts").endsWith(".webp"));
        // Mobile clients sending application/octet-stream or image/jpg are detected safely from magic bytes
        assertTrue(service.storeFile(new MockMultipartFile("f", "photo", "application/octet-stream", png), "avatars").endsWith(".png"));
        assertTrue(service.storeFile(new MockMultipartFile("f", "photo.jpg", "image/jpg; charset=binary", jpeg), "avatars").endsWith(".jpg"));
    }

    @Test
    void storeFileRejectsSpoofedContentMismatchedMimeAndPathTraversalSubdirectory() {
        MockMultipartFile spoofed = new MockMultipartFile("f", "evil.png", "image/png", "<html>not a png</html>".getBytes());
        assertThrows(BadRequestException.class, () -> service.storeFile(spoofed, "avatars"));

        byte[] jpeg = new byte[]{(byte) 0xFF, (byte) 0xD8, (byte) 0xFF, (byte) 0xE0};
        MockMultipartFile mismatched = new MockMultipartFile("f", "fake.png", "image/png", jpeg);
        assertThrows(BadRequestException.class, () -> service.storeFile(mismatched, "avatars"));

        byte[] png = new byte[]{(byte) 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A};
        MockMultipartFile validPng = new MockMultipartFile("f", "ok.png", "image/png", png);
        assertThrows(BadRequestException.class, () -> service.storeFile(validPng, "../escape"));
    }

    @Test
    void deleteFileRemovesStoredFileAndIgnoresTraversalOutsideUploads() throws Exception {
        Path outsideSecret = tempDir.resolve("secret.txt");
        Files.writeString(outsideSecret, "keep me");

        byte[] png = new byte[]{(byte) 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A};
        String storedUrl = service.storeFile(new MockMultipartFile("f", "a.png", "image/png", png), "avatars");
        Path storedPath = tempDir.resolve("uploads").resolve(storedUrl.substring("/uploads/".length()));
        assertTrue(Files.exists(storedPath));

        service.deleteFile("/uploads/../secret.txt");
        assertTrue(Files.exists(outsideSecret), "Traversal path outside uploads dir must never be deleted");

        service.deleteFile(storedUrl);
        assertFalse(Files.exists(storedPath));
    }
}
