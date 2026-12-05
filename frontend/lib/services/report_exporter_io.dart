import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'report_exporter.dart';

final RegExp _windowsReservedDevice =
    RegExp(r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\.|$)', caseSensitive: false);

const Set<String> _allowedExtensions = {'.html', '.csv', '.json', '.txt', '.png'};
const Set<String> _openableExtensions = {'.html', '.txt', '.png'};

/// Optional test/override directory provider so unit tests never pollute
/// `%USERPROFILE%\Downloads`.
Directory Function()? outputDirectoryProvider;

String _extractLowerExtension(String pathOrName) {
  final dot = pathOrName.lastIndexOf('.');
  if (dot <= 0 || dot >= pathOrName.length - 1) return '';
  return pathOrName.substring(dot).toLowerCase();
}

String _sanitizeFilename(String filename, {String fallbackExtension = '.txt'}) {
  final safeFallbackExt =
      _allowedExtensions.contains(fallbackExtension) ? fallbackExtension : '.txt';
  var cleaned = filename
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F\x7F]'), '_')
      .replaceAll('..', '_')
      .replaceAll(RegExp(r'^[\s.]+|[\s.]+$'), '')
      .trim();
  if (cleaned.isEmpty || RegExp(r'^_+$').hasMatch(cleaned)) {
    return 'carvigym_report$safeFallbackExt';
  }

  final dot = cleaned.lastIndexOf('.');
  if (dot > 0 && dot < cleaned.length - 1) {
    final ext = cleaned.substring(dot).toLowerCase();
    var stem = cleaned.substring(0, dot).replaceAll(RegExp(r'[\s.]+$'), '');
    if (stem.isEmpty || RegExp(r'^_+$').hasMatch(stem)) {
      stem = 'carvigym_report';
    }
    if (_allowedExtensions.contains(ext)) {
      cleaned = '$stem$ext';
    } else {
      // Block executable / script / shortcut extensions (.exe, .bat, .ps1, .hta, .vbs, .lnk, ...).
      cleaned = '$stem$safeFallbackExt';
    }
  } else {
    cleaned = '$cleaned$safeFallbackExt';
  }

  if (_windowsReservedDevice.hasMatch(cleaned)) {
    cleaned = '_$cleaned';
  }
  return cleaned;
}

Directory _resolveDownloadsDirectory() {
  final custom = outputDirectoryProvider;
  if (custom != null) return custom();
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
  final ext = _extractLowerExtension(filePath);
  if (!_openableExtensions.contains(ext) || !File(filePath).existsSync()) {
    return false;
  }
  try {
    if (Platform.isWindows) {
      // Resolve absolute System32\rundll32.exe (never unqualified 'rundll32')
      // and avoid cmd.exe / runInShell to eliminate PATH hijacking and shell injection.
      final systemRoot = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      final rundll32 = '$systemRoot\\System32\\rundll32.exe';
      if (!File(rundll32).existsSync()) return false;
      await Process.start(
        rundll32,
        ['url.dll,FileProtocolHandler', filePath],
        mode: ProcessStartMode.detached,
        runInShell: false,
      );
      return true;
    }
    if (Platform.isMacOS) {
      await Process.start(
        '/usr/bin/open',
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

/// Writes binary PNG bytes (e.g. 3x HD shareable cards) to disk with a strict
/// `.png` sanitized filename and returns the saved file path (or `null` on failure).
Future<String?> exportPngBytes(Uint8List bytes, String filename) async {
  if (bytes.isEmpty) return null;
  var safeName = _sanitizeFilename(filename, fallbackExtension: '.png');
  if (!safeName.toLowerCase().endsWith('.png')) {
    final dot = safeName.lastIndexOf('.');
    final stem = dot > 0 ? safeName.substring(0, dot) : safeName;
    safeName = '$stem.png';
    if (_windowsReservedDevice.hasMatch(safeName)) {
      safeName = '_$safeName';
    }
  }

  final sep = Platform.pathSeparator;
  final dir = (Platform.isWindows ||
          Platform.isMacOS ||
          Platform.isLinux ||
          outputDirectoryProvider != null)
      ? _resolveDownloadsDirectory()
      : Directory.systemTemp;

  try {
    final file = File('${dir.path}$sep$safeName');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  } catch (_) {
    try {
      final fallback = File('${Directory.systemTemp.path}$sep$safeName');
      await fallback.writeAsBytes(bytes, flush: true);
      return fallback.path;
    } catch (_) {
      return null;
    }
  }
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

  // Mobile (Android/iOS): do NOT auto-copy confidential B2B/HR reports into
  // the shared OS clipboard; the caller opens an in-app preview modal with an
  // explicit user-initiated Copy button.
  return const ExportSaveResult(savedPath: null, copiedToClipboard: false);
}
