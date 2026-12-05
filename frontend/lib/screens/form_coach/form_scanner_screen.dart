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

  const FormScannerScreen({super.key, this.args = const FormScannerArgs()});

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
  bool _cameraAvailable = false;
  int _cameraRetryNonce = 0;
  bool _simulateFlaw = false;
  bool _paused = false;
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
    _simulatorMode = widget.args.startInSimulator;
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _isAppActive = false;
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
      _isAppActive = true;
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
      _onPoseFrame(frame);
    });
  }

  void _stopSimulator() {
    _simTimer?.cancel();
    _simTimer = null;
  }

  void _onStatusChanged(bool cameraAvailable, String? note) {
    if (!mounted) return;
    final switchingToSim = !cameraAvailable && !_simulatorMode;
    setState(() {
      _cameraAvailable = cameraAvailable;
      _statusNote = note;
      if (!cameraAvailable) {
        _simulatorMode = true;
      }
    });
    if (switchingToSim) {
      _resetAnalyzerOnly();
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

  void _onPoseFrame(PoseFrame frame) {
    if (!mounted || _paused) return;
    final prevReps = _snapshotNotifier.value?.reps ?? 0;
    final snap = _analyzer.processFrame(frame);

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
        _analyzer.markSpokenRejected(event);
      } else {
        final isRepCountLane = event.cueKey.startsWith('rep_complete_') ||
            event.cueKey.startsWith('rep_count_') ||
            event.cueKey.startsWith('depth_good_');
        final priority = isRepCountLane
            ? VoicePriority.repCount
            : (event.urgent ? VoicePriority.safety : VoicePriority.correction);
        unawaited(
          _dispatchAutoCue(
            event,
            priority: priority,
            isRepCompletion: snap.reps > prevReps,
          ),
        );
      }
    }
  }

  Future<void> _dispatchAutoCue(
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
    if (!accepted) {
      _analyzer.markSpokenRejected(event);
    } else {
      _analyzer.confirmSpoken(event);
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
        await _listener.stop();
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
        setState(() => _paused = true);
        await _respondLocally(
          text,
          'Escáner en pausa. Dime "sigue" cuando quieras continuar.',
        );
        return;

      case SpotterCommandType.resume:
        setState(() => _paused = false);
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
          setState(() => _useFrontCamera = !_useFrontCamera);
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
      setState(() => _paused = true);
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
      _paused = true;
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
  }

  static String _defaultMuscleForProfile(FormProfile profile) => switch (profile) {
        FormProfile.squat => 'QUADRICEPS',
        FormProfile.deadlift => 'HAMSTRINGS',
        FormProfile.press => 'CHEST',
        FormProfile.curl => 'BICEPS',
        FormProfile.pushupDip => 'CHEST',
        FormProfile.pull => 'BACK',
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
    });
    _frameNotifier.value = null;
    _snapshotNotifier.value = null;
    _poseLostNotifier.value = false;
    _simElapsed = 0.0;
  }

  void _resetSession() {
    AppTheme.tap();
    _resetAnalyzerOnly();
    if (mounted) setState(() {});
  }

  void _toggleSimulatorMode() {
    AppTheme.tap();
    final nextSim = !_simulatorMode;
    _resetAnalyzerOnly();
    setState(() => _simulatorMode = nextSim);
    if (nextSim) {
      _startSimulator();
    } else {
      _stopSimulator();
    }
  }

  void _retryCamera() {
    AppTheme.tap();
    _stopSimulator();
    _resetAnalyzerOnly();
    setState(() {
      _simulatorMode = false;
      _cameraRetryNonce++;
    });
  }

  void _finishAndReturn() {
    final result = _analyzer.buildResult();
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
    setState(() => _paused = true);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final brand = BrandTheme.of(ctx);
        return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (result.verified
                              ? AppTheme.success
                              : brand.primary)
                          .withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      result.verified
                          ? Icons.verified_rounded
                          : Icons.analytics_rounded,
                      color:
                          result.verified ? AppTheme.success : brand.secondary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          result.verified
                              ? 'Serie verificada ✓'
                              : 'Resumen de la serie',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '$_exerciseName · ${result.profile.shortLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _MetricTile(
                      label: 'REPS',
                      value: '${result.reps}',
                      subtitle: 'Completadas',
                      accent: brand.secondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MetricTile(
                      label: 'TÉCNICA',
                      value: '${result.formScore}%',
                      subtitle: result.verified ? 'Verificada' : 'Mejorable',
                      accent: result.formScore >= 85
                          ? AppTheme.success
                          : AppTheme.warning,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MetricTile(
                      label: 'VBT / RIR',
                      value: result.avgVelocity > 0
                          ? result.avgVelocity.toStringAsFixed(2)
                          : '--',
                      subtitle: result.estimatedRir != null
                          ? 'm/s · RIR ~${result.estimatedRir}'
                          : 'm/s',
                      accent: brand.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'DIAGNÓSTICO BIOMECÁNICO',
                      style: AppTheme.label,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      result.feedback,
                      style: const TextStyle(fontSize: 13.5, height: 1.35),
                    ),
                    if (issues.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ...issues.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.tips_and_updates_rounded,
                                size: 15,
                                color: AppTheme.warning,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  item,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _resetSession();
                        if (mounted) setState(() => _paused = false);
                      },
                      icon: const Icon(Icons.replay_rounded, size: 18),
                      label: const Text('Nueva serie'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        }
                      },
                      child: const Text('Cerrar'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      },
    ).whenComplete(() {
      if (mounted && !wasPaused && _paused) {
        setState(() => _paused = false);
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
                            onTap: () => setState(
                              () => _useFrontCamera = !_useFrontCamera,
                            ),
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
                            : () => unawaited(
                                  _voice.speakReply(
                                    _latestTurn!.coachReply,
                                    waitForCompletion: false,
                                  ),
                                ),
                        onDismiss: () => setState(() => _latestTurn = null),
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
                            builder: (context, snap, _) => Row(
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
                                    subtitle: (snap?.verified ?? false)
                                        ? '✓ VERIFICADA'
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
                            ),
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
                              final verified = snap?.verified ?? false;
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
                                    onPressed: () =>
                                        setState(() => _paused = !_paused),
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

class _SpotterAskSheet extends StatefulWidget {
  final String? hint;
  final List<String> quickQuestions;
  final ValueChanged<String> onSubmit;

  const _SpotterAskSheet({
    required this.hint,
    required this.quickQuestions,
    required this.onSubmit,
  });

  @override
  State<_SpotterAskSheet> createState() => _SpotterAskSheetState();
}

class _SpotterAskSheetState extends State<_SpotterAskSheet> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submitText() {
    final v = _controller.text.trim();
    if (v.isEmpty) return;
    widget.onSubmit(v);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.record_voice_over_rounded, color: brand.secondary),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Habla con tu Spotter IA',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                widget.hint ??
                    'Pregúntale sobre tu profundidad, espalda, velocidad, peso o di un comando ("pausa", "pon descanso de 90 segundos", "cambia a peso muerto").',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: widget.quickQuestions
                    .map(
                      (q) => ActionChip(
                        label: Text(q),
                        onPressed: () => widget.onSubmit(q),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.send,
                      decoration: const InputDecoration(
                        hintText: 'Ej: ¿Estoy bajando bien o subo peso?',
                        isDense: true,
                      ),
                      onSubmitted: (value) {
                        if (value.trim().isEmpty) return;
                        widget.onSubmit(value.trim());
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _submitText,
                    tooltip: 'Enviar pregunta',
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VoiceConversationCard extends StatelessWidget {
  final bool listening;
  final bool thinking;
  final String partialTranscript;
  final double soundLevel;
  final _SpotterTurn? turn;
  final VoidCallback? onReplay;
  final VoidCallback onDismiss;

  const _VoiceConversationCard({
    required this.listening,
    required this.thinking,
    required this.partialTranscript,
    required this.soundLevel,
    required this.turn,
    required this.onReplay,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: AppTheme.card.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: listening
              ? AppTheme.hot.withValues(alpha: 0.8)
              : AppTheme.accent.withValues(alpha: 0.55),
        ),
      ),
      child: listening
          ? Row(
              children: [
                const Icon(Icons.mic_rounded, color: AppTheme.hot, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'ESCUCHANDO TU VOZ…',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.hot,
                          letterSpacing: 0.8,
                        ),
                      ),
                      Text(
                        partialTranscript.isEmpty
                            ? 'Pregunta: "¿Cómo voy?", "¿Bajo el peso?", "Pon descanso de 90s"...'
                            : '"$partialTranscript"',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _SoundBars(level: soundLevel),
              ],
            )
          : thinking
              ? const Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppTheme.accent,
                      ),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Analizando tus ángulos y velocidad para responderte…',
                        style: TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        color: AppTheme.accent,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Tú: "${turn!.userText}"',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            turn!.coachReply,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (onReplay != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Repetir respuesta',
                        onPressed: onReplay,
                        icon: const Icon(
                          Icons.volume_up_rounded,
                          size: 18,
                          color: AppTheme.accent,
                        ),
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Ocultar',
                      onPressed: onDismiss,
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _SoundBars extends StatelessWidget {
  final double level;
  const _SoundBars({required this.level});

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final norm = (level / 10.0).clamp(0.15, 1.0);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final factor in [0.55, 1.0, 0.72])
          AnimatedContainer(
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 100),
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            width: 3.5,
            height: 8 + (16 * norm * factor),
            decoration: BoxDecoration(
              color: AppTheme.hot,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    );
  }
}

class _HudIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  const _HudIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            // Keep active fill opaque so brand.onPrimary guarantees WCAG AA >= 4.5:1
            // over both dark gym backgrounds and bright camera frames.
            color: active
                ? brand.primary
                : Colors.black.withValues(alpha: 0.58),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active
                  ? brand.secondary
                  : Colors.white.withValues(alpha: 0.18),
            ),
          ),
          child: Icon(
            icon,
            color: active ? brand.onPrimary : Colors.white,
            size: 20,
          ),
        ),
      ),
    );
  }
}

class _MiniPillButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  const _MiniPillButton({
    super.key,
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
    this.activeColor = AppTheme.accent,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? activeColor.withValues(alpha: 0.25)
              : Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? activeColor : Colors.white.withValues(alpha: 0.22),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: active ? activeColor : Colors.white70),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: active ? Colors.white : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;
  final Color accent;

  const _MetricTile({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: AppTheme.card.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: AppTheme.textSecondary,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.display(25, color: accent),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// High-performance RepaintBoundary-isolated skeleton & bar-path painter.
///
/// Optimizations:
/// - Driven directly by `ValueListenable`s via `super(repaint: ...)` (zero widget rebuilds).
/// - Uses exact `PoseProjection.projectToViewport` (`Preview ↔ ImageAnalysis` center-crop + `BoxFit.cover`).
/// - Replaces expensive `MaskFilter.blur` with a low-alpha wide under-stroke.
/// - Reuses hoisted `Paint` instances and caches the angle pill `TextPainter`.
class _SkeletonOverlayPainter extends CustomPainter {
  final ValueListenable<PoseFrame?> frameListenable;
  final ValueListenable<FormAnalysisSnapshot?> snapshotListenable;
  final FormProfile profile;
  final bool isLiveCamera;
  final Color brandPrimary;

  // Hoisted reusable Paint objects (zero per-frame allocations)
  final Paint _underStrokePaint = Paint()
    ..color = AppTheme.accent.withValues(alpha: 0.22)
    ..strokeWidth = 9.0
    ..strokeCap = StrokeCap.round;

  final Paint _bonePaint = Paint()
    ..color = AppTheme.accent.withValues(alpha: 0.92)
    ..strokeWidth = 3.2
    ..strokeCap = StrokeCap.round;

  final Paint _barPathPaint = Paint()..strokeCap = StrokeCap.round;

  final Paint _headFillPaint = Paint()
    ..color = AppTheme.accent.withValues(alpha: 0.16)
    ..style = PaintingStyle.fill;

  final Paint _headStrokePaint = Paint()
    ..color = AppTheme.accent
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.2;

  final Paint _jointHaloPaint = Paint();
  final Paint _jointCorePaint = Paint();
  final Paint _jointCenterPaint = Paint()..color = Colors.white;

  final Paint _pillBgPaint = Paint()
    ..color = Colors.black.withValues(alpha: 0.74);

  final Paint _pillBorderPaint = Paint()
    ..color = AppTheme.accent.withValues(alpha: 0.72)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2;

  int? _cachedAngleDeg;
  TextPainter? _cachedTextPainter;

  _SkeletonOverlayPainter({
    required this.frameListenable,
    required this.snapshotListenable,
    required this.profile,
    required this.isLiveCamera,
    required this.brandPrimary,
  }) : super(repaint: Listenable.merge([frameListenable, snapshotListenable]));

  static const _bones = <(JointId, JointId)>[
    (JointId.leftShoulder, JointId.rightShoulder),
    (JointId.leftShoulder, JointId.leftElbow),
    (JointId.leftElbow, JointId.leftWrist),
    (JointId.rightShoulder, JointId.rightElbow),
    (JointId.rightElbow, JointId.rightWrist),
    (JointId.leftShoulder, JointId.leftHip),
    (JointId.rightShoulder, JointId.rightHip),
    (JointId.leftHip, JointId.rightHip),
    (JointId.leftHip, JointId.leftKnee),
    (JointId.leftKnee, JointId.leftAnkle),
    (JointId.rightHip, JointId.rightKnee),
    (JointId.rightKnee, JointId.rightAnkle),
  ];

  Offset _project(PoseFrame frame, double nx, double ny, Size viewSize) {
    return PoseProjection.projectToViewport(
      nx: nx,
      ny: ny,
      viewSize: viewSize,
      isLiveCamera: isLiveCamera,
      imageWidth: frame.imageWidth,
      imageHeight: frame.imageHeight,
      previewWidth: frame.previewWidth,
      previewHeight: frame.previewHeight,
    );
  }

  TextPainter _anglePainterFor(int degrees) {
    if (_cachedAngleDeg == degrees && _cachedTextPainter != null) {
      return _cachedTextPainter!;
    }
    _cachedAngleDeg = degrees;
    _cachedTextPainter = TextPainter(
      text: TextSpan(
        text: '$degrees°',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          fontFamily: AppTheme.fontBody,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return _cachedTextPainter!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final frame = frameListenable.value;
    if (frame == null) return;
    final snapshot = snapshotListenable.value;

    Offset toPx(PosePoint p) => _project(frame, p.x, p.y, size);

    // 1. Draw glowing bar-path / tracking trail (reusing hoisted Paint)
    final pathPoints = snapshot?.barPath ?? const <Offset>[];
    if (pathPoints.length >= 2) {
      for (int i = 1; i < pathPoints.length; i++) {
        final t = i / pathPoints.length;
        final p0 = _project(frame, pathPoints[i - 1].dx, pathPoints[i - 1].dy, size);
        final p1 = _project(frame, pathPoints[i].dx, pathPoints[i].dy, size);
        _barPathPaint
          ..color = Color.lerp(brandPrimary, AppTheme.accent, t)!
              .withValues(alpha: t * 0.85)
          ..strokeWidth = 2.0 + t * 3.0;
        canvas.drawLine(p0, p1, _barPathPaint);
      }
    }

    // 2. Draw skeleton bones with GPU-friendly low-alpha under-stroke (no MaskFilter.blur)
    for (final (aId, bId) in _bones) {
      final a = frame[aId];
      final b = frame[bId];
      if (a == null || b == null) continue;
      final pa = toPx(a);
      final pb = toPx(b);
      canvas.drawLine(pa, pb, _underStrokePaint);
      canvas.drawLine(pa, pb, _bonePaint);
    }

    // Head ring
    final nose = frame[JointId.nose];
    if (nose != null) {
      final center = toPx(nose);
      final radius = math.min(size.width, size.height) * 0.04;
      canvas.drawCircle(center, radius, _headFillPaint);
      canvas.drawCircle(center, radius, _headStrokePaint);
    }

    // 3. Draw color-coded joints
    final states = snapshot?.jointStates ?? const <JointId, CueSeverity>{};
    frame.joints.forEach((id, pt) {
      if (id == JointId.nose) return;
      final pos = toPx(pt);
      final sev = states[id] ?? CueSeverity.good;
      final color = switch (sev) {
        CueSeverity.good => AppTheme.success,
        CueSeverity.warn => AppTheme.warning,
        CueSeverity.error => AppTheme.error,
      };
      _jointHaloPaint.color = color.withValues(alpha: 0.28);
      _jointCorePaint.color = color;
      canvas.drawCircle(pos, 8.5, _jointHaloPaint);
      canvas.drawCircle(pos, 5.2, _jointCorePaint);
      canvas.drawCircle(pos, 2.2, _jointCenterPaint);
    });

    // 4. Draw live angle callout badge anchored to the EXACT tracked active side
    if (snapshot != null) {
      final useLeft = snapshot.activeSideIsLeft;
      final primaryId = switch (profile) {
        FormProfile.squat => useLeft ? JointId.leftKnee : JointId.rightKnee,
        FormProfile.deadlift => useLeft ? JointId.leftHip : JointId.rightHip,
        _ => useLeft ? JointId.leftElbow : JointId.rightElbow,
      };
      final fallbackId = switch (profile) {
        FormProfile.squat => useLeft ? JointId.rightKnee : JointId.leftKnee,
        FormProfile.deadlift => useLeft ? JointId.rightHip : JointId.leftHip,
        _ => useLeft ? JointId.rightElbow : JointId.leftElbow,
      };
      final anchor = frame[primaryId] ?? frame[fallbackId];
      if (anchor != null) {
        final rawPt = toPx(anchor) + const Offset(14, -18);
        final tp = _anglePainterFor(snapshot.primaryAngle.round());
        final clampedX = rawPt.dx
            .clamp(10.0, math.max(10.0, size.width - tp.width - 14.0))
            .toDouble();
        final clampedY = rawPt.dy
            .clamp(10.0, math.max(10.0, size.height - tp.height - 10.0))
            .toDouble();
        final pt = Offset(clampedX, clampedY);

        final bgRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(pt.dx - 6, pt.dy - 3, tp.width + 12, tp.height + 6),
          const Radius.circular(8),
        );
        canvas.drawRRect(bgRect, _pillBgPaint);
        canvas.drawRRect(bgRect, _pillBorderPaint);
        tp.paint(canvas, pt);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SkeletonOverlayPainter oldDelegate) =>
      oldDelegate.profile != profile ||
      oldDelegate.isLiveCamera != isLiveCamera ||
      oldDelegate.brandPrimary != brandPrimary ||
      oldDelegate.frameListenable != frameListenable ||
      oldDelegate.snapshotListenable != snapshotListenable;
}
