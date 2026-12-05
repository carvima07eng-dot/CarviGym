import 'dart:math' as math;
import 'dart:ui';

import 'pose_geometry.dart';

export 'pose_geometry.dart';

/// Supported biomechanical exercise profiles for real-time form analysis (v4.0 — 11 profiles).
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
  ),
  legExtension(
    label: 'Extensión de Cuádriceps',
    shortLabel: 'Ext. cuádriceps',
    cameraTip: 'Coloca el móvil de perfil a la máquina para ver cadera, rodilla y tobillo.',
  ),
  legCurl(
    label: 'Curl Femoral',
    shortLabel: 'Curl femoral',
    cameraTip: 'Grábate de perfil mostrando cadera, rodilla y recorrido completo del tobillo.',
  ),
  hipThrust(
    label: 'Hip Thrust / Glúteo',
    shortLabel: 'Hip thrust',
    cameraTip: 'Enfoca de lado para ver hombro, cadera, rodilla y bloqueo pélvico arriba.',
  ),
  lateralRaise(
    label: 'Elevaciones Laterales',
    shortLabel: 'Elev. laterales',
    cameraTip: 'Coloca el móvil de frente a ~2 m para medir abducción y simetría de brazos.',
  ),
  plankCore(
    label: 'Plancha / Core',
    shortLabel: 'Plancha',
    cameraTip: 'Coloca el móvil bajo y de perfil para controlar alineación hombro-cadera-tobillo.',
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
  /// *decreases* the primary joint angle (`curl`, `pull`, `legCurl`).
  bool get concentricDecreasesAngle =>
      this == FormProfile.curl ||
      this == FormProfile.pull ||
      this == FormProfile.legCurl;

  /// True for movements that start flexed/lowered and whose active concentric
  /// phase *increases* the primary joint angle (`legExtension`, `hipThrust`, `lateralRaise`).
  bool get concentricIncreasesAngle =>
      this == FormProfile.legExtension ||
      this == FormProfile.hipThrust ||
      this == FormProfile.lateralRaise;

  /// True for static isometric holds (`plankCore`).
  bool get isIsometric => this == FormProfile.plankCore;

  /// True for predominantly sagittal-plane exercises where a straight-on
  /// front-facing camera view cannot accurately measure joint flexion angles.
  bool get isSagittalProfile =>
      this == FormProfile.squat ||
      this == FormProfile.deadlift ||
      this == FormProfile.curl ||
      this == FormProfile.pushupDip ||
      this == FormProfile.legExtension ||
      this == FormProfile.legCurl ||
      this == FormProfile.hipThrust ||
      this == FormProfile.plankCore;

  /// True for hinge/arc/non-vertical profiles where 2D isotropic displacement
  /// `hypot(dx, dy)` represents true bar/limb travel better than Y-only.
  bool get uses2DVelocityDisplacement =>
      this == FormProfile.deadlift ||
      this == FormProfile.curl ||
      this == FormProfile.pull ||
      this == FormProfile.legExtension ||
      this == FormProfile.legCurl ||
      this == FormProfile.hipThrust ||
      this == FormProfile.lateralRaise;

  /// Profile-specific Minimum Velocity Threshold (MVT, m/s) at 1RM / RIR 0.
  double get mvt => switch (this) {
        FormProfile.squat => 0.30,
        FormProfile.deadlift => 0.20,
        FormProfile.press => 0.20,
        FormProfile.curl => 0.25,
        FormProfile.pushupDip => 0.22,
        FormProfile.pull => 0.26,
        FormProfile.legExtension => 0.25,
        FormProfile.legCurl => 0.25,
        FormProfile.hipThrust => 0.24,
        FormProfile.lateralRaise => 0.26,
        FormProfile.plankCore => 0.0,
      };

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

    // 1. Specific lower-body isolation & posterior-chain profiles FIRST
    if (n.contains('leg extension') ||
        n.contains('quad extension') ||
        n.contains('extensiones de cuadriceps') ||
        n.contains('extension de cuadriceps') ||
        n.contains('extensiones cuadriceps') ||
        n.contains('extension cuadriceps') ||
        n.contains('extensiones de pierna') ||
        n.contains('extension de pierna') ||
        n.contains('extension pierna')) {
      return FormProfile.legExtension;
    }

    if (n.contains('leg curl') ||
        n.contains('curl femoral') ||
        n.contains('curl de femoral') ||
        n.contains('curl isquiotibial') ||
        n.contains('curl de isquiotibial') ||
        n.contains('femoral tumbado') ||
        n.contains('femoral sentado') ||
        n.contains('maquina femoral') ||
        n.contains('maquina de femoral')) {
      return FormProfile.legCurl;
    }

    if (n.contains('hip thrust') ||
        n.contains('hip-thrust') ||
        n.contains('hipthrust') ||
        n.contains('puente de gluteo') ||
        n.contains('puente gluteo') ||
        n.contains('puente de cadera') ||
        n.contains('puente pelvico') ||
        n.contains('glute bridge') ||
        n.contains('elevacion de cadera') ||
        n == 'puente' ||
        n.startsWith('puente ')) {
      return FormProfile.hipThrust;
    }

    // 2. Shoulder abduction / rear-delt raises BEFORE generic hombro/press
    if (n.contains('elevaciones laterales') ||
        n.contains('elevacion lateral') ||
        n.contains('lateral raise') ||
        n.contains('vuelos laterales') ||
        n.contains('vuelo lateral') ||
        n.contains('pajaros') ||
        n.contains('pajaro') ||
        n.contains('rear delt') ||
        n.contains('reverse fly')) {
      return FormProfile.lateralRaise;
    }

    // 3. Isometric core holds
    if (n.contains('plancha') ||
        n.contains('plank') ||
        n.contains('hollow') ||
        n.contains('ab wheel') ||
        n.contains('rueda abdominal') ||
        n.contains('dead bug')) {
      return FormProfile.plankCore;
    }

    // 4. Lower-body compound (Leg Press / Squat / Lunge)
    if (n.contains('leg press') ||
        n.contains('prensa') ||
        n.contains('sentadilla') ||
        n.contains('squat') ||
        n.contains('zancada') ||
        n.contains('lunge') ||
        n.contains('hack') ||
        n.contains('bulgara')) {
      return FormProfile.squat;
    }

    // 5. Hip hinge / Deadlift
    if (n.contains('peso muerto') ||
        n.contains('deadlift') ||
        n.contains('rumano') ||
        n.contains('buenos dias') ||
        n.contains('good morning')) {
      return FormProfile.deadlift;
    }

    // 6. Pushups & Dips
    if (n.contains('flexion') ||
        n.contains('pushup') ||
        n.contains('push-up') ||
        n.contains('push up') ||
        n.contains('fondo') ||
        n.contains('dip')) {
      return FormProfile.pushupDip;
    }

    // 7. Upper-body Curl
    if (n.contains('curl') ||
        n.contains('bicep') ||
        n.contains('martillo') ||
        n.contains('hammer') ||
        n.contains('predicador')) {
      return FormProfile.curl;
    }

    // 8. Pulls & Rows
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

    // 9. Presses & Triceps extensions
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
        return FormProfile.squat;
      case 'GLUTES':
        return FormProfile.hipThrust;
      case 'HAMSTRINGS':
        return FormProfile.deadlift;
      case 'BICEPS':
        return FormProfile.curl;
      case 'BACK':
      case 'LATS':
      case 'TRAPS':
        return FormProfile.pull;
      case 'ABS':
      case 'CORE':
      case 'OBLIQUES':
        return FormProfile.plankCore;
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

/// Velocity-annotated normalized sample along the bar/limb trajectory.
class PathSample {
  final Offset normPos;

  /// Normalized instantaneous movement speed (`0.0` grinding .. `1.0` explosive).
  final double speedNorm;
  final RepPhase phase;
  final int repIndex;

  const PathSample({
    required this.normPos,
    required this.speedNorm,
    required this.phase,
    required this.repIndex,
  });
}

/// Complete biomechanical telemetry record for a single completed repetition (or isometric hold block).
class RepReport {
  final int repNumber;
  final int score;
  final double minAngle;
  final double eccentricSec;
  final double pauseSec;
  final double concentricSec;
  final double velocityMs;
  final double? symmetryPct;
  final List<String> flags;

  const RepReport({
    required this.repNumber,
    required this.score,
    required this.minAngle,
    required this.eccentricSec,
    required this.pauseSec,
    required this.concentricSec,
    required this.velocityMs,
    this.symmetryPct,
    this.flags = const [],
  });
}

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

  /// Minimum (or peak for rising profiles) primary angle reached during the most recently completed rep.
  final double? lastRepMinAngle;

  /// Average target extreme angle across the last 3 completed reps.
  final double? recent3RepAvgMinAngle;

  /// True when the athlete appears straight-on to the camera during a sagittal exercise.
  final bool isFrontViewWarning;

  /// Smoothed landmark coordinates in lockstep with angle math & bar-path rendering.
  final Map<JointId, PosePoint> smoothedJoints;

  /// Velocity-colored bar-path samples for the active ribbon.
  final List<PathSample> pathSamples;

  /// Frozen trajectory from Rep 1 used as a subtle ghost reference overlay on Reps 2..N.
  final List<PathSample> rep1GhostPath;

  /// Normalized X anchor where the current rep started (for vertical plumb reference line).
  final double? repStartAnchorNormX;

  /// Live tempo telemetry (seconds).
  final double currentPhaseElapsedSec;
  final double? lastEccentricSec;
  final double? lastPauseSec;
  final double? lastConcentricSec;
  final double? avgEccentricSec;
  final double? avgConcentricSec;

  /// Real-time bilateral L/R symmetry when both sides have likelihood >= 0.65 (`0..100`).
  final double? liveSymmetryPct;

  /// Signed L/R balance bias (`-1.0` left bias .. `0.0` balanced .. `+1.0` right bias).
  final double symmetryBias;

  /// Per-rep biomechanical breakdown recorded so far in the current set.
  final List<RepReport> repHistory;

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
    this.smoothedJoints = const {},
    this.pathSamples = const [],
    this.rep1GhostPath = const [],
    this.repStartAnchorNormX,
    this.currentPhaseElapsedSec = 0.0,
    this.lastEccentricSec,
    this.lastPauseSec,
    this.lastConcentricSec,
    this.avgEccentricSec,
    this.avgConcentricSec,
    this.liveSymmetryPct,
    this.symmetryBias = 0.0,
    this.repHistory = const [],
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

  /// Anti-cheat flag: true whenever synthetic/demo frames contributed to this set.
  /// Simulated sets NEVER qualify as verified (`verified == false`).
  final bool isSimulated;

  /// Per-rep biomechanical breakdown for the Post-Set Pro Form Report Card.
  final List<RepReport> repHistory;

  const FormScanResult({
    required this.reps,
    required this.formScore,
    required this.avgVelocity,
    required this.velocityLossPct,
    required this.estimatedRir,
    required bool verified,
    required this.feedback,
    required this.profile,
    this.isSimulated = false,
    this.repHistory = const [],
  }) : verified = verified && !isSimulated;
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

/// Real-time biomechanical engine (v4.0): computes isotropic smoothed joint
/// angles across 11 kinematic profiles, debounced posture diagnostics,
/// mid-rep side-switch lock, spatial ROM unracking gates, velocity-colored bar
/// paths with Rep 1 ghost, bilateral L/R symmetry, MVT-calibrated VBT & live
/// tempo telemetry, pause compensation, and anti-repetition Spanish coaching.
class FormAnalyzer {
  static const int _minRepDurationMs = 550;
  static const int _maxActiveRepDurationMs = 12000;
  static const int _restAutoResetMs = 25000;
  static const int _phaseBoundaryFrames = 2;
  static const int _plankBlockMs = 2500;
  static const double _minSpatialRomRatio = 0.14;
  static const double _bilateralMinLikelihood = 0.65;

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

  // Profile-aware side selection with mid-rep lock & 4-frame / 0.25 hysteresis
  bool _activeSideIsLeft = true;
  int _sideSwitchStreak = 0;
  int _activeSideMissingFrames = 0;

  // Phase boundary confirmation streaks (>= 2 consecutive frames)
  int _startCrossFrames = 0;
  double? _startCrossFirstAngle;
  int _bottomCrossFrames = 0;
  int _turnaroundCrossFrames = 0;
  int _topCrossFrames = 0;
  int _abortCrossFrames = 0;

  // Per-rep tracking (all geometric trackers stored in isotropic units)
  int _lastFrameTsMs = 0;
  int _lastRepCompletedMs = 0;
  int _phaseEnteredMs = 0;
  bool _waitingForNewSet = false;
  bool _repStartedFromFloor = false;
  double _repMinAngle = 180.0;
  double _repMaxAngle = 0.0;
  double _sessionExtremeAngle = 180.0;
  bool _hasSessionExtreme = false;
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
  double _repMaxDisplacementIso = 0.0;
  double? _repStartAnchorNormX;
  int _repStartTimeMs = 0;
  int _repBottomTimeMs = 0;
  int _repPauseStartMs = 0;
  int _repLastBottomHoldMs = 0;
  int _repConcentricStartMs = 0;
  int _plankBlockStartMs = 0;
  PosePoint? _lastReadyTrackedIso;
  bool _repHadDepthWarning = false;
  bool _repHadPostureError = false;
  bool _repHadFastEccentric = false;
  bool _repIsHorizontalPress = false;
  bool _repIsVerticalDip = false;

  // Instantaneous path speed & Rep 1 ghost tracking
  PosePoint? _prevTrackedIso;
  int _prevTrackedTsMs = 0;
  double _smoothPathSpeedNorm = 0.6;
  final List<PathSample> _pathSamples = [];
  final List<PathSample> _rep1ActivePath = [];
  List<PathSample> _rep1GhostPath = const [];

  // Live & average tempo telemetry
  double? _lastEccentricSec;
  double? _lastPauseSec;
  double? _lastConcentricSec;
  final List<double> _repEccentricSecs = [];
  final List<double> _repConcentricSecs = [];

  // Bilateral L/R symmetry telemetry
  double? _liveSymmetryPct;
  double _symmetryBias = 0.0;
  double _repSymmetrySum = 0.0;
  int _repSymmetryCount = 0;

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
  final List<RepReport> _repHistory = [];
  Map<JointId, PosePoint> _lastSmoothedJoints = const {};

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

  bool get _exerciseLooksLikeDip {
    final n = FormProfile._stripAccents(exerciseName ?? '');
    return n.contains('fondo') || n.contains('dip');
  }

  /// Shifts internal timing anchors forward by [pauseDurationMs] when the user
  /// pauses & resumes the scanner so pauses >25s never silently wipe reps or
  /// trigger false active-rep timeouts.
  void adjustForPause(int pauseDurationMs) {
    if (pauseDurationMs <= 0) return;
    if (_lastFrameTsMs > 0) _lastFrameTsMs += pauseDurationMs;
    if (_lastRepCompletedMs > 0) _lastRepCompletedMs += pauseDurationMs;
    if (_repStartTimeMs > 0) _repStartTimeMs += pauseDurationMs;
    if (_repBottomTimeMs > 0) _repBottomTimeMs += pauseDurationMs;
    if (_repPauseStartMs > 0) _repPauseStartMs += pauseDurationMs;
    if (_repLastBottomHoldMs > 0) _repLastBottomHoldMs += pauseDurationMs;
    if (_repConcentricStartMs > 0) _repConcentricStartMs += pauseDurationMs;
    if (_phaseEnteredMs > 0) _phaseEnteredMs += pauseDurationMs;
    if (_plankBlockStartMs > 0) _plankBlockStartMs += pauseDurationMs;
    if (_prevTrackedTsMs > 0) _prevTrackedTsMs += pauseDurationMs;
    if (_cueLastSpokenMs.isNotEmpty) {
      for (final k in List<String>.from(_cueLastSpokenMs.keys)) {
        _cueLastSpokenMs[k] = _cueLastSpokenMs[k]! + pauseDurationMs;
      }
    }
    _waitingForNewSet = false;
  }

  /// Fully resets session & set state (reps, scores, cues, smoothers, bar path).
  void reset() {
    _smoother.reset();
    _reps = 0;
    _phase = RepPhase.ready;
    _smoothPrimary = profile.concentricIncreasesAngle ? 85.0 : 170.0;
    _smoothSecondary = 10.0;
    _hasSmoothed = false;
    _lastAngleDir = 0;
    _activeSideIsLeft = true;
    _sideSwitchStreak = 0;
    _activeSideMissingFrames = 0;
    _lastFrameTsMs = 0;
    _lastRepCompletedMs = 0;
    _phaseEnteredMs = 0;
    _waitingForNewSet = false;
    _sessionExtremeAngle = profile.concentricIncreasesAngle ? 0.0 : 180.0;
    _hasSessionExtreme = false;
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
    _repHistory.clear();
    _pathSamples.clear();
    _rep1ActivePath.clear();
    _rep1GhostPath = const [];
    _prevTrackedIso = null;
    _prevTrackedTsMs = 0;
    _smoothPathSpeedNorm = 0.6;
    _lastEccentricSec = null;
    _lastPauseSec = null;
    _lastConcentricSec = null;
    _repEccentricSecs.clear();
    _repConcentricSecs.clear();
    _liveSymmetryPct = null;
    _symmetryBias = 0.0;
    _lastSmoothedJoints = const {};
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
    _activeSideMissingFrames = 0;
    _prevTrackedIso = null;
    _prevTrackedTsMs = 0;
    _lastReadyTrackedIso = null;
    _liveSymmetryPct = null;
    _symmetryBias = 0.0;
    _lastSmoothedJoints = const {};
    _resetRepTrackers();
    _resetBoundaryCounters();
    _pathSamples.clear();
    if (_reps == 0) {
      _rep1ActivePath.clear();
    }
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
    _sessionExtremeAngle = profile.concentricIncreasesAngle ? 0.0 : 180.0;
    _hasSessionExtreme = false;
    _lastRepMinAngle = null;
    _recentRepMinAngles.clear();
    _repScores.clear();
    _repVelocities.clear();
    _sessionIssues.clear();
    _repHistory.clear();
    _pathSamples.clear();
    _rep1ActivePath.clear();
    _rep1GhostPath = const [];
    _repEccentricSecs.clear();
    _repConcentricSecs.clear();
    _lastEccentricSec = null;
    _lastPauseSec = null;
    _lastConcentricSec = null;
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
    _startCrossFirstAngle = null;
    _bottomCrossFrames = 0;
    _turnaroundCrossFrames = 0;
    _topCrossFrames = 0;
    _abortCrossFrames = 0;
  }

  void _resetRepTrackers() {
    if (_reps == 0) {
      _rep1ActivePath.clear();
    }
    _repStartedFromFloor = false;
    _repMinAngle = 180.0;
    _repMaxAngle = 0.0;
    _repMaxSecondary = 0.0;
    _repMinTorsoLean = 180.0;
    _repMaxTorsoLean = 0.0;
    _repMinDriftX = 1.0;
    _repMaxDriftX = 0.0;
    _repStartXIso = 0.5;
    _repStartYIso = 0.5;
    _repBottomXIso = 0.5;
    _repBottomYIso = 0.5;
    _repMaxDisplacementIso = 0.0;
    _repStartAnchorNormX = null;
    _repStartTimeMs = 0;
    _repBottomTimeMs = 0;
    _repPauseStartMs = 0;
    _repLastBottomHoldMs = 0;
    _repConcentricStartMs = 0;
    _plankBlockStartMs = 0;
    _repHadDepthWarning = false;
    _repHadPostureError = false;
    _repHadFastEccentric = false;
    _repIsHorizontalPress = _exerciseLooksLikeBenchPress;
    _repIsVerticalDip = _exerciseLooksLikeDip;
    _postureSpokenThisRep = false;
    _shallowSpokenThisRep = false;
    _repSymmetrySum = 0.0;
    _repSymmetryCount = 0;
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

  /// Computes real-time bilateral L/R symmetry when both sides are cleanly visible
  /// (`likelihood >= 0.65`). Returns `(symmetryPct, bias)` or `(null, 0.0)`.
  (double?, double) _computeBilateralSymmetry(
    Map<JointId, PosePoint> smoothed,
    PosePoint Function(PosePoint) iso,
  ) {
    bool ok(PosePoint? p) => p != null && p.likelihood >= _bilateralMinLikelihood;

    double? leftAngle;
    double? rightAngle;

    switch (profile) {
      case FormProfile.squat:
      case FormProfile.legExtension:
      case FormProfile.legCurl:
        final lH = smoothed[JointId.leftHip];
        final lK = smoothed[JointId.leftKnee];
        final lA = smoothed[JointId.leftAnkle];
        final rH = smoothed[JointId.rightHip];
        final rK = smoothed[JointId.rightKnee];
        final rA = smoothed[JointId.rightAnkle];
        if (ok(lH) && ok(lK) && ok(lA) && ok(rH) && ok(rK) && ok(rA)) {
          leftAngle = angleDegrees(iso(lH!), iso(lK!), iso(lA!));
          rightAngle = angleDegrees(iso(rH!), iso(rK!), iso(rA!));
        }
      case FormProfile.deadlift:
      case FormProfile.hipThrust:
      case FormProfile.plankCore:
        final lS = smoothed[JointId.leftShoulder];
        final lH = smoothed[JointId.leftHip];
        final lK = smoothed[JointId.leftKnee];
        final rS = smoothed[JointId.rightShoulder];
        final rH = smoothed[JointId.rightHip];
        final rK = smoothed[JointId.rightKnee];
        if (ok(lS) && ok(lH) && ok(lK) && ok(rS) && ok(rH) && ok(rK)) {
          leftAngle = angleDegrees(iso(lS!), iso(lH!), iso(lK!));
          rightAngle = angleDegrees(iso(rS!), iso(rH!), iso(rK!));
        }
      case FormProfile.press:
      case FormProfile.curl:
      case FormProfile.pushupDip:
      case FormProfile.pull:
        final lS = smoothed[JointId.leftShoulder];
        final lE = smoothed[JointId.leftElbow];
        final lW = smoothed[JointId.leftWrist];
        final rS = smoothed[JointId.rightShoulder];
        final rE = smoothed[JointId.rightElbow];
        final rW = smoothed[JointId.rightWrist];
        if (ok(lS) && ok(lE) && ok(lW) && ok(rS) && ok(rE) && ok(rW)) {
          leftAngle = angleDegrees(iso(lS!), iso(lE!), iso(lW!));
          rightAngle = angleDegrees(iso(rS!), iso(rE!), iso(rW!));
        }
      case FormProfile.lateralRaise:
        final lH = smoothed[JointId.leftHip];
        final lS = smoothed[JointId.leftShoulder];
        final lE = smoothed[JointId.leftElbow];
        final rH = smoothed[JointId.rightHip];
        final rS = smoothed[JointId.rightShoulder];
        final rE = smoothed[JointId.rightElbow];
        if (ok(lH) && ok(lS) && ok(lE) && ok(rH) && ok(rS) && ok(rE)) {
          leftAngle = angleDegrees(iso(lH!), iso(lS!), iso(lE!));
          rightAngle = angleDegrees(iso(rH!), iso(rS!), iso(rE!));
        }
    }

    if (leftAngle == null || rightAngle == null) {
      return (null, 0.0);
    }
    final diffDeg = rightAngle - leftAngle;
    final symPct = (100.0 - diffDeg.abs() * 1.8).clamp(0.0, 100.0);
    final bias = (diffDeg / 30.0).clamp(-1.0, 1.0);
    return (double.parse(symPct.toStringAsFixed(1)), double.parse(bias.toStringAsFixed(2)));
  }

  FormAnalysisSnapshot processFrame(PoseFrame frame) {
    // 1. Velocity-adaptive landmark smoothing (resets joints missing > 300ms)
    final smoothedJoints = _smoother.smooth(
      rawJoints: frame.joints,
      timestampMs: frame.timestampMs,
      imageWidth: frame.imageWidth,
      imageHeight: frame.imageHeight,
    );
    _lastSmoothedJoints = Map<JointId, PosePoint>.unmodifiable(smoothedJoints);

    // 2. Profile-aware side selection with mid-rep side-switch lock & hysteresis
    final prevSide = _activeSideIsLeft;
    final useLeft = _preferLeftSide(smoothedJoints);
    final switchedMidRep = prevSide != useLeft && _phase != RepPhase.ready;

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
      _liveSymmetryPct = null;
      _symmetryBias = 0.0;
      const framingCue = FormCue(
        'Aléjate un paso para encuadrar el cuerpo completo',
        CueSeverity.warn,
        cueKey: 'framing',
      );
      return _buildSnapshot(
        cue: framingCue,
        spokenEvent: null,
        jointStates: const {},
        timestampMs: frame.timestampMs,
      );
    }

    // 3. Project all landmarks into orientation-invariant isotropic space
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

    // Compute bilateral L/R symmetry
    final sym = _computeBilateralSymmetry(smoothedJoints, iso);
    _liveSymmetryPct = sym.$1;
    _symmetryBias = sym.$2;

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
    bool isVerticalDipFrame = _exerciseLooksLikeDip;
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
            timestampMs: frame.timestampMs,
          );
        }
        rawPrimary = angleDegrees(hip, knee, ankle);
        rawSecondary = torsoLeanIso;
        // Aligned barbell/shoulder anchor: bar-path, VBT, and drift all track shoulder/bar zone!
        trackedRaw = shoulderRaw;
        trackedIso = shoulder;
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
            timestampMs: frame.timestampMs,
          );
        }
        rawPrimary = angleDegrees(shoulder, hip, knee);
        rawSecondary = torsoLeanIso;
        // Stable hip anchor consistent with drift (immune to wrist dropout)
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
            timestampMs: frame.timestampMs,
          );
        }
        rawPrimary = angleDegrees(shoulder, elbow, wrist);
        rawSecondary = (wrist.x - shoulder.x).abs() / torsoHeightIso * 100.0;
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
            timestampMs: frame.timestampMs,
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
            timestampMs: frame.timestampMs,
          );
        }
        rawPrimary = angleDegrees(shoulder, elbow, wrist);
        // Chest-leaning dips (~48-55° forward lean) are detected via exercise name OR
        // vertical hanging legs/thighs (hip clearly above ankle or knee) rather than brittle torsoLean <= 45°!
        final legsHangVertically = shoulder.y < hip.y &&
            ((ankle != null &&
                    (ankle.y - hip.y) > (ankle.x - hip.x).abs() * 1.15 &&
                    (ankle.y - hip.y) > torsoHeightIso * 0.45) ||
                (knee != null &&
                    (knee.y - hip.y) > (knee.x - hip.x).abs() * 1.15 &&
                    (knee.y - hip.y) > torsoHeightIso * 0.35));
        isVerticalDipFrame =
            _exerciseLooksLikeDip || torsoLeanIso <= 48.0 || legsHangVertically;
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
            timestampMs: frame.timestampMs,
          );
        }
        rawPrimary = angleDegrees(shoulder, elbow, wrist);
        rawSecondary = torsoLeanIso;
        trackedRaw = elbowRaw;
        trackedIso = elbow;
        driftXIso = shoulder.x;

      case FormProfile.legExtension:
        if (knee == null || ankle == null || ankleRaw == null) {
          return _buildSnapshot(
            cue: const FormCue(
              'Enfoca de perfil cadera, rodilla y tobillo',
              CueSeverity.warn,
              cueKey: 'framing_leg_ext',
            ),
            spokenEvent: null,
            jointStates: const {},
            isFrontViewWarning: isFrontView,
            timestampMs: frame.timestampMs,
          );
        }
        rawPrimary = angleDegrees(hip, knee, ankle);
        rawSecondary = torsoLeanIso;
        trackedRaw = ankleRaw;
        trackedIso = ankle;
        driftXIso = hip.x;

      case FormProfile.legCurl:
        if (knee == null || ankle == null || ankleRaw == null) {
          return _buildSnapshot(
            cue: const FormCue(
              'Enfoca de perfil cadera, rodilla y tobillo',
              CueSeverity.warn,
              cueKey: 'framing_leg_curl',
            ),
            spokenEvent: null,
            jointStates: const {},
            isFrontViewWarning: isFrontView,
            timestampMs: frame.timestampMs,
          );
        }
        rawPrimary = angleDegrees(hip, knee, ankle);
        rawSecondary = torsoLeanIso;
        trackedRaw = ankleRaw;
        trackedIso = ankle;
        driftXIso = hip.x;

      case FormProfile.hipThrust:
        if (knee == null) {
          return _buildSnapshot(
            cue: const FormCue(
              'Enfoca hombro, cadera y rodilla de perfil',
              CueSeverity.warn,
              cueKey: 'framing_hip_thrust',
            ),
            spokenEvent: null,
            jointStates: const {},
            isFrontViewWarning: isFrontView,
            timestampMs: frame.timestampMs,
          );
        }
        rawPrimary = angleDegrees(shoulder, hip, knee);
        rawSecondary = ankle != null ? angleDegrees(hip, knee, ankle) : 90.0;
        trackedRaw = hipRaw;
        trackedIso = hip;
        driftXIso = shoulder.x;

      case FormProfile.lateralRaise:
        if (elbow == null || wrist == null || wristRaw == null) {
          return _buildSnapshot(
            cue: const FormCue(
              'Enfoca tronco y brazos completos de frente',
              CueSeverity.warn,
              cueKey: 'framing_lateral_raise',
            ),
            spokenEvent: null,
            jointStates: const {},
            timestampMs: frame.timestampMs,
          );
        }
        rawPrimary = angleDegrees(hip, shoulder, elbow);
        rawSecondary = torsoLeanIso;
        trackedRaw = wristRaw;
        trackedIso = wrist;
        driftXIso = shoulder.x;

      case FormProfile.plankCore:
        final lowerRef = ankle ?? knee;
        if (lowerRef == null) {
          return _buildSnapshot(
            cue: const FormCue(
              'Enfoca cuerpo completo de perfil en plancha',
              CueSeverity.warn,
              cueKey: 'framing_plank',
            ),
            spokenEvent: null,
            jointStates: const {},
            isFrontViewWarning: isFrontView,
            timestampMs: frame.timestampMs,
          );
        }
        rawPrimary = angleDegrees(shoulder, hip, lowerRef);
        rawSecondary = torsoLeanIso;
        trackedRaw = hipRaw;
        trackedIso = hip;
        driftXIso = hip.x;
    }

    // If a mid-rep side switch happened after >=3 missing frames, re-seed drift bounds,
    // plumb anchor, and speed/displacement trackers cleanly so switching sides never
    // injects a fake horizontal drift penalty or speed spike!
    if (switchedMidRep) {
      _repMinDriftX = driftXIso;
      _repMaxDriftX = driftXIso;
      if (_prevTrackedIso != null) {
        final dxJump = trackedIso.x - _prevTrackedIso!.x;
        _repStartXIso += dxJump;
        _repBottomXIso += dxJump;
      }
      _prevTrackedIso = null;
      _prevTrackedTsMs = 0;
      _repStartAnchorNormX = trackedRaw.x;
    }

    // 5. Out-of-frame > 3s gap resets active in-progress phase cleanly
    if (_lastFrameTsMs > 0 && (frame.timestampMs - _lastFrameTsMs) > 3000) {
      _phase = RepPhase.ready;
      _phaseEnteredMs = frame.timestampMs;
      _hasSmoothed = false;
      _lastAngleDir = 0;
      _postureStreakFrames = 0;
      _prevTrackedIso = null;
      _prevTrackedTsMs = 0;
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
      if (_phaseEnteredMs == 0) _phaseEnteredMs = frame.timestampMs;
    } else {
      final delta = rawPrimary - _smoothPrimary;
      final dir = delta.abs() < 0.75 ? 0 : (delta > 0 ? 1 : -1);
      final primaryAlpha = (dir != 0 && dir == _lastAngleDir) ? 0.52 : 0.34;
      _smoothPrimary =
          _smoothPrimary * (1.0 - primaryAlpha) + rawPrimary * primaryAlpha;
      _smoothSecondary = _smoothSecondary * 0.66 + rawSecondary * 0.34;
      if (dir != 0) _lastAngleDir = dir;
    }

    // 7. Compute instantaneous isotropic speed for velocity-colored bar-path samples
    if (_prevTrackedIso != null && _prevTrackedTsMs > 0) {
      final dtMs = frame.timestampMs - _prevTrackedTsMs;
      if (dtMs > 0 && dtMs <= 400) {
        final dx = trackedIso.x - _prevTrackedIso!.x;
        final dy = trackedIso.y - _prevTrackedIso!.y;
        final distIso = math.sqrt(dx * dx + dy * dy);
        final metersPerSec =
            ((distIso / torsoHeightIso) * 0.50) / (dtMs / 1000.0);
        final rawSpeedNorm = ((metersPerSec - 0.15) / 0.85).clamp(0.0, 1.0);
        _smoothPathSpeedNorm =
            _smoothPathSpeedNorm * 0.65 + rawSpeedNorm * 0.35;
      }
    }
    _prevTrackedIso = trackedIso;
    _prevTrackedTsMs = frame.timestampMs;

    final sample = PathSample(
      normPos: trackedRaw.toOffset(),
      speedNorm: _smoothPathSpeedNorm,
      phase: _phase,
      repIndex: _reps + (_phase == RepPhase.ready ? 0 : 1),
    );
    _pathSamples.add(sample);
    if (_pathSamples.length > 65) {
      _pathSamples.removeAt(0);
    }

    final spokenEvent = profile.isIsometric
        ? _updateIsometricStateMachine(
            angle: _smoothPrimary,
            torsoLeanIso: torsoLeanIso,
            timestampMs: frame.timestampMs,
            useLeft: useLeft,
            isFrontView: isFrontView,
            jointStates: jointStates,
          )
        : _updateStateMachine(
            angle: _smoothPrimary,
            rawPrimary: rawPrimary,
            secondary: _smoothSecondary,
            torsoLeanIso: torsoLeanIso,
            trackedRaw: trackedRaw,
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

    // Record Rep 1 active trajectory for ghost overlay comparison
    if (_reps == 0 && _phase != RepPhase.ready) {
      _rep1ActivePath.add(
        PathSample(
          normPos: trackedRaw.toOffset(),
          speedNorm: _smoothPathSpeedNorm,
          phase: _phase,
          repIndex: 1,
        ),
      );
      if (_rep1ActivePath.length > 80) {
        _rep1ActivePath.removeAt(0);
      }
    }

    return _buildSnapshot(
      cue: _lastCue,
      spokenEvent: spokenEvent,
      jointStates: jointStates,
      isFrontViewWarning: isFrontView,
      timestampMs: frame.timestampMs,
    );
  }

  FormCue? _maybeEmitVoice(
    FormCue cue, {
    required int timestampMs,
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

  /// Dedicated state machine for isometric holds (`FormProfile.plankCore`).
  /// Counts continuous 2.5-second hold blocks while horizontal (`torsoLean >= 50°`)
  /// and penalizes hip sag / pike (`bodyAngle < 152°`).
  FormCue? _updateIsometricStateMachine({
    required double angle,
    required double torsoLeanIso,
    required int timestampMs,
    required bool useLeft,
    required bool isFrontView,
    required Map<JointId, CueSeverity> jointStates,
  }) {
    final isHorizontal = torsoLeanIso >= 50.0;
    final hipJoint = useLeft ? JointId.leftHip : JointId.rightHip;
    final torsoJoint = useLeft ? JointId.leftShoulder : JointId.rightShoulder;
    FormCue? spokenEvent;

    if (_phase == RepPhase.ready) {
      if (_reps > 0 &&
          _lastRepCompletedMs > 0 &&
          (timestampMs - _lastRepCompletedMs) > _restAutoResetMs) {
        _waitingForNewSet = true;
      }
      if (isHorizontal) {
        _startCrossFrames++;
        if (_startCrossFrames >= _phaseBoundaryFrames) {
          if (_waitingForNewSet) {
            _startNewSetAfterRest();
          }
          _phase = RepPhase.bottom;
          _phaseEnteredMs = timestampMs;
          _resetRepTrackers();
          _resetBoundaryCounters();
          _repStartTimeMs = timestampMs;
          _plankBlockStartMs = timestampMs;
          _repMinAngle = angle;
          _lastCue = const FormCue(
            'Plancha activa · Mantén abdomen y glúteos firmes',
            CueSeverity.good,
            cueKey: 'plank_active',
          );
        }
      } else {
        _startCrossFrames = 0;
        _lastCue = isFrontView
            ? const FormCue(
                'Gírate de perfil (~90°) para controlar tu línea de plancha',
                CueSeverity.warn,
                cueKey: 'front_view_hint',
              )
            : const FormCue(
                'Colócate en posición de plancha para empezar',
                CueSeverity.good,
                cueKey: 'ready',
              );
      }
      jointStates[torsoJoint] = CueSeverity.good;
      jointStates[hipJoint] = CueSeverity.good;
      return null;
    }

    // Active isometric hold (RepPhase.bottom)
    if (!isHorizontal) {
      _abortCrossFrames++;
      if (_abortCrossFrames >= _phaseBoundaryFrames) {
        _phase = RepPhase.ready;
        _phaseEnteredMs = timestampMs;
        _postureStreakFrames = 0;
        _resetRepTrackers();
        _resetBoundaryCounters();
        return null;
      }
    } else {
      _abortCrossFrames = 0;
    }

    _repMinAngle = math.min(_repMinAngle, angle);
    if (!_hasSessionExtreme || angle < _sessionExtremeAngle) {
      _sessionExtremeAngle = angle;
      _hasSessionExtreme = true;
    }
    if (_liveSymmetryPct != null) {
      _repSymmetrySum += _liveSymmetryPct!;
      _repSymmetryCount++;
    }

    final sagFlaw = angle < 152.0;
    if (sagFlaw) {
      _postureStreakFrames++;
      if (_postureStreakFrames >= 3) {
        _repHadPostureError = true;
      }
    } else {
      _postureStreakFrames = 0;
    }

    final hipSev = _postureStreakFrames >= 3 ? CueSeverity.error : CueSeverity.good;
    jointStates[torsoJoint] = hipSev;
    jointStates[hipJoint] = hipSev;

    if (_postureStreakFrames >= 3 && !_postureSpokenThisRep) {
      _postureSpokenThisRep = true;
      final phrase = _pickFromBag(
        'posture_plankCore',
        _postureSpokenPool(FormProfile.plankCore),
      );
      final c = FormCue(
        phrase,
        CueSeverity.error,
        speakText: phrase,
        cueKey: 'posture_plankCore',
      );
      _lastCue = c;
      spokenEvent = _maybeEmitVoice(
        c,
        timestampMs: timestampMs,
        cooldownMs: 12000,
        maxPerSet: 2,
        bagKey: 'posture_plankCore',
        bagPhrase: phrase,
      );
    }

    // Complete an isometric hold block every 2.5 seconds
    if (_plankBlockStartMs > 0 && (timestampMs - _plankBlockStartMs) >= _plankBlockMs) {
      _reps++;
      _lastRepCompletedMs = timestampMs;
      _waitingForNewSet = false;
      _lastRepMinAngle = _repMinAngle;
      _recentRepMinAngles.add(_repMinAngle);
      if (_recentRepMinAngles.length > 3) _recentRepMinAngles.removeAt(0);

      final holdSec = double.parse(
        ((timestampMs - _plankBlockStartMs) / 1000.0).toStringAsFixed(1),
      );
      _lastEccentricSec = 0.0;
      _lastPauseSec = holdSec;
      _lastConcentricSec = 0.0;

      final flags = <String>[];
      int blockScore = 97;
      if (_repHadPostureError || _repMinAngle < 152.0) {
        final deficit = (160.0 - _repMinAngle).clamp(0.0, 35.0);
        blockScore -= (16 + (deficit * 0.4)).round();
        final issue = _postureIssueSummary(FormProfile.plankCore);
        _sessionIssues.add(issue);
        flags.add(issue);
      }
      blockScore = blockScore.clamp(45, 100);
      _repScores.add(blockScore);

      final avgSym = _repSymmetryCount > 0
          ? double.parse((_repSymmetrySum / _repSymmetryCount).toStringAsFixed(1))
          : null;
      _repHistory.add(
        RepReport(
          repNumber: _reps,
          score: blockScore,
          minAngle: double.parse(_repMinAngle.toStringAsFixed(1)),
          eccentricSec: 0.0,
          pauseSec: holdSec,
          concentricSec: 0.0,
          velocityMs: 0.0,
          symmetryPct: avgSym,
          flags: List<String>.unmodifiable(flags),
        ),
      );

      final cue = blockScore >= 85
          ? FormCue(
              'Bloque $_reps · ¡Core sólido! ($blockScore%)',
              CueSeverity.good,
              speakText: '$_reps',
              cueKey: 'rep_complete_$_reps',
              urgent: true,
            )
          : FormCue(
              'Bloque $_reps · ${_postureIssueSummary(FormProfile.plankCore)}',
              CueSeverity.error,
              speakText: '$_reps',
              cueKey: 'rep_count_$_reps',
              urgent: true,
            );
      _lastCue = cue;
      spokenEvent ??= _maybeEmitVoice(
        cue,
        timestampMs: timestampMs,
        cooldownMs: 0,
        maxPerSet: 99,
      );

      // Start next continuous hold block
      _plankBlockStartMs = timestampMs;
      _phaseEnteredMs = timestampMs;
      _repMinAngle = angle;
      _repHadPostureError = false;
      _postureSpokenThisRep = false;
      _repSymmetrySum = 0.0;
      _repSymmetryCount = 0;
    }

    return spokenEvent;
  }

  FormCue? _updateStateMachine({
    required double angle,
    required double rawPrimary,
    required double secondary,
    required double torsoLeanIso,
    required PosePoint trackedRaw,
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
    final isRising = profile.concentricIncreasesAngle;
    final isConcentricFirst = profile.concentricDecreasesAngle || isRising;

    // 1. Max active-rep timeout (12s) prevents stuck eccentric/bottom/concentric phases
    if (_phase != RepPhase.ready &&
        _repStartTimeMs > 0 &&
        (timestampMs - _repStartTimeMs) > _maxActiveRepDurationMs) {
      _phase = RepPhase.ready;
      _phaseEnteredMs = timestampMs;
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
      final disp = math.sqrt(
        math.pow(trackedIso.x - _repStartXIso, 2) +
            math.pow(trackedIso.y - _repStartYIso, 2),
      );
      if (disp > _repMaxDisplacementIso) {
        _repMaxDisplacementIso = disp;
      }
      if (isHorizontalPressFrame) _repIsHorizontalPress = true;
      if (isVerticalDipFrame) _repIsVerticalDip = true;
      if (_liveSymmetryPct != null) {
        _repSymmetrySum += _liveSymmetryPct!;
        _repSymmetryCount++;
      }
    }

    // 2. Evaluate posture diagnostics independently (never inside phase if/else!)
    CueSeverity postureSeverity = CueSeverity.good;
    String? postureWarning;
    String? postureBagKey;
    final postureKey = 'posture_${profile.name}';
    final torsoSwingDeg = _repMaxTorsoLean > _repMinTorsoLean
        ? (_repMaxTorsoLean - _repMinTorsoLean)
        : 0.0;
    // Direct ratio of horizontal drift to torsoHeightIso (zero artificial *0.22 factor!)
    final driftRatio = (_repMaxDriftX - _repMinDriftX) / torsoHeightIso;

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
          // Unified drift limit directly calibrated to torsoHeightIso:
          // 0.52 Bench (natural shoulder-to-lower-sternum J-curve) vs 0.16 OHP (strict vertical bar path).
          final driftLimit = _pressDriftLimit(_repIsHorizontalPress);
          if (driftRatio > driftLimit) {
            postureSeverity = CueSeverity.warn;
            postureBagKey = postureKey;
          }
        case FormProfile.pull:
          if (torsoSwingDeg > 18.0) {
            postureSeverity = CueSeverity.warn;
            postureBagKey = postureKey;
          }
        case FormProfile.legExtension:
          if (torsoSwingDeg > 16.0) {
            postureSeverity = CueSeverity.warn;
            postureBagKey = postureKey;
          }
        case FormProfile.legCurl:
          if (torsoSwingDeg > 18.0) {
            postureSeverity = CueSeverity.warn;
            postureBagKey = postureKey;
          }
        case FormProfile.hipThrust:
          // Flag shoulder sliding off bench or severe knee collapse (<62° or >126°)
          if (driftRatio > 0.28 || secondary < 62.0 || secondary > 126.0) {
            postureSeverity = CueSeverity.warn;
            postureBagKey = postureKey;
          }
        case FormProfile.lateralRaise:
          if (torsoSwingDeg > 14.0 || angle > 118.0) {
            postureSeverity = CueSeverity.warn;
            postureBagKey = postureKey;
          }
        case FormProfile.plankCore:
          break;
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

    final primaryJoint = _primaryJointFor(profile, useLeft);
    final torsoJoint = useLeft ? JointId.leftShoulder : JointId.rightShoulder;
    final hipJoint = useLeft ? JointId.leftHip : JointId.rightHip;
    final elbowJoint = useLeft ? JointId.leftElbow : JointId.rightElbow;
    final wristJoint = useLeft ? JointId.leftWrist : JointId.rightWrist;

    final activePostureSev =
        _postureStreakFrames >= 3 ? postureSeverity : CueSeverity.good;
    jointStates[torsoJoint] = activePostureSev;
    jointStates[hipJoint] = activePostureSev;
    if (activePostureSev != CueSeverity.good) {
      if (profile == FormProfile.press) {
        jointStates[elbowJoint] = activePostureSev;
        jointStates[wristJoint] = activePostureSev;
      } else if (profile == FormProfile.curl) {
        jointStates[elbowJoint] = activePostureSev;
      }
    }
    final metGoodTarget = isRising ? angle >= goodBottom : angle <= goodBottom;
    final primaryDepthSev = _repHadDepthWarning
        ? CueSeverity.warn
        : (metGoodTarget
            ? CueSeverity.good
            : (_phase == RepPhase.bottom
                ? CueSeverity.warn
                : CueSeverity.good));
    // Merge instead of overwriting so deadlift/hipThrust/lateralRaise posture flaws
    // remain visible on primaryJoint & its protractor stress arc!
    jointStates[primaryJoint] = _worstSeverity(
      jointStates[primaryJoint] ?? CueSeverity.good,
      primaryDepthSev,
    );

    FormCue? spokenEvent;

    FormCue? maybeEmitVoice(
      FormCue cue, {
      int cooldownMs = 12000,
      int maxPerSet = 2,
      String? bagKey,
      String? bagPhrase,
    }) =>
        _maybeEmitVoice(
          cue,
          timestampMs: timestampMs,
          cooldownMs: cooldownMs,
          maxPerSet: maxPerSet,
          bagKey: bagKey,
          bagPhrase: bagPhrase,
        );

    // 3. State machine phase transitions (decoupled from posture warnings!)
    final RepPhase firstHalfPhase =
        isConcentricFirst ? RepPhase.concentric : RepPhase.eccentric;
    final RepPhase secondHalfPhase =
        isConcentricFirst ? RepPhase.eccentric : RepPhase.concentric;

    if (_phase == RepPhase.ready) {
      // Detect >= 25s rest period between sets -> remain silent and auto-reset on next rep
      if (_reps > 0 &&
          _lastRepCompletedMs > 0 &&
          (timestampMs - _lastRepCompletedMs) > _restAutoResetMs) {
        _waitingForNewSet = true;
      }

      final crossedStart = isRising
          ? (angle > startThreshold && rawPrimary > startThreshold)
          : (angle < startThreshold && rawPrimary < startThreshold);
      if (crossedStart) {
        if (_startCrossFrames == 0) {
          _startCrossFirstAngle = angle;
        }
        _startCrossFrames++;
        if (_startCrossFrames >= _phaseBoundaryFrames) {
          final firstCrossAngle = _startCrossFirstAngle ?? angle;
          if (_waitingForNewSet) {
            _startNewSetAfterRest();
          }
          _phase = firstHalfPhase;
          _phaseEnteredMs = timestampMs;
          _resetRepTrackers();
          _resetBoundaryCounters();
          _repStartTimeMs = timestampMs;
          // Dead-stop floor start detection (e.g., conventional deadlift pulled off the floor):
          // Require BOTH confirmation frames to already be below goodBottom + 10° so a rapid
          // 14 FPS dive-bomb from standing upright NEVER bypasses fast-eccentric detection!
          _repStartedFromFloor = !isConcentricFirst &&
              firstCrossAngle <= goodBottom + 10.0 &&
              angle <= goodBottom + 10.0;
          _repMinAngle = angle;
          _repMaxAngle = angle;
          _repMaxSecondary = secondary;
          _repMinTorsoLean = torsoLeanIso;
          _repMaxTorsoLean = torsoLeanIso;
          _repMinDriftX = driftXIso;
          _repMaxDriftX = driftXIso;
          final startIso = _lastReadyTrackedIso ?? trackedIso;
          _repStartXIso = startIso.x;
          _repStartYIso = startIso.y;
          _repBottomXIso = trackedIso.x;
          _repBottomYIso = trackedIso.y;
          _repStartAnchorNormX = trackedRaw.x;
          _repBottomTimeMs = timestampMs;
          _repIsHorizontalPress = isHorizontalPressFrame;
          _repIsVerticalDip = isVerticalDipFrame;
          _lastCue = FormCue(
            isConcentricFirst
                ? _concentricStartCue(profile)
                : 'Controla la bajada',
            CueSeverity.good,
            cueKey: isConcentricFirst ? 'concentric_start' : 'eccentric',
          );
        }
      } else {
        _startCrossFrames = 0;
        _startCrossFirstAngle = null;
        _lastReadyTrackedIso = trackedIso;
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
      if (isRising) {
        if (angle > _repMaxAngle) {
          _repMaxAngle = angle;
          if (!_hasSessionExtreme || angle > _sessionExtremeAngle) {
            _sessionExtremeAngle = angle;
            _hasSessionExtreme = true;
          }
          _repBottomXIso = trackedIso.x;
          _repBottomYIso = trackedIso.y;
          _repBottomTimeMs = timestampMs;
        }
      } else {
        if (angle < _repMinAngle) {
          _repMinAngle = angle;
          if (!_hasSessionExtreme || angle < _sessionExtremeAngle) {
            _sessionExtremeAngle = angle;
            _hasSessionExtreme = true;
          }
          _repBottomXIso = trackedIso.x;
          _repBottomYIso = trackedIso.y;
          _repBottomTimeMs = timestampMs;
        }
      }

      final reachedGood = isRising
          ? (_repMaxAngle >= goodBottom && angle >= goodBottom - 2.0)
          : (_repMinAngle <= goodBottom && angle <= goodBottom + 2.0);
      if (reachedGood) {
        _bottomCrossFrames++;
      } else {
        _bottomCrossFrames = 0;
      }

      final returnedWithoutPartial = isRising
          ? (angle <= topThreshold && _repMaxAngle < partialBottom)
          : (angle >= topThreshold && _repMinAngle > partialBottom);
      if (returnedWithoutPartial) {
        _abortCrossFrames++;
      } else {
        _abortCrossFrames = 0;
      }

      final turnedAroundShallow = isRising
          ? (angle < _repMaxAngle - 12.0 && _repMaxAngle >= partialBottom)
          : (angle > _repMinAngle + 12.0 && _repMinAngle <= partialBottom);
      if (turnedAroundShallow) {
        _turnaroundCrossFrames++;
      } else {
        _turnaroundCrossFrames = 0;
      }

      if (_bottomCrossFrames >= _phaseBoundaryFrames) {
        _phase = RepPhase.bottom;
        _phaseEnteredMs = timestampMs;
        _repPauseStartMs = timestampMs;
        _repLastBottomHoldMs = _repBottomTimeMs > 0 ? _repBottomTimeMs : timestampMs;
        _resetBoundaryCounters();

        // Publish just-completed first phase duration live for the Live Tempo Pill
        if (_repStartTimeMs > 0 && timestampMs >= _repStartTimeMs) {
          final firstPhaseSec = double.parse(
            ((timestampMs - _repStartTimeMs) / 1000.0).toStringAsFixed(2),
          );
          if (isConcentricFirst) {
            _lastConcentricSec = firstPhaseSec;
          } else {
            _lastEccentricSec = _repStartedFromFloor ? 0.0 : firstPhaseSec;
          }
        }

        // Check fast eccentric ONLY when firstHalf is actually the lowering phase
        // AND rep did NOT start from a dead-stop floor position!
        if (!isConcentricFirst && !_repStartedFromFloor) {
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
        _phaseEnteredMs = timestampMs;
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
        _phaseEnteredMs = timestampMs;
        _repConcentricStartMs = timestampMs;
        _resetBoundaryCounters();
        _repHadDepthWarning = true;
        if (_repStartTimeMs > 0 && _repBottomTimeMs >= _repStartTimeMs) {
          final firstPhaseSec = double.parse(
            ((_repBottomTimeMs - _repStartTimeMs) / 1000.0).toStringAsFixed(2),
          );
          if (isConcentricFirst) {
            _lastConcentricSec = firstPhaseSec;
          } else {
            _lastEccentricSec = _repStartedFromFloor ? 0.0 : firstPhaseSec;
          }
          _lastPauseSec = 0.0;
        }
        final extreme = isRising ? _repMaxAngle : _repMinAngle;
        final deficit = (isRising ? (goodBottom - extreme) : (extreme - goodBottom))
            .round()
            .clamp(5, 35);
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
        jointStates[primaryJoint] = _worstSeverity(
          jointStates[primaryJoint] ?? CueSeverity.good,
          CueSeverity.warn,
        );
      }
    } else if (_phase == RepPhase.bottom) {
      if (isRising) {
        if (angle > _repMaxAngle) {
          _repMaxAngle = angle;
          if (!_hasSessionExtreme || angle > _sessionExtremeAngle) {
            _sessionExtremeAngle = angle;
            _hasSessionExtreme = true;
          }
          _repBottomXIso = trackedIso.x;
          _repBottomYIso = trackedIso.y;
          _repBottomTimeMs = timestampMs;
          _repLastBottomHoldMs = timestampMs;
        } else if (angle >= _repMaxAngle - 4.0) {
          // Athlete is holding an isometric pause at peak contraction
          _repLastBottomHoldMs = timestampMs;
          _repBottomXIso = trackedIso.x;
          _repBottomYIso = trackedIso.y;
        }
      } else {
        if (angle < _repMinAngle) {
          _repMinAngle = angle;
          if (!_hasSessionExtreme || angle < _sessionExtremeAngle) {
            _sessionExtremeAngle = angle;
            _hasSessionExtreme = true;
          }
          _repBottomXIso = trackedIso.x;
          _repBottomYIso = trackedIso.y;
          _repBottomTimeMs = timestampMs;
          _repLastBottomHoldMs = timestampMs;
        } else if (angle <= _repMinAngle + 4.0) {
          // Athlete is holding an isometric pause at bottom depth
          _repLastBottomHoldMs = timestampMs;
          _repBottomXIso = trackedIso.x;
          _repBottomYIso = trackedIso.y;
        }
      }

      final exitedBottom = isRising
          ? angle < _repMaxAngle - 10.0
          : angle > _repMinAngle + 10.0;
      if (exitedBottom) {
        _turnaroundCrossFrames++;
        if (_turnaroundCrossFrames >= _phaseBoundaryFrames) {
          _phase = secondHalfPhase;
          _phaseEnteredMs = timestampMs;
          // Anchor concentric turnaround to the end of the bottom hold (not +10° exit)
          // so touch-and-go reps stay aspect-ratio invariant AND paused reps isolate true speed!
          _repConcentricStartMs =
              _repLastBottomHoldMs > 0 ? _repLastBottomHoldMs : _repBottomTimeMs;
          if (_repPauseStartMs > 0 && _repConcentricStartMs >= _repPauseStartMs) {
            _lastPauseSec = double.parse(
              ((_repConcentricStartMs - _repPauseStartMs) / 1000.0)
                  .toStringAsFixed(2),
            );
          } else {
            _lastPauseSec = 0.0;
          }
          _resetBoundaryCounters();
        }
      } else {
        _turnaroundCrossFrames = 0;
      }
    } else if (_phase == secondHalfPhase) {
      final reachedTop = isRising ? angle <= topThreshold : angle >= topThreshold;
      if (reachedTop) {
        _topCrossFrames++;
        if (_topCrossFrames >= _phaseBoundaryFrames) {
          final repDurationMs = timestampMs - _repStartTimeMs;
          final dispReturn = math.sqrt(
            math.pow(trackedIso.x - _repBottomXIso, 2) +
                math.pow(trackedIso.y - _repBottomYIso, 2),
          );
          final spatialRom = math.max(_repMaxDisplacementIso, dispReturn);
          final spatialRomEnough =
              spatialRom >= _minSpatialRomRatio * torsoHeightIso;
          if ((_repStartTimeMs > 0 && repDurationMs < _minRepDurationMs) ||
              !spatialRomEnough) {
            // Reject sub-550ms glitch twitch or unracking micro-shift without incrementing reps
            _phase = RepPhase.ready;
            _phaseEnteredMs = timestampMs;
            _postureStreakFrames = 0;
            _resetRepTrackers();
            _resetBoundaryCounters();
          } else {
            // For concentric-first profiles (curl/pull/legCurl/legExtension/hipThrust/lateralRaise),
            // secondHalf is the eccentric lowering phase -> measure from turnaround (_repConcentricStartMs)
            // so pausing at peak contraction NEVER hides a dropped fast eccentric!
            if (isConcentricFirst) {
              final dropStartMs =
                  _repConcentricStartMs > 0 ? _repConcentricStartMs : _repBottomTimeMs;
              if (dropStartMs > 0) {
                final loweringSec = (timestampMs - dropStartMs) / 1000.0;
                if (loweringSec > 0.08 && loweringSec < 0.45) {
                  _repHadFastEccentric = true;
                }
              }
            }
            if (_reps == 0) {
              _rep1ActivePath.add(
                PathSample(
                  normPos: trackedRaw.toOffset(),
                  speedNorm: _smoothPathSpeedNorm,
                  phase: _phase,
                  repIndex: 1,
                ),
              );
            }
            spokenEvent = _completeRep(
              trackedIso: trackedIso,
              torsoHeightIso: torsoHeightIso,
              timestampMs: timestampMs,
              isConcentricFirst: isConcentricFirst,
              isRising: isRising,
              maybeEmitVoice: maybeEmitVoice,
            );
            _phase = RepPhase.ready;
            _phaseEnteredMs = timestampMs;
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

  static CueSeverity _worstSeverity(CueSeverity a, CueSeverity b) {
    if (a == CueSeverity.error || b == CueSeverity.error) {
      return CueSeverity.error;
    }
    if (a == CueSeverity.warn || b == CueSeverity.warn) {
      return CueSeverity.warn;
    }
    return CueSeverity.good;
  }

  // Horizontal bench press naturally follows a shoulder-to-lower-sternum J-curve,
  // whereas standing/seated OHP stays strictly vertical (<= 0.16 * torsoHeightIso).
  static double _pressDriftLimit(bool isHorizontalPress) =>
      isHorizontalPress ? 0.52 : 0.16;

  FormCue? _completeRep({
    required PosePoint trackedIso,
    required double torsoHeightIso,
    required int timestampMs,
    required bool isConcentricFirst,
    required bool isRising,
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

    // Freeze Rep 1 trajectory as ghost overlay
    if (_reps == 1 && _rep1ActivePath.length >= 2) {
      _rep1GhostPath = List<PathSample>.unmodifiable(_rep1ActivePath);
    }

    final thresholds = _thresholdsFor(profile);
    final goodBottom = thresholds.$3;
    final repExtremeAngle = isRising ? _repMaxAngle : _repMinAngle;

    // Track per-rep extreme angle separately from all-time session extreme
    _lastRepMinAngle = repExtremeAngle;
    _recentRepMinAngles.add(repExtremeAngle);
    if (_recentRepMinAngles.length > 3) {
      _recentRepMinAngles.removeAt(0);
    }

    final hadDepthFlaw = _repHadDepthWarning ||
        (isRising
            ? repExtremeAngle < goodBottom - 8.0
            : repExtremeAngle > goodBottom + 8.0);
    final driftRatio = (_repMaxDriftX - _repMinDriftX) / torsoHeightIso;

    // Press drift is unified & deduplicated: NEVER penalize both posture (-16) AND drift (-8) = -24!
    final pressDriftExceeded =
        profile == FormProfile.press && driftRatio > _pressDriftLimit(_repIsHorizontalPress);
    final hadPostureFlaw =
        profile == FormProfile.press ? (_repHadPostureError || pressDriftExceeded) : _repHadPostureError;
    final hadTempoFlaw = _repHadFastEccentric;

    final repFlags = <String>[];
    int repScore = 98;
    if (hadDepthFlaw) {
      final deficit = (isRising
              ? (goodBottom - repExtremeAngle)
              : (repExtremeAngle - goodBottom))
          .clamp(0.0, 40.0);
      repScore -= (10 + (deficit * 0.45)).round();
      final issue = _shallowWarning(profile);
      _sessionIssues.add(issue);
      repFlags.add(issue);
    }
    if (hadPostureFlaw) {
      // Press bar-drift single deduplicated penalty (-14 pts); other posture errors (-16 pts)
      repScore -= profile == FormProfile.press ? 14 : 16;
      final issue = _postureIssueSummary(profile, verticalDip: _repIsVerticalDip);
      _sessionIssues.add(issue);
      repFlags.add(issue);
    }
    if (hadTempoFlaw) {
      repScore -= 5;
      const issue = 'Controla más la fase de bajada sin rebotar';
      _sessionIssues.add(issue);
      repFlags.add(issue);
    }

    if (profile == FormProfile.squat && driftRatio > 0.20) {
      repScore -= 8;
      const issue = 'Trayectoria de barra con leve desvío lateral';
      _sessionIssues.add(issue);
      repFlags.add(issue);
    }

    repScore = repScore.clamp(45, 100);
    _repScores.add(repScore);

    // Exact phase tempo durations (separating pause at bottom/peak from concentric turnaround!)
    final double eccentricSec;
    final double pauseSec;
    final double concentricSec;
    if (isConcentricFirst) {
      final peakReachedMs =
          _repPauseStartMs > _repStartTimeMs ? _repPauseStartMs : _repBottomTimeMs;
      final turnaroundMs =
          _repConcentricStartMs > 0 ? _repConcentricStartMs : _repBottomTimeMs;
      concentricSec = math.max(0.0, (peakReachedMs - _repStartTimeMs) / 1000.0);
      pauseSec = (_repPauseStartMs > 0 && turnaroundMs > _repPauseStartMs)
          ? (turnaroundMs - _repPauseStartMs) / 1000.0
          : 0.0;
      eccentricSec = math.max(0.0, (timestampMs - turnaroundMs) / 1000.0);
    } else {
      final bottomEnteredMs =
          _repPauseStartMs > _repStartTimeMs ? _repPauseStartMs : _repBottomTimeMs;
      final turnaroundMs =
          _repConcentricStartMs > 0 ? _repConcentricStartMs : _repBottomTimeMs;
      eccentricSec = _repStartedFromFloor
          ? 0.0
          : math.max(0.0, (bottomEnteredMs - _repStartTimeMs) / 1000.0);
      pauseSec = (_repPauseStartMs > 0 && turnaroundMs > _repPauseStartMs)
          ? (turnaroundMs - _repPauseStartMs) / 1000.0
          : 0.0;
      concentricSec = math.max(0.0, (timestampMs - turnaroundMs) / 1000.0);
    }

    _lastEccentricSec = double.parse(eccentricSec.toStringAsFixed(2));
    _lastPauseSec = double.parse(pauseSec.toStringAsFixed(2));
    _lastConcentricSec = double.parse(concentricSec.toStringAsFixed(2));
    if (eccentricSec > 0.05) _repEccentricSecs.add(eccentricSec);
    if (concentricSec > 0.05) _repConcentricSecs.add(concentricSec);

    // Estimate concentric velocity (VBT) in m/s using isotropic displacement & turnaround timing
    final double dtSec = math.max(0.22, concentricSec);
    final double displacementIso;
    if (isConcentricFirst) {
      final dx = _repBottomXIso - _repStartXIso;
      final dy = _repBottomYIso - _repStartYIso;
      displacementIso = math.sqrt(dx * dx + dy * dy);
    } else if (profile.uses2DVelocityDisplacement) {
      final dx = trackedIso.x - _repBottomXIso;
      final dy = trackedIso.y - _repBottomYIso;
      displacementIso = math.sqrt(dx * dx + dy * dy);
    } else {
      displacementIso = (trackedIso.y - _repBottomYIso).abs();
    }
    final meters = math.max(0.18, (displacementIso / torsoHeightIso) * 0.50);
    final velocity = (meters / dtSec).clamp(0.15, 1.35);
    _currentVelocity = double.parse(velocity.toStringAsFixed(2));
    _repVelocities.add(_currentVelocity);

    // Outlier-resistant VBT baseline + profile-specific MVT cap (even on Rep 1!)
    final mvtCapRir = _rirCapFromAbsoluteVelocity(_currentVelocity, profile);
    if (_repVelocities.length >= 2) {
      final baseline = _robustVelocityBaseline();
      if (baseline > 0) {
        _velocityLossPct =
            (((baseline - _currentVelocity) / baseline) * 100.0)
                .clamp(0.0, 100.0);
        final lossRir = _rirFromVelocityLoss(_velocityLossPct);
        _estimatedRir = mvtCapRir != null ? math.min(lossRir, mvtCapRir) : lossRir;
      }
    } else {
      _velocityLossPct = 0.0;
      _estimatedRir = mvtCapRir ?? 4;
    }

    final repSym = _repSymmetryCount > 0
        ? double.parse((_repSymmetrySum / _repSymmetryCount).toStringAsFixed(1))
        : null;
    _repHistory.add(
      RepReport(
        repNumber: _reps,
        score: repScore,
        minAngle: double.parse(repExtremeAngle.toStringAsFixed(1)),
        eccentricSec: _lastEccentricSec!,
        pauseSec: _lastPauseSec!,
        concentricSec: _lastConcentricSec!,
        velocityMs: _currentVelocity,
        symmetryPct: repSym,
        flags: List<String>.unmodifiable(repFlags),
      ),
    );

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
      return math.min(high, low * 1.35);
    }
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

  static int? _rirCapFromAbsoluteVelocity(double velocity, FormProfile profile) {
    final mvt = profile.mvt;
    if (mvt <= 0) return null;
    if (velocity <= mvt * 1.05) return 0;
    if (velocity <= mvt * 1.25) return 1;
    if (velocity <= mvt * 1.50) return 2;
    if (velocity <= mvt * 1.80) return 3;
    return 4;
  }

  /// Target angle threshold used by HUD protractor & depth diagnostics.
  static double targetDepthAngleFor(FormProfile p) => _thresholdsFor(p).$3;

  /// Returns (top/restThreshold, startThreshold, idealExtremeAngle, partialExtremeAngle).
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
      case FormProfile.legExtension:
        return (115.0, 122.0, 156.0, 134.0);
      case FormProfile.legCurl:
        return (144.0, 132.0, 82.0, 114.0);
      case FormProfile.hipThrust:
        return (132.0, 138.0, 166.0, 148.0);
      case FormProfile.lateralRaise:
        return (34.0, 40.0, 78.0, 54.0);
      case FormProfile.plankCore:
        return (160.0, 160.0, 162.0, 152.0);
    }
  }

  static JointId _primaryJointFor(FormProfile profile, bool useLeft) =>
      switch (profile) {
        FormProfile.squat ||
        FormProfile.legExtension ||
        FormProfile.legCurl =>
          useLeft ? JointId.leftKnee : JointId.rightKnee,
        FormProfile.deadlift ||
        FormProfile.hipThrust ||
        FormProfile.plankCore =>
          useLeft ? JointId.leftHip : JointId.rightHip,
        FormProfile.lateralRaise =>
          useLeft ? JointId.leftShoulder : JointId.rightShoulder,
        FormProfile.press ||
        FormProfile.curl ||
        FormProfile.pushupDip ||
        FormProfile.pull =>
          useLeft ? JointId.leftElbow : JointId.rightElbow,
      };

  static String _concentricStartCue(FormProfile p) => switch (p) {
        FormProfile.curl => 'Sube firme con codos fijos',
        FormProfile.pull => 'Tracciona cerrando escápulas',
        FormProfile.legCurl => 'Flexiona firme apretando femoral',
        FormProfile.legExtension => 'Extiende completo apretando cuádriceps',
        FormProfile.hipThrust => 'Empuja arriba bloqueando glúteo',
        FormProfile.lateralRaise => 'Eleva controlado hasta la línea del hombro',
        _ => 'Empuja firme',
      };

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
        FormProfile.legExtension => const [
            'Extensión completa, baja lento',
            'Cuádriceps bloqueado, controla bajada',
            'Gran pico arriba, desciende suave',
            'Rodilla extendida, aguanta bajando',
          ],
        FormProfile.legCurl => const [
            'Contracción de femoral limpia, extiende lento',
            'Buen cierre de rodilla, vuelve controlado',
            'Isquios a tope, controla la vuelta',
            'Flexión completa, baja sin soltar',
          ],
        FormProfile.hipThrust => const [
            'Bloqueo de glúteo perfecto, baja controlado',
            'Cadera arriba completa, aprieta glúteo',
            'Gran extensión pélvica, desciende firme',
            'Tope limpio arriba, controla la bajada',
          ],
        FormProfile.lateralRaise => const [
            'Altura perfecta, baja controlado',
            'Hombro a la línea, aguanta la bajada',
            'Gran elevación lateral, desciende suave',
            'Control brutal en deltoides, baja lento',
          ],
        FormProfile.plankCore => const [
            'Core bloqueado, mantén línea recta',
            'Abdomen firme, aguanta la plancha',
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
        FormProfile.legExtension => const [
            'Extiende un poco más la rodilla arriba',
            'Busca el bloqueo completo de cuádriceps',
            'Sube un poco más la almohadilla antes de bajar',
            'Completa la extensión final en la siguiente',
          ],
        FormProfile.legCurl => const [
            'Flexiona un poco más la rodilla apretando femoral',
            'Lleva el talón más atrás en la siguiente',
            'Busca mayor contracción de isquios arriba',
            'Completa el cierre de rodilla antes de volver',
          ],
        FormProfile.hipThrust => const [
            'Sube un poco más la cadera hasta bloquear glúteo',
            'Completa la extensión pélvica arriba',
            'Aprieta más arriba sin cortar el recorrido',
            'Lleva la pelvis a la línea horizontal en la próxima',
          ],
        FormProfile.lateralRaise => const [
            'Eleva un poco más los codos hasta la línea del hombro',
            'Busca llegar a la horizontal en la siguiente',
            'Completa la abducción hasta los noventa grados',
            'Sube un punto más las mancuernas sin encoger',
          ],
        FormProfile.plankCore => const [
            'Alinea hombro, cadera y tobillo en tabla recta',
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
      FormProfile.legExtension => const [
          'Mantén la espalda pegada al respaldo sin impulsarte',
          'Fija la cadera al asiento, aísla el cuádriceps',
          'Evita despegar el glúteo al extender',
          'Tronco quieto, solo mueve las piernas',
        ],
      FormProfile.legCurl => const [
          'Fija la cadera al banco sin arquearte al flexionar',
          'Pega la pelvis al tapizado, puro femoral',
          'Evita levantar la cadera al cerrar la rodilla',
          'Controla el lumbar sin tomar impulso',
        ],
      FormProfile.hipThrust => const [
          'Mantén espinillas verticales y costillas bloqueadas',
          'Evita deslizar los hombros sobre el banco',
          'Ajusta la distancia de los pies para alinear rodillas',
          'Bloquea el abdomen sin hiperextender lumbar',
        ],
      FormProfile.lateralRaise => const [
          'Controla el tronco sin balancearte ni encoger trapecio',
          'Fija el torso, deja trabajar al deltoides medio',
          'Hombros abajo y lejos de las orejas',
          'Sin impulso lumbar al elevar los brazos',
        ],
      FormProfile.plankCore => const [
          'Aprieta core y glúteos, evita hundir la cadera',
          'Sube ligeramente la pelvis para alinear la tabla',
          'Bloquea abdomen y mantén la columna neutra',
          'No dejes caer la zona lumbar, aguanta firme',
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
            '¡Mucho mejor esa amplitud, así sí!',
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
        FormProfile.legExtension => '¡Extensión completa! Baja controlado',
        FormProfile.legCurl => '¡Contracción de femoral! Vuelve lento',
        FormProfile.hipThrust => '¡Bloqueo de glúteo! Controla el descenso',
        FormProfile.lateralRaise => '¡Altura perfecta! Desciende controlado',
        FormProfile.plankCore => '¡Plancha alineada! Mantén tensión',
      };

  static String _shallowWarning(FormProfile p) => switch (p) {
        FormProfile.squat => 'Baja un poco más para romper el paralelo',
        FormProfile.deadlift => 'Completa mejor la bisagra de cadera',
        FormProfile.press => 'Baja hasta 90° para rango completo',
        FormProfile.curl => 'Sube un poco más para completar la flexión',
        FormProfile.pushupDip => 'Baja más el pecho antes de subir',
        FormProfile.pull => 'Sube más hasta cerrar escápulas',
        FormProfile.legExtension => 'Extiende más la rodilla hasta bloquear cuádriceps',
        FormProfile.legCurl => 'Flexiona más la rodilla para activar femoral',
        FormProfile.hipThrust => 'Extiende más la cadera hasta bloquear glúteo',
        FormProfile.lateralRaise => 'Sube los brazos hasta la línea del hombro',
        FormProfile.plankCore => 'Mantén la línea recta hombro-cadera-tobillo',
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
      FormProfile.legExtension => 'Mantén la espalda fija al respaldo sin impulsarte',
      FormProfile.legCurl => 'Fija la cadera al banco sin arquearte',
      FormProfile.hipThrust => 'Alinea espinillas verticales y costillas bloqueadas',
      FormProfile.lateralRaise => 'Evita balancear el tronco al elevar brazos',
      FormProfile.plankCore => 'Aprieta core y glúteos, evita hundir la cadera',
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
      FormProfile.squat ||
      FormProfile.legExtension ||
      FormProfile.legCurl =>
        [sh, hi, kn, an],
      FormProfile.deadlift ||
      FormProfile.hipThrust ||
      FormProfile.plankCore =>
        [sh, hi, kn],
      FormProfile.press ||
      FormProfile.curl ||
      FormProfile.pull ||
      FormProfile.pushupDip ||
      FormProfile.lateralRaise =>
        [sh, el, wr, hi],
    };
  }

  /// Profile-aware side selector with mid-rep side-switch lock (`>= 3` missing
  /// frames required to switch mid-rep), `+10.0` completeness bonus, and
  /// 4-frame / `0.25` hysteresis while ready.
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
    if ((profile == FormProfile.pushupDip ||
            profile == FormProfile.plankCore ||
            profile == FormProfile.hipThrust) &&
        joints[JointId.leftAnkle] != null) {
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
    if ((profile == FormProfile.pushupDip ||
            profile == FormProfile.plankCore ||
            profile == FormProfile.hipThrust) &&
        joints[JointId.rightAnkle] != null) {
      rightScore += joints[JointId.rightAnkle]!.likelihood * 0.5;
    }

    final currentComplete = _activeSideIsLeft ? leftComplete : rightComplete;
    final otherComplete = _activeSideIsLeft ? rightComplete : leftComplete;

    // Mid-rep side-switch lock: NEVER switch sides mid-rep unless required joints
    // on the active side vanish for >= 3 consecutive frames while the other side is complete.
    if (_phase != RepPhase.ready) {
      if (currentComplete) {
        _activeSideMissingFrames = 0;
        _sideSwitchStreak = 0;
        return _activeSideIsLeft;
      }
      _activeSideMissingFrames++;
      if (otherComplete && _activeSideMissingFrames >= 3) {
        _activeSideIsLeft = !_activeSideIsLeft;
        _activeSideMissingFrames = 0;
        _sideSwitchStreak = 0;
      }
      return _activeSideIsLeft;
    }

    _activeSideMissingFrames = 0;

    // Ready phase: immediate fallback if active side lost a required joint while other is complete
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

  double? get _avgEccentricSec {
    if (_repEccentricSecs.isEmpty) return null;
    final avg =
        _repEccentricSecs.reduce((a, b) => a + b) / _repEccentricSecs.length;
    return double.parse(avg.toStringAsFixed(2));
  }

  double? get _avgConcentricSec {
    if (_repConcentricSecs.isEmpty) return null;
    final avg =
        _repConcentricSecs.reduce((a, b) => a + b) / _repConcentricSecs.length;
    return double.parse(avg.toStringAsFixed(2));
  }

  FormAnalysisSnapshot _buildSnapshot({
    required FormCue cue,
    required FormCue? spokenEvent,
    required Map<JointId, CueSeverity> jointStates,
    bool isFrontViewWarning = false,
    int? timestampMs,
  }) {
    final uniqueIssues = <String>[];
    for (final issue in _sessionIssues.reversed) {
      if (!uniqueIssues.contains(issue)) uniqueIssues.add(issue);
      if (uniqueIssues.length >= 4) break;
    }
    final elapsedSec = (_phase != RepPhase.ready &&
            timestampMs != null &&
            _phaseEnteredMs > 0 &&
            timestampMs >= _phaseEnteredMs)
        ? double.parse(((timestampMs - _phaseEnteredMs) / 1000.0).toStringAsFixed(2))
        : 0.0;
    return FormAnalysisSnapshot(
      reps: _reps,
      formScore: currentFormScore,
      primaryAngle: _smoothPrimary,
      secondaryAngle: _smoothSecondary,
      minAngleReached: _hasSessionExtreme ? _sessionExtremeAngle : _smoothPrimary,
      phase: _phase,
      cue: cue,
      spokenEvent: spokenEvent,
      currentVelocity: _currentVelocity,
      avgVelocity: averageVelocity,
      velocityLossPct: double.parse(_velocityLossPct.toStringAsFixed(1)),
      estimatedRir: _estimatedRir,
      barPath: List<Offset>.unmodifiable(_pathSamples.map((s) => s.normPos)),
      jointStates: Map<JointId, CueSeverity>.unmodifiable(jointStates),
      recentIssues: List<String>.unmodifiable(uniqueIssues.reversed),
      activeSideIsLeft: _activeSideIsLeft,
      lastRepMinAngle: _lastRepMinAngle,
      recent3RepAvgMinAngle: recent3RepAvgMinAngle,
      isFrontViewWarning: isFrontViewWarning,
      smoothedJoints: _lastSmoothedJoints,
      pathSamples: List<PathSample>.unmodifiable(_pathSamples),
      rep1GhostPath: _rep1GhostPath,
      repStartAnchorNormX: _repStartAnchorNormX,
      currentPhaseElapsedSec: elapsedSec,
      lastEccentricSec: _lastEccentricSec,
      lastPauseSec: _lastPauseSec,
      lastConcentricSec: _lastConcentricSec,
      avgEccentricSec: _avgEccentricSec,
      avgConcentricSec: _avgConcentricSec,
      liveSymmetryPct: _liveSymmetryPct,
      symmetryBias: _symmetryBias,
      repHistory: List<RepReport>.unmodifiable(_repHistory),
    );
  }

  FormScanResult buildResult({bool isSimulated = false}) {
    final score = currentFormScore;
    final verified = !isSimulated && _reps >= 1 && score >= 85;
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
      isSimulated: isSimulated,
      repHistory: List<RepReport>.unmodifiable(_repHistory),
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
/// and interactive in-app form coaching demos across all 11 profiles (clean & flawed).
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
      case FormProfile.legExtension:
        return _legExtensionFrame(effectiveDepth, depth, simulateFlaw, ts);
      case FormProfile.legCurl:
        return _legCurlFrame(effectiveDepth, depth, simulateFlaw, ts);
      case FormProfile.hipThrust:
        return _hipThrustFrame(effectiveDepth, depth, simulateFlaw, ts);
      case FormProfile.lateralRaise:
        return _lateralRaiseFrame(effectiveDepth, depth, simulateFlaw, ts);
      case FormProfile.plankCore:
        return _plankCoreFrame(elapsedSeconds, simulateFlaw, ts);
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
    // Clean squat balances hip travel so barbell/shoulder tracks cleanly over midfoot
    final lean = (flaw ? 0.34 : 0.12) * rawDepth;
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
    final elbowSwing = flaw ? 0.13 * rawDepth : 0.01 * d;
    final elbowX = shoulderX + elbowSwing;
    final elbowY = 0.47 - 0.02 * d;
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

  static PoseFrame _legExtensionFrame(
      double d, double rawDepth, bool flaw, int ts) {
    // Seated leg extension: hip (0.40, 0.56), knee (0.60, 0.56), shin extends 92° -> 170°
    const hipX = 0.40;
    const hipY = 0.56;
    final torsoRock = flaw ? -0.10 * rawDepth : 0.0;
    final shoulderX = 0.38 + torsoRock;
    const shoulderY = 0.34;
    const kneeX = 0.60;
    const kneeY = 0.56;
    const shinLen = 0.20;
    // Knee angle sweeps from 92° (flexed seated) to 172° (clean lockout) or ~142° (flaw partial)
    final kneeAngleDeg = 92.0 + (flaw ? 50.0 * rawDepth : 80.0 * d);
    // Thigh points left from knee (-1, 0 -> pi); shin rotates counter-clockwise toward (1, 0 -> 0)
    final shinRad = math.pi - (kneeAngleDeg * math.pi / 180.0);
    final ankleX = kneeX + shinLen * math.cos(shinRad);
    final ankleY = kneeY + shinLen * math.sin(shinRad);
    return _mirrorSide(
      nose: PosePoint(shoulderX + 0.02, shoulderY - 0.08),
      shoulder: PosePoint(shoulderX, shoulderY),
      elbow: PosePoint(shoulderX + 0.02, shoulderY + 0.14),
      wrist: PosePoint(hipX + 0.04, hipY + 0.02),
      hip: const PosePoint(hipX, hipY),
      knee: const PosePoint(kneeX, kneeY),
      ankle: PosePoint(ankleX, ankleY),
      ts: ts,
    );
  }

  static PoseFrame _legCurlFrame(double d, double rawDepth, bool flaw, int ts) {
    // Prone lying leg curl: shoulder (0.24, 0.58), hip (0.48, 0.58), knee (0.68, 0.58)
    final hipHeave = flaw ? -0.11 * rawDepth : 0.0;
    final shoulder = PosePoint(0.24, 0.58);
    final hip = PosePoint(0.48, 0.58 + hipHeave);
    const kneeX = 0.68;
    const kneeY = 0.58;
    const shinLen = 0.20;
    // Knee angle sweeps from 170° (extended) down to 70° (clean) or ~100° (flaw shallow)
    final kneeAngleDeg = 170.0 - (flaw ? 70.0 * rawDepth : 100.0 * d);
    final toHip = math.atan2(hip.y - kneeY, hip.x - kneeX);
    final toAnkle = toHip + kneeAngleDeg * math.pi / 180.0;
    final ankleX = kneeX + shinLen * math.cos(toAnkle);
    final ankleY = kneeY + shinLen * math.sin(toAnkle);
    return _mirrorSide(
      nose: const PosePoint(0.18, 0.54),
      shoulder: shoulder,
      elbow: const PosePoint(0.26, 0.68),
      wrist: const PosePoint(0.20, 0.72),
      hip: hip,
      knee: const PosePoint(kneeX, kneeY),
      ankle: PosePoint(ankleX.clamp(0.05, 0.95), ankleY.clamp(0.05, 0.95)),
      ts: ts,
    );
  }

  static PoseFrame _hipThrustFrame(double d, double rawDepth, bool flaw, int ts) {
    // Back on bench: shoulder (0.28, 0.50), knee (0.72, 0.52), ankle (0.72, 0.78)
    final shDrift = flaw ? -0.09 * rawDepth : 0.0;
    final shoulderX = 0.28 + shDrift;
    const shoulderY = 0.50;
    const kneeX = 0.72;
    const kneeY = 0.52;
    final ankleX = flaw ? 0.56 : 0.72;
    const ankleY = 0.78;
    final lift = flaw ? rawDepth * 0.72 : d;
    const hipX = 0.50;
    // Hip rises from flexed 0.72 (~104°) to full lockout 0.51 (~176° clean / ~155° flaw partial)
    final hipY = 0.72 - 0.21 * lift;
    return _mirrorSide(
      nose: PosePoint(shoulderX - 0.03, shoulderY - 0.07),
      shoulder: PosePoint(shoulderX, shoulderY),
      elbow: PosePoint(shoulderX + 0.06, shoulderY + 0.08),
      wrist: PosePoint(hipX, hipY - 0.03),
      hip: PosePoint(hipX, hipY),
      knee: const PosePoint(kneeX, kneeY),
      ankle: PosePoint(ankleX, ankleY),
      ts: ts,
    );
  }

  static PoseFrame _lateralRaiseFrame(
      double d, double rawDepth, bool flaw, int ts) {
    // Front view bilateral lateral raise: shoulder abduction sweeps 18° -> 88° (clean) / ~62° (flaw + torso swing)
    final torsoLeanShift = flaw ? 0.09 * rawDepth : 0.0;
    final lSh = PosePoint(0.41 + torsoLeanShift, 0.30);
    final rSh = PosePoint(0.59 + torsoLeanShift, 0.30);
    const lHip = PosePoint(0.43, 0.54);
    const rHip = PosePoint(0.57, 0.54);
    // In flaw mode, arm reaches ~64° relative to leaning torso (between partial 54° and good 78°) + torso swing > 14°
    final abdDeg = 18.0 + (flaw ? 62.0 * rawDepth : 72.0 * d);
    final abdRad = abdDeg * math.pi / 180.0;
    const upperArm = 0.14;
    const forearm = 0.13;
    final lEl = PosePoint(
      lSh.x - upperArm * math.sin(abdRad),
      lSh.y + upperArm * math.cos(abdRad),
    );
    final rEl = PosePoint(
      rSh.x + upperArm * math.sin(abdRad),
      rSh.y + upperArm * math.cos(abdRad),
    );
    final lWr = PosePoint(
      (lEl.x - forearm * math.sin(abdRad * 0.92)).clamp(0.04, 0.96),
      (lEl.y + forearm * math.cos(abdRad * 0.92)).clamp(0.04, 0.96),
    );
    final rWr = PosePoint(
      (rEl.x + forearm * math.sin(abdRad * 0.92)).clamp(0.04, 0.96),
      (rEl.y + forearm * math.cos(abdRad * 0.92)).clamp(0.04, 0.96),
    );
    return PoseFrame(
      timestampMs: ts,
      joints: {
        JointId.nose: PosePoint(0.50 + torsoLeanShift, 0.20),
        JointId.leftShoulder: lSh,
        JointId.rightShoulder: rSh,
        JointId.leftElbow: lEl,
        JointId.rightElbow: rEl,
        JointId.leftWrist: lWr,
        JointId.rightWrist: rWr,
        JointId.leftHip: lHip,
        JointId.rightHip: rHip,
        JointId.leftKnee: const PosePoint(0.44, 0.72),
        JointId.rightKnee: const PosePoint(0.56, 0.72),
        JointId.leftAnkle: const PosePoint(0.44, 0.88),
        JointId.rightAnkle: const PosePoint(0.56, 0.88),
      },
    );
  }

  static PoseFrame _plankCoreFrame(double elapsedSeconds, bool flaw, int ts) {
    // Horizontal forearm plank: shoulder (0.72, 0.56), hip (0.48, 0.58), ankle (0.20, 0.62)
    final breathe = 0.006 * math.sin(elapsedSeconds * 2.2);
    final sag = flaw ? 0.13 : 0.0;
    final shoulder = PosePoint(0.72, 0.56 + breathe);
    final hip = PosePoint(0.48, 0.59 + sag + breathe);
    final knee = PosePoint(0.34, 0.605 + sag * 0.55);
    const ankle = PosePoint(0.20, 0.62);
    return _mirrorSide(
      nose: PosePoint(0.80, 0.54 + breathe),
      shoulder: shoulder,
      elbow: const PosePoint(0.72, 0.72),
      wrist: const PosePoint(0.80, 0.73),
      hip: hip,
      knee: knee,
      ankle: ankle,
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
