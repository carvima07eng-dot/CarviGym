import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../repositories/api_client.dart';
import '../services/safe_storage.dart';

/// Device-local flags that must survive logout (unlike the session keys).
class AppPrefs {
  static final SafeStorage _storage = SafeStorage.instance;
  static const _introKey = 'intro_seen';
  static const restAutoStartKey = 'rest_auto_start';

  static bool introSeen = false;
  static bool restAutoStart = true;

  static Future<void> load() async {
    try {
      introSeen = await _storage.read(key: _introKey) == 'true';
    } catch (_) {
      introSeen = false;
    }
    try {
      final raw = await _storage.read(key: restAutoStartKey);
      restAutoStart = raw == null ? true : raw != 'false';
    } catch (_) {
      restAutoStart = true;
    }
  }

  static Future<void> setRestAutoStart(bool enabled) async {
    restAutoStart = enabled;
    try {
      await _storage.write(
        key: restAutoStartKey,
        value: enabled ? 'true' : 'false',
      );
    } catch (_) {}
  }

  /// The league week whose result this user has already been shown.
  static Future<String?> leagueResultSeen(int userId) async {
    try {
      return await _storage.read(key: 'league_seen_$userId');
    } catch (_) {
      return null;
    }
  }

  static Future<void> markLeagueResultSeen(int userId, String week) async {
    try {
      await _storage.write(key: 'league_seen_$userId', value: week);
    } catch (_) {}
  }

  static Future<void> markIntroSeen() async {
    introSeen = true;
    try {
      await _storage.write(key: _introKey, value: 'true');
    } catch (_) {}
  }
}

/// Persisted preference controlling whether the rest timer starts automatically
/// after logging a working set (default `true`).
final restAutoStartProvider =
    StateNotifierProvider<RestAutoStartNotifier, bool>((ref) {
  return RestAutoStartNotifier(ref.read(secureStorageProvider));
});

class RestAutoStartNotifier extends StateNotifier<bool> {
  final SafeStorage _storage;
  bool _hasUserSelection = false;

  RestAutoStartNotifier(this._storage)
      : super(identical(_storage, SafeStorage.instance) ? AppPrefs.restAutoStart : true) {
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await _storage.read(key: AppPrefs.restAutoStartKey);
      if (!mounted || _hasUserSelection) return;
      final parsed = raw == null ? true : raw != 'false';
      if (identical(_storage, SafeStorage.instance)) {
        AppPrefs.restAutoStart = parsed;
      }
      if (state != parsed) state = parsed;
    } catch (_) {
      // Keep default true on storage errors.
    }
  }

  Future<void> setEnabled(bool enabled) async {
    _hasUserSelection = true;
    if (identical(_storage, SafeStorage.instance)) {
      AppPrefs.restAutoStart = enabled;
    }
    state = enabled;
    try {
      await _storage.write(
        key: AppPrefs.restAutoStartKey,
        value: enabled ? 'true' : 'false',
      );
    } catch (_) {}
  }
}
