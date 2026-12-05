import 'dart:async';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Priority lanes for half-duplex voice arbitration.
/// Higher-ranked utterances may interrupt lower-ranked ones; lower-ranked
/// utterances (e.g. routine rep counts) NEVER interrupt active replies or safety alerts.
enum VoicePriority {
  repCount(1),
  correction(2),
  safety(3),
  conversationReply(4);

  final int rank;
  const VoicePriority(this.rank);
}

/// Platform-safe anti-spam Spanish voice spotter & half-duplex audio arbiter
/// powered by FlutterTts.
///
/// Design invariants:
/// - NEVER enables `awaitSpeakCompletion(true)` (prevents Windows native crash
///   and Android Binder deadlock). Uses a Dart-side utterance generation counter
///   + `Completer<void>` + dynamic timeout instead.
/// - Wraps all plugin calls in `.timeout(Duration(seconds: 3))` and skips
///   `stop()` before initialization succeeds.
/// - Uses Android `focus: true` for automatic music ducking and Spanish locale
///   fallback (`es-ES -> es-US -> es-MX -> es`).
/// - Enforces a 250 ms acoustic drain gap after TTS stops/completes before
///   handing the audio path to the microphone.
/// - Decouples `muteAutoCues` from `muteReplies` so explicit Q&A & Replay
///   continue speaking even when automatic mid-set cues are muted.
class VoiceCoach {
  static const Duration _pluginTimeout = Duration(seconds: 3);
  static const Duration _acousticDrainGap = Duration(milliseconds: 250);

  final FlutterTts _tts;
  bool _initialized = false;
  Future<void>? _initInFlight;
  bool _available = true;
  bool _muteAutoCues = false;
  bool _muteReplies = false;
  bool _speaking = false;
  bool _pausedForMic = false;
  bool _disposed = false;

  VoicePriority _activePriority = VoicePriority.repCount;
  int _utteranceSeq = 0;
  int _armedSeq = -1;
  bool _currentStarted = false;
  DateTime _currentDispatchAt = DateTime.fromMillisecondsSinceEpoch(0);
  Completer<void>? _activeUtterance;
  Timer? _speakingSafetyTimer;
  final Set<Timer> _pluginTimers = {};
  final Set<Completer<dynamic>> _pendingPluginCompleters = {};

  DateTime _lastSpokenAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastTtsEndedAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _lastText = '';
  final Map<String, DateTime> _keyCooldowns = {};

  VoiceCoach({FlutterTts? tts}) : _tts = tts ?? FlutterTts();

  bool get muted => _muteAutoCues;
  bool get muteAutoCues => _muteAutoCues;
  bool get muteReplies => _muteReplies;
  bool get isSpeaking => _speaking;
  bool get isPausedForMic => _pausedForMic;
  VoicePriority get activePriority => _activePriority;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Mutes or unmutes automatic mid-set coaching cues without silencing
  /// explicit conversational Q&A replies or the Replay button.
  void setMuted(bool value) {
    _muteAutoCues = value;
    if (value && _available && _initialized && _speaking &&
        _activePriority != VoicePriority.conversationReply) {
      unawaited(_safeStop());
    }
  }

  void setMuteReplies(bool value) {
    _muteReplies = value;
    if (value && _available && _initialized && _speaking &&
        _activePriority == VoicePriority.conversationReply) {
      unawaited(_safeStop());
    }
  }

  /// Stops active TTS immediately, blocks automatic cues while listening, and
  /// enforces a 250 ms acoustic drain gap so the mic never hears speaker bleed.
  Future<void> pauseForListening() async {
    _pausedForMic = true;
    await _safeStop();
    await waitForAcousticDrain(minGap: _acousticDrainGap);
  }

  void resumeAfterListening() {
    _pausedForMic = false;
  }

  /// Waits until at least [minGap] (default 250 ms) has elapsed since TTS last
  /// stopped or completed, giving the speaker + OS audio route time to drain.
  Future<void> waitForAcousticDrain({
    Duration minGap = _acousticDrainGap,
  }) async {
    if (_disposed) return;
    final elapsed = DateTime.now().difference(_lastTtsEndedAt);
    if (elapsed < minGap) {
      final remaining = minGap - elapsed;
      if (remaining > Duration.zero) {
        await Future<void>.delayed(remaining);
      }
    }
  }

  Future<void> _ensureInit() async {
    if (_initialized || !_available || _disposed) return;
    if (_initInFlight != null) {
      await _initInFlight;
      return;
    }
    final future = _doInit();
    _initInFlight = future;
    try {
      await future;
    } finally {
      _initInFlight = null;
    }
  }

  /// Races a plugin call against [_pluginTimeout] using a tracked timer that is
  /// immediately cancelled on completion OR on [dispose], preventing timer leaks
  /// if the platform TTS Binder hangs or the screen closes mid-call.
  Future<T> _withPluginTimeout<T>(Future<T> future) {
    if (_disposed) {
      return Future<T>.error(TimeoutException('VoiceCoach disposed'));
    }
    final completer = Completer<T>();
    _pendingPluginCompleters.add(completer);
    late final Timer timer;
    timer = Timer(_pluginTimeout, () {
      _pluginTimers.remove(timer);
      _pendingPluginCompleters.remove(completer);
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('TTS plugin call timed out', _pluginTimeout),
        );
      }
    });
    _pluginTimers.add(timer);

    future.then(
      (value) {
        timer.cancel();
        _pluginTimers.remove(timer);
        _pendingPluginCompleters.remove(completer);
        if (!completer.isCompleted) completer.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        timer.cancel();
        _pluginTimers.remove(timer);
        _pendingPluginCompleters.remove(completer);
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      },
    );
    return completer.future;
  }

  void _cancelPendingPluginCalls() {
    for (final t in List<Timer>.from(_pluginTimers)) {
      t.cancel();
    }
    _pluginTimers.clear();
    for (final c in List<Completer<dynamic>>.from(_pendingPluginCompleters)) {
      if (!c.isCompleted) {
        c.completeError(TimeoutException('VoiceCoach disposed'));
      }
    }
    _pendingPluginCompleters.clear();
  }

  Future<void> _doInit() async {
    try {
      // Bind handlers BEFORE first speak; never enable awaitSpeakCompletion(true)
      _tts.setStartHandler(() {
        if (_armedSeq == _utteranceSeq) {
          _speaking = true;
          _currentStarted = true;
        }
      });
      _tts.setCompletionHandler(() {
        _finishActiveUtterance(_utteranceSeq, fromNativeCallback: true);
      });
      _tts.setCancelHandler(() {
        _finishActiveUtterance(_utteranceSeq, fromNativeCallback: true);
      });
      _tts.setErrorHandler((_) {
        _finishActiveUtterance(_utteranceSeq, fromNativeCallback: false);
      });

      await _configureSpanishLocale();
      if (_disposed) return;
      await _withPluginTimeout(_tts.setSpeechRate(_isAndroid ? 0.52 : 0.50));
      if (_disposed) return;
      await _withPluginTimeout(_tts.setPitch(1.0));
      if (_disposed) return;

      if (_isIOS) {
        try {
          await _withPluginTimeout(
            _tts.setIosAudioCategory(
              IosTextToSpeechAudioCategory.playback,
              [
                IosTextToSpeechAudioCategoryOptions.duckOthers,
                IosTextToSpeechAudioCategoryOptions.mixWithOthers,
                IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
              ],
              IosTextToSpeechAudioMode.voicePrompt,
            ),
          );
        } catch (_) {}
      }

      if (!_disposed) {
        _initialized = true;
      }
    } on MissingPluginException {
      _available = false;
    } on PlatformException {
      _available = false;
    } catch (_) {
      // Transient failure (e.g. engine busy): leave _initialized = false so
      // next attempt can retry cleanly rather than bricking TTS permanently.
    }
  }

  Future<void> _configureSpanishLocale() async {
    const candidates = ['es-ES', 'es-US', 'es-MX', 'es'];
    bool canQueryAvailability = true;

    for (final loc in candidates) {
      if (_disposed) return;
      if (canQueryAvailability) {
        try {
          final avail = await _withPluginTimeout(_tts.isLanguageAvailable(loc));
          if (_disposed) return;
          if (avail == true || avail == 1) {
            await _withPluginTimeout(_tts.setLanguage(loc));
            return;
          }
          continue;
        } on MissingPluginException {
          // Windows flutter_tts_plugin.cpp does not implement isLanguageAvailable
          // (returns NotImplemented) even though setLanguage/speak work fine!
          // Fall through to probing setLanguage directly below; if the entire
          // plugin is missing, setLanguage will still throw MissingPluginException.
          canQueryAvailability = false;
        } catch (_) {
          canQueryAvailability = false;
        }
      }

      // Direct setLanguage fallback (Windows / engines without isLanguageAvailable)
      final res = await _withPluginTimeout(_tts.setLanguage(loc));
      if (_disposed) return;
      if (res == true || res == 1) {
        return;
      }
    }
    if (_disposed) return;
    if (canQueryAvailability) {
      await _withPluginTimeout(_tts.setLanguage('es-ES'));
    }
  }

  void _finishActiveUtterance(
    int expectedSeq, {
    required bool fromNativeCallback,
    bool updateDrainTimestamp = true,
  }) {
    if (_armedSeq != expectedSeq) return;
    // Ignore stale cancel OR pre-start completion callbacks emitted asynchronously
    // right after interrupting a previous utterance (Android Handler.post / Windows SAPI wait).
    if (fromNativeCallback &&
        !_currentStarted &&
        DateTime.now().difference(_currentDispatchAt).inMilliseconds < 140) {
      return;
    }
    _armedSeq = -1;
    _speaking = false;
    _currentStarted = false;
    _speakingSafetyTimer?.cancel();
    _speakingSafetyTimer = null;
    if (updateDrainTimestamp) {
      _lastTtsEndedAt = DateTime.now();
    }
    final comp = _activeUtterance;
    _activeUtterance = null;
    if (comp != null && !comp.isCompleted) {
      comp.complete();
    }
  }

  /// Speaks an automatic coaching cue with strict anti-spam throttling and
  /// priority-lane arbitration.
  ///
  /// Returns `true` ONLY when the cue was accepted and dispatched to TTS, or
  /// `false` if dropped so the caller (`FormAnalyzer`) can roll back its cue
  /// counter and phrase shuffle bag.
  Future<bool> speak(
    String text, {
    bool urgent = false,
    String cueKey = 'general',
    int keyCooldownMs = 14000,
    VoicePriority? priority,
  }) async {
    final cleaned = text.trim();
    if (_disposed || _muteAutoCues || _pausedForMic || !_available || cleaned.isEmpty) {
      return false;
    }

    final lane = priority ??
        (cueKey.startsWith('rep_')
            ? VoicePriority.repCount
            : (urgent ? VoicePriority.safety : VoicePriority.correction));

    // Priority arbitration: NEVER let rep counts or routine corrections
    // interrupt a higher-priority active utterance (such as a conversational reply!)
    if (_speaking) {
      if (lane.rank < _activePriority.rank) return false;
      if (lane.rank == _activePriority.rank && !urgent) return false;
      if (_activePriority == VoicePriority.conversationReply &&
          lane != VoicePriority.conversationReply) {
        return false;
      }
    }

    final now = DateTime.now();
    final elapsedMs = now.difference(_lastSpokenAt).inMilliseconds;
    if (!urgent && elapsedMs < 3200) return false;
    if (cleaned == _lastText && elapsedMs < 12000) return false;

    final lastKeyTime = _keyCooldowns[cueKey];
    if (!urgent &&
        lastKeyTime != null &&
        now.difference(lastKeyTime).inMilliseconds < keyCooldownMs) {
      return false;
    }

    return _speakNow(
      cleaned,
      interrupt: urgent || (_speaking && lane.rank > _activePriority.rank),
      cueKey: cueKey,
      priority: lane,
      urgent: urgent,
      waitForCompletion: false,
    );
  }

  /// Speaks a direct conversational reply or voice-command acknowledgement.
  ///
  /// Respects `muteReplies` (independent of `muteAutoCues`), runs on the highest
  /// priority lane (`conversationReply`), and by default awaits Dart-side
  /// completion + acoustic drain readiness so hands-free follow-up listening
  /// opens cleanly right after the Spotter finishes speaking.
  Future<bool> speakReply(
    String text, {
    bool waitForCompletion = true,
  }) async {
    final cleaned = text.trim();
    if (_disposed || _muteReplies || !_available || cleaned.isEmpty) {
      return false;
    }
    _pausedForMic = false;
    return _speakNow(
      cleaned,
      interrupt: true,
      cueKey: 'conversation_reply',
      priority: VoicePriority.conversationReply,
      urgent: true,
      waitForCompletion: waitForCompletion,
    );
  }

  Future<bool> _speakNow(
    String cleaned, {
    required bool interrupt,
    required String cueKey,
    required VoicePriority priority,
    required bool urgent,
    required bool waitForCompletion,
  }) async {
    final isReply = priority == VoicePriority.conversationReply;
    await _ensureInit();
    if (!_available || !_initialized || _disposed) return false;

    // Re-validate mute/mic/priority AFTER async init to prevent priority inversion races
    if (isReply) {
      if (_muteReplies) return false;
    } else {
      if (_muteAutoCues || _pausedForMic) return false;
      if (_speaking) {
        if (priority.rank < _activePriority.rank) return false;
        if (priority.rank == _activePriority.rank && !urgent) return false;
        if (_activePriority == VoicePriority.conversationReply) return false;
      }
    }

    // Advance utterance generation BEFORE stopping prior utterance so stale callbacks are ignored
    final seq = ++_utteranceSeq;
    final wasSpeaking = _speaking;
    _armedSeq = -1;
    _speakingSafetyTimer?.cancel();
    final prevComp = _activeUtterance;
    _activeUtterance = null;
    if (prevComp != null && !prevComp.isCompleted) {
      prevComp.complete();
    }

    final completer = Completer<void>();
    _activeUtterance = completer;
    _activePriority = priority;
    _speaking = true;

    try {
      if (interrupt && wasSpeaking) {
        await _withPluginTimeout(_tts.stop());
      }
      if (_disposed || seq != _utteranceSeq) {
        if (!completer.isCompleted) completer.complete();
        return false;
      }
      if (!isReply && (_muteAutoCues || _pausedForMic)) {
        _speaking = false;
        if (!completer.isCompleted) completer.complete();
        return false;
      }

      _currentStarted = false;
      _currentDispatchAt = DateTime.now();
      _armedSeq = seq;

      // Dynamic safety timeout proportional to utterance length (never hangs forever)
      final estMs = (2200 + cleaned.length * 85).clamp(3500, 14000);
      _speakingSafetyTimer = Timer(Duration(milliseconds: estMs), () {
        _finishActiveUtterance(seq, fromNativeCallback: false);
      });

      final speakRes =
          await _withPluginTimeout(_tts.speak(cleaned, focus: _isAndroid));
      if (speakRes == 0 || speakRes == false) {
        _finishActiveUtterance(
          seq,
          fromNativeCallback: false,
          updateDrainTimestamp: false,
        );
        return false;
      }

      final now = DateTime.now();
      _lastSpokenAt = now;
      _lastText = cleaned;
      _keyCooldowns[cueKey] = now;

      if (waitForCompletion && !_disposed && seq == _utteranceSeq) {
        await completer.future;
      }
      return true;
    } on MissingPluginException {
      _available = false;
      _finishActiveUtterance(
        seq,
        fromNativeCallback: false,
        updateDrainTimestamp: false,
      );
      return false;
    } on TimeoutException {
      _finishActiveUtterance(
        seq,
        fromNativeCallback: false,
        updateDrainTimestamp: false,
      );
      return false;
    } catch (_) {
      _finishActiveUtterance(
        seq,
        fromNativeCallback: false,
        updateDrainTimestamp: false,
      );
      return false;
    }
  }

  void resetSessionCooldowns() {
    _keyCooldowns.clear();
    _lastText = '';
  }

  Future<void> _safeStop() async {
    final wasSpeaking = _speaking;
    _utteranceSeq++;
    _armedSeq = -1;
    _speaking = false;
    _currentStarted = false;
    _speakingSafetyTimer?.cancel();
    _speakingSafetyTimer = null;
    if (wasSpeaking) {
      _lastTtsEndedAt = DateTime.now();
    }
    final comp = _activeUtterance;
    _activeUtterance = null;
    if (comp != null && !comp.isCompleted) {
      comp.complete();
    }
    if (!_initialized || !_available || _disposed) return;
    try {
      await _withPluginTimeout(_tts.stop());
    } on MissingPluginException {
      _available = false;
    } catch (_) {}
  }

  static void _noopVoid() {}
  static void _noopError(dynamic _) {}

  Future<void> dispose() async {
    final shouldStopNative = _initialized && _available;
    _disposed = true;
    _cancelPendingPluginCalls();
    try {
      _tts.setStartHandler(_noopVoid);
      _tts.setCompletionHandler(_noopVoid);
      _tts.setCancelHandler(_noopVoid);
      _tts.setErrorHandler(_noopError);
    } catch (_) {}
    await _safeStop();
    if (shouldStopNative) {
      try {
        unawaited(_tts.stop());
      } catch (_) {}
    }
  }
}
