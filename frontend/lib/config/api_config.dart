import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../services/safe_storage.dart';

class ApiConfig {
  // Build-time default, e.g. flutter build apk --dart-define=API_HOST=192.168.1.50:8080
  static const String _buildHost = String.fromEnvironment('API_HOST');
  static const String _storageKey = 'server_host';
  static final SafeStorage _storage = SafeStorage.instance;

  static String? _savedHost;

  static String get defaultHost {
    if (_buildHost.isNotEmpty) return normalizeHost(_buildHost);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) return '10.0.2.2:8080';
    return 'localhost:8080';
  }

  static String get host => _savedHost ?? defaultHost;

  static bool get _usesHttps => host.startsWith('https://');
  static String get _scheme => _usesHttps ? 'https' : 'http';
  static String get _wsScheme => _usesHttps ? 'wss' : 'ws';
  static String get _authority => host.replaceFirst(RegExp(r'^https?://'), '');

  static int get port {
    final uri = Uri.tryParse('$_scheme://$_authority');
    if (uri != null && uri.hasPort) return uri.port;
    return _usesHttps ? 443 : 8080;
  }

  static Future<void> load() async {
    try {
      final raw = await _storage.read(key: _storageKey);
      final cleaned = raw != null ? normalizeHost(raw) : '';
      _savedHost = cleaned.isEmpty ? null : cleaned;
    } catch (_) {
      _savedHost = null;
    }
  }

  static Future<void> setHost(String value) async {
    final cleaned = normalizeHost(value);
    if (cleaned.isEmpty || cleaned == defaultHost) {
      _savedHost = null;
      await _storage.delete(key: _storageKey);
    } else {
      _savedHost = cleaned;
      await _storage.write(key: _storageKey, value: _savedHost);
    }
  }

  /// Accepts "192.168.1.5", "192.168.1.5:8080", "http://192.168.1.5:8080/" or "https://gym.example.com".
  static String normalizeHost(String value) {
    var h = value.trim();
    if (h.isEmpty) return '';
    if (h.startsWith('https://')) {
      final rest = h.substring('https://'.length).replaceAll(RegExp(r'/+$'), '').trim();
      return rest.isEmpty ? '' : 'https://$rest';
    }
    if (h.startsWith('http://')) {
      h = h.substring('http://'.length);
    }
    h = h.replaceAll(RegExp(r'/+$'), '').trim();
    if (h.isEmpty) return '';
    if (!h.contains(':')) h = '$h:8080';
    return h;
  }

  static String originFor(String normalizedHost) =>
      normalizedHost.startsWith('https://') ? normalizedHost : 'http://$normalizedHost';

  static Future<bool> isReachable(
    String host, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    final cleaned = normalizeHost(host);
    if (cleaned.isEmpty) return false;
    final origin = originFor(cleaned);
    final dio = Dio(BaseOptions(
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
    ));
    try {
      for (final path in const ['/api/health', '/api/exercises']) {
        try {
          final r = await dio.get('$origin$path');
          if (r.statusCode == 200) return true;
        } on DioException catch (e) {
          // Unreachable host or timeout: fail fast instead of burning another timeout on fallback.
          if (e.response == null) return false;
        }
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      dio.close(force: true);
    }
  }

  static String get baseUrl => '$_scheme://$_authority/api';
  static String get wsUrl => '$_wsScheme://$_authority/ws';
  static String resolveImageUrl(String path) =>
      path.startsWith('http') ? path : '$_scheme://$_authority${path.startsWith('/') ? '' : '/'}$path';
  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 15);
  static const Duration sendTimeout = Duration(seconds: 15);
}
