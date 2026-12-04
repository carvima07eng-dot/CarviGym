import 'dart:math' as math;
import 'dart:ui';

import 'pose_geometry.dart';

export 'pose_geometry.dart';

/// Supported biomechanical exercise profiles for real-time form analysis.
enum FormProfile {
  squat(
    label: 'Sentadilla / Pierna',
    shortLabel: 'Sentadilla',
    cameraTip: 'Coloca el móvil de perfil a ~2 m para ver cadera, rodillas y espalda.',
  ),
  deadlift(
    label: 'Peso Muerto / Bisagra',
    shortLabel: 'Peso muerto',
    cameraTip: 'Grábate de lado mostrando espalda, cadera y rodillas completas.',
  ),
  press(
    label: 'Press (Banca / Militar)',
    shortLabel: 'Press',
    cameraTip: 'Enfoca torso, codos y muñecas de perfil o 45° para medir recorrido y barra.',
  ),
  curl(
    label: 'Curl de Bíceps',
    shortLabel: 'Curl',
    cameraTip: 'Ponte de perfil para vigilar balanceo de codos y extensión completa.',
  ),
  pushupDip(
    label: 'Flexiones / Fondos',
    shortLabel: 'Flexiones',
    cameraTip: 'Coloca el móvil bajo y de perfil para controlar cadera, core y codos.',
  ),
  pull(
    label: 'Dominadas / Remo / Jalón',
    shortLabel: 'Tirón',
    cameraTip: 'Enfoca espalda y brazos de lado o en diagonal para medir tracción.',
  );

  final String label;
  final String shortLabel;
  final String cameraTip;

  const FormProfile({
    required this.label,
    required this.shortLabel,
    required this.cameraTip,
  });

  /// True for pulling/flexion movements where the active concentric lift
  /// *decreases* the primary joint angle (`curl` and `pull`), as opposed to
  /// squat/deadlift/press/pushupDip where decreasing the angle is the eccentric
  /// lowering phase.
  bool get concentricDecreasesAngle =>
      this == FormProfile.curl || this == FormProfile.pull;

  /// True for predominantly sagittal-plane exercises where a straight-on
  /// front-facing camera view cannot accurately measure joint flexion angles.
  bool get isSagittalProfile =>
      this == FormProfile.squat ||
      this == FormProfile.deadlift ||
      this == FormProfile.curl ||
      this == FormProfile.pushupDip;

  static String _stripAccents(String input) => input
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u');

  static FormProfile detect(String exerciseName, {String? muscleGroup}) {
    final n = _stripAccents(exerciseName);

    // Route lower-body machines BEFORE curl/press/extension so "Leg Curl",
    // "Curl femoral", "Leg Extension", "Extensión de cuádriceps", and
    // "Leg Press" / "Prensa" never misroute to upper-body profiles.
    if (n.contains('leg curl') ||
        n.contains('curl femoral') ||
        n.contains('curl de femoral') ||
        n.contains('femoral tumbado') ||
        n.contains('femoral sentado') ||
        n.contains('leg extension') ||
        n.contains('extension de cuadriceps') ||
        n.contains('extension cuadriceps') ||
        n.contains('extension de pierna') ||
        n.contains('extension pierna') ||
        n.contains('leg press') ||
        n.contains('prensa')) {
      return FormProfile.squat;
    }

    if (n.contains('sentadilla') ||
        n.contains('squat') ||
        n.contains('zancada') ||
        n.contains('lunge') ||
        n.contains('hack') ||
        n.contains('bulgara')) {
      return FormProfile.squat;
    }
    if (n.contains('peso muerto') ||
        n.contains('deadlift') ||
        n.contains('rumano') ||
        n.contains('buenos dias') ||
        n.contains('good morning') ||
        n.contains('hip thrust') ||
        n.contains('puente')) {
      return FormProfile.deadlift;
    }
    if (n.contains('flexion') ||
        n.contains('pushup') ||
        n.contains('push-up') ||
        n.contains('push up') ||
        n.contains('fondo') ||
        n.contains('dip')) {
      return FormProfile.pushupDip;
    }
    if (n.contains('curl') ||
        n.contains('bicep') ||
        n.contains('martillo') ||
        n.contains('hammer') ||
        n.contains('predicador')) {
      return FormProfile.curl;
    }
    if (n.contains('dominada') ||
        n.contains('pullup') ||
        n.contains('pull-up') ||
        n.contains('pull up') ||
        n.contains('chinup') ||
        n.contains('chin-up') ||
        n.contains('chin up') ||
        n.contains('jalon') ||
        n.contains('pulldown') ||
        n.contains('remo') ||
        n.contains('row') ||
        n.contains('face pull')) {
      return FormProfile.pull;
    }
    if (n.contains('press') ||
        n.contains('banca') ||
        n.contains('bench') ||
        n.contains('militar') ||
        n.contains('hombro') ||
        n.contains('shoulder') ||
        n.contains('tricep') ||
        n.contains('pushdown') ||
        n.contains('extension')) {
      return FormProfile.press;
    }
    switch (muscleGroup?.toUpperCase()) {
      case 'QUADRICEPS':
      case 'GLUTES':
        return FormProfile.squat;
      case 'HAMSTRINGS':
        return FormProfile.deadlift;
      case 'BICEPS':
        return FormProfile.curl;
      case 'BACK':
      case 'LATS':
      case 'TRAPS':
        return FormProfile.pull;
      default:
        return FormProfile.press;
    }
  }
}

class PoseFrame {
  final Map<JointId, PosePoint> joints;
  final int timestampMs;

  /// Upright ImageAnalysis dimensions when captured from live camera, used for
  /// isotropic angle math and `Preview ↔ ImageAnalysis` FOV mapping.
  final double? imageWidth;
  final double? imageHeight;

  /// Oriented CameraPreview dimensions matching the `CameraPreview` widget so
  /// the skeleton overlay locks 1:1 even when Preview and ImageAnalysis have
  /// different aspect ratios (e.g. 16:9 preview vs 4:3 analysis).
  final double? previewWidth;
  final double? previewHeight;

  const PoseFrame({
    required this.joints,
    required this.timestampMs,
    this.imageWidth,
    this.imageHeight,
    this.previewWidth,
    this.previewHeight,
  });

  PosePoint? operator [](JointId id) => joints[id];
}

enum CueSeverity { good, warn, error }

class FormCue {
  final String message;
  final CueSeverity severity;
  final String? speakText;
  final String cueKey;
  final bool urgent;

  const FormCue(
    this.message,
    this.severity, {
    this.speakText,
    this.cueKey = 'general',
    this.urgent = false,
  });
}

enum RepPhase { ready, eccentric, bottom, concentric }

class FormAnalysisSnapshot {
  final int reps;
  final int formScore;
  final double primaryAngle;
  final double secondaryAngle;
  final double minAngleReached;
  final RepPhase phase;
  final FormCue cue;

  /// Non-null ONLY on genuine coaching transitions/events so voice output never spams every frame.
  final FormCue? spokenEvent;
  final double currentVelocity;
  final double avgVelocity;
  final double velocityLossPct;
  final int? estimatedRir;
  final List<Offset> barPath;
  final Map<JointId, CueSeverity> jointStates;
  final List<String> recentIssues;

  /// Which body side (`left` vs `right`) is currently tracked for angle math & UI callout.
  final bool activeSideIsLeft;

  /// Minimum primary angle reached during the most recently completed rep.
  final double? lastRepMinAngle;

  /// Average minimum angle across the last 3 completed reps.
  final double? recent3RepAvgMinAngle;

  /// True when the athlete appears straight-on to the camera during a sagittal exercise.
  final bool isFrontViewWarning;

  const FormAnalysisSnapshot({
    required this.reps,
    required this.formScore,
    required this.primaryAngle,
    required this.secondaryAngle,
    required this.minAngleReached,
    required this.phase,
    required this.cue,
    required this.spokenEvent,
    required this.currentVelocity,
    required this.avgVelocity,
    required this.velocityLossPct,
    required this.estimatedRir,
    required this.barPath,
    required this.jointStates,
    required this.recentIssues,
    this.activeSideIsLeft = true,
    this.lastRepMinAngle,
    this.recent3RepAvgMinAngle,
    this.isFrontViewWarning = false,
  });

  bool get verified => reps >= 1 && formScore >= 85;
}

class FormScanResult {
  final int reps;
  final int formScore;
  final double avgVelocity;
  final double velocityLossPct;
  final int? estimatedRir;
  final bool verified;
  final String feedback;
  final FormProfile profile;

  const FormScanResult({
    required this.reps,
    required this.formScore,
    required this.avgVelocity,
    required this.velocityLossPct,
    required this.estimatedRir,
    required this.verified,
    required this.feedback,
    required this.profile,
  });
}

/// Per-category shuffle bag guaranteeing zero consecutive repeats and full
/// pool rotation before reshuffling. Supports clean rollback if TTS rejects a cue.
class _PhraseShuffleBag {
  final List<String> _pool;
  final math.Random _rng;
  final List<String> _remaining = [];
  String? _lastPicked;
  String? _prevLastPicked;

  _PhraseShuffleBag(this._pool, this._rng);

  String next() {
    if (_pool.isEmpty) return '';
    if (_pool.length == 1) return _pool.first;
    if (_remaining.isEmpty) {
      _remaining.addAll(_pool);
      _remaining.shuffle(_rng);
      if (_lastPicked != null && _remaining.last == _lastPicked) {
        // Swap top (popped from end) with an earlier element so we never repeat across refills
        final swapIdx = _rng.nextInt(_remaining.length - 1);
        final tmp = _remaining.last;
        _remaining[_remaining.length - 1] = _remaining[swapIdx];
        _remaining[swapIdx] = tmp;
      }
    }
    final picked = _remaining.removeLast();
    _prevLastPicked = _lastPicked;
    _lastPicked = picked;
    return picked;
  }

  void putBack(String phrase) {
    if (phrase.isEmpty) return;
    if (_lastPicked == phrase) {
      _lastPicked = _prevLastPicked;
    }
    if (!_remaining.contains(phrase)) {
      _remaining.add(phrase);
    }
  }

  void reset() {
    _remaining.clear();
    _lastPicked = null;
    _prevLastPicked = null;
  }
}

class _SpokenCommitment {
  final String cueKey;
  final int? prevLastSpokenMs;
  final int prevCount;
  final String? bagKey;
  final String? bagPhrase;

  const _SpokenCommitment({
    required this.cueKey,
    required this.prevLastSpokenMs,
    required this.prevCount,
    this.bagKey,
    this.bagPhrase,
  });
}

/// Real-time biomechanical engine: computes isotropic smoothed joint angles,
/// debounced posture diagnostics, rep phases with hysteresis, bar-path
/// trajectory, outlier-resistant Velocity-Based Training (VBT) speed-loss & RIR,
/// and anti-repetition athletic Spanish voice coaching events.
class FormAnalyzer {
  static const int _minRepDurationMs = 550;
  static const int _maxActiveRepDurationMs = 12000;
  static const int _restAutoResetMs = 12000;
  static const int _phaseBoundaryFrames = 2;

  final FormProfile profile;
  final String? exerciseName;
  final LandmarkSmoother _smoother = LandmarkSmoother();
  final math.Random _rng;

  int _reps = 0;
  RepPhase _phase = RepPhase.ready;
  double _smoothPrimary = 170.0;
  double _smoothSecondary = 10.0;
  bool _hasSmoothed = false;
  int _lastAngleDir = 0; // -1 decreasing, +1 increasing, 0 neutral

  // Profile-aware side selection with 4-frame / 0.25 hysteresis
  bool _activeSideIsLeft = true;
  int _sideSwitchStreak = 0;

  // Phase boundary confirmation streaks (>= 2 consecutive frames)
  int _startCrossFrames = 0;
  int _bottomCrossFrames = 0;
  int _turnaroundCrossFrames = 0;
  int _topCrossFrames = 0;
  int _abortCrossFrames = 0;

  // Per-rep tracking (all geometric trackers stored in isotropic units)
  int _lastFrameTsMs = 0;
  int _lastRepCompletedMs = 0;
  bool _waitingForNewSet = false;
  double _repMinAngle = 180.0;
  double _sessionMinAngle = 180.0;
  double? _lastRepMinAngle;
  final List<double> _recentRepMinAngles = [];
  double _repMaxSecondary = 0.0;
  double _repMinTorsoLean = 180.0;
  double _repMaxTorsoLean = 0.0;
  double _repMinDriftX = 1.0;
  double _repMaxDriftX = 0.0;
  double _repStartXIso = 0.5;
  double _repStartYIso = 0.5;
  double _repBottomXIso = 0.5;
  double _repBottomYIso = 0.5;
  int _repStartTimeMs = 0;
  int _repBottomTimeMs = 0;
  bool _repHadDepthWarning = false;
  bool _repHadPostureError = false;
  bool _repHadFastEccentric = false;
  bool _repIsHorizontalPress = false;
  bool _repIsVerticalDip = false;

  // Previous rep flaw state for explicit issue-resolution praise
  bool _prevRepHadDepthFlaw = false;
  bool _prevRepHadPostureFlaw = false;
  bool _prevRepHadTempoFlaw = false;

  // Anti-spam & shuffle-bag coaching state
  int _postureStreakFrames = 0;
  bool _postureSpokenThisRep = false;
  bool _shallowSpokenThisRep = false;
  bool _fatigueSpoken = false;
  final Map<String, int> _cueLastSpokenMs = {};
  final Map<String, int> _cueSpokenCounts = {};
  final Map<String, _PhraseShuffleBag> _shuffleBags = {};
  final Map<FormCue, _SpokenCommitment> _pendingCommitments = {};

  final List<int> _repScores = [];
  final List<double> _repVelocities = [];
  final List<String> _sessionIssues = [];
  final List<Offset> _barPath = [];

  double _currentVelocity = 0.0;
  double _velocityLossPct = 0.0;
  int? _estimatedRir;
  FormCue _lastCue = const FormCue('Colócate en posición inicial', CueSeverity.good, cueKey: 'ready');

  FormAnalyzer({
    required this.profile,
    this.exerciseName,
    int? shuffleSeed,
  }) : _rng = shuffleSeed != null ? math.Random(shuffleSeed) : math.Random();

  bool get _exerciseLooksLikeBenchPress {
    final n = FormProfile._stripAccents(exerciseName ?? '');
    return n.contains('banca') ||
        n.contains('bench') ||
        n.contains('inclinad') ||
        n.contains('incline') ||
        n.contains('declinad') ||
        n.contains('decline') ||
        n.contains('pecho') ||
        n.contains('chest');
  }

  /// Fully resets session & set state (reps, scores, cues, smoothers, bar path).
  void reset() {
    _smoother.reset();
    _reps = 0;
    _phase = RepPhase.ready;
    _smoothPrimary = 170.0;
    _smoothSecondary = 10.0;
    _hasSmoothed = false;
    _lastAngleDir = 0;
    _activeSideIsLeft = true;
    _sideSwitchStreak = 0;
    _lastFrameTsMs = 0;
    _lastRepCompletedMs = 0;
    _waitingForNewSet = false;
    _sessionMinAngle = 180.0;
    _lastRepMinAngle = null;
    _recentRepMinAngles.clear();
    _resetRepTrackers();
    _resetBoundaryCounters();
    _prevRepHadDepthFlaw = false;
    _prevRepHadPostureFlaw = false;
    _prevRepHadTempoFlaw = false;
    _postureStreakFrames = 0;
    _fatigueSpoken = false;
    _cueLastSpokenMs.clear();
    _cueSpokenCounts.clear();
    _pendingCommitments.clear();
    for (final bag in _shuffleBags.values) {
      bag.reset();
    }
    _repScores.clear();
    _repVelocities.clear();
    _sessionIssues.clear();
    _barPath.clear();
    _currentVelocity = 0.0;
    _velocityLossPct = 0.0;
    _estimatedRir = null;
    _lastCue = const FormCue('Colócate en posición inicial', CueSeverity.good, cueKey: 'ready');
  }

  /// Called when the camera loses the athlete: cancels any in-progress rep,
  /// resets smoothers and clears bar path, while preserving completed reps and
  /// set statistics.
  void onPoseLost() {
    _smoother.reset();
    _phase = RepPhase.ready;
    _hasSmoothed = false;
    _lastAngleDir = 0;
    _postureStreakFrames = 0;
    _resetRepTrackers();
    _resetBoundaryCounters();
    _barPath.clear();
  }

  /// Rolls back phrase-bag cursor, cooldown timestamp, and spoken count when
  /// [VoiceCoach] drops or rejects a spoken event (e.g., muted, paused for mic,
  /// or busy speaking a higher-priority conversational reply).
  void markSpokenRejected(FormCue cue) {
    final rec = _pendingCommitments.remove(cue);
    if (rec == null) return;
    if (rec.prevLastSpokenMs == null) {
      _cueLastSpokenMs.remove(rec.cueKey);
    } else {
      _cueLastSpokenMs[rec.cueKey] = rec.prevLastSpokenMs!;
    }
    if (rec.prevCount <= 0) {
      _cueSpokenCounts.remove(rec.cueKey);
    } else {
      _cueSpokenCounts[rec.cueKey] = rec.prevCount;
    }
    if (rec.bagKey != null && rec.bagPhrase != null) {
      _shuffleBags[rec.bagKey]?.putBack(rec.bagPhrase!);
    }
  }

  /// Confirms that [VoiceCoach] accepted/spoke [cue] and releases rollback tracking.
  void confirmSpoken(FormCue cue) {
    _pendingCommitments.remove(cue);
  }

  void _startNewSetAfterRest() {
    _reps = 0;
    _waitingForNewSet = false;
    _lastRepCompletedMs = 0;
    _sessionMinAngle = 180.0;
    _lastRepMinAngle = null;
    _recentRepMinAngles.clear();
    _repScores.clear();
    _repVelocities.clear();
    _sessionIssues.clear();
    _barPath.clear();
    _currentVelocity = 0.0;
    _velocityLossPct = 0.0;
    _estimatedRir = null;
    _fatigueSpoken = false;
    _cueLastSpokenMs.clear();
    _cueSpokenCounts.clear();
    _pendingCommitments.clear();
    _prevRepHadDepthFlaw = false;
    _prevRepHadPostureFlaw = false;
    _prevRepHadTempoFlaw = false;
  }

  void _resetBoundaryCounters() {
    _startCrossFrames = 0;
    _bottomCrossFrames = 0;
    _turnaroundCrossFrames = 0;
    _topCrossFrames = 0;
    _abortCrossFrames = 0;
  }

  void _resetRepTrackers() {
    _repMinAngle = 180.0;
    _repMaxSecondary = 0.0;
    _repMinTorsoLean = 180.0;
    _repMaxTorsoLean = 0.0;
    _repMinDriftX = 1.0;
    _repMaxDriftX = 0.0;
    _repStartXIso = 0.5;
    _repStartYIso = 0.5;
    _repBottomXIso = 0.5;
    _repBottomYIso = 0.5;
    _repStartTimeMs = 0;
    _repBottomTimeMs = 0;
    _repHadDepthWarning = false;
    _repHadPostureError = false;
    _repHadFastEccentric = false;
    _repIsHorizontalPress = _exerciseLooksLikeBenchPress;
    _repIsVerticalDip = false;
    _postureSpokenThisRep = false;
    _shallowSpokenThisRep = false;
  }

  /// Angle ABC in degrees (0..180).
  static double angleDegrees(PosePoint a, PosePoint b, PosePoint c) {
    final bax = a.x - b.x;
    final bay = a.y - b.y;
    final bcx = c.x - b.x;
    final bcy = c.y - b.y;
    final magA = math.sqrt(bax * bax + bay * bay);
    final magC = math.sqrt(bcx * bcx + bcy * bcy);
    if (magA < 1e-6 || magC < 1e-6) return 180.0;
    final cosTheta = ((bax * bcx + bay * bcy) / (magA * magC)).clamp(-1.0, 1.0);
    return math.acos(cosTheta) * 180.0 / math.pi;
  }

  /// Angle from vertical (0° = completely upright torso, 90° = horizontal).
  static double torsoLeanDegrees(PosePoint shoulder, PosePoint hip) {
    final dx = (shoulder.x - hip.x).abs();
    final dy = (hip.y - shoulder.y).abs();
    if (dx < 1e-6 && dy < 1e-6) return 0.0;
    return math.atan2(dx, math.max(dy, 1e-6)) * 180.0 / math.pi;
  }

  FormAnalysisSnapshot processFrame(PoseFrame frame) {
    // 1. Velocity-adaptive landmark smoothing (resets joints missing > 300ms)
    final smoothedJoints = _smoother.smooth(
      rawJoints: frame.joints,
      timestampMs: frame.timestampMs,
      imageWidth: frame.imageWidth,
      imageHeight: frame.imageHeight,
    );

    // 2. Profile-aware side selection with completeness bonus & 4-frame hysteresis
    final useLeft = _preferLeftSide(smoothedJoints);

    final shoulderRaw =
        smoothedJoints[useLeft ? JointId.leftShoulder : JointId.rightShoulder];
    final elbowRaw =
        smoothedJoints[useLeft ? JointId.leftElbow : JointId.rightElbow];
    final wristRaw =
        smoothedJoints[useLeft ? JointId.leftWrist : JointId.rightWrist];
    final hipRaw =
        smoothedJoints[useLeft ? JointId.leftHip : JointId.rightHip];
    final kneeRaw =
        smoothedJoints[useLeft ? JointId.leftKnee : JointId.rightKnee];
    final ankleRaw =
        smoothedJoints[useLeft ? JointId.leftAnkle : JointId.rightAnkle];

    if (shoulderRaw == null || hipRaw == null) {
      _postureStreakFrames = 0;
      const framingCue = FormCue(
        'Aléjate un paso para encuadrar el cuerpo completo',
        CueSeverity.warn,
        cueKey: 'framing',
      );
      return _buildSnapshot(
        cue: framingCue,
        spokenEvent: null,
        jointStates: const {},
      );
    }

    // 3. Project all landmarks into orientation-invariant isotropic space
    //    (xScale = imgW / maxDim, yScale = imgH / maxDim) for accurate portrait geometry!
    PosePoint iso(PosePoint p) =>
        PoseProjection.toIsotropic(p, frame.imageWidth, frame.imageHeight);

    final shoulder = iso(shoulderRaw);
    final elbow = elbowRaw != null ? iso(elbowRaw) : null;
    final wrist = wristRaw != null ? iso(wristRaw) : null;
    final hip = iso(hipRaw);
    final knee = kneeRaw != null ? iso(kneeRaw) : null;
    final ankle = ankleRaw != null ? iso(ankleRaw) : null;

    final torsoHeightIso = math.max(
      0.12,
      math.sqrt(
        math.pow(shoulder.x - hip.x, 2) + math.pow(shoulder.y - hip.y, 2),
      ),
    );
    final torsoLeanIso = torsoLeanDegrees(shoulder, hip);

    // 4. Straight-on front-view detection for sagittal exercises
    bool isFrontView = false;
    if (profile.isSagittalProfile) {
      final lSh = smoothedJoints[JointId.leftShoulder];
      final rSh = smoothedJoints[JointId.rightShoulder];
      if (lSh != null && rSh != null) {
        final lShIso = iso(lSh);
        final rShIso = iso(rSh);
        final shoulderSpanIso = math.sqrt(
          math.pow(lShIso.x - rShIso.x, 2) + math.pow(lShIso.y - rShIso.y, 2),
        );
        if ((shoulderSpanIso / torsoHeightIso) > 0.52) {
          isFrontView = true;
        }
      }
    }

    double rawPrimary;
    double rawSecondary;
    PosePoint trackedRaw;
    PosePoint trackedIso;
    double driftXIso;
    bool isHorizontalPressFrame = _exerciseLooksLikeBenchPress;
    bool isVerticalDipFrame = false;
    final jointStates = <JointId, CueSeverity>{};

    switch (profile) {
      case FormProfile.squat:
        if (knee == null || ankle == null) {
          return _buildSnapshot(
            cue: const FormCue(
              'Asegura que se vean caderas, rodillas y tobillos',
              CueSeverity.warn,
              cueKey: 'framing_legs',
            ),
            spokenEvent: null,
            jointStates: const {},
            isFrontViewWarning: isFrontView,
          );
        }
        rawPrimary = angleDegrees(hip, knee, ankle);
        rawSecondary = torsoLeanIso;
        trackedRaw = hipRaw;
        trackedIso = hip;
        // Track bar-path drift via shoulder (where the bar rests), not hip hinge
        driftXIso = shoulder.x;

      case FormProfile.deadlift:
        if (knee == null) {
          return _buildSnapshot(
            cue: const FormCue(
              'Coloca la cámara para ver espalda, cadera y rodillas',
              CueSeverity.warn,
              cueKey: 'framing_hinge',
            ),
            spokenEvent: null,
            jointStates: const {},
            isFrontViewWarning: isFrontView,
          );
        }
        rawPrimary = angleDegrees(shoulder, hip, knee);
        rawSecondary = torsoLeanIso;
        // Always track stable hip (never wrist ?? hip which teleports on wrist drop)
        trackedRaw = hipRaw;
        trackedIso = hip;
        driftXIso = hip.x;

      case FormProfile.press:
        if (elbow == null || wrist == null || wristRaw == null) {
          return _buildSnapshot(
            cue: const FormCue(
              'Enfoca hombros, codos y muñecas',
              CueSeverity.warn,
              cueKey: 'framing_press',
            ),
            spokenEvent: null,
            jointStates: const {},
          );
        }
        rawPrimary = angleDegrees(shoulder, elbow, wrist);
        rawSecondary = (wrist.x - shoulder.x).abs() / torsoHeightIso * 22.0;
        trackedRaw = wristRaw;
        trackedIso = wrist;
        driftXIso = wrist.x;
        // Supine bench press (torso > 55° from vertical) naturally uses a J-curve
        isHorizontalPressFrame = _exerciseLooksLikeBenchPress || torsoLeanIso > 55.0;

      case FormProfile.curl:
        if (elbow == null || wrist == null || wristRaw == null) {
          return _buildSnapshot(
            cue: const FormCue(
              'Enfoca perfil completo de brazo y hombro',
              CueSeverity.warn,
              cueKey: 'framing_curl',
            ),
            spokenEvent: null,
            jointStates: const {},
            isFrontViewWarning: isFrontView,
          );
        }
        rawPrimary = angleDegrees(shoulder, elbow, wrist);
        rawSecondary = (elbow.x - shoulder.x).abs() / torsoHeightIso * 100.0;
        trackedRaw = wristRaw;
        trackedIso = wrist;
        driftXIso = elbow.x;

      case FormProfile.pushupDip:
        if (elbow == null || wrist == null) {
          return _buildSnapshot(
            cue: const FormCue(
              'Enfoca cuerpo de lado completo',
              CueSeverity.warn,
              cueKey: 'framing_pushup',
            ),
            spokenEvent: null,
            jointStates: const {},
            isFrontViewWarning: isFrontView,
          );
        }
        rawPrimary = angleDegrees(shoulder, elbow, wrist);
        // Distinguish horizontal pushups (torso > 45°) from vertical dips (torso <= 45°)
        isVerticalDipFrame = torsoLeanIso <= 45.0;
        rawSecondary = isVerticalDipFrame
            ? torsoLeanIso
            : (ankle != null ? angleDegrees(shoulder, hip, ankle) : 175.0);
        trackedRaw = shoulderRaw;
        trackedIso = shoulder;
        driftXIso = shoulder.x;

      case FormProfile.pull:
        if (elbow == null || wrist == null || elbowRaw == null) {
          return _buildSnapshot(
            cue: const FormCue(
              'Enfoca espalda, codos y manos',
              CueSeverity.warn,
              cueKey: 'framing_pull',
            ),
            spokenEvent: null,
            jointStates: const {},
          );
        }
        rawPrimary = angleDegrees(shoulder, elbow, wrist);
        rawSecondary = torsoLeanIso;
        trackedRaw = elbowRaw;
        trackedIso = elbow;
        driftXIso = shoulder.x;
    }

    // 5. Out-of-frame > 3s gap resets active in-progress phase cleanly
    if (_lastFrameTsMs > 0 && (frame.timestampMs - _lastFrameTsMs) > 3000) {
      _phase = RepPhase.ready;
      _hasSmoothed = false;
      _lastAngleDir = 0;
      _postureStreakFrames = 0;
      _resetRepTrackers();
      _resetBoundaryCounters();
    }
    _lastFrameTsMs = frame.timestampMs;

    // 6. Tighter direction-confirmed angle EMA: 0.34 on jitter/1-frame spikes,
    //    stepping to 0.52 on sustained directional motion to preserve peak depth.
    if (!_hasSmoothed) {
      _smoothPrimary = rawPrimary;
      _smoothSecondary = rawSecondary;
      _hasSmoothed = true;
      _lastAngleDir = 0;
    } else {
      final delta = rawPrimary - _smoothPrimary;
      final dir = delta.abs() < 0.75 ? 0 : (delta > 0 ? 1 : -1);
      final primaryAlpha = (dir != 0 && dir == _lastAngleDir) ? 0.52 : 0.34;
      _smoothPrimary =
          _smoothPrimary * (1.0 - primaryAlpha) + rawPrimary * primaryAlpha;
      _smoothSecondary = _smoothSecondary * 0.66 + rawSecondary * 0.34;
      if (dir != 0) _lastAngleDir = dir;
    }

    // Keep raw (0..1) coordinates for canvas bar-path painting
    _barPath.add(trackedRaw.toOffset());
    if (_barPath.length > 65) {
      _barPath.removeAt(0);
    }

    final spokenEvent = _updateStateMachine(
      angle: _smoothPrimary,
      secondary: _smoothSecondary,
      torsoLeanIso: torsoLeanIso,
      trackedIso: trackedIso,
      driftXIso: driftXIso,
      torsoHeightIso: torsoHeightIso,
      timestampMs: frame.timestampMs,
      useLeft: useLeft,
      isHorizontalPressFrame: isHorizontalPressFrame,
      isVerticalDipFrame: isVerticalDipFrame,
      isFrontView: isFrontView,
      jointStates: jointStates,
    );

    return _buildSnapshot(
      cue: _lastCue,
      spokenEvent: spokenEvent,
      jointStates: jointStates,
      isFrontViewWarning: isFrontView,
    );
  }

  FormCue? _updateStateMachine({
    required double angle,
    required double secondary,
    required double torsoLeanIso,
    required PosePoint trackedIso,
    required double driftXIso,
    required double torsoHeightIso,
    required int timestampMs,
    required bool useLeft,
    required bool isHorizontalPressFrame,
    required bool isVerticalDipFrame,
    required bool isFrontView,
    required Map<JointId, CueSeverity> jointStates,
  }) {
    final thresholds = _thresholdsFor(profile);
    final topThreshold = thresholds.$1;
    final startThreshold = thresholds.$2;
    final goodBottom = thresholds.$3;
    final partialBottom = thresholds.$4;
    final isConcentricFirst = profile.concentricDecreasesAngle;

    // 1. Max active-rep timeout (12s) prevents stuck eccentric/bottom/concentric phases
    if (_phase != RepPhase.ready &&
        _repStartTimeMs > 0 &&
        (timestampMs - _repStartTimeMs) > _maxActiveRepDurationMs) {
      _phase = RepPhase.ready;
      _postureStreakFrames = 0;
      _resetRepTrackers();
      _resetBoundaryCounters();
    }

    // Update running rep geometry trackers while actively moving
    final activelyMoving = _phase != RepPhase.ready;
    if (activelyMoving) {
      _repMaxSecondary = math.max(_repMaxSecondary, secondary);
      _repMinTorsoLean = math.min(_repMinTorsoLean, torsoLeanIso);
      _repMaxTorsoLean = math.max(_repMaxTorsoLean, torsoLeanIso);
      _repMinDriftX = math.min(_repMinDriftX, driftXIso);
      _repMaxDriftX = math.max(_repMaxDriftX, driftXIso);
      if (isHorizontalPressFrame) _repIsHorizontalPress = true;
      if (isVerticalDipFrame) _repIsVerticalDip = true;
    }

    // 2. Evaluate posture diagnostics independently (never inside phase if/else!)
    CueSeverity postureSeverity = CueSeverity.good;
    String? postureWarning;
    String? postureBagKey;
    final postureKey = 'posture_${profile.name}';
    final torsoSwingDeg = _repMaxTorsoLean > _repMinTorsoLean
        ? (_repMaxTorsoLean - _repMinTorsoLean)
        : 0.0;
    final driftNorm =
        ((_repMaxDriftX - _repMinDriftX) / torsoHeightIso) * 0.22;

    if (activelyMoving) {
      switch (profile) {
        case FormProfile.squat:
          if (secondary > 46.0) {
            postureSeverity = CueSeverity.error;
            postureBagKey = postureKey;
          }
        case FormProfile.deadlift:
          if (secondary > 76.0 && angle < 120.0) {
            postureSeverity = CueSeverity.warn;
            postureBagKey = postureKey;
          }
        case FormProfile.curl:
          if (secondary > 32.0) {
            postureSeverity = CueSeverity.error;
            postureBagKey = postureKey;
          }
        case FormProfile.pushupDip:
          if (_repIsVerticalDip) {
            if (torsoSwingDeg > 22.0) {
              postureSeverity = CueSeverity.warn;
              postureBagKey = 'posture_dip_swing';
            }
          } else if (secondary < 150.0) {
            postureSeverity = CueSeverity.error;
            postureBagKey = postureKey;
          }
        case FormProfile.press:
          // Bench press naturally follows a J-curve; standing/seated OHP stays vertical
          final driftLimit = _repIsHorizontalPress ? 0.24 : 0.11;
          if (driftNorm > driftLimit) {
            postureSeverity = CueSeverity.warn;
            postureBagKey = postureKey;
          }
        case FormProfile.pull:
          // Measure torso SWING RANGE (> 18°) so bent-over rows at 55° aren't penalized
          if (torsoSwingDeg > 18.0) {
            postureSeverity = CueSeverity.warn;
            postureBagKey = postureKey;
          }
      }
    }

    if (postureBagKey != null) {
      _postureStreakFrames++;
      if (_postureStreakFrames >= 3) {
        _repHadPostureError = true;
      }
    } else {
      _postureStreakFrames = 0;
    }

    final primaryJoint = switch (profile) {
      FormProfile.squat => useLeft ? JointId.leftKnee : JointId.rightKnee,
      FormProfile.deadlift => useLeft ? JointId.leftHip : JointId.rightHip,
      _ => useLeft ? JointId.leftElbow : JointId.rightElbow,
    };
    final torsoJoint = useLeft ? JointId.leftShoulder : JointId.rightShoulder;
    final hipJoint = useLeft ? JointId.leftHip : JointId.rightHip;

    jointStates[torsoJoint] =
        _postureStreakFrames >= 3 ? postureSeverity : CueSeverity.good;
    jointStates[hipJoint] =
        _postureStreakFrames >= 3 ? postureSeverity : CueSeverity.good;
    jointStates[primaryJoint] = angle <= goodBottom
        ? CueSeverity.good
        : (_phase == RepPhase.bottom && angle > goodBottom
            ? CueSeverity.warn
            : CueSeverity.good);

    FormCue? spokenEvent;

    FormCue? maybeEmitVoice(
      FormCue cue, {
      int cooldownMs = 12000,
      int maxPerSet = 2,
      String? bagKey,
      String? bagPhrase,
    }) {
      if (cue.speakText == null || cue.speakText!.isEmpty) return null;
      final lastMs = _cueLastSpokenMs[cue.cueKey];
      final count = _cueSpokenCounts[cue.cueKey] ?? 0;
      if (!cue.urgent) {
        if (count >= maxPerSet) {
          if (bagKey != null && bagPhrase != null) {
            _shuffleBags[bagKey]?.putBack(bagPhrase);
          }
          return null;
        }
        if (lastMs != null && (timestampMs - lastMs) < cooldownMs) {
          if (bagKey != null && bagPhrase != null) {
            _shuffleBags[bagKey]?.putBack(bagPhrase);
          }
          return null;
        }
      }
      _pendingCommitments[cue] = _SpokenCommitment(
        cueKey: cue.cueKey,
        prevLastSpokenMs: lastMs,
        prevCount: count,
        bagKey: bagKey,
        bagPhrase: bagPhrase,
      );
      if (_pendingCommitments.length > 24) {
        _pendingCommitments.remove(_pendingCommitments.keys.first);
      }
      _cueLastSpokenMs[cue.cueKey] = timestampMs;
      _cueSpokenCounts[cue.cueKey] = count + 1;
      return cue;
    }

    // 3. State machine phase transitions (decoupled from posture warnings!)
    final RepPhase firstHalfPhase =
        isConcentricFirst ? RepPhase.concentric : RepPhase.eccentric;
    final RepPhase secondHalfPhase =
        isConcentricFirst ? RepPhase.eccentric : RepPhase.concentric;

    if (_phase == RepPhase.ready) {
      // Detect > 12s rest period between sets -> remain silent and auto-reset on next rep
      if (_reps > 0 &&
          _lastRepCompletedMs > 0 &&
          (timestampMs - _lastRepCompletedMs) > _restAutoResetMs) {
        _waitingForNewSet = true;
      }

      if (angle < startThreshold) {
        _startCrossFrames++;
        if (_startCrossFrames >= _phaseBoundaryFrames) {
          if (_waitingForNewSet) {
            _startNewSetAfterRest();
          }
          _phase = firstHalfPhase;
          _resetRepTrackers();
          _resetBoundaryCounters();
          _repStartTimeMs = timestampMs;
          _repMinAngle = angle;
          _repMaxSecondary = secondary;
          _repMinTorsoLean = torsoLeanIso;
          _repMaxTorsoLean = torsoLeanIso;
          _repMinDriftX = driftXIso;
          _repMaxDriftX = driftXIso;
          _repStartXIso = trackedIso.x;
          _repStartYIso = trackedIso.y;
          _repBottomXIso = trackedIso.x;
          _repBottomYIso = trackedIso.y;
          _repBottomTimeMs = timestampMs;
          _repIsHorizontalPress = isHorizontalPressFrame;
          _repIsVerticalDip = isVerticalDipFrame;
          _lastCue = FormCue(
            isConcentricFirst
                ? (profile == FormProfile.curl
                    ? 'Sube firme con codos fijos'
                    : 'Tracciona cerrando escápulas')
                : 'Controla la bajada',
            CueSeverity.good,
            cueKey: isConcentricFirst ? 'concentric_start' : 'eccentric',
          );
        }
      } else {
        _startCrossFrames = 0;
        if (isFrontView) {
          _lastCue = const FormCue(
            'Gírate de perfil (~45°–90°) para medir ángulos y contar reps',
            CueSeverity.warn,
            cueKey: 'front_view_hint',
          );
        } else if (_waitingForNewSet) {
          _lastCue = const FormCue(
            'Descanso detectado · Empieza la siguiente serie cuando quieras',
            CueSeverity.good,
            cueKey: 'rest_ready',
          );
        } else {
          _lastCue = _reps == 0
              ? const FormCue(
                  'Posición lista · Empieza cuando quieras',
                  CueSeverity.good,
                  cueKey: 'ready',
                )
              : FormCue(
                  'Rep $_reps completada · Sigue firme',
                  CueSeverity.good,
                  cueKey: 'ready_next',
                );
        }
      }
    } else if (_phase == firstHalfPhase) {
      if (angle < _repMinAngle) {
        _repMinAngle = angle;
        _sessionMinAngle = math.min(_sessionMinAngle, angle);
        _repBottomXIso = trackedIso.x;
        _repBottomYIso = trackedIso.y;
        _repBottomTimeMs = timestampMs;
      }

      if (_repMinAngle <= goodBottom && angle <= goodBottom + 2.0) {
        _bottomCrossFrames++;
      } else {
        _bottomCrossFrames = 0;
      }

      if (angle >= topThreshold && _repMinAngle > partialBottom) {
        _abortCrossFrames++;
      } else {
        _abortCrossFrames = 0;
      }

      if (angle > _repMinAngle + 12.0 && _repMinAngle <= partialBottom) {
        _turnaroundCrossFrames++;
      } else {
        _turnaroundCrossFrames = 0;
      }

      if (_bottomCrossFrames >= _phaseBoundaryFrames) {
        _phase = RepPhase.bottom;
        _resetBoundaryCounters();

        // Check fast eccentric ONLY when firstHalf is actually the lowering phase
        if (!isConcentricFirst) {
          final eccentricSec = (timestampMs - _repStartTimeMs) / 1000.0;
          if (_repStartTimeMs > 0 && eccentricSec > 0.08 && eccentricSec < 0.45) {
            _repHadFastEccentric = true;
          }
        }

        // Athletic pacing: speak depth calibration confirmation ONLY on Rep 1
        final depthText = _goodDepthMessage(profile);
        String? spoken;
        final depthBagKey = 'depth_good_${profile.name}';
        if (_reps == 0) {
          spoken = _pickFromBag(depthBagKey, _goodDepthSpokenPool(profile));
        }
        final c = FormCue(
          depthText,
          CueSeverity.good,
          speakText: spoken,
          cueKey: depthBagKey,
        );
        _lastCue = c;
        if (spoken != null) {
          spokenEvent = maybeEmitVoice(
            c,
            cooldownMs: 9000,
            maxPerSet: 1,
            bagKey: depthBagKey,
            bagPhrase: spoken,
          );
        }
      } else if (_abortCrossFrames >= _phaseBoundaryFrames) {
        // Aborted shallow micro-bend: return cleanly to ready
        _phase = RepPhase.ready;
        _postureStreakFrames = 0;
        _resetRepTrackers();
        _resetBoundaryCounters();
        _lastCue = _reps == 0
            ? const FormCue(
                'Posición lista · Empieza cuando quieras',
                CueSeverity.good,
                cueKey: 'ready',
              )
            : FormCue(
                'Rep $_reps completada · Sigue firme',
                CueSeverity.good,
                cueKey: 'ready_next',
              );
      } else if (_turnaroundCrossFrames >= _phaseBoundaryFrames) {
        _phase = secondHalfPhase;
        _resetBoundaryCounters();
        _repHadDepthWarning = true;
        final deficit = (_repMinAngle - goodBottom).round().clamp(5, 35);
        final msg = _shallowWarning(profile);
        final shallowBagKey = 'shallow_${profile.name}';
        final speak = profile == FormProfile.squat
            ? 'Baja unos $deficit grados más para romper paralelo'
            : _pickFromBag(shallowBagKey, _shallowSpokenPool(profile));
        final c = FormCue(
          msg,
          CueSeverity.warn,
          speakText: speak,
          cueKey: 'shallow_depth',
        );
        _lastCue = c;
        spokenEvent = maybeEmitVoice(
          c,
          cooldownMs: 12000,
          maxPerSet: 2,
          bagKey: profile == FormProfile.squat ? null : shallowBagKey,
          bagPhrase: profile == FormProfile.squat ? null : speak,
        );
        if (spokenEvent != null) {
          _shallowSpokenThisRep = true;
        }
        jointStates[primaryJoint] = CueSeverity.warn;
      }
    } else if (_phase == RepPhase.bottom) {
      if (angle < _repMinAngle) {
        _repMinAngle = angle;
        _sessionMinAngle = math.min(_sessionMinAngle, angle);
        _repBottomXIso = trackedIso.x;
        _repBottomYIso = trackedIso.y;
        _repBottomTimeMs = timestampMs;
      }

      if (angle > _repMinAngle + 10.0) {
        _turnaroundCrossFrames++;
        if (_turnaroundCrossFrames >= _phaseBoundaryFrames) {
          _phase = secondHalfPhase;
          _resetBoundaryCounters();
        }
      } else {
        _turnaroundCrossFrames = 0;
      }
    } else if (_phase == secondHalfPhase) {
      if (angle >= topThreshold) {
        _topCrossFrames++;
        if (_topCrossFrames >= _phaseBoundaryFrames) {
          final repDurationMs = timestampMs - _repStartTimeMs;
          if (_repStartTimeMs > 0 && repDurationMs < _minRepDurationMs) {
            // Reject sub-550ms glitch twitch without incrementing reps
            _phase = RepPhase.ready;
            _postureStreakFrames = 0;
            _resetRepTrackers();
            _resetBoundaryCounters();
          } else {
            // For curl/pull, secondHalf is the eccentric lowering phase -> check drop speed here
            if (isConcentricFirst && _repBottomTimeMs > 0) {
              final loweringSec = (timestampMs - _repBottomTimeMs) / 1000.0;
              if (loweringSec > 0.08 && loweringSec < 0.45) {
                _repHadFastEccentric = true;
              }
            }
            spokenEvent = _completeRep(
              trackedIso: trackedIso,
              torsoHeightIso: torsoHeightIso,
              timestampMs: timestampMs,
              isConcentricFirst: isConcentricFirst,
              maybeEmitVoice: maybeEmitVoice,
            );
            _phase = RepPhase.ready;
            _postureStreakFrames = 0;
            _resetBoundaryCounters();
          }
        }
      } else {
        _topCrossFrames = 0;
      }
    }

    // 4. Independent posture warning emission (never blocks phase transitions!)
    if (_phase != RepPhase.ready &&
        _postureStreakFrames >= 3 &&
        postureBagKey != null &&
        !_postureSpokenThisRep) {
      _postureSpokenThisRep = true;
      postureWarning = _pickFromBag(
        postureBagKey,
        _postureSpokenPool(profile, verticalDip: _repIsVerticalDip),
      );
      final c = FormCue(
        postureWarning,
        postureSeverity,
        speakText: postureWarning,
        cueKey: postureKey,
      );
      _lastCue = c;
      spokenEvent ??= maybeEmitVoice(
        c,
        cooldownMs: 14000,
        maxPerSet: 2,
        bagKey: postureBagKey,
        bagPhrase: postureWarning,
      );
    }

    return spokenEvent;
  }

  FormCue? _completeRep({
    required PosePoint trackedIso,
    required double torsoHeightIso,
    required int timestampMs,
    required bool isConcentricFirst,
    required FormCue? Function(
      FormCue cue, {
      int cooldownMs,
      int maxPerSet,
      String? bagKey,
      String? bagPhrase,
    }) maybeEmitVoice,
  }) {
    _reps++;
    _lastRepCompletedMs = timestampMs;
    _waitingForNewSet = false;

    final thresholds = _thresholdsFor(profile);
    final goodBottom = thresholds.$3;

    // Track per-rep min angle separately from all-time session min
    _lastRepMinAngle = _repMinAngle;
    _recentRepMinAngles.add(_repMinAngle);
    if (_recentRepMinAngles.length > 3) {
      _recentRepMinAngles.removeAt(0);
    }

    final hadDepthFlaw =
        _repHadDepthWarning || _repMinAngle > goodBottom + 8.0;
    final hadPostureFlaw = _repHadPostureError;
    final hadTempoFlaw = _repHadFastEccentric;

    int repScore = 98;
    if (hadDepthFlaw) {
      final deficit = (_repMinAngle - goodBottom).clamp(0.0, 40.0);
      repScore -= (10 + (deficit * 0.45)).round();
      _sessionIssues.add(_shallowWarning(profile));
    }
    if (hadPostureFlaw) {
      repScore -= 16;
      _sessionIssues.add(
        _postureIssueSummary(profile, verticalDip: _repIsVerticalDip),
      );
    }
    if (hadTempoFlaw) {
      repScore -= 5;
      _sessionIssues.add('Controla más la fase de bajada sin rebotar');
    }

    final driftNorm =
        ((_repMaxDriftX - _repMinDriftX) / torsoHeightIso) * 0.22;
    if (profile == FormProfile.press) {
      final driftLimit = _repIsHorizontalPress ? 0.24 : 0.12;
      if (driftNorm > driftLimit) {
        repScore -= 8;
        _sessionIssues.add('Trayectoria de barra con leve desvío lateral');
      }
    } else if (profile == FormProfile.squat) {
      if (driftNorm > 0.14) {
        repScore -= 8;
        _sessionIssues.add('Trayectoria de barra con leve desvío lateral');
      }
    }

    repScore = repScore.clamp(45, 100);
    _repScores.add(repScore);

    // Estimate concentric velocity (VBT) in m/s in isotropic space using torso (~0.50m)
    final double dtSec;
    final double displacementIso;
    if (isConcentricFirst) {
      // Concentric was start -> peak contraction (curl/pull); use 2D isotropic
      // displacement so horizontal rows and arc curls measure true concentric speed.
      dtSec = math.max(0.22, (_repBottomTimeMs - _repStartTimeMs) / 1000.0);
      final dx = _repBottomXIso - _repStartXIso;
      final dy = _repBottomYIso - _repStartYIso;
      displacementIso = math.sqrt(dx * dx + dy * dy);
    } else {
      // Concentric was bottom -> lockout (squat/deadlift/press/pushupDip)
      dtSec = math.max(0.22, (timestampMs - _repBottomTimeMs) / 1000.0);
      displacementIso = (trackedIso.y - _repBottomYIso).abs();
    }
    final meters = math.max(0.18, (displacementIso / torsoHeightIso) * 0.50);
    final velocity = (meters / dtSec).clamp(0.15, 1.35);
    _currentVelocity = double.parse(velocity.toStringAsFixed(2));
    _repVelocities.add(_currentVelocity);

    // Outlier-resistant VBT baseline: 2nd-fastest rep once >= 3 reps
    if (_repVelocities.length >= 2) {
      final baseline = _robustVelocityBaseline();
      if (baseline > 0) {
        _velocityLossPct =
            (((baseline - _currentVelocity) / baseline) * 100.0)
                .clamp(0.0, 100.0);
        _estimatedRir = _rirFromVelocityLoss(_velocityLossPct);
      }
    } else {
      _velocityLossPct = 0.0;
      _estimatedRir = 4;
    }

    // Save prior rep flaw state before updating for next rep
    final fixedDepth = _prevRepHadDepthFlaw && !hadDepthFlaw;
    final fixedPosture = _prevRepHadPostureFlaw && !hadPostureFlaw;
    final fixedTempo = _prevRepHadTempoFlaw && !hadTempoFlaw;
    _prevRepHadDepthFlaw = hadDepthFlaw;
    _prevRepHadPostureFlaw = hadPostureFlaw;
    _prevRepHadTempoFlaw = hadTempoFlaw;

    FormCue emitCountOrCue(
      FormCue correctiveCue, {
      required int cooldownMs,
      required int maxPerSet,
      String? bagKey,
      String? bagPhrase,
    }) {
      final emitted = maybeEmitVoice(
        correctiveCue,
        cooldownMs: cooldownMs,
        maxPerSet: maxPerSet,
        bagKey: bagKey,
        bagPhrase: bagPhrase,
      );
      if (emitted != null) return emitted;
      // Corrective reminder already hit its cap/cooldown: always count the rep crisply!
      final countOnly = FormCue(
        correctiveCue.message,
        correctiveCue.severity,
        speakText: '$_reps',
        cueKey: 'rep_count_$_reps',
        urgent: true,
      );
      return maybeEmitVoice(countOnly, cooldownMs: 0, maxPerSet: 99) ??
          countOnly;
    }

    if (repScore >= 88) {
      String speak;
      String? usedBagKey;
      String? usedBagPhrase;

      if (fixedDepth) {
        usedBagKey = 'resolved_depth_${profile.name}';
        usedBagPhrase =
            _pickFromBag(usedBagKey, _resolvedDepthPool(profile));
        speak = '$_reps. $usedBagPhrase';
      } else if (fixedPosture) {
        usedBagKey = 'resolved_posture_${profile.name}';
        usedBagPhrase =
            _pickFromBag(usedBagKey, _resolvedPosturePool(profile));
        speak = '$_reps. $usedBagPhrase';
      } else if (fixedTempo) {
        usedBagKey = 'resolved_tempo';
        usedBagPhrase = _pickFromBag(usedBagKey, _resolvedTempoPool);
        speak = '$_reps. $usedBagPhrase';
      } else if (!_fatigueSpoken &&
          _estimatedRir != null &&
          _estimatedRir! <= 1 &&
          _reps >= 3) {
        _fatigueSpoken = true;
        speak = '$_reps. Buena rep, velocidad bajando, te queda una en reserva';
      } else if (_reps == 1) {
        usedBagKey = 'rep_first';
        usedBagPhrase = _pickFromBag(usedBagKey, _firstRepPool);
        speak = 'Uno, $usedBagPhrase';
      } else if (_isMilestoneRep(_reps)) {
        usedBagKey = 'rep_milestone';
        usedBagPhrase = _pickFromBag(usedBagKey, _milestonePool);
        speak = '$_reps. $usedBagPhrase';
      } else {
        // Athletic pacing: concise crisp rep count on non-milestone clean reps
        speak = '$_reps';
      }

      final cue = FormCue(
        'Rep $_reps · ¡Técnica limpia! ($repScore%)',
        CueSeverity.good,
        speakText: speak,
        cueKey: 'rep_complete_$_reps',
        urgent: true,
      );
      _lastCue = cue;
      return maybeEmitVoice(
        cue,
        cooldownMs: 0,
        maxPerSet: 99,
        bagKey: usedBagKey,
        bagPhrase: usedBagPhrase,
      );
    } else if (hadTempoFlaw && !hadDepthFlaw && !hadPostureFlaw) {
      const bagKey = 'rep_tempo_pool';
      final phrase = _pickFromBag(bagKey, _tempoFlawPool);
      final cue = FormCue(
        'Rep $_reps · Frena un poco la bajada',
        CueSeverity.warn,
        speakText: '$_reps. $phrase',
        cueKey: 'rep_tempo',
      );
      _lastCue = cue;
      return emitCountOrCue(
        cue,
        cooldownMs: 12000,
        maxPerSet: 2,
        bagKey: bagKey,
        bagPhrase: phrase,
      );
    } else if (hadDepthFlaw) {
      if (_shallowSpokenThisRep) {
        // Already corrected shallow depth mid-rep: announce crisp count only (avoid double-nagging)
        final countOnly = FormCue(
          'Rep $_reps · ${_shallowWarning(profile)}',
          CueSeverity.warn,
          speakText: '$_reps',
          cueKey: 'rep_count_$_reps',
          urgent: true,
        );
        _lastCue = countOnly;
        return maybeEmitVoice(countOnly, cooldownMs: 0, maxPerSet: 99) ??
            countOnly;
      }
      final bagKey = 'rep_depth_warn_${profile.name}';
      final phrase = _pickFromBag(bagKey, _shallowSpokenPool(profile));
      final cue = FormCue(
        'Rep $_reps · ${_shallowWarning(profile)}',
        CueSeverity.warn,
        speakText: '$_reps. $phrase',
        cueKey: 'rep_depth_warn',
      );
      _lastCue = cue;
      return emitCountOrCue(
        cue,
        cooldownMs: 10000,
        maxPerSet: 2,
        bagKey: bagKey,
        bagPhrase: phrase,
      );
    } else {
      if (_postureSpokenThisRep) {
        // Already warned posture mid-rep: announce crisp count only (avoid double-nagging)
        final countOnly = FormCue(
          'Rep $_reps · ${_postureIssueSummary(profile, verticalDip: _repIsVerticalDip)}',
          CueSeverity.error,
          speakText: '$_reps',
          cueKey: 'rep_count_$_reps',
          urgent: true,
        );
        _lastCue = countOnly;
        return maybeEmitVoice(countOnly, cooldownMs: 0, maxPerSet: 99) ??
            countOnly;
      }
      final bagKey = _repIsVerticalDip
          ? 'rep_posture_err_dip_swing'
          : 'rep_posture_err_${profile.name}';
      final phrase = _pickFromBag(
        bagKey,
        _postureSpokenPool(profile, verticalDip: _repIsVerticalDip),
      );
      final cue = FormCue(
        'Rep $_reps · ${_postureIssueSummary(profile, verticalDip: _repIsVerticalDip)}',
        CueSeverity.error,
        speakText: '$_reps. $phrase',
        cueKey: 'rep_posture_err',
      );
      _lastCue = cue;
      return emitCountOrCue(
        cue,
        cooldownMs: 12000,
        maxPerSet: 2,
        bagKey: bagKey,
        bagPhrase: phrase,
      );
    }
  }

  double _robustVelocityBaseline() {
    if (_repVelocities.isEmpty) return 0.0;
    if (_repVelocities.length == 1) return _repVelocities.first;
    if (_repVelocities.length == 2) {
      final a = _repVelocities[0];
      final b = _repVelocities[1];
      final low = math.min(a, b);
      final high = math.max(a, b);
      // Cap a single early glitch spike to 1.35x the companion rep
      return math.min(high, low * 1.35);
    }
    // 2nd-fastest rep across the set is immune to a 1-rep tracking outlier
    final sorted = List<double>.from(_repVelocities)..sort((a, b) => b.compareTo(a));
    return sorted[1];
  }

  static bool _isMilestoneRep(int rep) {
    if (rep == 5 || rep == 8 || rep == 10 || rep == 12 || rep == 15 || rep == 20) {
      return true;
    }
    return rep > 20 && rep % 5 == 0;
  }

  String _pickFromBag(String key, List<String> pool) {
    final bag = _shuffleBags.putIfAbsent(key, () => _PhraseShuffleBag(pool, _rng));
    return bag.next();
  }

  static int _rirFromVelocityLoss(double lossPct) {
    if (lossPct < 10) return 4;
    if (lossPct < 18) return 3;
    if (lossPct < 28) return 2;
    if (lossPct < 38) return 1;
    return 0;
  }

  /// Returns (topThreshold, startDescentThreshold, idealBottomAngle, partialBottomAngle).
  static (double, double, double, double) _thresholdsFor(FormProfile p) {
    switch (p) {
      case FormProfile.squat:
        return (150.0, 140.0, 96.0, 128.0);
      case FormProfile.deadlift:
        return (156.0, 142.0, 98.0, 130.0);
      case FormProfile.press:
        return (150.0, 136.0, 88.0, 122.0);
      case FormProfile.curl:
        return (146.0, 132.0, 72.0, 106.0);
      case FormProfile.pushupDip:
        return (150.0, 136.0, 92.0, 124.0);
      case FormProfile.pull:
        return (144.0, 130.0, 76.0, 112.0);
    }
  }

  static const _firstRepPool = [
    'limpia y controlada',
    'muy buen arranque',
    'técnica clavada',
    'rango perfecto, sigue así',
    'ritmo sólido desde la primera',
    'excelente control inicial',
  ];

  static const _milestonePool = [
    'Ritmo excelente, sigue así',
    'Muy sólida esa trayectoria',
    'Potencia y control impecables',
    'Gran consistencia en cada rep',
    'Mantén esa tensión, vas volando',
    'Técnica de diez, sigue firme',
    'Control brutal, no pierdas el foco',
    'Muy buena velocidad, aguanta el bloque',
    'Serie de libro, respira y empuja',
    'Clavadas una tras otra, brutal',
  ];

  static const _tempoFlawPool = [
    'Controla un poco más la bajada sin rebotar',
    'Frena el descenso un segundo extra',
    'Baja con tensión, no te dejes caer',
    'Aguanta la excéntrica un poco más despacio',
    'Mantén el tempo controlado al bajar',
    'Sin prisa en la bajada, domina el peso',
  ];

  static const _resolvedTempoPool = [
    '¡Genial control de bajada ahora!',
    '¡Eso es! Excéntrica súper sólida',
    '¡Mucho mejor ese ritmo controlado!',
    '¡Clavada esa bajada, sigue así!',
    '¡Perfecto el tempo en esta rep!',
    '¡Así se domina la carga, muy bien!',
  ];

  static List<String> _goodDepthSpokenPool(FormProfile p) => switch (p) {
        FormProfile.squat => const [
            'Buena profundidad, sube fuerte',
            'Paralelo roto, empuja el suelo',
            'Abajo perfecto, arriba explosivo',
            'Gran bajada, mantén el pecho alto',
            'Profundidad limpia, empuja firme',
            'Control abajo y arriba potente',
          ],
        FormProfile.deadlift => const [
            'Bisagra limpia, empuja el suelo',
            'Espalda sólida, extiende cadera',
            'Buen bloqueo, arriba fuerte',
            'Tensión perfecta, sube firme',
            'Gran bisagra, empuja con piernas',
            'Barra pegada, cierra arriba',
          ],
        FormProfile.press => const [
            'Rango completo, empuja arriba',
            'Buen toque abajo, sube explosivo',
            'Codos sólidos, extiende firme',
            'Gran recorrido, arriba potente',
            'Bajada controlada, empuja recto',
            'Recorrido limpio, sigue así',
          ],
        FormProfile.curl => const [
            'Contracción máxima, baja despacio',
            'Bíceps arriba, controla la bajada',
            'Codos fijos, excelente flexión',
            'Buen pico arriba, desciende lento',
            'Flexión completa, baja con control',
            'Gran tensión arriba, aguanta bajando',
          ],
        FormProfile.pushupDip => const [
            'Buena profundidad, empuja firme',
            'Pecho abajo, sube en bloque',
            'Core sólido, extiende completo',
            'Gran rango abajo, arriba fuerte',
            'Control abajo, empuja limpio',
            'Recorrido perfecto, sigue así',
          ],
        FormProfile.pull => const [
            'Tracción completa, baja controlado',
            'Escápulas cerradas, aguanta el descenso',
            'Buen tirón arriba, desciende lento',
            'Espalda activa, controla la vuelta',
            'Contracción arriba, baja sin soltar',
            'Gran tracción, vuelve con control',
          ],
      };

  static List<String> _shallowSpokenPool(FormProfile p) => switch (p) {
        FormProfile.squat => const [
            'Un poco más profundo en la siguiente',
            'Busca romper paralelo bajando un poco más',
            'Te faltó un punto de profundidad, abre rodillas',
            'Baja un poco más la cadera en la próxima',
            'Apunta más abajo manteniendo pecho arriba',
            'Alarga un poco más esa sentadilla',
          ],
        FormProfile.deadlift => const [
            'Completa un poco más la bisagra de cadera',
            'Lleva la cadera más atrás antes de subir',
            'Profundiza un poco más la bisagra manteniendo espalda neutra',
            'Busca un rango más completo en la siguiente',
            'Alarga un punto más el recorrido de cadera',
            'Un poco más de flexión de cadera en la próxima',
          ],
        FormProfile.press => const [
            'Baja hasta noventa grados para rango completo',
            'Un poco más de recorrido abajo en la siguiente',
            'No cortes el descenso, llega bien abajo',
            'Completa el rango de codos antes de empujar',
            'Baja un punto más con control',
            'Alarga un poco más la bajada en la próxima',
          ],
        FormProfile.curl => const [
            'Sube un poco más para completar la flexión',
            'Aprieta el bíceps más arriba en la siguiente',
            'Cierra un poco más el codo al final',
            'Busca contracción completa arriba',
            'Un poco más de recorrido en la subida',
            'Lleva la mano más cerca del hombro',
          ],
        FormProfile.pushupDip => const [
            'Baja más el pecho antes de empujar',
            'Completa el recorrido hasta noventa grados',
            'Un poco más profundo en la siguiente',
            'No cortes la bajada, controla el rango',
            'Flexiona un poco más los codos abajo',
            'Busca rango completo en la próxima',
          ],
        FormProfile.pull => const [
            'Tira un poco más arriba hasta cerrar escápulas',
            'Completa el final de la tracción en la siguiente',
            'Lleva los codos más atrás en el punto alto',
            'Aprieta un poco más la espalda arriba',
            'Un poco más de recorrido en el tirón',
            'Cierra bien arriba antes de bajar',
          ],
      };

  static List<String> _postureSpokenPool(FormProfile p, {bool verticalDip = false}) {
    if (p == FormProfile.pushupDip && verticalDip) {
      return const [
        'Estabiliza el tronco, evita balancearte al bajar',
        'Mantén los hombros firmes sin columpiarte',
        'Controla el torso en los fondos',
        'Aprieta abdomen para no balancear el cuerpo',
        'Baja y sube más estable en las paralelas',
        'Bloquea el tronco en el descenso',
      ];
    }
    return switch (p) {
      FormProfile.squat => const [
          'Sube el pecho, no te inclines tanto hacia delante',
          'Espalda más firme, mira al frente al subir',
          'Controla el torso para no caerte hacia las puntas',
          'Aprieta el abdomen y lidera la subida con el pecho',
          'Mantén el tronco más vertical al salir de abajo',
          'Abre el pecho y reparte el peso en todo el pie',
        ],
      FormProfile.deadlift => const [
          'Activa dorsales y mantén la espalda neutra',
          'Pega más la barra a las piernas y saca pecho',
          'Bloquea el core antes de despegar',
          'No dejes caer el pecho, espalda rígida',
          'Aprieta axilas y empuja el suelo con las piernas',
          'Mantén la columna neutra en toda la bisagra',
        ],
      FormProfile.curl => const [
          'Fija los codos al costado, no balancees el torso',
          'Codos quietos, deja que trabaje solo el bíceps',
          'Evita adelantar el codo al subir',
          'Bloquea el tronco y sube sin impulso',
          'Pega los codos a las costillas',
          'Controla el hombro, solo flexiona el antebrazo',
        ],
      FormProfile.pushupDip => const [
          'Aprieta el core, evita hundir la cadera',
          'Bloquea abdomen y glúteos para mantener línea recta',
          'Sube en bloque sin dejar caer la pelvis',
          'Tensión en el abdomen, cuerpo en tabla',
          'Corrige la cadera alineando hombros y tobillos',
          'Mantén el core firme de principio a fin',
        ],
      FormProfile.press => const [
          'Estabiliza la trayectoria recta de la barra',
          'Sube la barra en línea más vertical',
          'Controla las muñecas para evitar desvíos',
          'Mantén el recorrido firme sin irte hacia delante',
          'Alinea codos y muñecas al empujar',
          'Trayectoria más recta en la siguiente rep',
        ],
      FormProfile.pull => const [
          'Controla el impulso del torso al traccionar',
          'Tira con la espalda sin balancearte atrás',
          'Fija el tronco y deja trabajar al dorsal',
          'Evita columpiar la espalda al subir',
          'Aprieta el core para no tomar impulso',
          'Tracción limpia sin tirón lumbar',
        ],
    };
  }

  static List<String> _resolvedDepthPool(FormProfile p) => switch (p) {
        FormProfile.squat => const [
            '¡Eso es! Ahora sí rompiste paralelo',
            '¡Perfecto! Esa profundidad fue limpia',
            '¡Sí! Mucho mejor el rango en esta rep',
            '¡Clavada esa bajada, así sí!',
            '¡Gran corrección de profundidad!',
            '¡Brutal, ahora llegaste al punto exacto!',
          ],
        FormProfile.curl => const [
            '¡Eso es! Ahora sí completaste la flexión',
            '¡Mucho mejor ese pico de contracción!',
            '¡Sí! Rango completo de bíceps',
            '¡Gran corrección, contracción clavada!',
            '¡Perfecto recorrido ahora!',
            '¡Así sí, bíceps a tope!',
          ],
        _ => const [
            '¡Eso es! Ahora sí completaste el rango',
            '¡Mucho mejor esa profundidad, así sí!',
            '¡Gran corrección de recorrido!',
            '¡Clavada! Rango completo en esta rep',
            '¡Perfecto ajuste, mantén ese rango!',
            '¡Sí! Ahora llegaste al punto ideal',
          ],
      };

  static List<String> _resolvedPosturePool(FormProfile p) => switch (p) {
        FormProfile.squat => const [
            '¡Mucho mejor ese pecho arriba, así sí!',
            '¡Eso es! Torso súper firme en esta rep',
            '¡Gran corrección de espalda!',
            '¡Perfecta postura ahora, sigue así!',
            '¡Clavado ese equilibrio de tronco!',
            '¡Sí! Espalda sólida de principio a fin',
          ],
        FormProfile.curl => const [
            '¡Eso es! Codos súper fijos ahora',
            '¡Mucho mejor, cero balanceo en esta rep!',
            '¡Gran corrección, puro bíceps!',
            '¡Codos clavados, así sí!',
            '¡Perfecto control del tronco!',
            '¡Brutal aislamiento ahora!',
          ],
        _ => const [
            '¡Mucho mejor esa postura, así sí!',
            '¡Eso es! Gran corrección técnica',
            '¡Súper estable en esta repetición!',
            '¡Clavada la línea ahora, sigue así!',
            '¡Perfecto ajuste postural!',
            '¡Sí! Mucho más sólido ahora',
          ],
      };

  static String _goodDepthMessage(FormProfile p) => switch (p) {
        FormProfile.squat => '¡Profundidad perfecta! Sube explotando',
        FormProfile.deadlift => '¡Bisagra sólida! Empuja el suelo',
        FormProfile.press => '¡Rango completo! Empuja arriba',
        FormProfile.curl => '¡Contracción máxima! Baja controlado',
        FormProfile.pushupDip => '¡Buena profundidad! Empuja firme',
        FormProfile.pull => '¡Tracción completa! Controla el descenso',
      };

  static String _shallowWarning(FormProfile p) => switch (p) {
        FormProfile.squat => 'Baja un poco más para romper el paralelo',
        FormProfile.deadlift => 'Completa mejor la bisagra de cadera',
        FormProfile.press => 'Baja hasta 90° para rango completo',
        FormProfile.curl => 'Sube un poco más para completar la flexión',
        FormProfile.pushupDip => 'Baja más el pecho antes de subir',
        FormProfile.pull => 'Sube más hasta cerrar escápulas',
      };

  static String _postureIssueSummary(
    FormProfile p, {
    bool verticalDip = false,
  }) {
    if (p == FormProfile.pushupDip && verticalDip) {
      return 'Estabiliza el tronco y evita balancearte en los fondos';
    }
    return switch (p) {
      FormProfile.squat => 'Mantén el pecho más erguido en la subida',
      FormProfile.deadlift => 'Espalda neutra y barra pegada al cuerpo',
      FormProfile.curl => 'Codos fijos, evita balancear el torso',
      FormProfile.pushupDip => 'Mantén core bloqueado y cadera alineada',
      FormProfile.press => 'Estabiliza la trayectoria vertical de la barra',
      FormProfile.pull => 'Reduce el balanceo del torso al tirar',
    };
  }

  List<JointId> _requiredJointsForSide(bool left) {
    final sh = left ? JointId.leftShoulder : JointId.rightShoulder;
    final el = left ? JointId.leftElbow : JointId.rightElbow;
    final wr = left ? JointId.leftWrist : JointId.rightWrist;
    final hi = left ? JointId.leftHip : JointId.rightHip;
    final kn = left ? JointId.leftKnee : JointId.rightKnee;
    final an = left ? JointId.leftAnkle : JointId.rightAnkle;

    return switch (profile) {
      FormProfile.squat => [sh, hi, kn, an],
      FormProfile.deadlift => [sh, hi, kn],
      FormProfile.press || FormProfile.curl || FormProfile.pull => [sh, el, wr, hi],
      FormProfile.pushupDip => [sh, el, wr, hi],
    };
  }

  /// Profile-aware side selector with a `+10.0` completeness bonus for sides
  /// containing every required joint, plus 4-frame / `0.25` hysteresis so side
  /// tracking never flickers mid-rep.
  bool _preferLeftSide(Map<JointId, PosePoint> joints) {
    final leftReq = _requiredJointsForSide(true);
    final rightReq = _requiredJointsForSide(false);

    bool leftComplete = true;
    double leftScore = 0.0;
    for (final j in leftReq) {
      final pt = joints[j];
      if (pt == null) {
        leftComplete = false;
      } else {
        leftScore += pt.likelihood;
      }
    }
    if (leftComplete) leftScore += 10.0;
    if (profile == FormProfile.pushupDip && joints[JointId.leftAnkle] != null) {
      leftScore += joints[JointId.leftAnkle]!.likelihood * 0.5;
    }

    bool rightComplete = true;
    double rightScore = 0.0;
    for (final j in rightReq) {
      final pt = joints[j];
      if (pt == null) {
        rightComplete = false;
      } else {
        rightScore += pt.likelihood;
      }
    }
    if (rightComplete) rightScore += 10.0;
    if (profile == FormProfile.pushupDip && joints[JointId.rightAnkle] != null) {
      rightScore += joints[JointId.rightAnkle]!.likelihood * 0.5;
    }

    final currentComplete = _activeSideIsLeft ? leftComplete : rightComplete;
    final otherComplete = _activeSideIsLeft ? rightComplete : leftComplete;

    // Immediate fallback if active side lost a required joint while the other side is complete
    if (!currentComplete && otherComplete) {
      _activeSideIsLeft = !_activeSideIsLeft;
      _sideSwitchStreak = 0;
      return _activeSideIsLeft;
    }

    final currentScore = _activeSideIsLeft ? leftScore : rightScore;
    final otherScore = _activeSideIsLeft ? rightScore : leftScore;

    if (otherScore > currentScore + 0.25) {
      _sideSwitchStreak++;
      if (_sideSwitchStreak >= 4) {
        _activeSideIsLeft = !_activeSideIsLeft;
        _sideSwitchStreak = 0;
      }
    } else {
      _sideSwitchStreak = 0;
    }

    return _activeSideIsLeft;
  }

  int get currentFormScore {
    if (_repScores.isEmpty) {
      return _repHadPostureError ? 74 : 92;
    }
    final avg = _repScores.reduce((a, b) => a + b) / _repScores.length;
    return avg.round().clamp(0, 100);
  }

  double get averageVelocity {
    if (_repVelocities.isEmpty) return 0.0;
    final avg = _repVelocities.reduce((a, b) => a + b) / _repVelocities.length;
    return double.parse(avg.toStringAsFixed(2));
  }

  double? get recent3RepAvgMinAngle {
    if (_recentRepMinAngles.isEmpty) return null;
    final avg = _recentRepMinAngles.reduce((a, b) => a + b) /
        _recentRepMinAngles.length;
    return double.parse(avg.toStringAsFixed(1));
  }

  FormAnalysisSnapshot _buildSnapshot({
    required FormCue cue,
    required FormCue? spokenEvent,
    required Map<JointId, CueSeverity> jointStates,
    bool isFrontViewWarning = false,
  }) {
    final uniqueIssues = <String>[];
    for (final issue in _sessionIssues.reversed) {
      if (!uniqueIssues.contains(issue)) uniqueIssues.add(issue);
      if (uniqueIssues.length >= 4) break;
    }
    return FormAnalysisSnapshot(
      reps: _reps,
      formScore: currentFormScore,
      primaryAngle: _smoothPrimary,
      secondaryAngle: _smoothSecondary,
      minAngleReached: _sessionMinAngle < 179.0 ? _sessionMinAngle : _smoothPrimary,
      phase: _phase,
      cue: cue,
      spokenEvent: spokenEvent,
      currentVelocity: _currentVelocity,
      avgVelocity: averageVelocity,
      velocityLossPct: double.parse(_velocityLossPct.toStringAsFixed(1)),
      estimatedRir: _estimatedRir,
      barPath: List<Offset>.unmodifiable(_barPath),
      jointStates: Map<JointId, CueSeverity>.unmodifiable(jointStates),
      recentIssues: List<String>.unmodifiable(uniqueIssues.reversed),
      activeSideIsLeft: _activeSideIsLeft,
      lastRepMinAngle: _lastRepMinAngle,
      recent3RepAvgMinAngle: recent3RepAvgMinAngle,
      isFrontViewWarning: isFrontViewWarning,
    );
  }

  FormScanResult buildResult() {
    final score = currentFormScore;
    final verified = _reps >= 1 && score >= 85;
    final feedback = _sessionIssues.isEmpty
        ? 'Técnica limpia y estable (${profile.shortLabel}, $score/100)'
        : _mostFrequentIssue();
    return FormScanResult(
      reps: _reps,
      formScore: score,
      avgVelocity: averageVelocity,
      velocityLossPct: double.parse(_velocityLossPct.toStringAsFixed(1)),
      estimatedRir: _estimatedRir,
      verified: verified,
      feedback: feedback,
      profile: profile,
    );
  }

  String _mostFrequentIssue() {
    final counts = <String, int>{};
    for (final issue in _sessionIssues) {
      counts[issue] = (counts[issue] ?? 0) + 1;
    }
    String best = _sessionIssues.first;
    int maxC = 0;
    counts.forEach((k, v) {
      if (v > maxC) {
        maxC = v;
        best = k;
      }
    });
    return best;
  }
}

/// Generates realistic animated biomechanical poses in pure Dart for Desktop/Web
/// and interactive in-app form coaching demos across all 6 profiles (clean & flawed).
class SyntheticPoseGenerator {
  static PoseFrame generate({
    required FormProfile profile,
    required double elapsedSeconds,
    bool simulateFlaw = false,
  }) {
    final repPeriod = 2.4 + (elapsedSeconds * 0.03).clamp(0.0, 1.1);
    final phase = (elapsedSeconds / repPeriod) * 2.0 * math.pi;
    final depth = (1.0 - math.cos(phase)) * 0.5;
    final effectiveDepth = simulateFlaw ? depth * 0.62 : depth;
    final ts = (elapsedSeconds * 1000).round();

    switch (profile) {
      case FormProfile.squat:
        return _squatFrame(effectiveDepth, depth, simulateFlaw, ts);
      case FormProfile.deadlift:
        return _deadliftFrame(effectiveDepth, depth, simulateFlaw, ts);
      case FormProfile.press:
        return _pressFrame(effectiveDepth, depth, simulateFlaw, ts);
      case FormProfile.curl:
        return _curlFrame(effectiveDepth, depth, simulateFlaw, ts);
      case FormProfile.pushupDip:
        return _pushupFrame(effectiveDepth, depth, simulateFlaw, ts);
      case FormProfile.pull:
        return _pullFrame(effectiveDepth, depth, simulateFlaw, ts);
    }
  }

  static PoseFrame _squatFrame(double d, double rawDepth, bool flaw, int ts) {
    const ankleX = 0.52;
    const ankleY = 0.86;
    final depth = flaw ? d * 0.78 : d;
    final kneeX = 0.52 + 0.08 * depth;
    final kneeY = 0.66 + 0.02 * depth;
    final hipX = 0.50 - 0.14 * depth;
    final hipY = 0.48 + 0.18 * depth;
    final lean = (flaw ? 0.34 : 0.06) * rawDepth;
    final shoulderX = hipX + lean;
    final shoulderY = hipY - (flaw ? 0.21 : 0.24) + 0.04 * depth;
    return _mirrorSide(
      nose: PosePoint(shoulderX + 0.02, shoulderY - 0.08),
      shoulder: PosePoint(shoulderX, shoulderY),
      elbow: PosePoint(shoulderX - 0.04, shoulderY + 0.07),
      wrist: PosePoint(shoulderX + 0.02, shoulderY - 0.01),
      hip: PosePoint(hipX, hipY),
      knee: PosePoint(kneeX, kneeY),
      ankle: const PosePoint(ankleX, ankleY),
      ts: ts,
    );
  }

  static PoseFrame _deadliftFrame(double d, double rawDepth, bool flaw, int ts) {
    const ankleX = 0.52;
    const ankleY = 0.86;
    final kneeX = 0.52 + 0.04 * d;
    final kneeY = 0.66 + 0.02 * d;
    final hipX = 0.50 - 0.14 * d;
    final hipY = 0.48 + 0.08 * d;
    // In flaw mode: excessive horizontal back collapse (> 80° torso lean) + partial hinge
    final shoulderX = hipX + (flaw ? 0.27 * rawDepth : 0.17 * d);
    final shoulderY = hipY - 0.24 + (flaw ? 0.21 * rawDepth : 0.15 * d);
    return _mirrorSide(
      nose: PosePoint(shoulderX + 0.04, shoulderY - 0.06),
      shoulder: PosePoint(shoulderX, shoulderY),
      elbow: PosePoint(shoulderX, shoulderY + 0.13),
      wrist: PosePoint(shoulderX + 0.01, shoulderY + 0.25),
      hip: PosePoint(hipX, hipY),
      knee: PosePoint(kneeX, kneeY),
      ankle: const PosePoint(ankleX, ankleY),
      ts: ts,
    );
  }

  static PoseFrame _pressFrame(double d, double rawDepth, bool flaw, int ts) {
    const hipX = 0.48;
    const hipY = 0.58;
    const shoulderX = 0.48;
    const shoulderY = 0.36;
    final elbowX = 0.50 + 0.10 * d;
    final elbowY = 0.24 + 0.14 * d;
    // In flaw mode: pronounced forward bar drift (> 0.15) + shallow elbow lockout
    final wristDrift = flaw ? 0.16 * math.sin(rawDepth * math.pi) : 0.0;
    final wristX = 0.50 + wristDrift;
    final wristY = 0.11 + 0.16 * d;
    return _mirrorSide(
      nose: const PosePoint(0.49, 0.27),
      shoulder: const PosePoint(shoulderX, shoulderY),
      elbow: PosePoint(elbowX, elbowY),
      wrist: PosePoint(wristX, wristY),
      hip: const PosePoint(hipX, hipY),
      knee: const PosePoint(0.50, 0.74),
      ankle: const PosePoint(0.50, 0.88),
      ts: ts,
    );
  }

  static PoseFrame _curlFrame(double d, double rawDepth, bool flaw, int ts) {
    const shoulderX = 0.46;
    const shoulderY = 0.32;
    // In flaw mode: heavy elbow swing (> 50% of torso height) + partial flexion (~92°)
    final elbowSwing = flaw ? 0.13 * rawDepth : 0.01 * d;
    final elbowX = shoulderX + elbowSwing;
    final elbowY = 0.47 - 0.02 * d;
    // Measure forearm angle directly relative to the upper-arm vector so elbow
    // swing does not distort the intended elbow flexion angle.
    final elbowAngleRad = (165.0 - 118.0 * d) * math.pi / 180.0;
    final toShoulder = math.atan2(shoulderY - elbowY, shoulderX - elbowX);
    final toWrist = toShoulder + elbowAngleRad;
    const forearm = 0.14;
    final wristX = elbowX + forearm * math.cos(toWrist);
    final wristY = elbowY + forearm * math.sin(toWrist);
    return _mirrorSide(
      nose: const PosePoint(0.48, 0.22),
      shoulder: const PosePoint(shoulderX, shoulderY),
      elbow: PosePoint(elbowX, elbowY),
      wrist: PosePoint(wristX, wristY),
      hip: const PosePoint(0.46, 0.56),
      knee: const PosePoint(0.47, 0.72),
      ankle: const PosePoint(0.47, 0.88),
      ts: ts,
    );
  }

  static PoseFrame _pushupFrame(double d, double rawDepth, bool flaw, int ts) {
    const ankleX = 0.20;
    const ankleY = 0.76;
    final hipSag = flaw ? 0.14 * (0.5 + 0.5 * rawDepth) : 0.0;
    const hipX = 0.46;
    final hipY = 0.62 + 0.07 * d + hipSag;
    const shoulderX = 0.70;
    final shoulderY = 0.48 + 0.14 * d;
    final elbowX = 0.705 - 0.11 * d;
    final elbowY = 0.625 + 0.045 * d;
    const wristX = 0.71;
    const wristY = 0.77;
    return _mirrorSide(
      nose: PosePoint(shoulderX + 0.08, shoulderY - 0.03),
      shoulder: PosePoint(shoulderX, shoulderY),
      elbow: PosePoint(elbowX, elbowY),
      wrist: const PosePoint(wristX, wristY),
      hip: PosePoint(hipX, hipY),
      knee: PosePoint(0.33, 0.69 + hipSag * 0.4),
      ankle: const PosePoint(ankleX, ankleY),
      ts: ts,
    );
  }

  static PoseFrame _pullFrame(double d, double rawDepth, bool flaw, int ts) {
    // In flaw mode: torso swing heave (~34° range > 18°) + shallow pull range (~92°)
    final shoulderX = 0.48 + (flaw ? 0.15 * rawDepth : 0.0);
    final shoulderY = 0.44 - 0.13 * d;
    final wristX = 0.50 + (flaw ? 0.08 * rawDepth : 0.0);
    const wristY = 0.16;
    final elbowX = shoulderX + 0.015 + 0.12 * d;
    final elbowY = 0.30 + 0.06 * d;
    return _mirrorSide(
      nose: PosePoint(shoulderX + 0.01, shoulderY - 0.08),
      shoulder: PosePoint(shoulderX, shoulderY),
      elbow: PosePoint(elbowX, elbowY),
      wrist: PosePoint(wristX, wristY),
      hip: PosePoint(0.48, shoulderY + 0.22),
      knee: PosePoint(0.49, shoulderY + 0.37),
      ankle: PosePoint(0.49, (shoulderY + 0.50).clamp(0.0, 0.94)),
      ts: ts,
    );
  }

  static PoseFrame _mirrorSide({
    required PosePoint nose,
    required PosePoint shoulder,
    required PosePoint elbow,
    required PosePoint wrist,
    required PosePoint hip,
    required PosePoint knee,
    required PosePoint ankle,
    required int ts,
  }) {
    PosePoint shift(PosePoint p) => PosePoint(
          (p.x - 0.025).clamp(0.04, 0.96),
          (p.y + 0.01).clamp(0.04, 0.96),
          likelihood: 0.75,
        );
    return PoseFrame(
      timestampMs: ts,
      joints: {
        JointId.nose: nose,
        JointId.leftShoulder: shoulder,
        JointId.rightShoulder: shift(shoulder),
        JointId.leftElbow: elbow,
        JointId.rightElbow: shift(elbow),
        JointId.leftWrist: wrist,
        JointId.rightWrist: shift(wrist),
        JointId.leftHip: hip,
        JointId.rightHip: shift(hip),
        JointId.leftKnee: knee,
        JointId.rightKnee: shift(knee),
        JointId.leftAnkle: ankle,
        JointId.rightAnkle: shift(ankle),
      },
    );
  }
}
