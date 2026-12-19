import 'dart:async';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../features/form_coach/camera_pose_feed.dart';
import '../../features/form_coach/pose_analyzer.dart';
import '../../features/form_coach/spotter_voice_listener.dart';
import '../../features/form_coach/voice_coach.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/coach_repository.dart';

part 'spotter_controls.dart';
part 'post_set_report.dart';
part 'skeleton_overlay.dart';

class FormScannerArgs {
  final String exerciseName;
  final String? muscleGroup;
  final double? weight;
  final bool startInSimulator;
  final List<String> exerciseCues;
  final bool returnResultOnFinish;

  const FormScannerArgs({
    this.exerciseName = 'Sentadilla con barra',
    this.muscleGroup,
    this.weight,
    this.startInSimulator = false,
    this.exerciseCues = const [],
    this.returnResultOnFinish = false,
  });
}

class _SpotterTurn {
  final String userText;
  final String coachReply;
  final String source;

  const _SpotterTurn({
    required this.userText,
    required this.coachReply,
    required this.source,
  });
}

class FormScannerScreen extends ConsumerStatefulWidget {
  final FormScannerArgs args;

  /// Optional test-only live pose stream simulating real non-synthetic camera
  /// frames without enabling simulator/demo mode.
  @visibleForTesting
  final Stream<PoseFrame>? debugLivePoseStream;

  /// Optional test-only wall-clock override (ms since epoch) for deterministic
  /// pause / background-resume timing tests.
  @visibleForTesting
  final int Function()? debugNowMs;

  const FormScannerScreen({
    super.key,
    this.args = const FormScannerArgs(),
    @visibleForTesting this.debugLivePoseStream,
    @visibleForTesting this.debugNowMs,
  });

  @override
  ConsumerState<FormScannerScreen> createState() => _FormScannerScreenState();
}

class _FormScannerScreenState extends ConsumerState<FormScannerScreen>
    with WidgetsBindingObserver {
  static const _wakelockChannel = MethodChannel('carvigym/wakelock');

  static const _quickQuestions = [
    '¿Cómo voy?',
    '¿Estoy bajando suficiente?',
    '¿Qué fallo tengo?',
    '¿Subo peso en la siguiente?',
    '¿Bajo el peso?',
    'Consejo para la espalda',
    '¿Cuántas reps llevo?',
    '¿Qué músculos trabajo?',
  ];

  late String _exerciseName;
  late String? _muscleGroup;
  late FormProfile _profile;
  late FormAnalyzer _analyzer;
  final VoiceCoach _voice = VoiceCoach();
  final SpotterVoiceListener _listener = SpotterVoiceListener();
  StreamSubscription<PoseFrame>? _debugLiveSub;

  // Frame-rate ValueNotifiers isolate skeleton & telemetry repaints (0 Scaffold setState/frame!)
  final ValueNotifier<PoseFrame?> _frameNotifier = ValueNotifier(null);
  final ValueNotifier<FormAnalysisSnapshot?> _snapshotNotifier =
      ValueNotifier(null);
  final ValueNotifier<bool> _poseLostNotifier = ValueNotifier(false);
  final ValueNotifier<CameraDiagnostics?> _diagNotifier = ValueNotifier(null);

  Timer? _simTimer;
  Timer? _hintTimer;
  Timer? _handsFreeFollowUpTimer;
  double _simElapsed = 0.0;

  bool _useFrontCamera = true;
  bool _simulatorMode = false;
  bool _usedSimulatorForCurrentSet = false;
  bool _cameraAvailable = false;
  int _cameraRetryNonce = 0;
  bool _simulateFlaw = false;
  bool _paused = false;
  int? _pauseClockStartMs;
  bool _showGuide3d = false;
  Offset? _guide3dOffset;
  bool _isAppActive = true;
  bool _disposed = false;
  String? _statusNote;

  // Interactive two-way hands-free voice conversation state
  bool _listening = false;
  bool _micBusy = false;
  bool _handsFreeMode = false;
  bool _awaitingFinalDispatch = false;
  bool _thinkingReply = false;
  String _partialTranscript = '';
  String? _voiceStatusHint;
  double _soundLevel = 0.0;
  _SpotterTurn? _latestTurn;
  final List<String> _recentExchanges = [];

  // Monotonic chat request guard + Dio cancellation
  int _chatRequestId = 0;
  CancelToken? _activeChatCancelToken;

  // Cached skeleton painter so hoisted Paint objects & TextPainter persist across rebuilds
  _SkeletonOverlayPainter? _cachedPainter;
  FormProfile? _cachedPainterProfile;
  bool? _cachedPainterLiveCamera;
  Color? _cachedPainterBrandPrimary;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _exerciseName = widget.args.exerciseName;
    _muscleGroup = widget.args.muscleGroup;
    _profile = FormProfile.detect(
      widget.args.exerciseName,
      muscleGroup: widget.args.muscleGroup,
    );
    _analyzer = FormAnalyzer(profile: _profile, exerciseName: _exerciseName);
    final hasDebugLive = widget.debugLivePoseStream != null;
    _simulatorMode = hasDebugLive ? false : widget.args.startInSimulator;
    _usedSimulatorForCurrentSet = _simulatorMode;
    if (hasDebugLive) {
      _cameraAvailable = true;
      _debugLiveSub = widget.debugLivePoseStream!.listen((frame) {
        _onPoseFrame(frame, fromSimulator: false);
      });
    }
    unawaited(_setKeepScreenOn(true));
    if (_simulatorMode) {
      _startSimulator();
    }
  }

  Future<void> _setKeepScreenOn(bool enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _wakelockChannel.invokeMethod<void>(
        'setEnabled',
        <String, dynamic>{'enabled': enabled},
      );
    } catch (_) {}
  }

  int _nowMs() =>
      widget.debugNowMs?.call() ?? DateTime.now().millisecondsSinceEpoch;

  bool get _isEffectivelyPaused => _paused || !_isAppActive;

  /// Maintains a single unified pause-clock across manual pause & backgrounding
  /// so overlapping pause + background transitions NEVER double-shift timestamps,
  /// and skips wall-clock shifting in simulator mode (whose `_simElapsed` freezes).
  void _syncEffectivePauseClock({required bool wasEffectivelyPaused}) {
    final nowEffectivelyPaused = _isEffectivelyPaused;
    if (wasEffectivelyPaused == nowEffectivelyPaused) return;
    if (nowEffectivelyPaused) {
      if (!_simulatorMode) {
        _pauseClockStartMs = _nowMs();
      }
    } else {
      final startMs = _pauseClockStartMs;
      _pauseClockStartMs = null;
      if (!_simulatorMode && startMs != null) {
        final pauseMs = _nowMs() - startMs;
        if (pauseMs > 0) {
          _analyzer.adjustForPause(pauseMs);
        }
      }
    }
  }

  void _setPaused(bool nextPaused) {
    if (_paused == nextPaused) return;
    final wasEffectivelyPaused = _isEffectivelyPaused;
    if (mounted) {
      setState(() => _paused = nextPaused);
    } else {
      _paused = nextPaused;
    }
    _syncEffectivePauseClock(wasEffectivelyPaused: wasEffectivelyPaused);
  }

  void _flipCameraLens() {
    _analyzer.onPoseLost();
    _frameNotifier.value = null;
    if (mounted) {
      setState(() => _useFrontCamera = !_useFrontCamera);
    } else {
      _useFrontCamera = !_useFrontCamera;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    // NEVER tear down mic/camera on `inactive` (runtime permission dialogs &
    // control overlays transition to `inactive`, not `paused`).
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      final wasEffectivelyPaused = _isEffectivelyPaused;
      _isAppActive = false;
      _syncEffectivePauseClock(wasEffectivelyPaused: wasEffectivelyPaused);
      _stopSimulator();
      _handsFreeFollowUpTimer?.cancel();
      _chatRequestId++;
      _activeChatCancelToken?.cancel('app_backgrounded');
      _activeChatCancelToken = null;
      _awaitingFinalDispatch = false;
      unawaited(_listener.cancel());
      unawaited(_voice.pauseForListening());
      unawaited(_setKeepScreenOn(false));
      if (mounted && (_listening || _thinkingReply || _showGuide3d)) {
        setState(() {
          _listening = false;
          _thinkingReply = false;
          _soundLevel = 0;
          _partialTranscript = '';
        });
      }
    } else if (state == AppLifecycleState.resumed) {
      final wasEffectivelyPaused = _isEffectivelyPaused;
      _isAppActive = true;
      _syncEffectivePauseClock(wasEffectivelyPaused: wasEffectivelyPaused);
      _voice.resumeAfterListening();
      unawaited(_setKeepScreenOn(true));
      if (_simulatorMode && !_paused) {
        _startSimulator();
      }
      if (mounted && _showGuide3d) {
        setState(() {});
      }
    }
  }

  void _startSimulator() {
    _simTimer?.cancel();
    _simTimer = Timer.periodic(const Duration(milliseconds: 45), (_) {
      if (!mounted || _paused || !_isAppActive) return;
      _simElapsed += 0.045;
      final frame = SyntheticPoseGenerator.generate(
        profile: _profile,
        elapsedSeconds: _simElapsed,
        simulateFlaw: _simulateFlaw,
      );
      _onPoseFrame(frame, fromSimulator: true);
    });
  }

  void _stopSimulator() {
    _simTimer?.cancel();
    _simTimer = null;
  }

  void _onStatusChanged(bool cameraAvailable, String? note) {
    if (!mounted) return;
    if (widget.debugLivePoseStream != null) {
      // Keep live non-simulated stream active during live-camera widget tests
      return;
    }
    final switchingToSim = !cameraAvailable && !_simulatorMode;
    setState(() {
      _cameraAvailable = cameraAvailable;
      _statusNote = note;
      if (!cameraAvailable) {
        _simulatorMode = true;
        _usedSimulatorForCurrentSet = true;
      }
    });
    if (switchingToSim) {
      _resetAnalyzerOnly();
      _usedSimulatorForCurrentSet = true;
    }
    if (!cameraAvailable || _simulatorMode) {
      _startSimulator();
    } else {
      _stopSimulator();
    }
  }

  void _onPoseLost() {
    if (!mounted || _simulatorMode) return;
    _analyzer.onPoseLost();
    _poseLostNotifier.value = true;
    _frameNotifier.value = null;
  }

  void _onDiagnostics(CameraDiagnostics diag) {
    if (!mounted) return;
    _diagNotifier.value = diag;
  }

  void _onPoseFrame(PoseFrame frame, {bool fromSimulator = false}) {
    if (!mounted || _paused) return;
    if (fromSimulator && !_usedSimulatorForCurrentSet) {
      setState(() => _usedSimulatorForCurrentSet = true);
    }
    final activeAnalyzer = _analyzer;
    final prevReps = _snapshotNotifier.value?.reps ?? 0;
    final snap = activeAnalyzer.processFrame(frame);

    // Zero full-Scaffold setState(): notify only RepaintBoundary & telemetry listeners
    if (_poseLostNotifier.value) {
      _poseLostNotifier.value = false;
    }
    _frameNotifier.value = frame;
    _snapshotNotifier.value = snap;

    if (snap.reps > prevReps) {
      AppTheme.impact();
    }

    // Speak ONLY on genuine transition events emitted by FormAnalyzer.
    // If VoiceCoach drops the cue (muted/listening/busy with reply), roll back
    // FormAnalyzer's phrase bag & cooldown budget so it stays 100% in sync!
    final event = snap.spokenEvent;
    if (event != null &&
        event.speakText != null &&
        event.speakText!.isNotEmpty) {
      if (_listening ||
          _thinkingReply ||
          _awaitingFinalDispatch ||
          _voice.muted ||
          _voice.isPausedForMic) {
        activeAnalyzer.markSpokenRejected(event);
      } else {
        final isRepCountLane = event.cueKey.startsWith('rep_complete_') ||
            event.cueKey.startsWith('rep_count_') ||
            event.cueKey.startsWith('depth_good_');
        final priority = isRepCountLane
            ? VoicePriority.repCount
            : (event.urgent ? VoicePriority.safety : VoicePriority.correction);
        unawaited(
          _dispatchAutoCue(
            activeAnalyzer,
            event,
            priority: priority,
            isRepCompletion: snap.reps > prevReps,
          ),
        );
      }
    }
  }

  Future<void> _dispatchAutoCue(
    FormAnalyzer analyzer,
    FormCue event, {
    required VoicePriority priority,
    required bool isRepCompletion,
  }) async {
    final accepted = await _voice.speak(
      event.speakText!,
      urgent: event.urgent || isRepCompletion,
      cueKey: event.cueKey,
      priority: priority,
    );
    if (_disposed || !identical(analyzer, _analyzer)) return;
    if (!accepted) {
      analyzer.markSpokenRejected(event);
    } else {
      analyzer.confirmSpoken(event);
    }
  }

  void _showInlineHint(String message) {
    _hintTimer?.cancel();
    if (!mounted) return;
    setState(() => _voiceStatusHint = message);
    _hintTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _voiceStatusHint = null);
    });
  }

  Future<void> _toggleHandsFree() async {
    AppTheme.tap();
    _handsFreeFollowUpTimer?.cancel();
    if (_handsFreeMode) {
      setState(() => _handsFreeMode = false);
      if (_listening) {
        // Cancel immediately so no late final transcript fires after disabling hands-free
        await _listener.cancel();
        _voice.resumeAfterListening();
        if (mounted) {
          setState(() {
            _listening = false;
            _soundLevel = 0;
            _partialTranscript = '';
          });
        }
      }
      _showInlineHint('Modo manos libres desactivado');
      return;
    }

    if (!_listener.isPlatformSupported) {
      _showInlineHint(
        'Manos libres requiere micrófono en Android/iOS o Web · Usa el botón de chat',
      );
      return;
    }

    setState(() => _handsFreeMode = true);
    _showInlineHint('Manos libres activo · Habla y te respondo en cadena');
    if (!_listening && !_thinkingReply) {
      await _startListeningSession(isFollowUp: false);
    }
  }

  void _scheduleHandsFreeFollowUp() {
    _handsFreeFollowUpTimer?.cancel();
    if (!_handsFreeMode || !_isAppActive || _disposed || !mounted) return;
    if (_listening || _thinkingReply || _micBusy) return;

    // Wait for 250ms acoustic drain gap, then open a 7s follow-up listen window
    _handsFreeFollowUpTimer = Timer(const Duration(milliseconds: 280), () {
      if (!_handsFreeMode || !_isAppActive || _disposed || !mounted) return;
      if (_listening || _thinkingReply || _micBusy) return;
      unawaited(_startListeningSession(isFollowUp: true));
    });
  }

  Future<void> _toggleMic() async {
    AppTheme.tap();
    if (_micBusy) return;
    _handsFreeFollowUpTimer?.cancel();

    if (_listening) {
      _micBusy = true;
      try {
        final captured = await _listener.stopAndFinalize();
        final fallbackPartial = _partialTranscript.trim();
        final spoken = (captured != null && captured.isNotEmpty)
            ? captured
            : fallbackPartial;
        if (mounted) {
          setState(() {
            _listening = false;
            _soundLevel = 0;
            _partialTranscript = '';
          });
        }
        if (spoken.isNotEmpty) {
          _awaitingFinalDispatch = true;
          await _handleUserSpeech(spoken);
        } else {
          _awaitingFinalDispatch = false;
          _voice.resumeAfterListening();
        }
      } finally {
        _micBusy = false;
      }
      return;
    }

    await _startListeningSession(isFollowUp: false);
  }

  Future<void> _startListeningSession({required bool isFollowUp}) async {
    if (_micBusy || _disposed || !mounted || !_isAppActive) return;
    _micBusy = true;
    try {
      // Stop TTS and wait 250ms acoustic drain gap so mic never captures speaker echo
      await _voice.pauseForListening();
      if (!mounted || _disposed || !_isAppActive) {
        _voice.resumeAfterListening();
        return;
      }
      _awaitingFinalDispatch = false;
      setState(() {
        _partialTranscript = '';
        _soundLevel = 0;
        _voiceStatusHint = null;
      });

      final started = await _listener.startListening(
        initialPauseFor: const Duration(seconds: 7),
        onPartial: (text) {
          if (mounted) setState(() => _partialTranscript = text);
        },
        onFinal: (finalText) {
          _awaitingFinalDispatch = true;
          if (!mounted) return;
          setState(() {
            _listening = false;
            _soundLevel = 0;
            _partialTranscript = '';
          });
          unawaited(_handleUserSpeech(finalText));
        },
        onSoundLevel: (lvl) {
          if (mounted) setState(() => _soundLevel = lvl.clamp(0.0, 12.0));
        },
        onListeningChanged: (active) {
          if (!mounted) return;
          setState(() => _listening = active);
          // Keep VoiceCoach paused until onFinal actually finishes or silence closes cleanly
          if (!active && !_thinkingReply && !_awaitingFinalDispatch) {
            if (_partialTranscript.trim().isEmpty) {
              _voice.resumeAfterListening();
            }
          }
        },
        onStatusHint: (hint) {
          _awaitingFinalDispatch = false;
          _voice.resumeAfterListening();
          if (!mounted) return;
          setState(() {
            _listening = false;
            _soundLevel = 0;
            _partialTranscript = '';
          });
          _showInlineHint(
            isFollowUp ? 'En espera · Toca "Hablar" cuando quieras preguntar' : hint,
          );
        },
        onError: (err) {
          _awaitingFinalDispatch = false;
          _voice.resumeAfterListening();
          if (!mounted) return;
          setState(() {
            _listening = false;
            _soundLevel = 0;
            if (isFollowUp) _handsFreeMode = false;
          });
          if (!isFollowUp) {
            _openAskSheet(
              hint:
                  'No se pudo usar el micrófono ($err). Escribe o elige una pregunta rápida:',
            );
          } else {
            _showInlineHint('Micrófono interrumpido ($err)');
          }
        },
      );

      if (!started && mounted) {
        _awaitingFinalDispatch = false;
        _voice.resumeAfterListening();
        if (isFollowUp) {
          setState(() => _handsFreeMode = false);
        } else {
          _openAskSheet(
            hint:
                'Micrófono no disponible en este dispositivo. Pregunta al Spotter por texto o toca una opción:',
          );
        }
      }
    } finally {
      _micBusy = false;
    }
  }

  static String _clampStr(String s, int maxLen) =>
      s.length <= maxLen ? s : s.substring(0, maxLen).trim();

  Future<void> _handleUserSpeech(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || !mounted) {
      _awaitingFinalDispatch = false;
      _voice.resumeAfterListening();
      return;
    }

    // Supersede any earlier in-flight backend query immediately so a stale HTTP
    // reply can NEVER overwrite or interrupt a pain stop, command, or newer turn.
    final reqId = ++_chatRequestId;
    _activeChatCancelToken?.cancel('superseded');
    _activeChatCancelToken = null;

    _handsFreeFollowUpTimer?.cancel();
    final intent = SpotterCommandParser.parse(text);

    switch (intent.type) {
      case SpotterCommandType.pause:
        _setPaused(true);
        await _respondLocally(
          text,
          'Escáner en pausa. Dime "sigue" cuando quieras continuar.',
        );
        return;

      case SpotterCommandType.resume:
        _setPaused(false);
        await _respondLocally(
          text,
          'Reanudado. Cuando quieras arranca la siguiente repetición.',
        );
        return;

      case SpotterCommandType.reset:
        _resetSession();
        await _respondLocally(
          text,
          'Contador reiniciado a cero. Vamos con serie limpia.',
        );
        return;

      case SpotterCommandType.muteCues:
        setState(() {
          _voice.setMuted(true);
          _latestTurn = _SpotterTurn(
            userText: text,
            coachReply:
                'Avisos automáticos silenciados. Seguiré respondiendo tus preguntas cuando me hables.',
            source: 'VOICE_COMMAND',
          );
        });
        _awaitingFinalDispatch = false;
        _voice.resumeAfterListening();
        return;

      case SpotterCommandType.unmuteCues:
        setState(() => _voice.setMuted(false));
        await _respondLocally(
          text,
          'Voz activada de nuevo. Te acompaño en cada serie.',
        );
        return;

      case SpotterCommandType.switchCamera:
        if (_cameraAvailable && !_simulatorMode) {
          _flipCameraLens();
          await _respondLocally(
            text,
            _useFrontCamera
                ? 'Cambiado a cámara frontal.'
                : 'Cambiado a cámara trasera.',
          );
        } else {
          await _respondLocally(
            text,
            'Estás en modo simulador. Activa la cámara real para cambiar de lente.',
          );
        }
        return;

      case SpotterCommandType.switchProfile:
        if (intent.targetProfile != null) {
          _changeProfile(intent.targetProfile!);
          await _respondLocally(
            text,
            'Cambiado a ${intent.targetProfile!.shortLabel}. ${intent.targetProfile!.cameraTip}',
          );
        } else {
          _awaitingFinalDispatch = false;
          _voice.resumeAfterListening();
        }
        return;

      case SpotterCommandType.restStart:
        final secs = intent.durationSeconds ?? 90;
        ref.read(restTimerProvider.notifier).start(secs);
        await _respondLocally(
          text,
          'Descanso de ${_formatDurationSpoken(secs)} en marcha. Te aviso al terminar.',
        );
        return;

      case SpotterCommandType.restStop:
        ref.read(restTimerProvider.notifier).stop();
        await _respondLocally(
          text,
          'Descanso detenido. Listos para la siguiente serie.',
        );
        return;

      case SpotterCommandType.restAdd:
        final secs = intent.durationSeconds ?? 30;
        final timerState = ref.read(restTimerProvider);
        if (timerState.active) {
          ref.read(restTimerProvider.notifier).add(secs);
          await _respondLocally(
            text,
            'Añadidos ${_formatDurationSpoken(secs)} al descanso.',
          );
        } else {
          ref.read(restTimerProvider.notifier).start(secs);
          await _respondLocally(
            text,
            'Iniciado descanso de ${_formatDurationSpoken(secs)}.',
          );
        }
        return;

      case SpotterCommandType.finish:
        final reps = _snapshotNotifier.value?.reps ?? 0;
        if (reps > 0) {
          _handsFreeMode = false;
          _awaitingFinalDispatch = false;
          await _voice
              .speakReply('Guardando $reps repeticiones. Buen trabajo.')
              .timeout(const Duration(milliseconds: 2200), onTimeout: () => false);
          if (mounted) {
            _finishAndReturn();
          }
        } else {
          await _respondLocally(
            text,
            'Aún no hay repeticiones registradas para guardar.',
          );
        }
        return;

      case SpotterCommandType.question:
        break;
    }

    // 0 ms local safety handling for pain/injury (auto-pauses immediately!)
    if (OfflineSpotterBrain.isPainQuery(text)) {
      final safety = OfflineSpotterBrain.answer(
        question: text,
        exerciseName: _exerciseName,
        profile: _profile,
        snapshot: _snapshotNotifier.value,
        weight: widget.args.weight,
        exerciseCues: widget.args.exerciseCues,
        restRemainingSeconds: ref.read(restTimerProvider).remaining,
      );
      _setPaused(true);
      await _finishConversationalTurn(
        userText: text,
        reply: safety.reply,
        source: 'SAFETY_GUARD',
      );
      return;
    }

    // 0 ms local live status answers (reps, form score, active rest countdown)
    if (OfflineSpotterBrain.isLiveStatusQuery(text)) {
      final local = OfflineSpotterBrain.answer(
        question: text,
        exerciseName: _exerciseName,
        profile: _profile,
        snapshot: _snapshotNotifier.value,
        weight: widget.args.weight,
        exerciseCues: widget.args.exerciseCues,
        restRemainingSeconds: ref.read(restTimerProvider).remaining,
      );
      await _finishConversationalTurn(
        userText: text,
        reply: local.reply,
        source: 'LIVE_TELEMETRY',
      );
      return;
    }

    // Conversational question: query backend Spotter IA with CancelToken + 3.5s
    // timeout and fall back seamlessly to OfflineSpotterBrain.
    final cancelToken = CancelToken();
    _activeChatCancelToken = cancelToken;

    setState(() => _thinkingReply = true);
    String reply;
    String source;
    String? suggestedAction;

    final clampedQuestion = _clampStr(text, 500);
    final clampedExercise = _clampStr(_exerciseName, 120);
    final snap = _snapshotNotifier.value;
    final recentSlice = _recentExchanges.length > 6
        ? _recentExchanges.sublist(_recentExchanges.length - 6)
        : List<String>.from(_recentExchanges);

    try {
      final res = await _queryBackendSpotter(
        question: clampedQuestion,
        exerciseName: clampedExercise,
        snap: snap,
        recentExchanges: recentSlice,
        cancelToken: cancelToken,
      );
      if (res.reply.isEmpty) {
        throw StateError('Empty backend reply');
      }
      reply = res.reply;
      source = res.source;
      suggestedAction = res.suggestedAction;
    } catch (_) {
      if (!mounted || reqId != _chatRequestId || cancelToken.isCancelled) {
        return;
      }
      final fallback = OfflineSpotterBrain.answer(
        question: clampedQuestion,
        exerciseName: clampedExercise,
        profile: _profile,
        snapshot: snap,
        weight: widget.args.weight,
        exerciseCues: widget.args.exerciseCues,
        restRemainingSeconds: ref.read(restTimerProvider).remaining,
      );
      reply = fallback.reply;
      source = 'OFFLINE_BIOMECHANICS';
      suggestedAction = fallback.suggestedAction;
    }

    // Drop stale response if a newer question superseded this request or screen unmounted
    if (!mounted || reqId != _chatRequestId) return;
    if (identical(_activeChatCancelToken, cancelToken)) {
      _activeChatCancelToken = null;
    }
    if (suggestedAction == 'PAUSE') {
      _setPaused(true);
    }
    await _finishConversationalTurn(
      userText: text,
      reply: reply,
      source: source,
    );
  }

  Future<({String reply, String source, String? suggestedAction})>
      _queryBackendSpotter({
    required String question,
    required String exerciseName,
    required FormAnalysisSnapshot? snap,
    required List<String> recentExchanges,
    required CancelToken cancelToken,
  }) async {
    final repo = ref.read(coachRepositoryProvider);
    // Preserve custom CoachRepository mock overrides in widget tests
    if (repo.runtimeType != CoachRepository) {
      return repo
          .spotterChat(
            question: question,
            exerciseName: exerciseName,
            profile: _profile.name,
            reps: snap?.reps,
            formScore: snap?.formScore,
            primaryAngle: snap?.primaryAngle,
            secondaryAngle: snap?.secondaryAngle,
            minAngleReached: snap?.lastRepMinAngle ?? snap?.minAngleReached,
            currentVelocity: snap?.currentVelocity,
            avgVelocity: snap?.avgVelocity,
            velocityLossPct: snap?.velocityLossPct,
            estimatedRir: snap?.estimatedRir,
            recentIssues: snap?.recentIssues ?? const [],
            recentExchanges: recentExchanges,
          )
          .timeout(const Duration(milliseconds: 3500));
    }

    // Production path: real Dio CancelToken + 3.5s timeout + weight & exerciseCues
    final dio = ref.read(dioProvider);
    final response = await dio.post<dynamic>(
      '/coach/spotter-chat',
      cancelToken: cancelToken,
      options: Options(
        sendTimeout: const Duration(milliseconds: 3500),
        receiveTimeout: const Duration(milliseconds: 3500),
      ),
      data: <String, dynamic>{
        'question': question,
        'exerciseName': exerciseName,
        'profile': _profile.name,
        if (widget.args.weight != null) 'weight': widget.args.weight,
        if (widget.args.exerciseCues.isNotEmpty)
          'exerciseCues': widget.args.exerciseCues.take(6).toList(),
        if (snap?.reps != null) 'reps': snap!.reps.clamp(0, 500),
        if (snap?.formScore != null) 'formScore': snap!.formScore.clamp(0, 100),
        if (snap?.primaryAngle != null)
          'primaryAngle': snap!.primaryAngle.clamp(0.0, 360.0),
        if (snap?.secondaryAngle != null)
          'secondaryAngle': snap!.secondaryAngle.clamp(-180.0, 360.0),
        if ((snap?.lastRepMinAngle ?? snap?.minAngleReached) != null)
          'minAngleReached':
              (snap!.lastRepMinAngle ?? snap.minAngleReached).clamp(0.0, 360.0),
        if (snap?.currentVelocity != null)
          'currentVelocity': snap!.currentVelocity.clamp(0.0, 10.0),
        if (snap?.avgVelocity != null)
          'avgVelocity': snap!.avgVelocity.clamp(0.0, 10.0),
        if (snap?.velocityLossPct != null)
          'velocityLossPct': snap!.velocityLossPct.clamp(-100.0, 100.0),
        if (snap?.estimatedRir != null)
          'estimatedRir': snap!.estimatedRir!.clamp(0, 15),
        if (snap != null && snap.recentIssues.isNotEmpty)
          'recentIssues': snap.recentIssues
              .take(10)
              .map((s) => _clampStr(s, 180))
              .toList(),
        if (recentExchanges.isNotEmpty)
          'recentExchanges': recentExchanges
              .take(8)
              .map((s) => _clampStr(s, 600))
              .toList(),
      },
    ).timeout(const Duration(milliseconds: 3500));

    final data = response.data as Map<String, dynamic>;
    return (
      reply: (data['reply'] as String? ?? '').trim(),
      source: (data['source'] as String? ?? 'BIOMECHANICS_ENGINE'),
      suggestedAction: data['suggestedAction'] as String?,
    );
  }

  Future<void> _finishConversationalTurn({
    required String userText,
    required String reply,
    required String source,
  }) async {
    final exchangeLine = 'Atleta: $userText | Spotter: $reply';
    _recentExchanges.add(
      exchangeLine.length > 280
          ? '${exchangeLine.substring(0, 277)}...'
          : exchangeLine,
    );
    if (_recentExchanges.length > 8) {
      _recentExchanges.removeAt(0);
    }
    if (!mounted) return;
    setState(() {
      _thinkingReply = false;
      _latestTurn = _SpotterTurn(
        userText: userText,
        coachReply: reply,
        source: source,
      );
    });
    _awaitingFinalDispatch = false;
    await _voice.speakReply(reply);
    if (mounted) {
      _scheduleHandsFreeFollowUp();
    }
  }

  Future<void> _respondLocally(String userText, String reply) async {
    if (!mounted) return;
    setState(() {
      _thinkingReply = false;
      _latestTurn = _SpotterTurn(
        userText: userText,
        coachReply: reply,
        source: 'VOICE_COMMAND',
      );
    });
    _awaitingFinalDispatch = false;
    await _voice.speakReply(reply);
    if (mounted) {
      _scheduleHandsFreeFollowUp();
    }
  }

  static String _formatDurationSpoken(int seconds) {
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    if (mins == 0) return '$secs segundos';
    if (secs == 0) return '$mins ${mins == 1 ? 'minuto' : 'minutos'}';
    return '$mins ${mins == 1 ? 'minuto' : 'minutos'} y $secs segundos';
  }

  static String _formatClock(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  void _openAskSheet({String? hint}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SpotterAskSheet(
        hint: hint,
        quickQuestions: _quickQuestions,
        onSubmit: (value) {
          Navigator.of(ctx).pop();
          unawaited(_handleUserSpeech(value));
        },
      ),
    );
  }

  void _resetAnalyzerOnly() {
    _voice.resetSessionCooldowns();
    _analyzer.reset();
    _frameNotifier.value = null;
    _snapshotNotifier.value = null;
    _poseLostNotifier.value = false;
    _simElapsed = 0.0;
    _pauseClockStartMs = null;
    _usedSimulatorForCurrentSet = _simulatorMode;
  }

  static String _defaultMuscleForProfile(FormProfile profile) => switch (profile) {
        FormProfile.squat => 'QUADRICEPS',
        FormProfile.deadlift => 'HAMSTRINGS',
        FormProfile.press => 'CHEST',
        FormProfile.curl => 'BICEPS',
        FormProfile.pushupDip => 'CHEST',
        FormProfile.pull => 'BACK',
        FormProfile.legExtension => 'QUADRICEPS',
        FormProfile.legCurl => 'HAMSTRINGS',
        FormProfile.hipThrust => 'GLUTES',
        FormProfile.lateralRaise => 'SHOULDERS',
        FormProfile.plankCore => 'ABS',
      };

  String get _resolvedMuscleGroup {
    final explicit = _muscleGroup;
    if (explicit != null && explicit.trim().isNotEmpty) return explicit;
    return _defaultMuscleForProfile(_profile);
  }

  void _changeProfile(FormProfile next) {
    if (next == _profile) return;
    AppTheme.tap();
    _voice.resetSessionCooldowns();
    setState(() {
      _profile = next;
      _exerciseName = next.label;
      _muscleGroup = _defaultMuscleForProfile(next);
      _analyzer = FormAnalyzer(profile: next, exerciseName: _exerciseName);
      _usedSimulatorForCurrentSet = _simulatorMode;
    });
    _frameNotifier.value = null;
    _snapshotNotifier.value = null;
    _poseLostNotifier.value = false;
    _simElapsed = 0.0;
    _pauseClockStartMs = null;
  }

  void _resetSession() {
    AppTheme.tap();
    _resetAnalyzerOnly();
    if (mounted) setState(() {});
  }

  void _toggleSimulatorMode() {
    AppTheme.tap();
    final nextSim = !_simulatorMode;
    setState(() {
      _simulatorMode = nextSim;
      _usedSimulatorForCurrentSet = nextSim;
    });
    _resetAnalyzerOnly();
    if (nextSim) {
      _startSimulator();
    } else {
      _stopSimulator();
    }
  }

  void _retryCamera() {
    AppTheme.tap();
    _stopSimulator();
    setState(() {
      _simulatorMode = false;
      _usedSimulatorForCurrentSet = false;
      _cameraRetryNonce++;
    });
    _resetAnalyzerOnly();
  }

  void _finishAndReturn() {
    final isSimulated = _usedSimulatorForCurrentSet || _simulatorMode;
    final result = _analyzer.buildResult(isSimulated: isSimulated);
    AppTheme.celebrate();
    final routeExpectsResult =
        widget.args.returnResultOnFinish ||
            (ModalRoute.of(context) is Route<FormScanResult>);
    if (routeExpectsResult && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(result);
    } else {
      _showPostSetSummarySheet(result);
    }
  }

  void _showPostSetSummarySheet(FormScanResult result) {
    final issues = _snapshotNotifier.value?.recentIssues ?? const <String>[];
    final wasPaused = _paused;
    _setPaused(true);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _PostSetReportSheet(
        exerciseName: _exerciseName,
        result: result,
        issues: issues,
        onNewSet: () {
          Navigator.of(ctx).pop();
          _resetSession();
          _setPaused(false);
        },
        onClose: () {
          Navigator.of(ctx).pop();
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
        },
      ),
    ).whenComplete(() {
      if (mounted && !wasPaused && _paused) {
        _setPaused(false);
      }
    });
  }

  void _showProfilePicker() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final brand = BrandTheme.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Perfil biomecánico',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Elige el patrón de movimiento para ajustar los ángulos y avisos en tiempo real.',
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  ...FormProfile.values.map((p) {
                    final selected = p == _profile;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      tileColor: selected
                          ? brand.primary.withValues(alpha: 0.16)
                          : null,
                      leading: Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.accessibility_new_rounded,
                        color:
                            selected ? brand.secondary : AppTheme.textSecondary,
                      ),
                      title: Text(
                        p.label,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        p.cameraTip,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _changeProfile(p);
                      },
                    );
                  }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _isAppActive = false;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_debugLiveSub?.cancel());
    _stopSimulator();
    _hintTimer?.cancel();
    _handsFreeFollowUpTimer?.cancel();
    _activeChatCancelToken?.cancel('disposed');
    unawaited(_setKeepScreenOn(false));
    unawaited(_listener.dispose());
    unawaited(_voice.dispose());
    _frameNotifier.dispose();
    _snapshotNotifier.dispose();
    _poseLostNotifier.dispose();
    _diagNotifier.dispose();
    super.dispose();
  }

  Widget _buildSkeletonLayer(bool isLiveCamera, BrandTheme brand) {
    if (_cachedPainter == null ||
        _cachedPainterProfile != _profile ||
        _cachedPainterLiveCamera != isLiveCamera ||
        _cachedPainterBrandPrimary != brand.primary) {
      _cachedPainter = _SkeletonOverlayPainter(
        frameListenable: _frameNotifier,
        snapshotListenable: _snapshotNotifier,
        profile: _profile,
        isLiveCamera: isLiveCamera,
        brandPrimary: brand.primary,
      );
      _cachedPainterProfile = _profile;
      _cachedPainterLiveCamera = isLiveCamera;
      _cachedPainterBrandPrimary = brand.primary;
    }
    final painter = _cachedPainter!;

    final paintWidget = RepaintBoundary(
      child: IgnorePointer(
        child: CustomPaint(
          painter: painter,
          child: const SizedBox.expand(),
        ),
      ),
    );

    if (isLiveCamera) return paintWidget;

    // Aspect-preserving stage on wide Desktop/Web viewports (prevents 3x stretch!)
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final isWideViewport = h > 0 && (w / h) > 0.85;
        if (!isWideViewport) return paintWidget;

        final stageWidth = math.min(w * 0.92, h * 0.62);
        return Center(
          child: Container(
            width: stageWidth,
            height: h,
            decoration: BoxDecoration(
              border: Border.symmetric(
                vertical: BorderSide(
                  color: AppTheme.accent.withValues(alpha: 0.16),
                  width: 1,
                ),
              ),
              color: Colors.black.withValues(alpha: 0.14),
            ),
            child: paintWidget,
          ),
        );
      },
    );
  }

  Widget _buildGuide3dPip(BrandTheme brand) {
    final safePadding = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 390.0;
        final maxH = constraints.maxHeight.isFinite ? constraints.maxHeight : 780.0;
        final isDesktop = maxW >= 840;
        final cardW = isDesktop ? 220.0 : 140.0;
        final cardH = isDesktop ? 260.0 : 170.0;
        const headerH = 26.0;

        const minLeft = 8.0;
        final maxLeft = math.max(minLeft, maxW - cardW - 8.0);
        final desiredMinTop = safePadding.top + 96.0;
        final maxPossibleTop = math.max(8.0, maxH - cardH - safePadding.bottom - 12.0);
        final minTop = math.min(desiredMinTop, maxPossibleTop);
        final maxTop = math.max(minTop, maxH - cardH - safePadding.bottom - 140.0);

        final defaultLeft = maxLeft;
        final defaultTop = (maxH * 0.25).clamp(minTop, maxTop);
        final pos = _guide3dOffset ?? Offset(defaultLeft, defaultTop);
        final left = pos.dx.clamp(minLeft, maxLeft);
        final top = pos.dy.clamp(minTop, maxTop);

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: GestureDetector(
                onPanUpdate: (d) {
                  setState(() {
                    _guide3dOffset = Offset(
                      (left + d.delta.dx).clamp(minLeft, maxLeft),
                      (top + d.delta.dy).clamp(minTop, maxTop),
                    );
                  });
                },
                child: Container(
                  key: const Key('spotter_guide_3d_pip'),
                  width: cardW,
                  height: cardH,
                  decoration: BoxDecoration(
                    color: AppTheme.surface.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: brand.primary.withValues(alpha: 0.60),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: brand.primary.withValues(alpha: 0.25),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(17),
                    child: Column(
                      children: [
                        Container(
                          height: headerH,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: AppTheme.cardHigh.withValues(alpha: 0.85),
                            border: Border(
                              bottom: BorderSide(
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.view_in_ar_rounded,
                                size: 12,
                                color: brand.secondary,
                              ),
                              const SizedBox(width: 4),
                              const Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      'GUÍA 3D',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.7,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Tooltip(
                                message: 'Ocultar Guía 3D',
                                child: InkWell(
                                  key: const Key('spotter_guide_3d_close_btn'),
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () {
                                    AppTheme.tap();
                                    setState(() => _showGuide3d = false);
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.all(2),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 14,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.contain,
                            child: SizedBox(
                              width: 220,
                              height: 234,
                              child: MediaQuery(
                                data: MediaQuery.of(context).copyWith(
                                  textScaler: TextScaler.noScaling,
                                ),
                                child: ExerciseDemo3D(
                                  exerciseName: _exerciseName,
                                  muscleGroup: _resolvedMuscleGroup,
                                  height: 234,
                                  autoPlay: _isAppActive &&
                                      !MediaQuery.disableAnimationsOf(context),
                                  showControls: false,
                                  interactive: false,
                                  accentColor: brand.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final showStatusNote = _statusNote != null &&
        _statusNote!.isNotEmpty &&
        _statusNote != 'Cámara IA en vivo activa';

    return Scaffold(
      backgroundColor: Colors.black,
      body: CameraPoseFeed(
        useFrontCamera: _useFrontCamera,
        simulatorMode: _simulatorMode,
        paused: _paused,
        retryNonce: _cameraRetryNonce,
        onPoseFrame: _onPoseFrame,
        onPoseLost: _onPoseLost,
        onDiagnostics: _onDiagnostics,
        onStatusChanged: _onStatusChanged,
        overlayBuilder: (context, isLiveCamera) => Stack(
          fit: StackFit.expand,
          children: [
            // Isolated 60 FPS skeleton + bar-path neon overlay (zero Scaffold rebuilds)
            _buildSkeletonLayer(isLiveCamera, brand),

            // Subtle framing guide when live camera sees no athlete yet
            if (isLiveCamera)
              ValueListenableBuilder<bool>(
                valueListenable: _poseLostNotifier,
                builder: (context, poseLost, _) {
                  if (!poseLost) return const SizedBox.shrink();
                  return IgnorePointer(
                    child: Center(
                      child: Container(
                        width: 210,
                        height: 340,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(
                            color: AppTheme.accent.withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                          color: Colors.black.withValues(alpha: 0.18),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.accessibility_new_rounded,
                              size: 64,
                              color: AppTheme.accent.withValues(alpha: 0.7),
                            ),
                            const SizedBox(height: 10),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 16),
                              child: Text(
                                'Colócate de perfil a ~2 metros',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),

            // Top HUD bar
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _HudIconButton(
                          icon: Icons.close_rounded,
                          tooltip: 'Cerrar',
                          onTap: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InkWell(
                            onTap: _showProfilePicker,
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.58),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppTheme.accent.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _exerciseName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.auto_awesome_rounded,
                                        size: 12,
                                        color: AppTheme.accent,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          'Spotter IA · ${_profile.shortLabel}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.accent,
                                          ),
                                        ),
                                      ),
                                      const Icon(
                                        Icons.arrow_drop_down_rounded,
                                        size: 16,
                                        color: AppTheme.accent,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _HudIconButton(
                          icon: _voice.muted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          tooltip:
                              _voice.muted ? 'Activar voz' : 'Silenciar voz',
                          active: !_voice.muted,
                          onTap: () =>
                              setState(() => _voice.setMuted(!_voice.muted)),
                        ),
                        if (_cameraAvailable && !_simulatorMode) ...[
                          const SizedBox(width: 6),
                          _HudIconButton(
                            icon: Icons.cameraswitch_rounded,
                            tooltip: 'Cambiar cámara',
                            onTap: _flipCameraLens,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Mode, live FPS, active rest timer & simulator quick controls strip
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ValueListenableBuilder<CameraDiagnostics?>(
                          valueListenable: _diagNotifier,
                          builder: (context, diag, _) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.56),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: (isLiveCamera
                                        ? AppTheme.success
                                        : brand.primary)
                                    .withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isLiveCamera
                                      ? Icons.videocam_rounded
                                      : Icons.science_rounded,
                                  size: 13,
                                  color: isLiveCamera
                                      ? AppTheme.success
                                      : AppTheme.accent,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  isLiveCamera
                                      ? (diag != null && diag.fps > 0
                                          ? 'CÁMARA IA · ${diag.fps.round()} FPS · ${diag.jointsVisible}/13'
                                          : 'CÁMARA IA EN VIVO')
                                      : 'SIMULADOR BIOMECÁNICO',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_simulatorMode || _usedSimulatorForCurrentSet)
                          Container(
                            key: const Key('spotter_demo_unverifiable_badge'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.warning.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: AppTheme.warning.withValues(alpha: 0.72),
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.shield_outlined,
                                  size: 12,
                                  color: AppTheme.warning,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Demo · No verificable',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.warning,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Consumer(
                          builder: (context, ref, _) {
                            final restState = ref.watch(restTimerProvider);
                            if (!restState.active) {
                              return const SizedBox.shrink();
                            }
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: brand.primary.withValues(alpha: 0.28),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: brand.secondary),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.timer_rounded,
                                    size: 13,
                                    color: brand.secondary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _formatClock(restState.remaining),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Tooltip(
                                    message: 'Añadir 30 segundos',
                                    child: InkWell(
                                      onTap: () => ref
                                          .read(restTimerProvider.notifier)
                                          .add(30),
                                      child: Text(
                                        '+30s',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: brand.secondary,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Tooltip(
                                    message: 'Detener descanso',
                                    child: InkWell(
                                      onTap: () => ref
                                          .read(restTimerProvider.notifier)
                                          .stop(),
                                      child: const Icon(
                                        Icons.close_rounded,
                                        size: 13,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _MiniPillButton(
                              key: const Key('spotter_guide_3d_toggle'),
                              label: 'Guía 3D',
                              icon: Icons.view_in_ar_rounded,
                              active: _showGuide3d,
                              activeColor: brand.primary,
                              onTap: () {
                                AppTheme.tap();
                                setState(() => _showGuide3d = !_showGuide3d);
                              },
                            ),
                            if (_cameraAvailable)
                              _MiniPillButton(
                                label:
                                    _simulatorMode ? 'Usar cámara' : 'Demo IA',
                                icon: _simulatorMode
                                    ? Icons.videocam_rounded
                                    : Icons.play_circle_outline_rounded,
                                active: _simulatorMode,
                                onTap: _toggleSimulatorMode,
                              )
                            else if (!kIsWeb &&
                                (defaultTargetPlatform ==
                                        TargetPlatform.android ||
                                    defaultTargetPlatform ==
                                        TargetPlatform.iOS))
                              _MiniPillButton(
                                label: 'Reintentar cámara',
                                icon: Icons.refresh_rounded,
                                active: true,
                                onTap: _retryCamera,
                              ),
                            if (_simulatorMode)
                              _MiniPillButton(
                                label: _simulateFlaw
                                    ? 'Fallo activo'
                                    : 'Simular fallo',
                                icon: _simulateFlaw
                                    ? Icons.warning_amber_rounded
                                    : Icons.bug_report_outlined,
                                active: _simulateFlaw,
                                activeColor: AppTheme.warning,
                                onTap: () => setState(
                                  () => _simulateFlaw = !_simulateFlaw,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Live coaching cue banner (rebuilds independently on snapshot/poseLost changes)
                    ValueListenableBuilder<bool>(
                      valueListenable: _poseLostNotifier,
                      builder: (context, poseLost, _) =>
                          ValueListenableBuilder<FormAnalysisSnapshot?>(
                        valueListenable: _snapshotNotifier,
                        builder: (context, snap, _) {
                          final cue = poseLost
                              ? FormCue(
                                  'No te veo en el encuadre · ${_profile.cameraTip}',
                                  CueSeverity.warn,
                                  cueKey: 'lost',
                                )
                              : (snap?.cue ??
                                  const FormCue(
                                    'Preparando escáner biomecánico…',
                                    CueSeverity.good,
                                  ));
                          final cueColor = switch (cue.severity) {
                            CueSeverity.good => AppTheme.success,
                            CueSeverity.warn => AppTheme.warning,
                            CueSeverity.error => AppTheme.error,
                          };
                          return AnimatedContainer(
                            duration: disableAnimations
                                ? Duration.zero
                                : const Duration(milliseconds: 220),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: cueColor.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: cueColor.withValues(alpha: 0.7),
                                width: 1.2,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  cue.severity == CueSeverity.good
                                      ? Icons.verified_rounded
                                      : cue.severity == CueSeverity.warn
                                          ? Icons.tips_and_updates_rounded
                                          : Icons.error_outline_rounded,
                                  color: cueColor,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    cue.message,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),

                    // Show status warnings in BOTH live camera and simulator modes
                    if (showStatusNote) ...[
                      const SizedBox(height: 4),
                      Text(
                        _statusNote!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Bottom telemetry + two-way hands-free voice dock
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Inline non-modal voice status hint (e.g. error_no_match / timeout)
                    if (_voiceStatusHint != null &&
                        !_listening &&
                        !_thinkingReply)
                      Container(
                        margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.cardHigh.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppTheme.warning.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.mic_none_rounded,
                              size: 16,
                              color: AppTheme.warning,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _voiceStatusHint!,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    // Live two-way voice conversation overlay bubble
                    if (_listening || _thinkingReply || _latestTurn != null)
                      _VoiceConversationCard(
                        listening: _listening,
                        thinking: _thinkingReply,
                        partialTranscript: _partialTranscript,
                        soundLevel: _soundLevel,
                        turn: _latestTurn,
                        onReplay: _latestTurn == null
                            ? null
                            : () {
                                _handsFreeFollowUpTimer?.cancel();
                                unawaited(
                                  _voice.speakReply(
                                    _latestTurn!.coachReply,
                                    waitForCompletion: false,
                                  ),
                                );
                              },
                        onDismiss: () => setState(() => _latestTurn = null),
                      ),

                    // Compact glassmorphic Live Tempo Pill & Bilateral L/R Symmetry Bar
                    ValueListenableBuilder<FormAnalysisSnapshot?>(
                      valueListenable: _snapshotNotifier,
                      builder: (context, snap, _) {
                        if (snap == null) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _LiveTempoPill(snapshot: snap),
                              if (snap.liveSymmetryPct != null)
                                _BilateralSymmetryBar(
                                  symmetryPct: snap.liveSymmetryPct!,
                                  bias: snap.symmetryBias,
                                ),
                            ],
                          ),
                        );
                      },
                    ),

                    Container(
                      margin: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: (_listening || _handsFreeMode)
                              ? AppTheme.accent
                              : AppTheme.border,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // 3-column live metrics strip
                          ValueListenableBuilder<FormAnalysisSnapshot?>(
                            valueListenable: _snapshotNotifier,
                            builder: (context, snap, _) {
                              final isSim =
                                  _usedSimulatorForCurrentSet || _simulatorMode;
                              final liveVerified =
                                  (snap?.verified ?? false) && !isSim;
                              return Row(
                                children: [
                                  Expanded(
                                    child: _MetricTile(
                                      label: 'REPS',
                                      value: '${snap?.reps ?? 0}',
                                      accent: AppTheme.accent,
                                      subtitle:
                                          '${(snap?.primaryAngle ?? 170).round()}°',
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _MetricTile(
                                      label: 'TÉCNICA',
                                      value: '${snap?.formScore ?? 92}%',
                                      accent: (snap?.formScore ?? 92) >= 85
                                          ? AppTheme.success
                                          : (snap?.formScore ?? 92) >= 70
                                              ? AppTheme.warning
                                              : AppTheme.error,
                                      subtitle: liveVerified
                                          ? '✓ VERIFICADA'
                                          : isSim
                                              ? 'Demo · No verif.'
                                              : 'Mín. 85%',
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _MetricTile(
                                      label: 'VBT / RIR',
                                      value: snap != null && snap.avgVelocity > 0
                                          ? snap.currentVelocity
                                              .toStringAsFixed(2)
                                          : '--',
                                      accent: brand.primary,
                                      subtitle: snap?.estimatedRir != null
                                          ? 'm/s · RIR ~${snap!.estimatedRir}'
                                          : 'm/s · En espera',
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 10),

                          // Row 1: Two-way voice controls (Hablar + Manos libres + Chat)
                          Row(
                            children: [
                              Expanded(
                                child: Tooltip(
                                  message: _listening
                                      ? 'Detener escucha'
                                      : 'Hablar con Spotter IA',
                                  child: InkWell(
                                    onTap: _toggleMic,
                                    borderRadius: BorderRadius.circular(14),
                                    child: AnimatedContainer(
                                      duration: disableAnimations
                                          ? Duration.zero
                                          : const Duration(milliseconds: 200),
                                      height: 42,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        gradient: _listening
                                            ? AppTheme.fireGradient
                                            : brand.brandGradient,
                                        borderRadius: BorderRadius.circular(14),
                                        boxShadow: [
                                          BoxShadow(
                                            color: (_listening
                                                    ? AppTheme.hot
                                                    : brand.secondary)
                                                .withValues(
                                              alpha: _listening ? 0.5 : 0.25,
                                            ),
                                            blurRadius: _listening ? 14 : 6,
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            _listening
                                                ? Icons.graphic_eq_rounded
                                                : Icons.mic_rounded,
                                            color: _listening
                                                ? pickOnGradient(
                                                    AppTheme.fireGradient.colors,
                                                  )
                                                : brand.onBrandGradient,
                                            size: 19,
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              _listening ? 'Oigo…' : 'Hablar',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: _listening
                                                    ? pickOnGradient(
                                                        AppTheme
                                                            .fireGradient.colors,
                                                      )
                                                    : brand.onBrandGradient,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 12.5,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                flex: 0,
                                child: Tooltip(
                                  message: _handsFreeMode
                                      ? 'Desactivar conversación manos libres'
                                      : 'Activar conversación manos libres',
                                  child: InkWell(
                                    onTap: _toggleHandsFree,
                                    borderRadius: BorderRadius.circular(14),
                                    child: AnimatedContainer(
                                      duration: disableAnimations
                                          ? Duration.zero
                                          : const Duration(milliseconds: 200),
                                      height: 42,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _handsFreeMode
                                            ? AppTheme.accent
                                                .withValues(alpha: 0.22)
                                            : AppTheme.cardHigh,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: _handsFreeMode
                                              ? AppTheme.accent
                                              : AppTheme.border,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            _handsFreeMode
                                                ? Icons.hearing_rounded
                                                : Icons.headset_mic_rounded,
                                            size: 17,
                                            color: _handsFreeMode
                                                ? AppTheme.accent
                                                : AppTheme.textSecondary,
                                          ),
                                          const SizedBox(width: 5),
                                          Flexible(
                                            child: Text(
                                              'Manos libres',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: _handsFreeMode
                                                    ? Colors.white
                                                    : AppTheme.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton.filledTonal(
                                onPressed: () => _openAskSheet(),
                                tooltip: 'Preguntar por texto / chips',
                                style: IconButton.styleFrom(
                                  minimumSize: const Size(42, 42),
                                  backgroundColor: AppTheme.cardHigh,
                                  foregroundColor: AppTheme.accent,
                                ),
                                icon: const Icon(
                                  Icons.chat_bubble_outline_rounded,
                                  size: 19,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),

                          // Row 2: Session controls + unclipped high-contrast Aplicar button (safe on 360px!)
                          ValueListenableBuilder<FormAnalysisSnapshot?>(
                            valueListenable: _snapshotNotifier,
                            builder: (context, snap, _) {
                              final reps = snap?.reps ?? 0;
                              final isSim =
                                  _usedSimulatorForCurrentSet || _simulatorMode;
                              final verified =
                                  (snap?.verified ?? false) && !isSim;
                              return Row(
                                children: [
                                  IconButton.filledTonal(
                                    onPressed: _resetSession,
                                    tooltip: 'Reiniciar serie',
                                    style: IconButton.styleFrom(
                                      minimumSize: const Size(42, 42),
                                      backgroundColor: AppTheme.cardHigh,
                                      foregroundColor: AppTheme.textPrimary,
                                    ),
                                    icon: const Icon(
                                      Icons.replay_rounded,
                                      size: 19,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton.filledTonal(
                                    onPressed: () => _setPaused(!_paused),
                                    tooltip: _paused ? 'Reanudar' : 'Pausar',
                                    style: IconButton.styleFrom(
                                      minimumSize: const Size(42, 42),
                                      backgroundColor: AppTheme.cardHigh,
                                      foregroundColor: AppTheme.textPrimary,
                                    ),
                                    icon: Icon(
                                      _paused
                                          ? Icons.play_arrow_rounded
                                          : Icons.pause_rounded,
                                      size: 19,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ElevatedButton(
                                      onPressed:
                                          reps > 0 ? _finishAndReturn : null,
                                      style: ElevatedButton.styleFrom(
                                        minimumSize: const Size(0, 44),
                                        backgroundColor: verified
                                            ? AppTheme.success
                                            : brand.primary,
                                        // Dark #0A0A12 foreground on neon #22D39B green for WCAG AAA contrast
                                        foregroundColor: verified
                                            ? AppTheme.background
                                            : brand.onPrimary,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 11,
                                        ),
                                      ),
                                      child: Text(
                                        reps == 0
                                            ? 'Aplicar'
                                            : verified
                                                ? 'Aplicar · $reps ✓'
                                                : isSim
                                                    ? 'Aplicar · $reps (Demo)'
                                                    : 'Aplicar · $reps reps',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Optional collapsible Picture-in-Picture 3D biomechanical form guide
            if (_showGuide3d) _buildGuide3dPip(brand),
          ],
        ),
      ),
    );
  }
}
