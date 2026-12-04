import 'report_exporter_stub.dart'
    if (dart.library.io) 'report_exporter_io.dart' as impl;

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
/// - On Windows/macOS/Linux: writes UTF-8 to the user's Downloads folder
///   (falling back to [Directory.systemTemp]) and optionally opens it safely
///   without shell interpolation (`rundll32 url.dll,FileProtocolHandler` on Windows).
/// - On Android/iOS/Web: copies to clipboard and returns
///   `ExportSaveResult(savedPath: null, copiedToClipboard: true)` so the UI can
///   present an in-app preview modal.
class ReportExporter {
  static Future<ExportSaveResult> saveAndOpenReport({
    required String filename,
    required String content,
    required bool openInBrowser,
  }) =>
      impl.saveAndOpenReportImpl(
        filename: filename,
        content: content,
        openInBrowser: openInBrowser,
      );
}
