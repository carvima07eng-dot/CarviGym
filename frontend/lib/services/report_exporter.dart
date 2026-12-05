import 'dart:typed_data';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'report_exporter_stub.dart'
    if (dart.library.io) 'report_exporter_io.dart' as impl;

export 'report_exporter_stub.dart'
    if (dart.library.io) 'report_exporter_io.dart' show exportPngBytes;

class ExportSaveResult {
  final String? savedPath;
  final bool copiedToClipboard;
  final bool opened;

  const ExportSaveResult({
    this.savedPath,
    this.copiedToClipboard = false,
    this.opened = false,
  });
}

/// Cross-platform report saver/exporter with zero external dependencies.
///
/// - On Windows/macOS/Linux: writes UTF-8 or PNG bytes to the user's Downloads
///   folder (falling back to [Directory.systemTemp]) and optionally opens safe
///   file types without shell interpolation.
/// - On Android/iOS/Web: returns `savedPath: null` for text reports so the UI
///   can present an explicit in-app preview modal without silent clipboard leaks.
class ReportExporter {
  @visibleForTesting
  static Future<String?> Function(Uint8List bytes, String filename)?
      pngExporterOverride;

  @visibleForTesting
  static Future<ExportSaveResult> Function({
    required String filename,
    required String content,
    required bool openInBrowser,
  })? reportSaverOverride;

  static Future<ExportSaveResult> saveAndOpenReport({
    required String filename,
    required String content,
    required bool openInBrowser,
  }) {
    final override = reportSaverOverride;
    if (override != null) {
      return override(
        filename: filename,
        content: content,
        openInBrowser: openInBrowser,
      );
    }
    return impl.saveAndOpenReportImpl(
      filename: filename,
      content: content,
      openInBrowser: openInBrowser,
    );
  }

  static Future<String?> exportPngBytes(Uint8List bytes, String filename) {
    final override = pngExporterOverride;
    if (override != null) {
      return override(bytes, filename);
    }
    return impl.exportPngBytes(bytes, filename);
  }
}
