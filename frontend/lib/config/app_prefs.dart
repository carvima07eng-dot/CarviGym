import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Device-local flags that must survive logout (unlike the session keys).
class AppPrefs {
  static const _storage = FlutterSecureStorage();
  static const _introKey = 'intro_seen';

  static bool introSeen = false;

  static Future<void> load() async {
    try {
      introSeen = await _storage.read(key: _introKey) == 'true';
    } catch (_) {
      introSeen = false;
    }
  }

  static Future<void> markIntroSeen() async {
    introSeen = true;
    try {
      await _storage.write(key: _introKey, value: 'true');
    } catch (_) {}
  }
}
