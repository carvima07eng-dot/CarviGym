import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ApiConfig {
  // Build-time default, e.g. flutter build apk --dart-define=API_HOST=192.168.1.50:8080
  static const String _buildHost = String.fromEnvironment('API_HOST');
  static const String _storageKey = 'server_host';
  static const _storage = FlutterSecureStorage();

  static String? _savedHost;

  static String get defaultHost {
    if (_buildHost.isNotEmpty) return _buildHost;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) return '10.0.2.2:8080';
    return 'localhost:8080';
  }

  static String get host => _savedHost ?? defaultHost;

  static Future<void> load() async {
    try {
      _savedHost = await _storage.read(key: _storageKey);
    } catch (_) {
      _savedHost = null;
    }
  }

  static Future<void> setHost(String value) async {
    final cleaned = normalizeHost(value);
    _savedHost = cleaned == defaultHost ? null : cleaned;
    if (_savedHost == null) {
      await _storage.delete(key: _storageKey);
    } else {
      await _storage.write(key: _storageKey, value: _savedHost);
    }
  }

  /// Accepts "192.168.1.5", "192.168.1.5:8080" or "http://192.168.1.5:8080/".
  static String normalizeHost(String value) {
    var h = value.trim().replaceFirst(RegExp(r'^https?://'), '');
    h = h.replaceAll(RegExp(r'/+$'), '');
    if (h.isNotEmpty && !h.contains(':')) h = '$h:8080';
    return h;
  }

  static Future<bool> isReachable(String host, {Duration timeout = const Duration(seconds: 3)}) async {
    try {
      final dio = Dio(BaseOptions(connectTimeout: timeout, receiveTimeout: timeout));
      final r = await dio.get('http://$host/api/exercises');
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static String get baseUrl => 'http://$host/api';
  static String get wsUrl => 'ws://$host/ws';
  static String resolveImageUrl(String path) =>
      path.startsWith('http') ? path : 'http://$host${path.startsWith('/') ? '' : '/'}$path';
  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 15);
}
