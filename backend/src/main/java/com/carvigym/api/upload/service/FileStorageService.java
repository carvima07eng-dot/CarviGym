package com.carvigym.api.upload.service;

import com.carvigym.api.common.exception.BadRequestException;
import jakarta.annotation.PostConstruct;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;

import javax.imageio.ImageIO;
import javax.imageio.ImageReader;
import javax.imageio.stream.ImageInputStream;
import java.awt.*;
import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.Iterator;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

@Slf4j
@Service
public class FileStorageService {

    private static final String UPLOADS_PREFIX = "/uploads/";

    public static final Set<String> ALLOWED_SUBDIRECTORIES = Set.of("avatars", "posts", "org-logos");

    private static final long MAX_AVATAR_OR_LOGO_BYTES = 2L * 1024L * 1024L; // 2 MB
    private static final long MAX_POST_IMAGE_BYTES = 5L * 1024L * 1024L;     // 5 MB
    private static final int MAX_WIDTH = 4096;
    private static final int MAX_HEIGHT = 4096;
    private static final long MAX_PIXELS = 16_000_000L; // 16 MP

    private static final Map<String, String> ALLOWED_TYPES = Map.of(
            "image/jpeg", ".jpg",
            "image/png", ".png",
            "image/gif", ".gif",
            "image/webp", ".webp"
    );

    private static final Set<String> SAFE_WEBP_CHUNKS = Set.of(
            "VP8X", "ALPH", "VP8 ", "VP8L", "ANIM", "ANMF"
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
        if (subdirectory == null || !ALLOWED_SUBDIRECTORIES.contains(subdirectory)) {
            throw new BadRequestException("Directorio de destino no permitido");
        }

        long maxBytes = "posts".equals(subdirectory) ? MAX_POST_IMAGE_BYTES : MAX_AVATAR_OR_LOGO_BYTES;
        if (file.getSize() > maxBytes) {
            throw new BadRequestException("El archivo supera el tamaño máximo permitido para " + subdirectory);
        }

        String normalizedType = normalizeContentType(file.getContentType());
        if (normalizedType != null
                && !"application/octet-stream".equals(normalizedType)
                && !ALLOWED_TYPES.containsKey(normalizedType)) {
            throw new BadRequestException("Tipo de archivo no permitido. Use JPEG, PNG, GIF o WebP");
        }

        try {
            byte[] rawBytes = readBoundedBytes(file, maxBytes);
            String detectedType = detectImageType(rawBytes);
            if (detectedType == null) {
                throw new BadRequestException("El contenido del archivo no corresponde a una imagen válida");
            }
            if (normalizedType != null
                    && !"application/octet-stream".equals(normalizedType)
                    && !normalizedType.equals(detectedType)) {
                throw new BadRequestException("El contenido del archivo no corresponde al tipo de imagen declarado");
            }

            byte[] sanitizedBytes = sanitizeImage(rawBytes, detectedType);

            String filename = UUID.randomUUID() + ALLOWED_TYPES.get(detectedType);

            Path rootReal = uploadPath.toRealPath();
            Path targetDir = rootReal.resolve(subdirectory).normalize();
            if (!targetDir.startsWith(rootReal)) {
                throw new BadRequestException("Ruta de destino no permitida");
            }
            Files.createDirectories(targetDir);
            Path targetDirReal = targetDir.toRealPath();
            if (!targetDirReal.startsWith(rootReal)) {
                throw new BadRequestException("Ruta de destino no permitida");
            }
            Path targetPath = targetDirReal.resolve(filename).normalize();
            if (!targetPath.startsWith(targetDirReal)) {
                throw new BadRequestException("Ruta de archivo no permitida");
            }

            Path tmp = Files.createTempFile(targetDirReal, ".upload-", ".tmp");
            try {
                Files.write(tmp, sanitizedBytes, StandardOpenOption.WRITE, StandardOpenOption.TRUNCATE_EXISTING);
                try {
                    Files.move(tmp, targetPath, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
                } catch (AtomicMoveNotSupportedException e) {
                    Files.move(tmp, targetPath, StandardCopyOption.REPLACE_EXISTING);
                }
            } catch (IOException | RuntimeException e) {
                Files.deleteIfExists(tmp);
                throw e;
            }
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
            Path rootReal = uploadPath.toRealPath();
            Path candidate = rootReal.resolve(relativePath).normalize();
            if (!candidate.startsWith(rootReal) || !Files.exists(candidate, LinkOption.NOFOLLOW_LINKS)) {
                return;
            }
            if (Files.isSymbolicLink(candidate)) {
                return;
            }
            Path realCandidate = candidate.toRealPath();
            if (!realCandidate.startsWith(rootReal) || !Files.isRegularFile(realCandidate)) {
                return;
            }
            Files.deleteIfExists(realCandidate);
        } catch (IOException e) {
            log.warn("No se pudo eliminar el archivo {}: {}", fileUrl, e.getMessage());
        }
    }

    private static byte[] readBoundedBytes(MultipartFile file, long maxBytes) throws IOException {
        try (InputStream in = file.getInputStream();
             ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buf = new byte[8192];
            long total = 0;
            int read;
            while ((read = in.read(buf)) != -1) {
                total += read;
                if (total > maxBytes) {
                    throw new BadRequestException("El archivo supera el tamaño máximo permitido");
                }
                out.write(buf, 0, read);
            }
            if (total == 0) {
                throw new BadRequestException("El archivo está vacío");
            }
            return out.toByteArray();
        }
    }

    private static byte[] sanitizeImage(byte[] rawBytes, String detectedType) {
        if ("image/webp".equals(detectedType)) {
            return validateAndSanitizeWebp(rawBytes);
        }

        String formatName = switch (detectedType) {
            case "image/png" -> "png";
            case "image/jpeg" -> "jpeg";
            case "image/gif" -> "gif";
            default -> throw new BadRequestException("Formato de imagen no soportado");
        };

        ImageReader reader = null;
        try (ImageInputStream iis = ImageIO.createImageInputStream(new ByteArrayInputStream(rawBytes))) {
            if (iis == null) {
                throw new BadRequestException("No se pudo leer la imagen");
            }
            Iterator<ImageReader> readers = ImageIO.getImageReadersByFormatName(formatName);
            if (!readers.hasNext()) {
                throw new BadRequestException("Decodificador de imagen no disponible");
            }
            reader = readers.next();
            reader.setInput(iis, true, true);

            // Pre-decode dimension check defeats decompression bombs BEFORE allocating pixel buffers
            int width = reader.getWidth(0);
            int height = reader.getHeight(0);
            validateDimensions(width, height);

            BufferedImage decoded = reader.read(0);
            if (decoded == null) {
                throw new BadRequestException("La imagen está corrupta o truncada");
            }
            validateDimensions(decoded.getWidth(), decoded.getHeight());

            // Redraw onto a fresh clean canvas and re-encode: strips ALL EXIF/GPS/XMP/tEXt and trailing polyglots
            boolean opaqueTarget = "jpeg".equals(formatName);
            BufferedImage clean = new BufferedImage(
                    decoded.getWidth(),
                    decoded.getHeight(),
                    opaqueTarget ? BufferedImage.TYPE_INT_RGB : BufferedImage.TYPE_INT_ARGB);
            Graphics2D g = clean.createGraphics();
            try {
                if (opaqueTarget) {
                    g.setColor(Color.WHITE);
                    g.fillRect(0, 0, clean.getWidth(), clean.getHeight());
                }
                g.drawImage(decoded, 0, 0, null);
            } finally {
                g.dispose();
            }

            ByteArrayOutputStream reencoded = new ByteArrayOutputStream();
            boolean written = ImageIO.write(clean, formatName, reencoded);
            if (!written || reencoded.size() == 0) {
                throw new BadRequestException("No se pudo re-codificar la imagen de forma segura");
            }
            return reencoded.toByteArray();
        } catch (BadRequestException e) {
            throw e;
        } catch (Exception e) {
            throw new BadRequestException("La imagen está corrupta, truncada o contiene datos inválidos");
        } finally {
            if (reader != null) {
                reader.dispose();
            }
        }
    }

    /**
     * Strictly validates WebP RIFF/VP8/VP8L/VP8X/ANIM/ANMF framing, enforces 4096x4096 / 16 MP bounds,
     * validates VP8 partition sizes and ANMF nested sub-chunks, rejects truncated frames or trailing
     * polyglot bytes, and strips EXIF/XMP/ICCP metadata chunks.
     */
    private static byte[] validateAndSanitizeWebp(byte[] raw) {
        if (raw.length < 20) {
            throw new BadRequestException("Imagen WebP truncada o inválida");
        }
        long riffSize = readUInt32LE(raw, 4);
        long expectedLength = 8L + riffSize;
        if (riffSize < 12 || expectedLength != raw.length) {
            throw new BadRequestException("Contenedor WebP inválido o con datos adicionales no permitidos");
        }

        int offset = 12;
        boolean hasVp8x = false;
        boolean hasAnimationFlag = false;
        boolean hasAnimChunk = false;
        boolean foundDimensions = false;
        boolean foundImageBitstream = false;
        int topLevelImageChunks = 0;
        ByteArrayOutputStream sanitizedChunks = new ByteArrayOutputStream();

        while (offset < raw.length) {
            if (offset + 8 > raw.length) {
                throw new BadRequestException("Chunk WebP truncado");
            }
            String fourCc = new String(raw, offset, 4, StandardCharsets.US_ASCII);
            long chunkSizeLong = readUInt32LE(raw, offset + 4);
            if (chunkSizeLong < 0 || chunkSizeLong > raw.length - (offset + 8)) {
                throw new BadRequestException("Tamaño de chunk WebP inválido o truncado");
            }
            int chunkSize = (int) chunkSizeLong;
            int dataStart = offset + 8;
            int paddedSize = chunkSize + (chunkSize & 1);
            if (dataStart + paddedSize > raw.length) {
                throw new BadRequestException("Padding de chunk WebP truncado");
            }

            switch (fourCc) {
                case "VP8 " -> {
                    if (hasAnimationFlag || ++topLevelImageChunks > 1) {
                        throw new BadRequestException("Estructura de frames WebP VP8 no permitida");
                    }
                    validateVp8Chunk(raw, dataStart, chunkSize);
                    foundDimensions = true;
                    foundImageBitstream = true;
                }
                case "VP8L" -> {
                    if (hasAnimationFlag || ++topLevelImageChunks > 1) {
                        throw new BadRequestException("Estructura de frames WebP VP8L no permitida");
                    }
                    validateVp8lChunk(raw, dataStart, chunkSize);
                    foundDimensions = true;
                    foundImageBitstream = true;
                }
                case "VP8X" -> {
                    if (offset != 12 || hasVp8x || chunkSize != 10) {
                        throw new BadRequestException("Cabecera WebP VP8X inválida");
                    }
                    int flags = raw[dataStart] & 0xFF;
                    if ((flags & 0xC1) != 0) {
                        throw new BadRequestException("Flags reservados inválidos en cabecera WebP VP8X");
                    }
                    int width = readUInt24LE(raw, dataStart + 4) + 1;
                    int height = readUInt24LE(raw, dataStart + 7) + 1;
                    validateDimensions(width, height);
                    hasVp8x = true;
                    hasAnimationFlag = (flags & 0x02) != 0;
                    foundDimensions = true;
                }
                case "ANIM" -> {
                    if (!hasVp8x || !hasAnimationFlag || hasAnimChunk || chunkSize != 6) {
                        throw new BadRequestException("Chunk WebP ANIM inválido");
                    }
                    hasAnimChunk = true;
                }
                case "ANMF" -> {
                    if (!hasVp8x || !hasAnimationFlag || !hasAnimChunk) {
                        throw new BadRequestException("Chunk WebP ANMF fuera de animación válida");
                    }
                    validateAnmfChunk(raw, dataStart, chunkSize);
                    foundImageBitstream = true;
                }
                case "ALPH" -> {
                    if (!hasVp8x || chunkSize < 1) {
                        throw new BadRequestException("Chunk WebP ALPH inválido");
                    }
                }
                case "EXIF", "XMP ", "ICCP" -> {
                    if (!hasVp8x) {
                        throw new BadRequestException("Chunk de metadatos WebP sin cabecera VP8X");
                    }
                    // Valid known metadata chunks are stripped below
                }
                default -> throw new BadRequestException("Chunk WebP no permitido: " + fourCc);
            }

            if (SAFE_WEBP_CHUNKS.contains(fourCc)) {
                sanitizedChunks.write(raw, offset, 8);
                if ("VP8X".equals(fourCc)) {
                    byte[] vp8x = new byte[paddedSize];
                    System.arraycopy(raw, dataStart, vp8x, 0, paddedSize);
                    // Clear ICCP (0x20), EXIF (0x08), XMP (0x04) metadata flags
                    vp8x[0] = (byte) (vp8x[0] & ~0x2C);
                    sanitizedChunks.write(vp8x, 0, paddedSize);
                } else {
                    sanitizedChunks.write(raw, dataStart, paddedSize);
                }
            }

            offset = dataStart + paddedSize;
        }

        if (!foundDimensions || !foundImageBitstream) {
            throw new BadRequestException("Imagen WebP incompleta o sin fotograma de imagen");
        }

        byte[] payload = sanitizedChunks.toByteArray();
        int totalRiffSize = 4 + payload.length;
        ByteArrayOutputStream finalWebp = new ByteArrayOutputStream(8 + totalRiffSize);
        finalWebp.write('R');
        finalWebp.write('I');
        finalWebp.write('F');
        finalWebp.write('F');
        writeUInt32LE(finalWebp, totalRiffSize);
        finalWebp.write('W');
        finalWebp.write('E');
        finalWebp.write('B');
        finalWebp.write('P');
        finalWebp.write(payload, 0, payload.length);
        return finalWebp.toByteArray();
    }

    private static void validateVp8Chunk(byte[] raw, int dataStart, int chunkSize) {
        if (chunkSize < 11) {
            throw new BadRequestException("Frame WebP VP8 truncado");
        }
        int frameTag = (raw[dataStart] & 0xFF)
                | ((raw[dataStart + 1] & 0xFF) << 8)
                | ((raw[dataStart + 2] & 0xFF) << 16);
        if ((frameTag & 0x01) != 0) {
            throw new BadRequestException("WebP VP8 debe comenzar con un keyframe válido");
        }
        int firstPartSize = (frameTag >>> 5) & 0x7FFFF;
        if (firstPartSize <= 0 || firstPartSize > chunkSize - 10) {
            throw new BadRequestException("Partición WebP VP8 inválida o truncada");
        }
        if ((raw[dataStart + 3] & 0xFF) != 0x9D
                || (raw[dataStart + 4] & 0xFF) != 0x01
                || (raw[dataStart + 5] & 0xFF) != 0x2A) {
            throw new BadRequestException("Cabecera WebP VP8 inválida");
        }
        int width = ((raw[dataStart + 6] & 0xFF) | ((raw[dataStart + 7] & 0xFF) << 8)) & 0x3FFF;
        int height = ((raw[dataStart + 8] & 0xFF) | ((raw[dataStart + 9] & 0xFF) << 8)) & 0x3FFF;
        validateDimensions(width, height);
    }

    private static void validateVp8lChunk(byte[] raw, int dataStart, int chunkSize) {
        if (chunkSize < 6 || (raw[dataStart] & 0xFF) != 0x2F) {
            throw new BadRequestException("Cabecera WebP VP8L inválida o truncada");
        }
        long bits = readUInt32LE(raw, dataStart + 1);
        int versionNumber = (int) ((bits >>> 29) & 0x07);
        if (versionNumber != 0) {
            throw new BadRequestException("Versión WebP VP8L no soportada");
        }
        int width = (int) (bits & 0x3FFF) + 1;
        int height = (int) ((bits >>> 14) & 0x3FFF) + 1;
        validateDimensions(width, height);
    }

    private static void validateAnmfChunk(byte[] raw, int dataStart, int chunkSize) {
        if (chunkSize < 24) {
            throw new BadRequestException("Frame WebP ANMF truncado");
        }
        int frameWidth = readUInt24LE(raw, dataStart + 6) + 1;
        int frameHeight = readUInt24LE(raw, dataStart + 9) + 1;
        validateDimensions(frameWidth, frameHeight);

        int subEnd = dataStart + chunkSize;
        int pos = dataStart + 16;
        boolean hasBitstream = false;
        boolean hasAlph = false;
        while (pos < subEnd) {
            if (pos + 8 > subEnd) {
                throw new BadRequestException("Sub-chunk WebP ANMF truncado");
            }
            String subFourCc = new String(raw, pos, 4, StandardCharsets.US_ASCII);
            long subSizeLong = readUInt32LE(raw, pos + 4);
            if (subSizeLong < 0 || subSizeLong > subEnd - (pos + 8)) {
                throw new BadRequestException("Tamaño de sub-chunk WebP ANMF inválido");
            }
            int subSize = (int) subSizeLong;
            int subDataStart = pos + 8;
            int subPadded = subSize + (subSize & 1);
            if (subDataStart + subPadded > subEnd) {
                throw new BadRequestException("Padding de sub-chunk WebP ANMF truncado");
            }
            switch (subFourCc) {
                case "ALPH" -> {
                    if (hasAlph || hasBitstream || subSize < 1) {
                        throw new BadRequestException("Sub-chunk WebP ALPH inválido en ANMF");
                    }
                    hasAlph = true;
                }
                case "VP8 " -> {
                    if (hasBitstream) {
                        throw new BadRequestException("Múltiples bitstreams en frame ANMF");
                    }
                    validateVp8Chunk(raw, subDataStart, subSize);
                    hasBitstream = true;
                }
                case "VP8L" -> {
                    if (hasBitstream) {
                        throw new BadRequestException("Múltiples bitstreams en frame ANMF");
                    }
                    validateVp8lChunk(raw, subDataStart, subSize);
                    hasBitstream = true;
                }
                default -> throw new BadRequestException("Sub-chunk WebP no permitido en ANMF: " + subFourCc);
            }
            pos = subDataStart + subPadded;
        }
        if (!hasBitstream) {
            throw new BadRequestException("Frame WebP ANMF sin bitstream de imagen válido");
        }
    }

    private static void validateDimensions(int width, int height) {
        if (width <= 0 || height <= 0) {
            throw new BadRequestException("Dimensiones de imagen inválidas");
        }
        if (width > MAX_WIDTH || height > MAX_HEIGHT || (long) width * (long) height > MAX_PIXELS) {
            throw new BadRequestException("La imagen excede las dimensiones máximas permitidas (4096x4096 y 16 MP)");
        }
    }

    private static long readUInt32LE(byte[] data, int offset) {
        return (data[offset] & 0xFFL)
                | ((data[offset + 1] & 0xFFL) << 8)
                | ((data[offset + 2] & 0xFFL) << 16)
                | ((data[offset + 3] & 0xFFL) << 24);
    }

    private static int readUInt24LE(byte[] data, int offset) {
        return (data[offset] & 0xFF)
                | ((data[offset + 1] & 0xFF) << 8)
                | ((data[offset + 2] & 0xFF) << 16);
    }

    private static void writeUInt32LE(ByteArrayOutputStream out, int value) {
        out.write(value & 0xFF);
        out.write((value >>> 8) & 0xFF);
        out.write((value >>> 16) & 0xFF);
        out.write((value >>> 24) & 0xFF);
    }

    private static String normalizeContentType(String contentType) {
        if (contentType == null) return null;
        int semi = contentType.indexOf(';');
        String base = (semi >= 0 ? contentType.substring(0, semi) : contentType)
                .trim()
                .toLowerCase(Locale.ROOT);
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
