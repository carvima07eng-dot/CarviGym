import 'dart:typed_data';

/// Pure-Dart YUV_420_888 (3-plane with arbitrary row/pixel strides) to tightly
/// packed NV21 converter. Required by Google ML Kit on Android when CameraX
/// streams multi-plane YUV_420_888 frames.
///
/// Pass an optional reusable [scratchBuffer] to avoid allocating a new ~460 KB
/// buffer on every camera frame.
Uint8List packYuv420PlanesToNv21({
  required int width,
  required int height,
  required Uint8List yBytes,
  required int yRowStride,
  required int yPixelStride,
  required Uint8List uBytes,
  required int uRowStride,
  required int uPixelStride,
  required Uint8List vBytes,
  required int vRowStride,
  required int vPixelStride,
  Uint8List? scratchBuffer,
}) {
  final int ySize = width * height;
  final int uvWidth = width ~/ 2;
  final int uvHeight = height ~/ 2;
  final int totalSize = ySize + uvWidth * uvHeight * 2;
  final Uint8List out =
      (scratchBuffer != null && scratchBuffer.length == totalSize)
          ? scratchBuffer
          : Uint8List(totalSize);

  final int yLen = yBytes.length;
  final int uLen = uBytes.length;
  final int vLen = vBytes.length;

  // 1. Copy Y luminance plane with hoisted per-row bounds checks
  int dstIdx = 0;
  if (yPixelStride == 1 && yRowStride == width && yLen >= ySize) {
    out.setRange(0, ySize, yBytes);
    dstIdx = ySize;
  } else if (yPixelStride == 1) {
    for (int row = 0; row < height; row++) {
      final int rowOffset = row * yRowStride;
      if (rowOffset + width <= yLen) {
        out.setRange(dstIdx, dstIdx + width, yBytes, rowOffset);
        dstIdx += width;
      } else {
        final int avail = (yLen - rowOffset).clamp(0, width);
        if (avail > 0) {
          out.setRange(dstIdx, dstIdx + avail, yBytes, rowOffset);
        }
        for (int col = avail; col < width; col++) {
          out[dstIdx + col] = 0;
        }
        dstIdx += width;
      }
    }
  } else {
    final int lastColOffset = (width - 1) * yPixelStride;
    for (int row = 0; row < height; row++) {
      final int rowOffset = row * yRowStride;
      if (width > 0 && rowOffset + lastColOffset < yLen) {
        int src = rowOffset;
        for (int col = 0; col < width; col++) {
          out[dstIdx++] = yBytes[src];
          src += yPixelStride;
        }
      } else {
        for (int col = 0; col < width; col++) {
          final int src = rowOffset + col * yPixelStride;
          out[dstIdx++] = src < yLen ? yBytes[src] : 0;
        }
      }
    }
  }

  // 2. Interleave V then U chrominance planes (NV21 layout: Y... V U V U ...)
  final int lastVColOffset = uvWidth > 0 ? (uvWidth - 1) * vPixelStride : 0;
  final int lastUColOffset = uvWidth > 0 ? (uvWidth - 1) * uPixelStride : 0;
  for (int row = 0; row < uvHeight; row++) {
    final int vRowOffset = row * vRowStride;
    final int uRowOffset = row * uRowStride;
    final bool rowInBounds = uvWidth > 0 &&
        (vRowOffset + lastVColOffset) < vLen &&
        (uRowOffset + lastUColOffset) < uLen;
    if (rowInBounds) {
      int vIdx = vRowOffset;
      int uIdx = uRowOffset;
      for (int col = 0; col < uvWidth; col++) {
        out[dstIdx++] = vBytes[vIdx];
        out[dstIdx++] = uBytes[uIdx];
        vIdx += vPixelStride;
        uIdx += uPixelStride;
      }
    } else {
      for (int col = 0; col < uvWidth; col++) {
        final int vIdx = vRowOffset + col * vPixelStride;
        final int uIdx = uRowOffset + col * uPixelStride;
        out[dstIdx++] = vIdx < vLen ? vBytes[vIdx] : 128;
        out[dstIdx++] = uIdx < uLen ? uBytes[uIdx] : 128;
      }
    }
  }
  return out;
}

/// Strips row-stride padding from a single-plane Android NV21 buffer when
/// `bytesPerRow > width`, producing a tightly packed NV21 frame (`bytesPerRow == width`).
Uint8List stripNv21RowPadding({
  required int width,
  required int height,
  required Uint8List bytes,
  required int bytesPerRow,
  Uint8List? scratchBuffer,
}) {
  final int ySize = width * height;
  final int uvHeight = height ~/ 2;
  final int uvRowBytes = (width ~/ 2) * 2;
  final int totalSize = ySize + uvHeight * uvRowBytes;

  if (bytesPerRow == width && bytes.length == totalSize) {
    return bytes;
  }

  final Uint8List out =
      (scratchBuffer != null && scratchBuffer.length == totalSize)
          ? scratchBuffer
          : Uint8List(totalSize);
  final int srcLen = bytes.length;

  int dstIdx = 0;
  // Y plane rows
  for (int row = 0; row < height; row++) {
    final int srcOffset = row * bytesPerRow;
    if (srcOffset + width <= srcLen) {
      out.setRange(dstIdx, dstIdx + width, bytes, srcOffset);
    } else {
      final int avail = (srcLen - srcOffset).clamp(0, width);
      if (avail > 0) {
        out.setRange(dstIdx, dstIdx + avail, bytes, srcOffset);
      }
      for (int i = avail; i < width; i++) {
        out[dstIdx + i] = 0;
      }
    }
    dstIdx += width;
  }

  // Interleaved VU plane rows start after height * bytesPerRow
  final int uvBase = height * bytesPerRow;
  for (int row = 0; row < uvHeight; row++) {
    final int srcOffset = uvBase + row * bytesPerRow;
    if (srcOffset + uvRowBytes <= srcLen) {
      out.setRange(dstIdx, dstIdx + uvRowBytes, bytes, srcOffset);
    } else {
      final int avail = (srcLen - srcOffset).clamp(0, uvRowBytes);
      if (avail > 0) {
        out.setRange(dstIdx, dstIdx + avail, bytes, srcOffset);
      }
      for (int i = avail; i < uvRowBytes; i++) {
        out[dstIdx + i] = 128;
      }
    }
    dstIdx += uvRowBytes;
  }

  return out;
}
