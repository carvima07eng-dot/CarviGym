import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'report_exporter.dart';

final RegExp _windowsReservedDevice =
    RegExp(r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)', caseSensitive: false);

String _sanitizeFilename(String filename) {
  var cleaned = filename
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
      .replaceAll('..', '_')
      .replaceAll(RegExp(r'^[\s.]+|[\s.]+$'), '')
      .trim();
  if (cleaned.isEmpty || RegExp(r'^_+$').hasMatch(cleaned)) {
    return 'carvigym_report.txt';
  }
  if (_windowsReservedDevice.hasMatch(cleaned)) {
    cleaned = '_$cleaned';
  }
  return cleaned;
}

Directory _resolveDownloadsDirectory() {
  final home = Platform.isWindows
      ? Platform.environment['USERPROFILE']
      : Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    final sep = Platform.pathSeparator;
    final downloads = Directory('$home${sep}Downloads');
    if (downloads.existsSync()) {
      return downloads;
    }
  }
  return Directory.systemTemp;
}

Future<File> _writeReportFile(String safeName, String content) async {
  final sep = Platform.pathSeparator;
  final primaryDir = _resolveDownloadsDirectory();
  try {
    final file = File('${primaryDir.path}$sep$safeName');
    await file.writeAsString(content, encoding: utf8, flush: true);
    return file;
  } catch (_) {
    // Fallback to temp dir if Downloads is blocked (e.g. Controlled Folder Access).
    final fallback = File('${Directory.systemTemp.path}$sep$safeName');
    await fallback.writeAsString(content, encoding: utf8, flush: true);
    return fallback;
  }
}

Future<bool> _openFileSafely(String filePath) async {
  try {
    if (Platform.isWindows) {
      // Avoid cmd.exe / runInShell to eliminate shell metacharacter injection.
      await Process.start(
        'rundll32',
        ['url.dll,FileProtocolHandler', filePath],
        mode: ProcessStartMode.detached,
        runInShell: false,
      );
      return true;
    }
    if (Platform.isMacOS) {
      await Process.start(
        'open',
        [filePath],
        mode: ProcessStartMode.detached,
        runInShell: false,
      );
      return true;
    }
    if (Platform.isLinux) {
      await Process.start(
        'xdg-open',
        [filePath],
        mode: ProcessStartMode.detached,
        runInShell: false,
      );
      return true;
    }
  } catch (_) {
    // Ignore launcher failures; file was still written successfully.
  }
  return false;
}

Future<ExportSaveResult> saveAndOpenReportImpl({
  required String filename,
  required String content,
  required bool openInBrowser,
}) async {
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    final safeName = _sanitizeFilename(filename);
    final file = await _writeReportFile(safeName, content);
    final opened = openInBrowser ? await _openFileSafely(file.path) : false;
    return ExportSaveResult(
      savedPath: file.path,
      copiedToClipboard: false,
      opened: opened,
    );
  }

  // Mobile (Android/iOS): copy to clipboard so UI can display an in-app preview modal.
  try {
    await Clipboard.setData(ClipboardData(text: content));
  } catch (_) {}
  return const ExportSaveResult(savedPath: null, copiedToClipboard: true);
}
