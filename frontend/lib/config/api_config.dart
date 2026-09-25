import 'package:flutter/foundation.dart';

class ApiConfig {
  // Override with: flutter run --dart-define=API_HOST=192.168.1.50:8080
  static const String _hostOverride = String.fromEnvironment('API_HOST');

  static String get _host {
    if (_hostOverride.isNotEmpty) return _hostOverride;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) return '10.0.2.2:8080';
    return 'localhost:8080';
  }

  static String get baseUrl => 'http://$_host/api';
  static String get wsUrl => 'ws://$_host/ws';
  static String resolveImageUrl(String path) =>
      path.startsWith('http') ? path : 'http://$_host${path.startsWith('/') ? '' : '/'}$path';
  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 15);
}
