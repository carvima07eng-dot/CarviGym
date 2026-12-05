import 'dart:typed_data';
import 'report_exporter.dart';

/// Web stub for PNG export (handled via in-app preview / browser download elsewhere).
Future<String?> exportPngBytes(Uint8List bytes, String filename) async => null;

/// Web implementation: returns `savedPath: null` without silently copying
/// confidential B2B/HR reports into the OS clipboard so the UI displays the
/// in-app Executive Summary preview modal with an explicit Copy action.
Future<ExportSaveResult> saveAndOpenReportImpl({
  required String filename,
  required String content,
  required bool openInBrowser,
}) async {
  return const ExportSaveResult(savedPath: null, copiedToClipboard: false);
}
