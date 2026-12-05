package com.carvigym.api.upload.service;

import com.carvigym.api.common.exception.BadRequestException;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.util.ReflectionTestUtils;

import javax.imageio.ImageIO;
import java.awt.*;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.zip.CRC32;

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
    void storeFileAcceptsRealEncodedImagesForAllSupportedFormats() throws Exception {
        byte[] png = encodeImage("png", 4, 4);
        byte[] jpeg = encodeImage("jpeg", 4, 4);
        byte[] gif = encodeImage("gif", 4, 4);
        byte[] webp = buildValidVp8lWebp(4, 4);

        assertTrue(service.storeFile(new MockMultipartFile("f", "a.bin", "image/png", png), "avatars").endsWith(".png"));
        assertTrue(service.storeFile(new MockMultipartFile("f", "b.bin", "image/jpeg", jpeg), "avatars").endsWith(".jpg"));
        assertTrue(service.storeFile(new MockMultipartFile("f", "c.bin", "image/gif", gif), "posts").endsWith(".gif"));
        assertTrue(service.storeFile(new MockMultipartFile("f", "d.bin", "image/webp", webp), "posts").endsWith(".webp"));
        // Mobile clients sending application/octet-stream or image/jpg are detected safely from magic bytes
        assertTrue(service.storeFile(new MockMultipartFile("f", "photo", "application/octet-stream", png), "avatars").endsWith(".png"));
        assertTrue(service.storeFile(new MockMultipartFile("f", "photo.jpg", "image/jpg; charset=binary", jpeg), "org-logos").endsWith(".jpg"));
    }

    @Test
    void storeFileRejectsTruncatedHeadersSpoofedContentMismatchedMimeAndDisallowedSubdirectory() throws Exception {
        byte[] truncatedPng = new byte[]{(byte) 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00};
        byte[] truncatedJpeg = new byte[]{(byte) 0xFF, (byte) 0xD8, (byte) 0xFF, (byte) 0xE0};
        byte[] truncatedGif = new byte[]{'G', 'I', 'F', '8', '9', 'a', 0x01};
        byte[] truncatedWebp = new byte[]{'R', 'I', 'F', 'F', 0x24, 0x00, 0x00, 0x00, 'W', 'E', 'B', 'P', 0x00};

        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "t.png", "image/png", truncatedPng), "avatars"));
        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "t.jpg", "image/jpeg", truncatedJpeg), "avatars"));
        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "t.gif", "image/gif", truncatedGif), "posts"));
        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "t.webp", "image/webp", truncatedWebp), "posts"));

        MockMultipartFile spoofed = new MockMultipartFile("f", "evil.png", "image/png", "<html>not a png</html>".getBytes());
        assertThrows(BadRequestException.class, () -> service.storeFile(spoofed, "avatars"));

        byte[] realJpeg = encodeImage("jpeg", 2, 2);
        MockMultipartFile mismatched = new MockMultipartFile("f", "fake.png", "image/png", realJpeg);
        assertThrows(BadRequestException.class, () -> service.storeFile(mismatched, "avatars"));

        byte[] realPng = encodeImage("png", 2, 2);
        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "ok.png", "image/png", realPng), "../escape"));
        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "ok.png", "image/png", realPng), "scripts"));
    }

    @Test
    void storeFileStripsExifMetadataAndTrailingPolyglotPayloadViaReencoding() throws Exception {
        byte[] basePng = encodeImage("png", 4, 4);
        byte[] pngWithTextAndPolyglot = appendTrailingBytes(
                injectPngTextChunk(basePng, "Comment", "GPS:40.4168,-3.7038;EXIF_SECRET_LOCATION"),
                "<script>alert('xss')</script>".getBytes(StandardCharsets.UTF_8));

        String url = service.storeFile(
                new MockMultipartFile("f", "poly.png", "image/png", pngWithTextAndPolyglot), "avatars");
        Path storedPath = tempDir.resolve("uploads").resolve(url.substring("/uploads/".length()));
        String storedText = new String(Files.readAllBytes(storedPath), StandardCharsets.ISO_8859_1);

        assertFalse(storedText.contains("GPS:40.4168"), "EXIF/GPS text metadata must be stripped");
        assertFalse(storedText.contains("EXIF_SECRET_LOCATION"), "PNG tEXt metadata must be stripped");
        assertFalse(storedText.contains("<script>"), "Trailing polyglot HTML/JS must be destroyed by re-encoding");

        // WebP VP8X + EXIF metadata chunk must be stripped; trailing polyglot WebP must be rejected
        byte[] webpWithExif = buildVp8xWebpWithExif(8, 8, "EXIF_GPS_40.4168");
        String webpUrl = service.storeFile(
                new MockMultipartFile("f", "meta.webp", "image/webp", webpWithExif), "posts");
        Path storedWebp = tempDir.resolve("uploads").resolve(webpUrl.substring("/uploads/".length()));
        String storedWebpText = new String(Files.readAllBytes(storedWebp), StandardCharsets.ISO_8859_1);
        assertFalse(storedWebpText.contains("EXIF_GPS_40.4168"), "WebP EXIF chunk must be stripped");

        byte[] polyWebp = appendTrailingBytes(buildValidVp8lWebp(4, 4), "<script>boom</script>".getBytes(StandardCharsets.UTF_8));
        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "poly.webp", "image/webp", polyWebp), "posts"));

        // Crafted WebP with unvalidated ANMF polyglot payload must be rejected
        byte[] anmfPolyglot = buildCraftedAnmfWebp(true, "<script>alert(1)</script>".getBytes(StandardCharsets.UTF_8));
        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "anmf-evil.webp", "image/webp", anmfPolyglot), "posts"));

        // Crafted WebP with VP8 claiming partition0 larger than chunk must be rejected
        byte[] badVp8 = buildMalformedVp8PartitionWebp();
        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "bad-vp8.webp", "image/webp", badVp8), "posts"));

        // Valid animated WebP (VP8X + ANIM + ANMF containing valid nested VP8L + EXIF) succeeds & strips EXIF
        byte[] validAnimatedWebp = buildValidAnimatedWebpWithExif(8, 8, "ANIM_EXIF_GPS_SECRET");
        String animUrl = service.storeFile(
                new MockMultipartFile("f", "anim.webp", "image/webp", validAnimatedWebp), "posts");
        Path storedAnim = tempDir.resolve("uploads").resolve(animUrl.substring("/uploads/".length()));
        String storedAnimText = new String(Files.readAllBytes(storedAnim), StandardCharsets.ISO_8859_1);
        assertFalse(storedAnimText.contains("ANIM_EXIF_GPS_SECRET"), "EXIF must be stripped from animated WebP");
    }

    @Test
    void storeFileRejectsDecompressionBombDimensionsBeforePixelAllocationAndEnforcesSizeCaps() throws Exception {
        // Craft a minimal PNG whose IHDR claims 10000x10000 pixels (100 MP > 16 MP & > 4096x4096)
        byte[] bombPng = buildPngWithFakeIhdrDimensions(10_000, 10_000);
        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "bomb.png", "image/png", bombPng), "avatars"));

        // Oversized WebP VP8X (> 4096) rejected
        byte[] bombWebp = buildVp8xWebpWithExif(5000, 5000, null);
        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "bomb.webp", "image/webp", bombWebp), "posts"));

        // Over 2MB limit for avatars rejected
        byte[] tooLargeForAvatar = new byte[2 * 1024 * 1024 + 64];
        System.arraycopy(encodeImage("png", 2, 2), 0, tooLargeForAvatar, 0, 16);
        assertThrows(BadRequestException.class,
                () -> service.storeFile(new MockMultipartFile("f", "big.png", "image/png", tooLargeForAvatar), "avatars"));
    }

    @Test
    void deleteFileRemovesStoredFileAndIgnoresTraversalOutsideUploads() throws Exception {
        Path outsideSecret = tempDir.resolve("secret.txt");
        Files.writeString(outsideSecret, "keep me");

        byte[] png = encodeImage("png", 2, 2);
        String storedUrl = service.storeFile(new MockMultipartFile("f", "a.png", "image/png", png), "avatars");
        Path storedPath = tempDir.resolve("uploads").resolve(storedUrl.substring("/uploads/".length()));
        assertTrue(Files.exists(storedPath));

        service.deleteFile("/uploads/../secret.txt");
        assertTrue(Files.exists(outsideSecret), "Traversal path outside uploads dir must never be deleted");

        service.deleteFile(storedUrl);
        assertFalse(Files.exists(storedPath));
    }

    private static byte[] encodeImage(String format, int w, int h) throws IOException {
        BufferedImage img = new BufferedImage(w, h,
                "jpeg".equals(format) ? BufferedImage.TYPE_INT_RGB : BufferedImage.TYPE_INT_ARGB);
        Graphics2D g = img.createGraphics();
        g.setColor(Color.BLUE);
        g.fillRect(0, 0, w, h);
        g.dispose();
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        assertTrue(ImageIO.write(img, format, out));
        return out.toByteArray();
    }

    private static byte[] buildValidVp8lWebp(int width, int height) {
        int bits = ((width - 1) & 0x3FFF) | (((height - 1) & 0x3FFF) << 14);
        byte[] vp8lPayload = new byte[]{
                0x2F,
                (byte) (bits & 0xFF),
                (byte) ((bits >>> 8) & 0xFF),
                (byte) ((bits >>> 16) & 0xFF),
                (byte) ((bits >>> 24) & 0xFF),
                0x00
        };
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        int riffSize = 4 + 8 + vp8lPayload.length;
        out.writeBytes("RIFF".getBytes(StandardCharsets.US_ASCII));
        writeLE32(out, riffSize);
        out.writeBytes("WEBP".getBytes(StandardCharsets.US_ASCII));
        out.writeBytes("VP8L".getBytes(StandardCharsets.US_ASCII));
        writeLE32(out, vp8lPayload.length);
        out.writeBytes(vp8lPayload);
        return out.toByteArray();
    }

    private static byte[] buildVp8xWebpWithExif(int width, int height, String exifPayload) {
        int wMinus1 = width - 1;
        int hMinus1 = height - 1;
        byte[] vp8x = new byte[]{
                exifPayload != null ? (byte) 0x08 : 0x00, 0, 0, 0,
                (byte) (wMinus1 & 0xFF), (byte) ((wMinus1 >>> 8) & 0xFF), (byte) ((wMinus1 >>> 16) & 0xFF),
                (byte) (hMinus1 & 0xFF), (byte) ((hMinus1 >>> 8) & 0xFF), (byte) ((hMinus1 >>> 16) & 0xFF)
        };
        int bits = (Math.min(width, 4096) - 1 & 0x3FFF) | (((Math.min(height, 4096) - 1) & 0x3FFF) << 14);
        byte[] vp8l = new byte[]{
                0x2F,
                (byte) (bits & 0xFF), (byte) ((bits >>> 8) & 0xFF),
                (byte) ((bits >>> 16) & 0xFF), (byte) ((bits >>> 24) & 0xFF), 0x00
        };

        ByteArrayOutputStream chunks = new ByteArrayOutputStream();
        chunks.writeBytes("VP8X".getBytes(StandardCharsets.US_ASCII));
        writeLE32(chunks, vp8x.length);
        chunks.writeBytes(vp8x);

        chunks.writeBytes("VP8L".getBytes(StandardCharsets.US_ASCII));
        writeLE32(chunks, vp8l.length);
        chunks.writeBytes(vp8l);

        if (exifPayload != null) {
            byte[] exifBytes = exifPayload.getBytes(StandardCharsets.UTF_8);
            chunks.writeBytes("EXIF".getBytes(StandardCharsets.US_ASCII));
            writeLE32(chunks, exifBytes.length);
            chunks.writeBytes(exifBytes);
            if ((exifBytes.length & 1) == 1) {
                chunks.write(0);
            }
        }

        byte[] chunkBytes = chunks.toByteArray();
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.writeBytes("RIFF".getBytes(StandardCharsets.US_ASCII));
        writeLE32(out, 4 + chunkBytes.length);
        out.writeBytes("WEBP".getBytes(StandardCharsets.US_ASCII));
        out.writeBytes(chunkBytes);
        return out.toByteArray();
    }

    private static byte[] buildCraftedAnmfWebp(boolean withAnim, byte[] fakeAnmfPayload) {
        byte[] vp8x = new byte[]{0x02, 0, 0, 0, 7, 0, 0, 7, 0, 0};
        ByteArrayOutputStream chunks = new ByteArrayOutputStream();
        chunks.writeBytes("VP8X".getBytes(StandardCharsets.US_ASCII));
        writeLE32(chunks, vp8x.length);
        chunks.writeBytes(vp8x);
        if (withAnim) {
            chunks.writeBytes("ANIM".getBytes(StandardCharsets.US_ASCII));
            writeLE32(chunks, 6);
            chunks.writeBytes(new byte[]{0, 0, 0, 0, 0, 0});
        }
        chunks.writeBytes("ANMF".getBytes(StandardCharsets.US_ASCII));
        writeLE32(chunks, fakeAnmfPayload.length);
        chunks.writeBytes(fakeAnmfPayload);
        if ((fakeAnmfPayload.length & 1) == 1) chunks.write(0);
        byte[] chunkBytes = chunks.toByteArray();
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.writeBytes("RIFF".getBytes(StandardCharsets.US_ASCII));
        writeLE32(out, 4 + chunkBytes.length);
        out.writeBytes("WEBP".getBytes(StandardCharsets.US_ASCII));
        out.writeBytes(chunkBytes);
        return out.toByteArray();
    }

    private static byte[] buildMalformedVp8PartitionWebp() {
        // Keyframe bit=0, version=0, show=1, first_part_size=5000 (far exceeding 12-byte chunk)
        int tag = (5000 << 5) | 0x10;
        byte[] vp8 = new byte[]{
                (byte) (tag & 0xFF), (byte) ((tag >>> 8) & 0xFF), (byte) ((tag >>> 16) & 0xFF),
                (byte) 0x9D, 0x01, 0x2A,
                4, 0, 4, 0,
                0x00, 0x00
        };
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.writeBytes("RIFF".getBytes(StandardCharsets.US_ASCII));
        writeLE32(out, 4 + 8 + vp8.length);
        out.writeBytes("WEBP".getBytes(StandardCharsets.US_ASCII));
        out.writeBytes("VP8 ".getBytes(StandardCharsets.US_ASCII));
        writeLE32(out, vp8.length);
        out.writeBytes(vp8);
        return out.toByteArray();
    }

    private static byte[] buildValidAnimatedWebpWithExif(int w, int h, String exifPayload) {
        int wm1 = w - 1;
        int hm1 = h - 1;
        byte[] vp8x = new byte[]{
                0x0A, 0, 0, 0, // EXIF (0x08) + Animation (0x02)
                (byte) (wm1 & 0xFF), (byte) ((wm1 >>> 8) & 0xFF), (byte) ((wm1 >>> 16) & 0xFF),
                (byte) (hm1 & 0xFF), (byte) ((hm1 >>> 8) & 0xFF), (byte) ((hm1 >>> 16) & 0xFF)
        };
        int bits = (wm1 & 0x3FFF) | ((hm1 & 0x3FFF) << 14);
        byte[] vp8l = new byte[]{
                0x2F,
                (byte) (bits & 0xFF), (byte) ((bits >>> 8) & 0xFF),
                (byte) ((bits >>> 16) & 0xFF), (byte) ((bits >>> 24) & 0xFF),
                0x00
        };
        ByteArrayOutputStream anmf = new ByteArrayOutputStream();
        anmf.writeBytes(new byte[]{0, 0, 0, 0, 0, 0}); // X, Y
        anmf.writeBytes(new byte[]{(byte) (wm1 & 0xFF), (byte) ((wm1 >>> 8) & 0xFF), (byte) ((wm1 >>> 16) & 0xFF)});
        anmf.writeBytes(new byte[]{(byte) (hm1 & 0xFF), (byte) ((hm1 >>> 8) & 0xFF), (byte) ((hm1 >>> 16) & 0xFF)});
        anmf.writeBytes(new byte[]{100, 0, 0, 0}); // duration + flags
        anmf.writeBytes("VP8L".getBytes(StandardCharsets.US_ASCII));
        writeLE32(anmf, vp8l.length);
        anmf.writeBytes(vp8l);
        byte[] anmfBytes = anmf.toByteArray();

        ByteArrayOutputStream chunks = new ByteArrayOutputStream();
        chunks.writeBytes("VP8X".getBytes(StandardCharsets.US_ASCII));
        writeLE32(chunks, vp8x.length);
        chunks.writeBytes(vp8x);
        chunks.writeBytes("ANIM".getBytes(StandardCharsets.US_ASCII));
        writeLE32(chunks, 6);
        chunks.writeBytes(new byte[]{0, 0, 0, 0, 0, 0});
        chunks.writeBytes("ANMF".getBytes(StandardCharsets.US_ASCII));
        writeLE32(chunks, anmfBytes.length);
        chunks.writeBytes(anmfBytes);
        if ((anmfBytes.length & 1) == 1) chunks.write(0);
        byte[] exif = exifPayload.getBytes(StandardCharsets.UTF_8);
        chunks.writeBytes("EXIF".getBytes(StandardCharsets.US_ASCII));
        writeLE32(chunks, exif.length);
        chunks.writeBytes(exif);
        if ((exif.length & 1) == 1) chunks.write(0);

        byte[] chunkBytes = chunks.toByteArray();
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.writeBytes("RIFF".getBytes(StandardCharsets.US_ASCII));
        writeLE32(out, 4 + chunkBytes.length);
        out.writeBytes("WEBP".getBytes(StandardCharsets.US_ASCII));
        out.writeBytes(chunkBytes);
        return out.toByteArray();
    }

    private static byte[] injectPngTextChunk(byte[] png, String keyword, String text) {
        // Insert a valid tEXt chunk right before the final IEND chunk (last 12 bytes)
        int iendOffset = png.length - 12;
        byte[] data = (keyword + "\0" + text).getBytes(StandardCharsets.ISO_8859_1);
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.write(png, 0, iendOffset);
        writeBE32(out, data.length);
        byte[] type = "tEXt".getBytes(StandardCharsets.US_ASCII);
        out.writeBytes(type);
        out.writeBytes(data);
        CRC32 crc = new CRC32();
        crc.update(type);
        crc.update(data);
        writeBE32(out, (int) crc.getValue());
        out.write(png, iendOffset, 12);
        return out.toByteArray();
    }

    private static byte[] buildPngWithFakeIhdrDimensions(int width, int height) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.writeBytes(new byte[]{(byte) 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A});
        ByteArrayOutputStream ihdrData = new ByteArrayOutputStream();
        writeBE32(ihdrData, width);
        writeBE32(ihdrData, height);
        ihdrData.write(8); // bit depth
        ihdrData.write(2); // color type RGB
        ihdrData.write(0);
        ihdrData.write(0);
        ihdrData.write(0);
        byte[] ihdrBytes = ihdrData.toByteArray();
        byte[] ihdrType = "IHDR".getBytes(StandardCharsets.US_ASCII);
        writeBE32(out, ihdrBytes.length);
        out.writeBytes(ihdrType);
        out.writeBytes(ihdrBytes);
        CRC32 crc = new CRC32();
        crc.update(ihdrType);
        crc.update(ihdrBytes);
        writeBE32(out, (int) crc.getValue());
        // Minimal IEND
        byte[] iendType = "IEND".getBytes(StandardCharsets.US_ASCII);
        writeBE32(out, 0);
        out.writeBytes(iendType);
        CRC32 endCrc = new CRC32();
        endCrc.update(iendType);
        writeBE32(out, (int) endCrc.getValue());
        return out.toByteArray();
    }

    private static byte[] appendTrailingBytes(byte[] a, byte[] b) {
        byte[] res = new byte[a.length + b.length];
        System.arraycopy(a, 0, res, 0, a.length);
        System.arraycopy(b, 0, res, a.length, b.length);
        return res;
    }

    private static void writeLE32(ByteArrayOutputStream out, int v) {
        out.write(v & 0xFF);
        out.write((v >>> 8) & 0xFF);
        out.write((v >>> 16) & 0xFF);
        out.write((v >>> 24) & 0xFF);
    }

    private static void writeBE32(ByteArrayOutputStream out, int v) {
        out.write((v >>> 24) & 0xFF);
        out.write((v >>> 16) & 0xFF);
        out.write((v >>> 8) & 0xFF);
        out.write(v & 0xFF);
    }
}
