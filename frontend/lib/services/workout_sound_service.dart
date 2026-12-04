import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'safe_storage.dart';

/// Tactile haptic impulse types triggered by [WorkoutSoundService].
enum WorkoutHapticType {
  selection,
  light,
  medium,
  heavy,
  vibrate,
}

/// Lightweight, zero-dependency cross-platform workout audio & haptic engine.
///
/// Persists user preference under `'workout_sounds_enabled'` via [SafeStorage]
/// (the same storage backing `AppPrefs`), defaults to `true`, and fails open as
/// a safe no-op in headless widget/unit tests or unsupported hosts.
class WorkoutSoundService {
  static const String prefKey = 'workout_sounds_enabled';

  /// Shared singleton used across workout, rest timer, and kiosk flows.
  static final WorkoutSoundService instance = WorkoutSoundService();

  final SafeStorage _storage;
  final Future<void> Function(WorkoutHapticType type) _hapticDispatcher;
  final Future<void> Function(SystemSoundType type) _soundDispatcher;

  bool _enabled = true;
  bool _loaded = false;
  int _generation = 0;
  Future<bool>? _inFlightLoad;

  WorkoutSoundService({
    SafeStorage? storage,
    Future<void> Function(WorkoutHapticType type)? hapticDispatcher,
    Future<void> Function(SystemSoundType type)? soundDispatcher,
  })  : _storage = storage ?? SafeStorage.instance,
        _hapticDispatcher = hapticDispatcher ?? _defaultHaptic,
        _soundDispatcher = soundDispatcher ?? _defaultSound;

  bool get enabled => _enabled;
  bool get isLoaded => _loaded;

  static Future<void> _defaultHaptic(WorkoutHapticType type) async {
    switch (type) {
      case WorkoutHapticType.selection:
        await HapticFeedback.selectionClick();
      case WorkoutHapticType.light:
        await HapticFeedback.lightImpact();
      case WorkoutHapticType.medium:
        await HapticFeedback.mediumImpact();
      case WorkoutHapticType.heavy:
        await HapticFeedback.heavyImpact();
      case WorkoutHapticType.vibrate:
        await HapticFeedback.vibrate();
    }
  }

  static Future<void> _defaultSound(SystemSoundType type) =>
      SystemSound.play(type);

  /// Loads persisted enabled state (`true` by default when absent or unreadable).
  ///
  /// Protected by a generation counter so an older in-flight read can never
  /// clobber a newer explicit [setEnabled] call.
  Future<bool> load() async {
    final genBeforeRead = _generation;
    bool resolved = true;
    try {
      final raw = await _storage.read(key: prefKey);
      if (raw == null || raw.trim().isEmpty) {
        resolved = true;
      } else {
        resolved = raw.trim().toLowerCase() != 'false';
      }
    } catch (_) {
      resolved = true;
    }
    if (_generation == genBeforeRead) {
      _enabled = resolved;
      _loaded = true;
    }
    return _enabled;
  }

  Future<bool> _ensureLoaded() {
    if (_loaded) return Future<bool>.value(_enabled);
    return _inFlightLoad ??= load().whenComplete(() => _inFlightLoad = null);
  }

  /// Updates and persists the user's workout sound/haptic preference.
  Future<void> setEnabled(bool value) async {
    _generation++;
    _enabled = value;
    _loaded = true;
    try {
      await _storage.write(key: prefKey, value: value ? 'true' : 'false');
    } catch (_) {
      // Safe no-op if storage backend is unavailable in test environments.
    }
  }

  /// Toggles the preference and returns the new enabled state.
  Future<bool> toggle() async {
    await _ensureLoaded();
    final next = !_enabled;
    await setEnabled(next);
    return next;
  }

  Future<void> _safeHaptic(WorkoutHapticType type) async {
    try {
      await _hapticDispatcher(type);
    } catch (_) {
      // Safe no-op on platforms/tests without native haptic channel.
    }
  }

  Future<void> _safeSound(SystemSoundType type) async {
    try {
      await _soundDispatcher(type);
    } catch (_) {
      // Safe no-op on platforms/tests without native system sound channel.
    }
  }

  /// Crisp tactile confirmation when a working set is logged.
  Future<void> playSetLogged() async {
    if (!await _ensureLoaded()) return;
    await _safeHaptic(WorkoutHapticType.medium);
    await _safeSound(SystemSoundType.click);
  }

  /// Celebratory double-impulse + alert tone on a new Personal Record (PR).
  Future<void> playPrCelebration() async {
    if (!await _ensureLoaded()) return;
    await _safeHaptic(WorkoutHapticType.heavy);
    await _safeSound(SystemSoundType.alert);
    await _safeHaptic(WorkoutHapticType.selection);
  }

  /// Subtle countdown tick during the final seconds of a rest timer.
  Future<void> playRestCountdownTick() async {
    if (!await _ensureLoaded()) return;
    await _safeHaptic(WorkoutHapticType.selection);
    await _safeSound(SystemSoundType.click);
  }

  /// Distinct end-of-rest signal when it's time for the next set.
  Future<void> playRestFinished() async {
    if (!await _ensureLoaded()) return;
    await _safeHaptic(WorkoutHapticType.heavy);
    await _safeSound(SystemSoundType.alert);
  }

  /// Positive reception / QR pass check-in tone & haptic.
  Future<void> playCheckInGranted() async {
    if (!await _ensureLoaded()) return;
    await _safeHaptic(WorkoutHapticType.medium);
    await _safeSound(SystemSoundType.click);
  }

  /// Distinct rejection vibration + alert when a QR check-in is denied.
  Future<void> playCheckInDenied() async {
    if (!await _ensureLoaded()) return;
    await _safeHaptic(WorkoutHapticType.vibrate);
    await _safeSound(SystemSoundType.alert);
  }
}

/// Provides the shared [WorkoutSoundService] instance via Riverpod.
final workoutSoundServiceProvider = Provider<WorkoutSoundService>(
  (ref) => WorkoutSoundService.instance,
);

/// Reactive notifier exposing whether workout sounds & haptics are enabled.
class WorkoutSoundsNotifier extends StateNotifier<bool> {
  final WorkoutSoundService _service;

  WorkoutSoundsNotifier(this._service) : super(_service.enabled) {
    if (!_service.isLoaded) {
      load();
    }
  }

  Future<void> load() async {
    final value = await _service.load();
    if (mounted) state = value;
  }

  Future<void> setEnabled(bool enabled) async {
    await _service.setEnabled(enabled);
    if (mounted) state = enabled;
  }

  Future<void> toggle() async {
    final next = await _service.toggle();
    if (mounted) state = next;
  }
}

final workoutSoundsEnabledProvider =
    StateNotifierProvider<WorkoutSoundsNotifier, bool>(
  (ref) => WorkoutSoundsNotifier(ref.watch(workoutSoundServiceProvider)),
);
