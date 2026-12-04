import 'package:flutter/services.dart';
import 'report_exporter.dart';

/// Web implementation: copies report content to clipboard so the UI can show
/// an in-app Executive Summary preview modal without relying on `dart:io`.
Future<ExportSaveResult> saveAndOpenReportImpl({
  required String filename,
  required String content,
  required bool openInBrowser,
}) async {
  try {
    await Clipboard.setData(ClipboardData(text: content));
  } catch (_) {}
  return const ExportSaveResult(savedPath: null, copiedToClipboard: true);
}
