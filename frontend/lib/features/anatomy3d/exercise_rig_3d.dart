import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'math3d.dart';
import 'muscle_mesh_builder.dart';

/// Biomechanical phase of a single repetition cycle.
enum ExercisePhase {
  eccentric('Excéntrica'),
  pause('Pausa'),
  concentric('Concéntrica');

  final String label;
  const ExercisePhase(this.label);
}

/// 4-phase resistance training tempo (eccentric - bottom pause - concentric - top pause) in seconds.
class ExerciseTempo {
  final int eccentric;
  final int bottomPause;
  final int concentric;
  final int topPause;

  const ExerciseTempo(
    this.eccentric,
    this.bottomPause,
    this.concentric,
    this.topPause,
  );

  int get totalSeconds => eccentric + bottomPause + concentric + topPause;
  String get formatted => '$eccentric·$bottomPause·$concentric·$topPause';
}

/// 3D gym apparatus rendered with the animated athlete.
enum ExerciseEquipment {
  barbell,
  dumbbells,
  benchBarbell,
  pullUpRig,
  bench,
  bodyweight,
  inclineBenchDumbbells,
  benchDumbbells,
  cableMachine,
  dipStation,
}

/// 27 biomechanically articulated 3D exercise animations covering CarviGym's full catalog.
enum ExerciseAnimationType {
  squat(
    displayName: 'Sentadilla',
    primaryMuscle: 'QUADS',
    secondaryMuscles: ['GLUTES', 'HAMSTRINGS', 'CORE'],
    equipment: ExerciseEquipment.barbell,
  ),
  benchPress(
    displayName: 'Press Banca',
    primaryMuscle: 'CHEST',
    secondaryMuscles: ['TRICEPS', 'SHOULDERS'],
    equipment: ExerciseEquipment.benchBarbell,
  ),
  deadlift(
    displayName: 'Peso Muerto',
    primaryMuscle: 'HAMSTRINGS',
    secondaryMuscles: ['GLUTES', 'LOWER_BACK', 'TRAPS'],
    equipment: ExerciseEquipment.barbell,
  ),
  overheadPress(
    displayName: 'Press Militar',
    primaryMuscle: 'SHOULDERS',
    secondaryMuscles: ['TRICEPS', 'TRAPS', 'CORE'],
    equipment: ExerciseEquipment.barbell,
  ),
  pullUp(
    displayName: 'Dominadas',
    primaryMuscle: 'LATS',
    secondaryMuscles: ['BICEPS', 'BACK', 'FOREARMS'],
    equipment: ExerciseEquipment.pullUpRig,
  ),
  barbellRow(
    displayName: 'Remo con Barra',
    primaryMuscle: 'BACK',
    secondaryMuscles: ['LATS', 'BICEPS', 'LOWER_BACK'],
    equipment: ExerciseEquipment.barbell,
  ),
  bicepCurl(
    displayName: 'Curl de Bíceps',
    primaryMuscle: 'BICEPS',
    secondaryMuscles: ['FOREARMS'],
    equipment: ExerciseEquipment.dumbbells,
  ),
  tricepExtension(
    displayName: 'Extensión de Tríceps',
    primaryMuscle: 'TRICEPS',
    secondaryMuscles: ['SHOULDERS'],
    equipment: ExerciseEquipment.dumbbells,
  ),
  pushUp(
    displayName: 'Flexiones',
    primaryMuscle: 'CHEST',
    secondaryMuscles: ['TRICEPS', 'SHOULDERS', 'CORE'],
    equipment: ExerciseEquipment.bodyweight,
  ),
  lunge(
    displayName: 'Zancadas',
    primaryMuscle: 'QUADS',
    secondaryMuscles: ['GLUTES', 'HAMSTRINGS', 'CALVES'],
    equipment: ExerciseEquipment.dumbbells,
  ),
  lateralRaise(
    displayName: 'Elevaciones Laterales',
    primaryMuscle: 'SHOULDERS',
    secondaryMuscles: ['TRAPS'],
    equipment: ExerciseEquipment.dumbbells,
  ),
  legCurl(
    displayName: 'Curl Femoral',
    primaryMuscle: 'HAMSTRINGS',
    secondaryMuscles: ['CALVES', 'GLUTES'],
    equipment: ExerciseEquipment.bench,
  ),
  legExtension(
    displayName: 'Extensión de Cuádriceps',
    primaryMuscle: 'QUADS',
    secondaryMuscles: ['CORE'],
    equipment: ExerciseEquipment.bench,
  ),
  corePlankCrunch(
    displayName: 'Crunch / Core',
    primaryMuscle: 'ABS',
    secondaryMuscles: ['CORE'],
    equipment: ExerciseEquipment.bodyweight,
  ),
  calfRaise(
    displayName: 'Elevación de Gemelos',
    primaryMuscle: 'CALVES',
    secondaryMuscles: ['QUADS'],
    equipment: ExerciseEquipment.dumbbells,
  ),
  inclineBenchPress(
    displayName: 'Press Inclinado',
    primaryMuscle: 'CHEST',
    secondaryMuscles: ['SHOULDERS', 'TRICEPS'],
    equipment: ExerciseEquipment.inclineBenchDumbbells,
  ),
  romanianDeadlift(
    displayName: 'Peso Muerto Rumano',
    primaryMuscle: 'HAMSTRINGS',
    secondaryMuscles: ['GLUTES', 'LOWER_BACK'],
    equipment: ExerciseEquipment.barbell,
  ),
  hipThrust(
    displayName: 'Hip Thrust',
    primaryMuscle: 'GLUTES',
    secondaryMuscles: ['HAMSTRINGS', 'QUADS', 'CORE'],
    equipment: ExerciseEquipment.benchBarbell,
  ),
  bulgarianSplitSquat(
    displayName: 'Sentadilla Búlgara',
    primaryMuscle: 'QUADS',
    secondaryMuscles: ['GLUTES', 'HAMSTRINGS', 'CORE'],
    equipment: ExerciseEquipment.benchDumbbells,
  ),
  latPulldown(
    displayName: 'Jalón al Pecho',
    primaryMuscle: 'LATS',
    secondaryMuscles: ['BICEPS', 'BACK', 'FOREARMS'],
    equipment: ExerciseEquipment.cableMachine,
  ),
  seatedCableRow(
    displayName: 'Remo Sentado',
    primaryMuscle: 'BACK',
    secondaryMuscles: ['LATS', 'BICEPS', 'FOREARMS'],
    equipment: ExerciseEquipment.cableMachine,
  ),
  cableChestFly(
    displayName: 'Cruces en Polea',
    primaryMuscle: 'CHEST',
    secondaryMuscles: ['SHOULDERS', 'CORE'],
    equipment: ExerciseEquipment.cableMachine,
  ),
  cableTricepPushdown(
    displayName: 'Extensiones en Polea',
    primaryMuscle: 'TRICEPS',
    secondaryMuscles: ['FOREARMS', 'CORE'],
    equipment: ExerciseEquipment.cableMachine,
  ),
  facePull(
    displayName: 'Face Pull',
    primaryMuscle: 'SHOULDERS',
    secondaryMuscles: ['TRAPS', 'BACK'],
    equipment: ExerciseEquipment.cableMachine,
  ),
  parallelBarDips(
    displayName: 'Fondos en Paralelas',
    primaryMuscle: 'CHEST',
    secondaryMuscles: ['TRICEPS', 'SHOULDERS'],
    equipment: ExerciseEquipment.dipStation,
  ),
  hangingLegRaise(
    displayName: 'Elevación de Piernas',
    primaryMuscle: 'ABS',
    secondaryMuscles: ['CORE', 'FOREARMS', 'QUADS'],
    equipment: ExerciseEquipment.pullUpRig,
  ),
  shrugs(
    displayName: 'Encogimientos',
    primaryMuscle: 'TRAPS',
    secondaryMuscles: ['FOREARMS', 'SHOULDERS'],
    equipment: ExerciseEquipment.dumbbells,
  );

  final String displayName;
  final String primaryMuscle;
  final List<String> secondaryMuscles;
  final ExerciseEquipment equipment;

  const ExerciseAnimationType({
    required this.displayName,
    required this.primaryMuscle,
    required this.secondaryMuscles,
    required this.equipment,
  });

  /// Maps ANY Spanish or English exercise name in CarviGym's catalog to the best 3D animation.
  static ExerciseAnimationType detect(String exerciseName, {String? muscleGroup}) {
    final s = _normalizeText(exerciseName);

    // Specific multi-word or disambiguated patterns checked first.
    if (_hasAny(s, ['bulgara', 'bulgarian', 'split squat'])) {
      return ExerciseAnimationType.bulgarianSplitSquat;
    }
    if (_hasAny(s, ['zancada', 'lunge', 'step up', 'step-up'])) {
      return ExerciseAnimationType.lunge;
    }
    if (_hasAny(s, ['curl femoral', 'leg curl', 'hamstring curl', 'femoral tumbado', 'femoral sentado', 'flexion femoral'])) {
      return ExerciseAnimationType.legCurl;
    }
    if (_hasAny(s, ['extensiones de cuadriceps', 'extension de cuadriceps', 'leg extension', 'quad extension', 'cuadriceps'])) {
      return ExerciseAnimationType.legExtension;
    }
    if (_hasAny(s, ['gemelo', 'calf', 'calves', 'pantorrilla', 'soleo'])) {
      return ExerciseAnimationType.calfRaise;
    }
    if (_hasAny(s, ['hip thrust', 'puente de gluteo', 'glute bridge'])) {
      return ExerciseAnimationType.hipThrust;
    }
    if (_hasAny(s, ['peso muerto rumano', 'romanian deadlift', 'rdl', 'rumano', 'romanian', 'buenos dias', 'good morning'])) {
      return ExerciseAnimationType.romanianDeadlift;
    }
    if (_hasAny(s, ['peso muerto', 'deadlift', 'patada de gluteo', 'glute kickback'])) {
      return ExerciseAnimationType.deadlift;
    }
    if (_hasAny(s, ['sentadilla', 'squat', 'prensa de piernas', 'press de piernas', 'leg press', 'hack', 'abduccion', 'abductor'])) {
      return ExerciseAnimationType.squat;
    }
    if (_hasAny(s, ['face pull', 'facepull'])) {
      return ExerciseAnimationType.facePull;
    }
    if (_hasAny(s, ['encogimiento', 'shrug'])) {
      return ExerciseAnimationType.shrugs;
    }
    if (_hasAny(s, ['press militar', 'militar', 'overhead press', 'shoulder press', 'ohp', 'press hombro', 'press de hombro', 'press arnold', 'arnold'])) {
      return ExerciseAnimationType.overheadPress;
    }
    // Check lateral / rear-delt raises BEFORE generic 'fly' / 'flyes' in cableChestFly/benchPress.
    if (_hasAny(s, ['elevaciones laterales', 'elevacion lateral', 'lateral raise', 'side raise', 'elevaciones frontales', 'front raise', 'pajaros', 'reverse fly', 'rear delt'])) {
      return ExerciseAnimationType.lateralRaise;
    }
    if (_hasAny(s, ['extensiones en polea', 'extension en polea', 'tricep pushdown', 'triceps pushdown', 'cable pushdown', 'pushdown']) ||
        (_hasAny(s, ['tricep']) && _hasAny(s, ['polea', 'cable', 'cuerda']))) {
      return ExerciseAnimationType.cableTricepPushdown;
    }
    if (_hasAny(s, ['press frances', 'skullcrusher', 'skull crusher', 'tricep', 'patada de tricep', 'extension mancuerna sobre cabeza', 'fondos en banco', 'bench dip', 'press cerrado', 'close grip bench', 'close-grip bench', 'close grip press', 'close-grip press', 'kickback'])) {
      return ExerciseAnimationType.tricepExtension;
    }
    // Check bicep/wrist curls before generic 'flexion' so 'Flexión de Bíceps' never matches pushUp.
    if (_hasAny(s, ['curl', 'bicep', 'scott', 'preacher', 'martillo', 'hammer', 'concentrado', 'muneca', 'wrist'])) {
      return ExerciseAnimationType.bicepCurl;
    }
    if (_hasAny(s, ['jalon', 'pulldown', 'lat pull', 'pullover', 'pull-over', 'pull over'])) {
      return ExerciseAnimationType.latPulldown;
    }
    if (_hasAny(s, ['dominada', 'pull-up', 'pullup', 'pull up', 'chin-up', 'chinup', 'chin up'])) {
      return ExerciseAnimationType.pullUp;
    }
    if (_hasAny(s, ['remo sentado', 'remo en polea', 'remo en maquina', 'cable row', 'seated row', 'machine row', 'remo gironda', 'polea baja'])) {
      return ExerciseAnimationType.seatedCableRow;
    }
    if (_hasAny(s, ['remo', 'row', 'farmer'])) {
      return ExerciseAnimationType.barbellRow;
    }
    if (_hasAny(s, ['hip dip', 'hip-dip'])) {
      return ExerciseAnimationType.corePlankCrunch;
    }
    if (_hasAny(s, ['fondos en paralelas', 'fondos paralelas', 'parallel bar dip', 'chest dip', 'fondos', 'dips', 'dip'])) {
      return ExerciseAnimationType.parallelBarDips;
    }
    if (_hasAny(s, ['flexiones', 'flexion de pecho', 'flexion de brazo', 'push-up', 'pushup', 'push up'])) {
      return ExerciseAnimationType.pushUp;
    }
    if (_hasAny(s, ['press inclinado', 'incline bench', 'incline press', 'incline dumbbell']) ||
        (_hasAny(s, ['inclinado', 'incline']) &&
            _hasAny(s, ['press', 'banca', 'bench', 'chest', 'pectoral', 'mancuerna']))) {
      return ExerciseAnimationType.inclineBenchPress;
    }
    if (_hasAny(s, ['cruces en polea', 'cruce en polea', 'cruces de polea', 'cruce de polea', 'cable crossover', 'cable fly', 'pec deck', 'peck deck', 'aperturas', 'flyes', 'fly'])) {
      return ExerciseAnimationType.cableChestFly;
    }
    if (_hasAny(s, ['press banca', 'bench press', 'press declinado', 'decline press', 'press en maquina', 'chest press', 'pectoral'])) {
      return ExerciseAnimationType.benchPress;
    }
    if (_hasAny(s, ['elevacion de piernas', 'elevaciones de piernas', 'elevacion de rodillas', 'elevaciones de rodillas', 'rodillas colgado', 'leg raise', 'hanging leg', 'hanging knee', 'toes to bar'])) {
      return ExerciseAnimationType.hangingLegRaise;
    }
    if (_hasAny(s, ['crunch', 'plancha', 'plank', 'ab wheel', 'ab roller', 'woodchop', 'wood chop', 'abdominal', 'sit-up', 'situp', 'sit up', 'dead bug', 'hollow', 'pallof', 'bird dog', 'core', 'russian twist'])) {
      return ExerciseAnimationType.corePlankCrunch;
    }

    // Fallback to muscleGroup when name is unfamiliar or generic.
    if (muscleGroup != null && muscleGroup.trim().isNotEmpty) {
      final norm = AnatomyMuscleGroups.normalize(muscleGroup);
      return switch (norm) {
        'CHEST' => ExerciseAnimationType.benchPress,
        'QUADS' => ExerciseAnimationType.squat,
        'GLUTES' => ExerciseAnimationType.hipThrust,
        'HAMSTRINGS' || 'LOWER_BACK' => ExerciseAnimationType.deadlift,
        'LATS' => ExerciseAnimationType.pullUp,
        'TRAPS' => ExerciseAnimationType.shrugs,
        'BACK' => ExerciseAnimationType.barbellRow,
        'SHOULDERS' => ExerciseAnimationType.overheadPress,
        'BICEPS' || 'FOREARMS' => ExerciseAnimationType.bicepCurl,
        'TRICEPS' => ExerciseAnimationType.tricepExtension,
        'ABS' || 'CORE' => ExerciseAnimationType.corePlankCrunch,
        'CALVES' => ExerciseAnimationType.calfRaise,
        _ => ExerciseAnimationType.squat,
      };
    }

    return ExerciseAnimationType.squat;
  }

  static String _normalizeText(String input) {
    final lower = input.toLowerCase().trim();
    const replacements = {
      'á': 'a',
      'à': 'a',
      'ä': 'a',
      'é': 'e',
      'è': 'e',
      'ë': 'e',
      'í': 'i',
      'ì': 'i',
      'ï': 'i',
      'ó': 'o',
      'ò': 'o',
      'ö': 'o',
      'ú': 'u',
      'ù': 'u',
      'ü': 'u',
      'ñ': 'n',
    };
    final buf = StringBuffer();
    for (var i = 0; i < lower.length; i++) {
      final ch = lower[i];
      buf.write(replacements[ch] ?? ch);
    }
    return buf.toString();
  }

  static bool _hasAny(String text, List<String> needles) {
    for (final n in needles) {
      if (text.contains(n)) return true;
    }
    return false;
  }
}

/// Complete hierarchical 3D joint positions for a single animation frame.
class SkeletonPose3D {
  final Vec3 pelvis;
  final Vec3 torsoMid;
  final Vec3 chestCenter;
  final Vec3 neck;
  final Vec3 head;
  final Vec3 torsoFrontDir; // unit direction pointing out of athlete's chest

  final Vec3 leftShoulder;
  final Vec3 leftElbow;
  final Vec3 leftHand;

  final Vec3 rightShoulder;
  final Vec3 rightElbow;
  final Vec3 rightHand;

  final Vec3 leftHip;
  final Vec3 leftKnee;
  final Vec3 leftAnkle;
  final Vec3 leftToe;

  final Vec3 rightHip;
  final Vec3 rightKnee;
  final Vec3 rightAnkle;
  final Vec3 rightToe;

  const SkeletonPose3D({
    required this.pelvis,
    required this.torsoMid,
    required this.chestCenter,
    required this.neck,
    required this.head,
    required this.torsoFrontDir,
    required this.leftShoulder,
    required this.leftElbow,
    required this.leftHand,
    required this.rightShoulder,
    required this.rightElbow,
    required this.rightHand,
    required this.leftHip,
    required this.leftKnee,
    required this.leftAnkle,
    required this.leftToe,
    required this.rightHip,
    required this.rightKnee,
    required this.rightAnkle,
    required this.rightToe,
  });

  /// Shifts entire skeleton uniformly by [offset] (used to keep feet locked on floor).
  SkeletonPose3D translate(Vec3 offset) => SkeletonPose3D(
        pelvis: pelvis + offset,
        torsoMid: torsoMid + offset,
        chestCenter: chestCenter + offset,
        neck: neck + offset,
        head: head + offset,
        torsoFrontDir: torsoFrontDir,
        leftShoulder: leftShoulder + offset,
        leftElbow: leftElbow + offset,
        leftHand: leftHand + offset,
        rightShoulder: rightShoulder + offset,
        rightElbow: rightElbow + offset,
        rightHand: rightHand + offset,
        leftHip: leftHip + offset,
        leftKnee: leftKnee + offset,
        leftAnkle: leftAnkle + offset,
        leftToe: leftToe + offset,
        rightHip: rightHip + offset,
        rightKnee: rightKnee + offset,
        rightAnkle: rightAnkle + offset,
        rightToe: rightToe + offset,
      );

  /// Converts this articulated skeleton pose into an interior [XraySkeleton3D] descriptor.
  XraySkeleton3D get toXraySkeleton => XraySkeleton3D(
        pelvis: pelvis,
        torsoMid: torsoMid,
        chestCenter: chestCenter,
        neck: neck,
        head: head,
        torsoFrontDir: torsoFrontDir,
        leftShoulder: leftShoulder,
        leftElbow: leftElbow,
        leftHand: leftHand,
        rightShoulder: rightShoulder,
        rightElbow: rightElbow,
        rightHand: rightHand,
        leftHip: leftHip,
        leftKnee: leftKnee,
        leftAnkle: leftAnkle,
        leftToe: leftToe,
        rightHip: rightHip,
        rightKnee: rightKnee,
        rightAnkle: rightAnkle,
        rightToe: rightToe,
      );
}

/// Complete 3D geometry & biomechanical telemetry for one animated exercise frame.
class ExerciseFrame3D {
  final List<MeshFace3D> faces;
  final SkeletonPose3D pose;
  final double contraction;
  final ExercisePhase phase;
  final String primaryMuscle;
  final List<String> secondaryMuscles;
  final double repProgress;
  final int activeTempoSlot;
  final ExerciseTempo tempo;
  final BiomechanicalGuide3D? guide;
  final List<JointTorqueSpec3D> torqueJoints;

  const ExerciseFrame3D({
    required this.faces,
    required this.pose,
    required this.contraction,
    required this.phase,
    required this.primaryMuscle,
    required this.secondaryMuscles,
    this.repProgress = 0.0,
    this.activeTempoSlot = 0,
    this.tempo = const ExerciseTempo(3, 1, 1, 0),
    this.guide,
    this.torqueJoints = const [],
  });
}

/// Hierarchical 3D Analytic 2-Bone IK Exercise Rig & Sculpted Athletic Mannequin Builder.
class ExerciseRig3D {
  static const double floorY = -1.00;
  static const double benchTopY = -0.48;
  static const double _torsoLen = 0.56;
  static const double _upperArmLen = 0.31;
  static const double _forearmLen = 0.28;
  static const double _thighLen = 0.44;
  static const double _shinLen = 0.42;
  static const double _hipHalfX = 0.115;
  static const double _shoulderHalfX = 0.225;

  /// Canonical anatomical bone lengths exposed for biomechanical verification.
  static const double upperArmLength = _upperArmLen;
  static const double forearmLength = _forearmLen;
  static const double thighLength = _thighLen;
  static const double shinLength = _shinLen;

  static const Color _chassisColor = Color(0xFF1F2338);
  static const Color _jointColor = Color(0xFF151828);
  static const Color _inactiveMuscleColor = Color(0xFF2D3250);
  static const Color _chromeColor = Color(0xFFD2DCED);
  static const Color _knurlColor = Color(0xFF4C546B);
  static const Color _bumperColor = Color(0xFF181B2C);
  static const Color _rubberColor = Color(0xFF121422);
  static const Color _benchPadColor = Color(0xFF1B1D30);
  static const Color _steelFrameColor = Color(0xFF2C3147);

  static final Map<(ExerciseAnimationType, AvatarMorphology), List<Vec3>> _trajectoryCache = {};

  /// Canonical 4-phase resistance training tempo for each animated 3D movement.
  static ExerciseTempo tempoFor(ExerciseAnimationType type) => switch (type) {
        ExerciseAnimationType.romanianDeadlift ||
        ExerciseAnimationType.deadlift =>
          const ExerciseTempo(3, 1, 2, 0),
        ExerciseAnimationType.inclineBenchPress ||
        ExerciseAnimationType.bulgarianSplitSquat ||
        ExerciseAnimationType.parallelBarDips ||
        ExerciseAnimationType.squat ||
        ExerciseAnimationType.benchPress ||
        ExerciseAnimationType.pushUp ||
        ExerciseAnimationType.lunge ||
        ExerciseAnimationType.tricepExtension =>
          const ExerciseTempo(3, 1, 1, 0),
        ExerciseAnimationType.hangingLegRaise ||
        ExerciseAnimationType.corePlankCrunch ||
        ExerciseAnimationType.overheadPress =>
          const ExerciseTempo(2, 1, 2, 0),
        ExerciseAnimationType.shrugs => const ExerciseTempo(2, 2, 1, 0),
        ExerciseAnimationType.hipThrust ||
        ExerciseAnimationType.latPulldown ||
        ExerciseAnimationType.seatedCableRow ||
        ExerciseAnimationType.cableChestFly ||
        ExerciseAnimationType.cableTricepPushdown ||
        ExerciseAnimationType.facePull ||
        ExerciseAnimationType.pullUp ||
        ExerciseAnimationType.barbellRow ||
        ExerciseAnimationType.bicepCurl ||
        ExerciseAnimationType.lateralRaise ||
        ExerciseAnimationType.legCurl ||
        ExerciseAnimationType.legExtension ||
        ExerciseAnimationType.calfRaise =>
          const ExerciseTempo(2, 1, 1, 1),
      };

  /// Generates a complete sculpted 3D mannequin + equipment props frame for [type] at cycle [t] (`0.0..1.0`).
  static ExerciseFrame3D buildFrame(
    ExerciseAnimationType type,
    double t, {
    Color primaryAccent = const Color(0xFF00D9FF),
    Color secondaryAccent = const Color(0xFF7C5CFF),
    AvatarMorphology morphology = AvatarMorphology.athletic,
  }) {
    final cycle = t.isFinite ? (t % 1.0 + 1.0) % 1.0 : 0.0;
    final tempo = tempoFor(type);
    final wave = _computeBiomechanicalWave(cycle, startsConcentric(type), tempo);
    final rep = wave.rep; // 0 = neutral/extended start, 1 = peak depth/flexion
    final contraction = wave.contraction;
    final phase = wave.phase;

    final pose = _evaluatePose(type, rep, morphology: morphology);
    final faces = <MeshFace3D>[];

    // 1. Sculpted 3D gym equipment props (barbell, dumbbells, benches, cable towers, dip station, rig, mat).
    _addEquipmentProps(
      faces,
      type: type,
      pose: pose,
      rep: rep,
      accentColor: primaryAccent,
      secondaryAccent: secondaryAccent,
    );

    // 2. Sculpted 3D athletic mannequin built over zero-stretch 2-bone IK skeleton.
    _addMannequinGeometry(
      faces,
      pose: pose,
      primaryMuscle: type.primaryMuscle,
      secondaryMuscles: type.secondaryMuscles,
      contraction: contraction,
      primaryAccent: primaryAccent,
      secondaryAccent: secondaryAccent,
      morphology: morphology,
    );

    return ExerciseFrame3D(
      faces: faces,
      pose: pose,
      contraction: contraction,
      phase: phase,
      primaryMuscle: type.primaryMuscle,
      secondaryMuscles: type.secondaryMuscles,
      repProgress: rep,
      activeTempoSlot: wave.tempoSlot,
      tempo: tempo,
      guide: _buildBiomechanicalGuide(type, pose, rep),
      torqueJoints: _buildTorqueJoints(type, pose, contraction),
    );
  }

  /// Lazily cached 16-sample 3D motion trajectory arc along `rep ∈ [0.0..1.0]` for [type] & [morphology].
  static List<Vec3> trajectoryPath(
    ExerciseAnimationType type, {
    AvatarMorphology morphology = AvatarMorphology.athletic,
  }) {
    return _trajectoryCache.putIfAbsent((type, morphology), () {
      const sampleCount = 16;
      final pts = <Vec3>[];
      for (var i = 0; i < sampleCount; i++) {
        final rep = i / (sampleCount - 1);
        final pose = _evaluatePose(type, rep, morphology: morphology);
        pts.add(_trajectorySamplePoint(type, pose));
      }
      return List<Vec3>.unmodifiable(pts);
    });
  }

  static Vec3 _trajectorySamplePoint(ExerciseAnimationType type, SkeletonPose3D pose) {
    return switch (type) {
      ExerciseAnimationType.squat ||
      ExerciseAnimationType.benchPress ||
      ExerciseAnimationType.inclineBenchPress ||
      ExerciseAnimationType.deadlift ||
      ExerciseAnimationType.romanianDeadlift ||
      ExerciseAnimationType.overheadPress ||
      ExerciseAnimationType.barbellRow ||
      ExerciseAnimationType.latPulldown ||
      ExerciseAnimationType.seatedCableRow =>
        pose.leftHand.lerp(pose.rightHand, 0.5),
      ExerciseAnimationType.pullUp ||
      ExerciseAnimationType.pushUp ||
      ExerciseAnimationType.corePlankCrunch ||
      ExerciseAnimationType.parallelBarDips =>
        pose.chestCenter,
      ExerciseAnimationType.bicepCurl ||
      ExerciseAnimationType.tricepExtension ||
      ExerciseAnimationType.lateralRaise ||
      ExerciseAnimationType.cableChestFly ||
      ExerciseAnimationType.cableTricepPushdown ||
      ExerciseAnimationType.facePull ||
      ExerciseAnimationType.shrugs =>
        pose.leftHand,
      ExerciseAnimationType.lunge ||
      ExerciseAnimationType.bulgarianSplitSquat ||
      ExerciseAnimationType.hipThrust =>
        pose.pelvis,
      ExerciseAnimationType.legCurl ||
      ExerciseAnimationType.legExtension ||
      ExerciseAnimationType.calfRaise ||
      ExerciseAnimationType.hangingLegRaise =>
        pose.leftAnkle.lerp(pose.rightAnkle, 0.5),
    };
  }

  /// Dynamic grounded contact shadow anchor positions on `floorY` for [pose] and [type].
  static List<Vec3> shadowAnchors(SkeletonPose3D pose, ExerciseAnimationType type) {
    return switch (type) {
      ExerciseAnimationType.benchPress ||
      ExerciseAnimationType.inclineBenchPress =>
        [
          pose.leftAnkle.lerp(pose.leftToe, 0.5),
          pose.rightAnkle.lerp(pose.rightToe, 0.5),
          const Vec3(0, floorY, -0.42),
          const Vec3(0, floorY, 0.42),
        ],
      ExerciseAnimationType.hipThrust => [
          pose.leftAnkle.lerp(pose.leftToe, 0.5),
          pose.rightAnkle.lerp(pose.rightToe, 0.5),
          const Vec3(-0.36, floorY, -0.35),
          const Vec3(0.36, floorY, -0.35),
        ],
      ExerciseAnimationType.bulgarianSplitSquat => [
          pose.leftAnkle.lerp(pose.leftToe, 0.5),
          const Vec3(0, floorY, -0.56),
        ],
      ExerciseAnimationType.legCurl ||
      ExerciseAnimationType.legExtension =>
        const [
          Vec3(0, floorY, -0.35),
          Vec3(0, floorY, 0.35),
        ],
      ExerciseAnimationType.pushUp => [
          pose.leftHand,
          pose.rightHand,
          pose.leftToe,
          pose.rightToe,
        ],
      ExerciseAnimationType.corePlankCrunch => [
          pose.pelvis,
          pose.leftAnkle.lerp(pose.leftToe, 0.5),
          pose.rightAnkle.lerp(pose.rightToe, 0.5),
        ],
      ExerciseAnimationType.pullUp ||
      ExerciseAnimationType.hangingLegRaise =>
        [
          const Vec3(-0.64, floorY, 0.0),
          const Vec3(0.64, floorY, 0.0),
          pose.pelvis,
        ],
      ExerciseAnimationType.parallelBarDips => [
          const Vec3(-0.33, floorY, -0.34),
          const Vec3(0.33, floorY, -0.34),
          pose.pelvis,
        ],
      ExerciseAnimationType.latPulldown => [
          pose.leftAnkle.lerp(pose.leftToe, 0.5),
          pose.rightAnkle.lerp(pose.rightToe, 0.5),
          const Vec3(0, floorY, 0.02),
          const Vec3(0, floorY, 0.44),
        ],
      ExerciseAnimationType.seatedCableRow => const [
          Vec3(0, floorY, -0.28),
          Vec3(0, floorY, 0.72),
        ],
      ExerciseAnimationType.cableChestFly => [
          pose.leftAnkle.lerp(pose.leftToe, 0.5),
          pose.rightAnkle.lerp(pose.rightToe, 0.5),
          const Vec3(-0.88, floorY, -0.28),
          const Vec3(0.88, floorY, -0.28),
        ],
      ExerciseAnimationType.cableTricepPushdown ||
      ExerciseAnimationType.facePull =>
        [
          pose.leftAnkle.lerp(pose.leftToe, 0.5),
          pose.rightAnkle.lerp(pose.rightToe, 0.5),
          const Vec3(0, floorY, 0.70),
        ],
      _ => [
          pose.leftAnkle.lerp(pose.leftToe, 0.5),
          pose.rightAnkle.lerp(pose.rightToe, 0.5),
        ],
    };
  }

  /// Exercises that start from rest and contract upward/inward first.
  static bool startsConcentric(ExerciseAnimationType type) => switch (type) {
        ExerciseAnimationType.bicepCurl ||
        ExerciseAnimationType.pullUp ||
        ExerciseAnimationType.barbellRow ||
        ExerciseAnimationType.lateralRaise ||
        ExerciseAnimationType.legCurl ||
        ExerciseAnimationType.legExtension ||
        ExerciseAnimationType.corePlankCrunch ||
        ExerciseAnimationType.calfRaise ||
        ExerciseAnimationType.overheadPress ||
        ExerciseAnimationType.hipThrust ||
        ExerciseAnimationType.latPulldown ||
        ExerciseAnimationType.seatedCableRow ||
        ExerciseAnimationType.cableChestFly ||
        ExerciseAnimationType.cableTricepPushdown ||
        ExerciseAnimationType.facePull ||
        ExerciseAnimationType.hangingLegRaise ||
        ExerciseAnimationType.shrugs =>
          true,
        ExerciseAnimationType.squat ||
        ExerciseAnimationType.benchPress ||
        ExerciseAnimationType.deadlift ||
        ExerciseAnimationType.tricepExtension ||
        ExerciseAnimationType.pushUp ||
        ExerciseAnimationType.lunge ||
        ExerciseAnimationType.inclineBenchPress ||
        ExerciseAnimationType.romanianDeadlift ||
        ExerciseAnimationType.bulgarianSplitSquat ||
        ExerciseAnimationType.parallelBarDips =>
          false,
      };

  static double _smoothstep(double x) {
    final c = x.clamp(0.0, 1.0);
    return c * c * (3.0 - 2.0 * c);
  }

  static ({double rep, double contraction, ExercisePhase phase, int tempoSlot})
      _computeBiomechanicalWave(
    double t,
    bool concentricFirst,
    ExerciseTempo tempo,
  ) {
    if (concentricFirst) {
      // 0.00..0.40: Concentric drive (slot 2) -> 0.40..0.55: Peak Squeeze Pause (rep == 1.0 at t=0.45..0.55!)
      // -> 0.55..0.94: Eccentric lower (slot 0) -> 0.94..1.00: Bottom Reset Pause
      final peakPauseSlot = tempo.topPause > 0 ? 3 : 1;
      final resetPauseSlot = tempo.topPause > 0 ? 1 : 3;
      if (t < 0.40) {
        final u = _smoothstep(t / 0.40);
        return (
          rep: u,
          contraction: 0.25 + 0.75 * u,
          phase: ExercisePhase.concentric,
          tempoSlot: 2,
        );
      } else if (t < 0.55) {
        return (
          rep: 1.0,
          contraction: 1.0,
          phase: ExercisePhase.pause,
          tempoSlot: peakPauseSlot,
        );
      } else if (t < 0.94) {
        final u = 1.0 - _smoothstep((t - 0.55) / 0.39);
        return (
          rep: u,
          contraction: 0.18 + 0.62 * u,
          phase: ExercisePhase.eccentric,
          tempoSlot: 0,
        );
      } else {
        return (
          rep: 0.0,
          contraction: 0.18,
          phase: ExercisePhase.pause,
          tempoSlot: resetPauseSlot,
        );
      }
    } else {
      // 0.00..0.44: Controlled Eccentric descent (slot 0) -> 0.44..0.55: Bottom Pause (slot 1; rep == 1.0 at t=0.45..0.55!)
      // -> 0.55..0.92: Concentric drive (slot 2) -> 0.92..1.00: Lockout Pause (slot 3)
      if (t < 0.44) {
        final u = _smoothstep(t / 0.44);
        return (
          rep: u,
          contraction: 0.22 + 0.58 * u,
          phase: ExercisePhase.eccentric,
          tempoSlot: 0,
        );
      } else if (t < 0.55) {
        return (
          rep: 1.0,
          contraction: 0.94,
          phase: ExercisePhase.pause,
          tempoSlot: 1,
        );
      } else if (t < 0.92) {
        final u = 1.0 - _smoothstep((t - 0.55) / 0.37);
        // Peak muscle tension during explosive concentric drive out of the hole.
        final drive = math.sin(((t - 0.55) / 0.37) * math.pi);
        return (
          rep: u,
          contraction: (0.45 + 0.55 * math.max(u, drive)).clamp(0.0, 1.0),
          phase: ExercisePhase.concentric,
          tempoSlot: 2,
        );
      } else {
        return (
          rep: 0.0,
          contraction: 0.25,
          phase: ExercisePhase.pause,
          tempoSlot: 3,
        );
      }
    }
  }

  /// Builds the live 3D biomechanical depth/touch/plumb/lockout/squeeze reference guide for [type].
  static BiomechanicalGuide3D _buildBiomechanicalGuide(
    ExerciseAnimationType type,
    SkeletonPose3D pose,
    double rep,
  ) {
    final atPeak = rep >= 0.86;
    return switch (type) {
      ExerciseAnimationType.squat ||
      ExerciseAnimationType.bulgarianSplitSquat ||
      ExerciseAnimationType.lunge =>
        BiomechanicalGuide3D(
          kind: BiomechanicalGuideKind.depthPlane,
          center: Vec3(0, pose.leftKnee.y, pose.pelvis.z * 0.5),
          axisA: Vec3.unitX,
          axisB: Vec3.unitZ,
          halfExtentA: 0.42,
          halfExtentB: 0.34,
          targetReached: pose.pelvis.y <= pose.leftKnee.y + 0.08 || atPeak,
          label: 'Paralelo',
        ),
      ExerciseAnimationType.benchPress ||
      ExerciseAnimationType.inclineBenchPress ||
      ExerciseAnimationType.pushUp ||
      ExerciseAnimationType.parallelBarDips ||
      ExerciseAnimationType.latPulldown =>
        BiomechanicalGuide3D(
          kind: BiomechanicalGuideKind.touchStrip,
          center: pose.chestCenter + pose.torsoFrontDir * 0.145,
          axisA: Vec3.unitX,
          axisB: (pose.neck - pose.pelvis).normalized(),
          halfExtentA: 0.36,
          halfExtentB: 0.09,
          targetReached: atPeak,
          label: 'Contacto',
        ),
      ExerciseAnimationType.deadlift ||
      ExerciseAnimationType.romanianDeadlift ||
      ExerciseAnimationType.overheadPress =>
        BiomechanicalGuide3D(
          kind: BiomechanicalGuideKind.verticalPlumb,
          center: Vec3(
            0,
            type == ExerciseAnimationType.overheadPress ? 0.18 : -0.42,
            (pose.leftHand.z + pose.rightHand.z) * 0.5,
          ),
          axisA: Vec3.unitX,
          axisB: Vec3.unitY,
          halfExtentA: 0.34,
          halfExtentB: type == ExerciseAnimationType.overheadPress ? 0.72 : 0.52,
          targetReached: atPeak,
          label: 'Plomada',
        ),
      ExerciseAnimationType.hipThrust => BiomechanicalGuide3D(
          kind: BiomechanicalGuideKind.lockoutPlane,
          center: Vec3(0, benchTopY + 0.14, 0.10),
          axisA: Vec3.unitX,
          axisB: Vec3.unitZ,
          halfExtentA: 0.36,
          halfExtentB: 0.48,
          targetReached: atPeak,
          label: 'Bloqueo',
        ),
      _ => BiomechanicalGuide3D(
          kind: BiomechanicalGuideKind.squeezeBeacon,
          center: _trajectorySamplePoint(type, pose),
          axisA: Vec3.unitX,
          axisB: Vec3.unitY,
          halfExtentA: 0.11,
          halfExtentB: 0.11,
          targetReached: atPeak,
          label: 'Pico',
        ),
    };
  }

  /// Selects the 1–2 primary biomechanical working joints for X-Ray live angle & torque rings.
  static List<JointTorqueSpec3D> _buildTorqueJoints(
    ExerciseAnimationType type,
    SkeletonPose3D pose,
    double contraction,
  ) {
    return switch (type) {
      ExerciseAnimationType.squat ||
      ExerciseAnimationType.lunge ||
      ExerciseAnimationType.bulgarianSplitSquat =>
        [
          JointTorqueSpec3D(
            joint: pose.leftKnee,
            parent: pose.leftHip,
            child: pose.leftAnkle,
            loadFactor: contraction,
          ),
          JointTorqueSpec3D(
            joint: pose.leftHip,
            parent: pose.chestCenter,
            child: pose.leftKnee,
            loadFactor: contraction * 0.90,
          ),
        ],
      ExerciseAnimationType.deadlift ||
      ExerciseAnimationType.romanianDeadlift ||
      ExerciseAnimationType.hipThrust =>
        [
          JointTorqueSpec3D(
            joint: pose.leftHip,
            parent: pose.chestCenter,
            child: pose.leftKnee,
            loadFactor: contraction,
          ),
          JointTorqueSpec3D(
            joint: pose.leftKnee,
            parent: pose.leftHip,
            child: pose.leftAnkle,
            loadFactor: contraction * 0.65,
          ),
        ],
      ExerciseAnimationType.legCurl ||
      ExerciseAnimationType.legExtension =>
        [
          JointTorqueSpec3D(
            joint: pose.leftKnee,
            parent: pose.leftHip,
            child: pose.leftAnkle,
            loadFactor: contraction,
          ),
        ],
      ExerciseAnimationType.calfRaise => [
          JointTorqueSpec3D(
            joint: pose.leftAnkle,
            parent: pose.leftKnee,
            child: pose.leftToe,
            loadFactor: contraction,
          ),
        ],
      ExerciseAnimationType.hangingLegRaise ||
      ExerciseAnimationType.corePlankCrunch =>
        [
          JointTorqueSpec3D(
            joint: pose.leftHip,
            parent: pose.chestCenter,
            child: pose.leftKnee,
            loadFactor: contraction,
          ),
        ],
      ExerciseAnimationType.lateralRaise ||
      ExerciseAnimationType.cableChestFly ||
      ExerciseAnimationType.shrugs =>
        [
          JointTorqueSpec3D(
            joint: pose.leftShoulder,
            parent: pose.pelvis,
            child: pose.leftElbow,
            loadFactor: contraction,
          ),
        ],
      _ => [
          JointTorqueSpec3D(
            joint: pose.leftElbow,
            parent: pose.leftShoulder,
            child: pose.leftHand,
            loadFactor: contraction,
          ),
          JointTorqueSpec3D(
            joint: pose.leftShoulder,
            parent: pose.pelvis,
            child: pose.leftElbow,
            loadFactor: contraction * 0.82,
          ),
        ],
    };
  }

  // ---------------------------------------------------------------------------
  // Analytic 2-Bone IK & Grounded Foot Placement Helpers

  /// Exact law-of-cosines 2-bone IK solver guaranteeing zero bone stretching
  /// (`|mid - root| == len1`, `|end - mid| == len2`) and clean reach clamping.
  static ({Vec3 mid, Vec3 end}) _solveTwoBoneIK(
    Vec3 root,
    Vec3 target,
    double len1,
    double len2,
    Vec3 poleHint,
  ) {
    final diff = target - root;
    final rawDist = diff.length;
    final minReach = (len1 - len2).abs() + 0.005;
    final maxReach = len1 + len2 - 0.005;

    final Vec3 dir;
    if (rawDist < 1e-6 || !rawDist.isFinite) {
      dir = poleHint.lengthSquared > 1e-6 ? poleHint.normalized() : -Vec3.unitY;
    } else {
      dir = diff / rawDist;
    }

    final d = rawDist.clamp(minReach, maxReach);
    final clampedEnd = root + dir * d;

    final a = ((len1 * len1 - len2 * len2 + d * d) / (2.0 * d)).clamp(-len1, len1);
    final h = math.sqrt(math.max(0.0, len1 * len1 - a * a));

    var bendDir = poleHint - dir * poleHint.dot(dir);
    if (bendDir.lengthSquared < 1e-6) {
      final fallback = dir.x.abs() < 0.8 ? Vec3.unitX : Vec3.unitZ;
      bendDir = fallback - dir * fallback.dot(dir);
    }
    bendDir = bendDir.normalized();

    final mid = root + dir * a + bendDir * h;
    return (mid: mid, end: clampedEnd);
  }

  /// Places an athletic foot flush on [floor] (`ankle.y = floor + 0.068`, `toe.y = floor + 0.036`).
  static ({Vec3 ankle, Vec3 toe}) _plantFoot(
    double x,
    double z, {
    double floor = floorY,
    double toeOutX = 0.0,
  }) {
    final ankle = Vec3(x, floor + 0.068, z);
    final toe = Vec3(x + toeOutX, floor + 0.036, z + 0.142);
    return (ankle: ankle, toe: toe);
  }

  // ---------------------------------------------------------------------------
  // 27 Zero-Stretch 2-Bone IK Pose Evaluators

  static SkeletonPose3D _evaluatePose(
    ExerciseAnimationType type,
    double rep, {
    AvatarMorphology morphology = AvatarMorphology.athletic,
  }) {
    return switch (type) {
      ExerciseAnimationType.squat => _poseSquat(rep),
      ExerciseAnimationType.benchPress => _poseBenchPress(rep),
      ExerciseAnimationType.deadlift => _poseDeadlift(rep),
      ExerciseAnimationType.overheadPress => _poseOverheadPress(rep),
      ExerciseAnimationType.pullUp => _posePullUp(rep),
      ExerciseAnimationType.barbellRow => _poseBarbellRow(rep),
      ExerciseAnimationType.bicepCurl => _poseBicepCurl(rep, morphology: morphology),
      ExerciseAnimationType.tricepExtension => _poseTricepExtension(rep),
      ExerciseAnimationType.pushUp => _posePushUp(rep),
      ExerciseAnimationType.lunge => _poseLunge(rep),
      ExerciseAnimationType.lateralRaise => _poseLateralRaise(rep),
      ExerciseAnimationType.legCurl => _poseLegCurl(rep),
      ExerciseAnimationType.legExtension => _poseLegExtension(rep),
      ExerciseAnimationType.corePlankCrunch => _poseCorePlankCrunch(rep),
      ExerciseAnimationType.calfRaise => _poseCalfRaise(rep),
      ExerciseAnimationType.inclineBenchPress => _poseInclineBenchPress(rep),
      ExerciseAnimationType.romanianDeadlift => _poseRomanianDeadlift(rep),
      ExerciseAnimationType.hipThrust => _poseHipThrust(rep),
      ExerciseAnimationType.bulgarianSplitSquat =>
        _poseBulgarianSplitSquat(rep, morphology: morphology),
      ExerciseAnimationType.latPulldown => _poseLatPulldown(rep),
      ExerciseAnimationType.seatedCableRow => _poseSeatedCableRow(rep),
      ExerciseAnimationType.cableChestFly => _poseCableChestFly(rep),
      ExerciseAnimationType.cableTricepPushdown => _poseCableTricepPushdown(rep),
      ExerciseAnimationType.facePull => _poseFacePull(rep),
      ExerciseAnimationType.parallelBarDips => _poseParallelBarDips(rep),
      ExerciseAnimationType.hangingLegRaise => _poseHangingLegRaise(rep),
      ExerciseAnimationType.shrugs => _poseShrugs(rep, morphology: morphology),
    };
  }

  /// Shifts entire skeleton uniformly so flat athletic shoe soles sit flush on [targetFloorY].
  static SkeletonPose3D _groundPose(SkeletonPose3D pose, {double targetFloorY = floorY}) {
    final minY = math.min(
      math.min(pose.leftAnkle.y, pose.leftToe.y),
      math.min(pose.rightAnkle.y, pose.rightToe.y),
    );
    final shift = targetFloorY - (minY - 0.036);
    return pose.translate(Vec3(0, shift, 0));
  }

  /// Builds standard symmetric upright torso from pelvis + forward pitch angle (`rad > 0` leans forward toward +Z).
  static ({
    Vec3 torsoMid,
    Vec3 chestCenter,
    Vec3 neck,
    Vec3 head,
    Vec3 torsoFront,
    Vec3 leftShoulder,
    Vec3 rightShoulder,
  }) _torsoChain(Vec3 pelvis, double pitchRad, {double shoulderHalfX = _shoulderHalfX}) {
    final upDir = Vec3(0, math.cos(pitchRad), math.sin(pitchRad)).normalized();
    final frontDir = Vec3(0, -math.sin(pitchRad), math.cos(pitchRad)).normalized();
    final torsoMid = pelvis + upDir * (_torsoLen * 0.48);
    final chestCenter = pelvis + upDir * (_torsoLen * 0.88);
    final neck = pelvis + upDir * (_torsoLen + 0.09);
    final head = neck + upDir * 0.19 + frontDir * 0.02;
    final ls = chestCenter + Vec3(shoulderHalfX, 0, 0);
    final rs = chestCenter + Vec3(-shoulderHalfX, 0, 0);
    return (
      torsoMid: torsoMid,
      chestCenter: chestCenter,
      neck: neck,
      head: head,
      torsoFront: frontDir,
      leftShoulder: ls,
      rightShoulder: rs,
    );
  }

  /// Evaluates an exact-length leg chain from hip given sagittal thigh & shin angles.
  static ({Vec3 knee, Vec3 ankle, Vec3 toe}) _legChain(
    Vec3 hip, {
    required double thighAngle, // 0 = straight down (-Y), +pi/2 = horizontal forward (+Z)
    required double shinAngle, // 0 = straight down (-Y), -pi/2 = horizontal back (-Z)
    double flareX = 0.0,
  }) {
    final thighDir = Vec3(flareX, -math.cos(thighAngle), math.sin(thighAngle)).normalized();
    final knee = hip + thighDir * _thighLen;
    final shinDir = Vec3(flareX * 0.3, -math.cos(shinAngle), math.sin(shinAngle)).normalized();
    final ankle = knee + shinDir * _shinLen;
    final toe = ankle + const Vec3(0, -0.032, 0.142);
    return (knee: knee, ankle: ankle, toe: toe);
  }

  /// 1. Barbell Back Squat: deep hip drop, exact leg lengths, 2-bone IK arms gripping trap bar.
  static SkeletonPose3D _poseSquat(double rep) {
    final shinLean = 0.06 + 0.44 * rep;
    final thighTilt = 0.08 + 1.38 * rep;
    final torsoLean = 0.06 + 0.48 * rep;

    final lFoot = _plantFoot(0.155, 0.0, toeOutX: 0.02);
    final rFoot = _plantFoot(-0.155, 0.0, toeOutX: -0.02);

    // Exact-length shin & thigh vectors with slight athletic knee-out tracking.
    final kneeX = 0.155 + 0.030 * rep;
    final dxShin = kneeX - lFoot.ankle.x;
    final rShinYZ = math.sqrt(_shinLen * _shinLen - dxShin * dxShin);
    final lKnee = lFoot.ankle + Vec3(dxShin, math.cos(shinLean) * rShinYZ, math.sin(shinLean) * rShinYZ);
    final rKnee = rFoot.ankle + Vec3(-dxShin, math.cos(shinLean) * rShinYZ, math.sin(shinLean) * rShinYZ);

    final dxThigh = _hipHalfX - kneeX;
    final rThighYZ = math.sqrt(_thighLen * _thighLen - dxThigh * dxThigh);
    final lHip = lKnee + Vec3(dxThigh, math.cos(thighTilt) * rThighYZ, -math.sin(thighTilt) * rThighYZ);
    final rHip = rKnee + Vec3(-dxThigh, math.cos(thighTilt) * rThighYZ, -math.sin(thighTilt) * rThighYZ);
    final pelvis = lHip.lerp(rHip, 0.5);

    final t = _torsoChain(pelvis, torsoLean);
    final spineUp = (t.neck - pelvis).normalized();
    final barShelf = t.chestCenter + spineUp * 0.085 - t.torsoFront * 0.115;
    final lHandTarget = Vec3(0.38, barShelf.y, barShelf.z);
    final rHandTarget = Vec3(-0.38, barShelf.y, barShelf.z);

    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.45, -1.0, -0.35),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.45, -1.0, -0.35),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lKnee,
      leftAnkle: lFoot.ankle,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rFoot.ankle,
      rightToe: rFoot.toe,
    );
  }

  /// 2. Barbell Bench Press: supine flush on `benchTopY` (-0.48), 2-bone IK arms (45° tuck) & legs.
  static SkeletonPose3D _poseBenchPress(double rep) {
    const bodyY = benchTopY + 0.132; // -0.348 -> upper back rests dead-flush on benchTopY (-0.480)
    const pelvis = Vec3(0, bodyY + 0.018, 0.24); // lHip.y = -0.330 -> gluteBot = -0.480!
    const torsoMid = Vec3(0, bodyY + 0.010, -0.02);
    const chestCenter = Vec3(0, bodyY, -0.26);
    const neck = Vec3(0, bodyY - 0.020, -0.38);
    const head = Vec3(0, bodyY - 0.034, -0.52); // headBot = -0.480 flush on bench!

    const lShoulder = Vec3(_shoulderHalfX, bodyY + 0.012, -0.25);
    const rShoulder = Vec3(-_shoulderHalfX, bodyY + 0.012, -0.25);

    const chestTopY = bodyY + 0.132; // -0.216
    final barTopY = lShoulder.y + 0.51; // +0.174 (rawDist = 0.528 <= 0.585)
    const barBotY = chestTopY + 0.022; // -0.194 (crisp chest hover)
    final barY = barTopY + (barBotY - barTopY) * rep;
    final barZ = -0.24 + 0.05 * rep;

    final lHandTarget = Vec3(0.36, barY, barZ);
    final rHandTarget = Vec3(-0.36, barY, barZ);
    final lArm = _solveTwoBoneIK(
      lShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.70, -0.50, 0.45),
    );
    final rArm = _solveTwoBoneIK(
      rShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.70, -0.50, 0.45),
    );

    const lHip = Vec3(_hipHalfX, bodyY + 0.018, 0.24);
    const rHip = Vec3(-_hipHalfX, bodyY + 0.018, 0.24);
    final lFoot = _plantFoot(0.28, 0.72, toeOutX: 0.03);
    final rFoot = _plantFoot(-0.28, 0.72, toeOutX: -0.03);
    final lLeg = _solveTwoBoneIK(
      lHip,
      lFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(0.50, 0.85, 0.60),
    );
    final rLeg = _solveTwoBoneIK(
      rHip,
      rFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(-0.50, 0.85, 0.60),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: torsoMid,
      chestCenter: chestCenter,
      neck: neck,
      head: head,
      torsoFrontDir: Vec3.unitY,
      leftShoulder: lShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: rShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lLeg.mid,
      leftAnkle: lLeg.end,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rLeg.mid,
      rightAnkle: rLeg.end,
      rightToe: rFoot.toe,
    );
  }

  /// 3. Conventional Barbell Deadlift: deep hip hinge, bumper plates flush on floorY, 2-bone IK arms.
  static SkeletonPose3D _poseDeadlift(double rep) {
    final shinLean = 0.04 + 0.36 * rep;
    final thighTilt = 0.06 + 1.29 * rep;
    final torsoLean = 0.05 + 1.16 * rep;

    final lFoot = _plantFoot(0.14, 0.0);
    final rFoot = _plantFoot(-0.14, 0.0);
    final lKnee = lFoot.ankle + Vec3(0, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final rKnee = rFoot.ankle + Vec3(0, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final lHip = lKnee + Vec3(0, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final rHip = rKnee + Vec3(0, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final pelvis = lHip.lerp(rHip, 0.5);

    final t = _torsoChain(pelvis, torsoLean);
    final barZ = 0.14 + 0.07 * rep;
    final barY = math.max(floorY + 0.172, t.leftShoulder.y - 0.562);
    final lHandTarget = Vec3(0.28, barY, barZ);
    final rHandTarget = Vec3(-0.28, barY, barZ);

    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.25, 0.0, -1.0),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.25, 0.0, -1.0),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lKnee,
      leftAnkle: lFoot.ankle,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rFoot.ankle,
      rightToe: rFoot.toe,
    );
  }

  /// 4. Overhead Press (Press Militar): chin-clearing smoothstep bar path + 2-bone arm IK.
  static SkeletonPose3D _poseOverheadPress(double rep) {
    final lLeg = _legChain(const Vec3(_hipHalfX, 0, 0), thighAngle: 0.05, shinAngle: -0.04);
    final rLeg = _legChain(const Vec3(-_hipHalfX, 0, 0), thighAngle: 0.05, shinAngle: -0.04);
    final torsoPitch = -0.09 * math.sin(rep * math.pi);
    final t = _torsoChain(Vec3.zero, torsoPitch);

    final barY = 0.54 + 0.50 * rep;
    final clearT = _smoothstep((rep - 0.48) / 0.52);
    final barZ = 0.168 + (0.02 - 0.168) * clearT;
    final lHandTarget = Vec3(0.32, barY, barZ);
    final rHandTarget = Vec3(-0.32, barY, barZ);

    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.55, -0.65, 0.75),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.55, -0.65, 0.75),
    );

    return _groundPose(SkeletonPose3D(
      pelvis: Vec3.zero,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: const Vec3(_hipHalfX, 0, 0),
      leftKnee: lLeg.knee,
      leftAnkle: lLeg.ankle,
      leftToe: lLeg.toe,
      rightHip: const Vec3(-_hipHalfX, 0, 0),
      rightKnee: rLeg.knee,
      rightAnkle: rLeg.ankle,
      rightToe: rLeg.toe,
    ));
  }

  /// 5. Pull-Up (Dominadas): hands locked on bar at y = 1.04, 2-bone IK arms, clean head & floor clearance.
  static SkeletonPose3D _posePullUp(double rep) {
    const barY = 1.04;
    const lHandTarget = Vec3(0.35, barY, 0.0);
    const rHandTarget = Vec3(-0.35, barY, 0.0);

    final pelvisY = 0.00 + 0.40 * rep;
    final pelvisZ = -0.06 - 0.08 * rep;
    final pelvis = Vec3(0, pelvisY, pelvisZ);
    final t = _torsoChain(pelvis, -0.07 - 0.12 * rep);

    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.75, -0.60, 0.20),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.75, -0.60, 0.20),
    );

    final lLeg = _legChain(
      pelvis + const Vec3(_hipHalfX, 0, 0),
      thighAngle: 0.14 * rep,
      shinAngle: -0.45 - 0.35 * rep,
    );
    final rLeg = _legChain(
      pelvis + const Vec3(-_hipHalfX, 0, 0),
      thighAngle: 0.14 * rep,
      shinAngle: -0.45 - 0.35 * rep,
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: pelvis + const Vec3(_hipHalfX, 0, 0),
      leftKnee: lLeg.knee,
      leftAnkle: lLeg.ankle,
      leftToe: lLeg.toe,
      rightHip: pelvis + const Vec3(-_hipHalfX, 0, 0),
      rightKnee: rLeg.knee,
      rightAnkle: rLeg.ankle,
      rightToe: rLeg.toe,
    );
  }

  /// 6. Bent-Over Barbell Row: 52° hip hinge, 2-bone IK arms rowing straight to navel/ribs.
  static SkeletonPose3D _poseBarbellRow(double rep) {
    const shinLean = 0.14;
    const thighTilt = 0.44;
    const torsoLean = 0.92;

    final lFoot = _plantFoot(0.15, 0.0);
    final rFoot = _plantFoot(-0.15, 0.0);
    final lKnee = lFoot.ankle + Vec3(0, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final rKnee = rFoot.ankle + Vec3(0, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final lHip = lKnee + Vec3(0, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final rHip = rKnee + Vec3(0, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final pelvis = lHip.lerp(rHip, 0.5);

    final t = _torsoChain(pelvis, torsoLean);
    final startHandL = Vec3(0.30, t.leftShoulder.y - 0.54, t.leftShoulder.z + 0.05);
    final endHandL = Vec3(0.28, t.torsoMid.y - 0.08, t.torsoMid.z + 0.10);
    final lHandTarget = startHandL.lerp(endHandL, rep);
    final rHandTarget = Vec3(-lHandTarget.x, lHandTarget.y, lHandTarget.z);

    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.45, 0.45, -1.0),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.45, 0.45, -1.0),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lKnee,
      leftAnkle: lFoot.ankle,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rFoot.ankle,
      rightToe: rFoot.toe,
    );
  }

  /// 7. Dumbbell Bicep Curl: anatomical carrying angle (`lElbow.x = 0.315`, `lHand.x = 0.365`;
  /// widened on `hypertrophy` to `dx1 = 0.104` for clean thigh clearance), exact bone lengths.
  static SkeletonPose3D _poseBicepCurl(
    double rep, {
    AvatarMorphology morphology = AvatarMorphology.athletic,
  }) {
    final lLeg = _legChain(const Vec3(_hipHalfX, 0, 0), thighAngle: 0.05, shinAngle: -0.03);
    final rLeg = _legChain(const Vec3(-_hipHalfX, 0, 0), thighAngle: 0.05, shinAngle: -0.03);
    final t = _torsoChain(Vec3.zero, 0.02);

    final dx1 = morphology == AvatarMorphology.hypertrophy
        ? 0.104
        : (0.315 - _shoulderHalfX); // 0.090 athletic carrying flare
    final dz1 = 0.02 + 0.03 * rep;
    final dy1 = -math.sqrt(_upperArmLen * _upperArmLen - dx1 * dx1 - dz1 * dz1);
    final lElbow = t.leftShoulder + Vec3(dx1, dy1, dz1);
    final rElbow = t.rightShoulder + Vec3(-dx1, dy1, dz1);

    const dx2 = 0.365 - 0.315; // 0.050 forearm carrying angle
    final rForeYZ = math.sqrt(_forearmLen * _forearmLen - dx2 * dx2);
    final curlAngle = -math.pi * 0.48 + 2.52 * rep;
    final lHand = lElbow + Vec3(dx2, math.sin(curlAngle) * rForeYZ, math.cos(curlAngle) * rForeYZ);
    final rHand = rElbow + Vec3(-dx2, math.sin(curlAngle) * rForeYZ, math.cos(curlAngle) * rForeYZ);

    return _groundPose(SkeletonPose3D(
      pelvis: Vec3.zero,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lElbow,
      leftHand: lHand,
      rightShoulder: t.rightShoulder,
      rightElbow: rElbow,
      rightHand: rHand,
      leftHip: const Vec3(_hipHalfX, 0, 0),
      leftKnee: lLeg.knee,
      leftAnkle: lLeg.ankle,
      leftToe: lLeg.toe,
      rightHip: const Vec3(-_hipHalfX, 0, 0),
      rightKnee: rLeg.knee,
      rightAnkle: rLeg.ankle,
      rightToe: rLeg.toe,
    ));
  }

  /// 8. Overhead Tricep Extension: 2-bone IK arms pinned high beside head, zero lockout snap.
  static SkeletonPose3D _poseTricepExtension(double rep) {
    final lLeg = _legChain(const Vec3(_hipHalfX, 0, 0), thighAngle: 0.06, shinAngle: -0.04);
    final rLeg = _legChain(const Vec3(-_hipHalfX, 0, 0), thighAngle: 0.06, shinAngle: -0.04);
    final t = _torsoChain(Vec3.zero, 0.03);

    final elbowPivotL = t.leftShoulder + const Vec3(-0.025, 0.305, 0.045);
    final elbowPivotR = t.rightShoulder + const Vec3(0.025, 0.305, 0.045);

    // Smooth overhead arc starting with slight soft-lockout micro-bend (rawDist <= 0.584).
    final extAngle = math.pi * 0.5 + 0.28 + 2.02 * rep;
    final lHandTarget =
        elbowPivotL + Vec3(-0.015, math.sin(extAngle) * 0.278, math.cos(extAngle) * 0.278);
    final rHandTarget =
        elbowPivotR + Vec3(0.015, math.sin(extAngle) * 0.278, math.cos(extAngle) * 0.278);

    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.06, 0.55, 0.85),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.06, 0.55, 0.85),
    );

    return _groundPose(SkeletonPose3D(
      pelvis: Vec3.zero,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: const Vec3(_hipHalfX, 0, 0),
      leftKnee: lLeg.knee,
      leftAnkle: lLeg.ankle,
      leftToe: lLeg.toe,
      rightHip: const Vec3(-_hipHalfX, 0, 0),
      rightKnee: rLeg.knee,
      rightAnkle: rLeg.ankle,
      rightToe: rLeg.toe,
    ));
  }

  /// 9. Athletic Push-Up: rigid plank pivoting on grounded toes, hands locked on mat, 2-bone IK arms.
  static SkeletonPose3D _posePushUp(double rep) {
    final bodyPitch = 0.36 - 0.26 * rep;
    final axis = Vec3(0, math.sin(bodyPitch), math.cos(bodyPitch)).normalized();
    final downNormal = Vec3(0, -math.cos(bodyPitch), math.sin(bodyPitch)).normalized();

    const lToe = Vec3(_hipHalfX, floorY + 0.036, -0.73);
    const rToe = Vec3(-_hipHalfX, floorY + 0.036, -0.73);
    const lAnkle = Vec3(_hipHalfX, floorY + 0.098, -0.815);
    const rAnkle = Vec3(-_hipHalfX, floorY + 0.098, -0.815);

    final lKnee = lAnkle + axis * _shinLen;
    final rKnee = rAnkle + axis * _shinLen;
    final lHip = lKnee + axis * _thighLen;
    final rHip = rKnee + axis * _thighLen;
    final pelvis = lHip.lerp(rHip, 0.5);
    final torsoMid = pelvis + axis * (_torsoLen * 0.48);
    final chestCenter = pelvis + axis * (_torsoLen * 0.88);
    final neck = pelvis + axis * (_torsoLen + 0.08);
    final head = pelvis + axis * (_torsoLen + 0.25);

    final lShoulder = chestCenter + const Vec3(_shoulderHalfX, 0, 0);
    final rShoulder = chestCenter + const Vec3(-_shoulderHalfX, 0, 0);

    // Hands stay 100% locked on mat (zero slide!).
    const lHandTarget = Vec3(0.28, floorY + 0.036, 0.58);
    const rHandTarget = Vec3(-0.28, floorY + 0.036, 0.58);
    final lArm = _solveTwoBoneIK(
      lShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.65, 0.25, -0.72),
    );
    final rArm = _solveTwoBoneIK(
      rShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.65, 0.25, -0.72),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: torsoMid,
      chestCenter: chestCenter,
      neck: neck,
      head: head,
      torsoFrontDir: downNormal,
      leftShoulder: lShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: rShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lKnee,
      leftAnkle: lAnkle,
      leftToe: lToe,
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: rToe,
    );
  }

  /// 10. Dumbbell Split Lunge: 2-bone IK on BOTH knees + exact 0.145 rear foot arc around ball of foot.
  static SkeletonPose3D _poseLunge(double rep) {
    final pelvis = Vec3(0, -0.22 - 0.26 * rep, -0.03);
    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.02);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, -0.02);

    // Front foot (left) flat on floor; rear foot (right) pivots cleanly at r = 0.145 around planted ball.
    final lFoot = _plantFoot(_hipHalfX + 0.02, 0.36);
    const rToe = Vec3(-_hipHalfX - 0.02, floorY + 0.036, -0.40);
    final heelAngle = 0.40 + 0.72 * rep;
    final rAnkle = rToe + Vec3(0, math.sin(heelAngle) * 0.145, -math.cos(heelAngle) * 0.145);

    final lLeg = _solveTwoBoneIK(
      lHip,
      lFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(0.04, 0.35, 1.0),
    );
    final rLeg = _solveTwoBoneIK(
      rHip,
      rAnkle,
      _thighLen,
      _shinLen,
      const Vec3(-0.04, -0.10, 1.0),
    );

    final t = _torsoChain(pelvis, 0.08 + 0.08 * rep);
    final upperDirL = const Vec3(0.20, -0.98, 0.0).normalized();
    final upperDirR = const Vec3(-0.20, -0.98, 0.0).normalized();
    final lElbow = t.leftShoulder + upperDirL * _upperArmLen;
    final rElbow = t.rightShoulder + upperDirR * _upperArmLen;
    final foreDirL = const Vec3(0.07, -0.995, 0.07).normalized();
    final foreDirR = const Vec3(-0.07, -0.995, 0.07).normalized();
    final lHand = lElbow + foreDirL * _forearmLen;
    final rHand = rElbow + foreDirR * _forearmLen;

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lElbow,
      leftHand: lHand,
      rightShoulder: t.rightShoulder,
      rightElbow: rElbow,
      rightHand: rHand,
      leftHip: lHip,
      leftKnee: lLeg.mid,
      leftAnkle: lLeg.end,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rLeg.mid,
      rightAnkle: rLeg.end,
      rightToe: rToe,
    );
  }

  /// 11. Dumbbell Lateral Raise: starts at `abd = 0.22` (zero thigh clip) with exact normalized bone lengths.
  static SkeletonPose3D _poseLateralRaise(double rep) {
    final lLeg = _legChain(const Vec3(_hipHalfX, 0, 0), thighAngle: 0.06, shinAngle: -0.04);
    final rLeg = _legChain(const Vec3(-_hipHalfX, 0, 0), thighAngle: 0.06, shinAngle: -0.04);
    final t = _torsoChain(Vec3.zero, 0.06);

    final abd = 0.22 + 1.32 * rep;
    final upperDirL = Vec3(math.sin(abd), -math.cos(abd), 0.14 * rep).normalized();
    final upperDirR = Vec3(-math.sin(abd), -math.cos(abd), 0.14 * rep).normalized();
    final lElbow = t.leftShoulder + upperDirL * _upperArmLen;
    final rElbow = t.rightShoulder + upperDirR * _upperArmLen;

    final foreAbd = abd - 0.14;
    final foreDirL = Vec3(math.sin(foreAbd), -math.cos(foreAbd), 0.26 * rep).normalized();
    final foreDirR = Vec3(-math.sin(foreAbd), -math.cos(foreAbd), 0.26 * rep).normalized();
    final lHand = lElbow + foreDirL * _forearmLen;
    final rHand = rElbow + foreDirR * _forearmLen;

    return _groundPose(SkeletonPose3D(
      pelvis: Vec3.zero,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lElbow,
      leftHand: lHand,
      rightShoulder: t.rightShoulder,
      rightElbow: rElbow,
      rightHand: rHand,
      leftHip: const Vec3(_hipHalfX, 0, 0),
      leftKnee: lLeg.knee,
      leftAnkle: lLeg.ankle,
      leftToe: lLeg.toe,
      rightHip: const Vec3(-_hipHalfX, 0, 0),
      rightKnee: rLeg.knee,
      rightAnkle: rLeg.ankle,
      rightToe: rLeg.toe,
    ));
  }

  /// 12. Lying Leg Curl: prone flush on `benchTopY`, knees aligned at `-0.58` edge, 2-bone IK arms.
  static SkeletonPose3D _poseLegCurl(double rep) {
    const bodyY = benchTopY + 0.132; // -0.348 -> chest rests flush on benchTopY (-0.48)
    const pelvis = Vec3(0, bodyY + 0.008, -0.14);
    const torsoMid = Vec3(0, bodyY + 0.008, 0.12);
    const chestCenter = Vec3(0, bodyY + 0.016, 0.34);
    const neck = Vec3(0, bodyY + 0.055, 0.45);
    const head = Vec3(0, bodyY + 0.115, 0.58);

    const lShoulder = Vec3(_shoulderHalfX, bodyY + 0.016, 0.34);
    const rShoulder = Vec3(-_shoulderHalfX, bodyY + 0.016, 0.34);
    const lHandTarget = Vec3(0.20, benchTopY - 0.04, 0.54);
    const rHandTarget = Vec3(-0.20, benchTopY - 0.04, 0.54);
    final lArm = _solveTwoBoneIK(
      lShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.75, -0.30, 0.35),
    );
    final rArm = _solveTwoBoneIK(
      rShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.75, -0.30, 0.35),
    );

    const lHip = Vec3(_hipHalfX, bodyY + 0.004, -0.14);
    const rHip = Vec3(-_hipHalfX, bodyY + 0.004, -0.14);
    // Exact _thighLen (0.44) puts knees cleanly at bench -Z edge (-0.58).
    final lKnee = lHip + const Vec3(0, 0, -_thighLen);
    final rKnee = rHip + const Vec3(0, 0, -_thighLen);

    final curlRad = 0.08 + 2.10 * rep;
    final shinOffset = Vec3(0, math.sin(curlRad) * _shinLen, -math.cos(curlRad) * _shinLen);
    final lAnkle = lKnee + shinOffset;
    final rAnkle = rKnee + shinOffset;
    final toeDir = Vec3(0, math.cos(curlRad) * 0.135, math.sin(curlRad) * 0.135);

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: torsoMid,
      chestCenter: chestCenter,
      neck: neck,
      head: head,
      torsoFrontDir: -Vec3.unitY,
      leftShoulder: lShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: rShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lKnee,
      leftAnkle: lAnkle,
      leftToe: lAnkle - toeDir,
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: rAnkle - toeDir,
    );
  }

  /// 13. Seated Leg Extension: seated on dedicated machine (seat ends +0.34, knees +0.40), 2-bone IK arms.
  static SkeletonPose3D _poseLegExtension(double rep) {
    const pelvis = Vec3(0, benchTopY + 0.105, -0.06);
    final t = _torsoChain(pelvis, -0.12);

    const lHandTarget = Vec3(0.24, benchTopY + 0.08, 0.04);
    const rHandTarget = Vec3(-0.24, benchTopY + 0.08, 0.04);
    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.45, -0.25, -0.85),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.45, -0.25, -0.85),
    );

    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.02);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, 0.02);
    final thighDirL = const Vec3(0.015, -0.020, _thighLen).normalized();
    final thighDirR = const Vec3(-0.015, -0.020, _thighLen).normalized();
    final lKnee = lHip + thighDirL * _thighLen; // z = +0.40 cleanly beyond seat edge +0.34
    final rKnee = rHip + thighDirR * _thighLen;

    final extRad = -math.pi * 0.48 + 1.48 * rep;
    final shinVec = Vec3(0, math.sin(extRad) * _shinLen, math.cos(extRad) * _shinLen);
    final lAnkle = lKnee + shinVec;
    final rAnkle = rKnee + shinVec;
    final toeVec = Vec3(0, math.cos(extRad) * 0.135, -math.sin(extRad) * 0.135);

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lKnee,
      leftAnkle: lAnkle,
      leftToe: lAnkle + toeVec,
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: rAnkle + toeVec,
    );
  }

  /// 14. Supine Core Crunch: pelvis flush on mat, 2-bone IK on BOTH knees & elbows (0.0% stretch!).
  static SkeletonPose3D _poseCorePlankCrunch(double rep) {
    const pelvis = Vec3(0, floorY + 0.155, 0.06);
    final curlAngle = 0.10 + 0.85 * rep;
    final upDir = Vec3(0, math.sin(curlAngle), -math.cos(curlAngle)).normalized();
    final frontDir = Vec3(0, math.cos(curlAngle), math.sin(curlAngle)).normalized();

    final torsoMid = pelvis + upDir * (_torsoLen * 0.46) + frontDir * (0.04 * rep);
    final chestCenter = pelvis + upDir * (_torsoLen * 0.88) + frontDir * (0.08 * rep);
    final neck = chestCenter + upDir * 0.16 + frontDir * (0.06 * rep);
    final head = neck + upDir * 0.16 + frontDir * (0.10 * rep);

    final lShoulder = chestCenter + const Vec3(_shoulderHalfX, 0, 0);
    final rShoulder = chestCenter + const Vec3(-_shoulderHalfX, 0, 0);

    final lHandTarget = head + const Vec3(0.115, 0.0, 0.02);
    final rHandTarget = head + const Vec3(-0.115, 0.0, 0.02);
    final lArm = _solveTwoBoneIK(
      lShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      (const Vec3(1.0, 0.0, 0.0) + frontDir * 0.45).normalized(),
    );
    final rArm = _solveTwoBoneIK(
      rShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      (const Vec3(-1.0, 0.0, 0.0) + frontDir * 0.45).normalized(),
    );

    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.02);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, 0.02);
    final lFoot = _plantFoot(0.135, 0.62);
    final rFoot = _plantFoot(-0.135, 0.62);
    final lLeg = _solveTwoBoneIK(
      lHip,
      lFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(0.05, 1.0, 0.0),
    );
    final rLeg = _solveTwoBoneIK(
      rHip,
      rFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(-0.05, 1.0, 0.0),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: torsoMid,
      chestCenter: chestCenter,
      neck: neck,
      head: head,
      torsoFrontDir: frontDir,
      leftShoulder: lShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: rShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lLeg.mid,
      leftAnkle: lLeg.end,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rLeg.mid,
      rightAnkle: rLeg.end,
      rightToe: rFoot.toe,
    );
  }

  /// 15. Standing Calf Raise: circular-arc plantarflexion (`r = 0.145`) on step block top `-0.894`.
  static SkeletonPose3D _poseCalfRaise(double rep) {
    const toeY = -0.894; // shoe sole sits flush on block top (-0.930 + 0.036)
    const lToe = Vec3(0.13, toeY, 0.10);
    const rToe = Vec3(-0.13, toeY, 0.10);

    final angle = -0.18 + 0.92 * rep;
    final ankleOffset = Vec3(0, math.sin(angle) * 0.145, -math.cos(angle) * 0.145);
    final lAnkle = lToe + ankleOffset;
    final rAnkle = rToe + ankleOffset;

    final shinDir = const Vec3(0.0, 0.999, 0.045).normalized();
    final lKnee = lAnkle + shinDir * _shinLen;
    final rKnee = rAnkle + shinDir * _shinLen;

    final thighDirL = const Vec3(-0.034, 0.999, -0.022).normalized();
    final thighDirR = const Vec3(0.034, 0.999, -0.022).normalized();
    final lHip = lKnee + thighDirL * _thighLen;
    final rHip = rKnee + thighDirR * _thighLen;
    final pelvis = lHip.lerp(rHip, 0.5);

    final t = _torsoChain(pelvis, 0.02);
    final upperDirL = const Vec3(0.20, -0.98, 0.0).normalized();
    final upperDirR = const Vec3(-0.20, -0.98, 0.0).normalized();
    final lElbow = t.leftShoulder + upperDirL * _upperArmLen;
    final rElbow = t.rightShoulder + upperDirR * _upperArmLen;
    final foreDirL = const Vec3(0.07, -0.995, 0.07).normalized();
    final foreDirR = const Vec3(-0.07, -0.995, 0.07).normalized();
    final lHand = lElbow + foreDirL * _forearmLen;
    final rHand = rElbow + foreDirR * _forearmLen;

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lElbow,
      leftHand: lHand,
      rightShoulder: t.rightShoulder,
      rightElbow: rElbow,
      rightHand: rHand,
      leftHip: lHip,
      leftKnee: lKnee,
      leftAnkle: lAnkle,
      leftToe: lToe,
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: rToe,
    );
  }

  /// 16. Incline Dumbbell Bench Press: spine flush on 35° angled backrest, 2-bone IK arms & legs.
  static SkeletonPose3D _poseInclineBenchPress(double rep) {
    const rad = 35.0 * math.pi / 180.0;
    final sin35 = math.sin(rad);
    final cos35 = math.cos(rad);
    final spineUp = Vec3(0, sin35, -cos35).normalized();
    final torsoFront = Vec3(0, cos35, sin35).normalized();

    const pelvis = Vec3(0, -0.36, 0.16);
    final torsoMid = pelvis + spineUp * (_torsoLen * 0.48);
    final chestCenter = pelvis + spineUp * (_torsoLen * 0.88);
    final neck = pelvis + spineUp * (_torsoLen + 0.09);
    final head = neck + spineUp * 0.19 + torsoFront * 0.02;

    final lShoulder = chestCenter + const Vec3(_shoulderHalfX, 0, 0);
    final rShoulder = chestCenter + const Vec3(-_shoulderHalfX, 0, 0);

    final lHandTarget = const Vec3(0.21, 0.44, -0.16).lerp(const Vec3(0.42, 0.01, -0.10), rep);
    final rHandTarget = Vec3(-lHandTarget.x, lHandTarget.y, lHandTarget.z);
    final lArm = _solveTwoBoneIK(
      lShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.75, -0.55, 0.35),
    );
    final rArm = _solveTwoBoneIK(
      rShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.75, -0.55, 0.35),
    );

    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, 0);
    final lFoot = _plantFoot(0.24, 0.66, toeOutX: 0.03);
    final rFoot = _plantFoot(-0.24, 0.66, toeOutX: -0.03);
    final lLeg = _solveTwoBoneIK(
      lHip,
      lFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(0.35, 0.85, 0.55),
    );
    final rLeg = _solveTwoBoneIK(
      rHip,
      rFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(-0.35, 0.85, 0.55),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: torsoMid,
      chestCenter: chestCenter,
      neck: neck,
      head: head,
      torsoFrontDir: torsoFront,
      leftShoulder: lShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: rShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lLeg.mid,
      leftAnkle: lLeg.end,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rLeg.mid,
      rightAnkle: rLeg.end,
      rightToe: rFoot.toe,
    );
  }

  /// 17. Romanian Deadlift (RDL): soft vertical shins, deep hamstring hip hinge, bar tracks close to thighs.
  static SkeletonPose3D _poseRomanianDeadlift(double rep) {
    final shinLean = 0.04 + 0.08 * rep;
    final thighTilt = 0.06 + 0.50 * rep;
    final torsoLean = 0.05 + 1.38 * rep;

    final lFoot = _plantFoot(0.14, 0.0);
    final rFoot = _plantFoot(-0.14, 0.0);
    final lKnee = lFoot.ankle + Vec3(0, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final rKnee = rFoot.ankle + Vec3(0, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final lHip = lKnee + Vec3(0, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final rHip = rKnee + Vec3(0, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final pelvis = lHip.lerp(rHip, 0.5);

    final t = _torsoChain(pelvis, torsoLean);
    final barY = t.leftShoulder.y - 0.555; // reaches exact -0.628 at rep = 1.0
    final barZ = 0.14 + 0.04 * rep;
    final lHandTarget = Vec3(0.26, barY, barZ);
    final rHandTarget = Vec3(-0.26, barY, barZ);

    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.25, 0.0, -1.0),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.25, 0.0, -1.0),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lKnee,
      leftAnkle: lFoot.ankle,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rFoot.ankle,
      rightToe: rFoot.toe,
    );
  }

  /// 18. Barbell Hip Thrust: scapula hinge flush on transverse bench (`-0.348`), vertical shin at lockout, bar across hip crease.
  static SkeletonPose3D _poseHipThrust(double rep) {
    const scapula = Vec3(0, benchTopY + 0.132, -0.34); // -0.348 dead-flush on benchTopY (-0.48)
    final torsoAngle = -0.64 * (1.0 - rep);
    final toPelvis = Vec3(0, math.sin(torsoAngle), math.cos(torsoAngle)).normalized();
    final spineUp = -toPelvis;
    final torsoFront = Vec3(0, math.cos(torsoAngle), -math.sin(torsoAngle)).normalized();

    const chestCenter = scapula;
    final pelvis = chestCenter + toPelvis * (_torsoLen * 0.88);
    final torsoMid = pelvis.lerp(chestCenter, 0.48);
    final neck = chestCenter + spineUp * 0.14 + torsoFront * 0.04;
    final head = neck + spineUp * 0.16 + torsoFront * 0.10;

    final lShoulder = chestCenter + const Vec3(_shoulderHalfX, 0, 0);
    final rShoulder = chestCenter + const Vec3(-_shoulderHalfX, 0, 0);

    final barCenter = pelvis + torsoFront * 0.125;
    final lHandTarget = Vec3(0.32, barCenter.y, barCenter.z);
    final rHandTarget = Vec3(-0.32, barCenter.y, barCenter.z);
    final lArm = _solveTwoBoneIK(
      lShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.65, -0.45, -0.25),
    );
    final rArm = _solveTwoBoneIK(
      rShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.65, -0.45, -0.25),
    );

    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, 0);
    final lFoot = _plantFoot(0.16, 0.56, toeOutX: 0.02);
    final rFoot = _plantFoot(-0.16, 0.56, toeOutX: -0.02);
    final lLeg = _solveTwoBoneIK(
      lHip,
      lFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(0.12, 0.90, 0.55),
    );
    final rLeg = _solveTwoBoneIK(
      rHip,
      rFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(-0.12, 0.90, 0.55),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: torsoMid,
      chestCenter: chestCenter,
      neck: neck,
      head: head,
      torsoFrontDir: torsoFront,
      leftShoulder: lShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: rShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lLeg.mid,
      leftAnkle: lLeg.end,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rLeg.mid,
      rightAnkle: rLeg.end,
      rightToe: rFoot.toe,
    );
  }

  /// 19. Bulgarian Split Squat: rear foot anchored on rear elevation bench (`topY = -0.48`), neutral dumbbells.
  static SkeletonPose3D _poseBulgarianSplitSquat(
    double rep, {
    AvatarMorphology morphology = AvatarMorphology.athletic,
  }) {
    final pelvis = Vec3(0, -0.22 - 0.28 * rep, 0.06 - 0.04 * rep);
    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.02);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, -0.02);

    final lFoot = _plantFoot(0.135, 0.36);
    const rToe = Vec3(-0.135, -0.444, -0.48); // sole flush on rear bench topY (-0.48)
    const rAnkle = Vec3(-0.135, -0.392, -0.348);

    final lLeg = _solveTwoBoneIK(
      lHip,
      lFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(0.05, 0.35, 1.0),
    );
    final rLeg = _solveTwoBoneIK(
      rHip,
      rAnkle,
      _thighLen,
      _shinLen,
      const Vec3(-0.04, -1.0, 0.25),
    );

    final t = _torsoChain(pelvis, 0.10 + 0.12 * rep);
    final handX = morphology == AvatarMorphology.hypertrophy ? 0.335 : 0.315;
    final lHandTarget = Vec3(handX, t.leftShoulder.y - 0.558, t.leftShoulder.z + 0.02);
    final rHandTarget = Vec3(-handX, t.rightShoulder.y - 0.558, t.rightShoulder.z + 0.02);
    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.45, -0.20, -0.85),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.45, -0.20, -0.85),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lLeg.mid,
      leftAnkle: lLeg.end,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rLeg.mid,
      rightAnkle: rLeg.end,
      rightToe: rToe,
    );
  }

  /// 20. Wide-Grip Lat Pulldown: low seat (`y = -0.58`), thighs locked under pad (`y = -0.40, z = 0.36`), overhead cable bar.
  static SkeletonPose3D _poseLatPulldown(double rep) {
    const pelvis = Vec3(0, -0.475, 0.02);
    final t = _torsoChain(pelvis, -0.05 - 0.17 * rep);

    final lHandTarget = const Vec3(0.40, 0.54, 0.12).lerp(const Vec3(0.42, 0.02, 0.16), rep);
    final rHandTarget = Vec3(-lHandTarget.x, lHandTarget.y, lHandTarget.z);
    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.80, -0.50, -0.25),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.80, -0.50, -0.25),
    );

    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.02);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, 0.02);
    final lFoot = _plantFoot(0.13, 0.46);
    final rFoot = _plantFoot(-0.13, 0.46);
    final lLeg = _solveTwoBoneIK(
      lHip,
      lFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(0.05, 0.85, 0.85),
    );
    final rLeg = _solveTwoBoneIK(
      rHip,
      rFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(-0.05, 0.85, 0.85),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lLeg.mid,
      leftAnkle: lLeg.end,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rLeg.mid,
      rightAnkle: rLeg.end,
      rightToe: rFoot.toe,
    );
  }

  /// 21. Seated Cable Row: seated on bench (`benchTopY`), feet braced on angled footplates, V-grip pull to abdomen.
  static SkeletonPose3D _poseSeatedCableRow(double rep) {
    const pelvis = Vec3(0, -0.40, -0.28);
    final t = _torsoChain(pelvis, 0.14 - 0.22 * rep);

    final lHandTarget = const Vec3(0.085, -0.10, 0.28).lerp(const Vec3(0.085, -0.12, -0.08), rep);
    final rHandTarget = Vec3(-lHandTarget.x, lHandTarget.y, lHandTarget.z);
    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.35, -0.25, -1.0),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.35, -0.25, -1.0),
    );

    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.02);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, 0.02);
    const lAnkle = Vec3(0.13, -0.48, 0.50);
    const rAnkle = Vec3(-0.13, -0.48, 0.50);
    const lToe = Vec3(0.13, -0.35, 0.56);
    const rToe = Vec3(-0.13, -0.35, 0.56);
    final lLeg = _solveTwoBoneIK(
      lHip,
      lAnkle,
      _thighLen,
      _shinLen,
      const Vec3(0.04, 1.0, 0.10),
    );
    final rLeg = _solveTwoBoneIK(
      rHip,
      rAnkle,
      _thighLen,
      _shinLen,
      const Vec3(-0.04, 1.0, 0.10),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lLeg.mid,
      leftAnkle: lLeg.end,
      leftToe: lToe,
      rightHip: rHip,
      rightKnee: rLeg.mid,
      rightAnkle: rLeg.end,
      rightToe: rToe,
    );
  }

  /// 22. Cable Chest Fly: athletic split stance, constant-radius horizontal pec hug (`rArc = 0.49`) sweeping `-0.26 -> +1.91 rad`.
  static SkeletonPose3D _poseCableChestFly(double rep) {
    const pelvis = Vec3(0, -0.14, 0.0);
    final t = _torsoChain(pelvis, 0.22);

    const rArc = 0.49;
    final arcAngle = -0.26 + 2.17 * rep; // sweeps -0.26 -> +1.91 rad
    final lHandTarget = t.leftShoulder +
        Vec3(math.cos(arcAngle) * rArc, -0.04, math.sin(arcAngle) * rArc);
    final rHandTarget = Vec3(-lHandTarget.x, lHandTarget.y, lHandTarget.z);

    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.85, -0.20, -0.50),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.85, -0.20, -0.50),
    );

    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.02);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, -0.02);
    final lFoot = _plantFoot(0.135, 0.22);
    final rFoot = _plantFoot(-0.135, -0.22);
    final lLeg = _solveTwoBoneIK(
      lHip,
      lFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(0.05, 0.20, 1.0),
    );
    final rLeg = _solveTwoBoneIK(
      rHip,
      rFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(-0.05, 0.20, 1.0),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lLeg.mid,
      leftAnkle: lLeg.end,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rLeg.mid,
      rightAnkle: rLeg.end,
      rightToe: rFoot.toe,
    );
  }

  /// 23. Cable Tricep Pushdown: pinned elbows beside ribs, exact-length forearm sweep (`+0.30 -> -1.48 rad`) with Y-rope flare.
  static SkeletonPose3D _poseCableTricepPushdown(double rep) {
    const pelvis = Vec3(0, -0.10, -0.04);
    final t = _torsoChain(pelvis, 0.12);

    final upperDirL = const Vec3(0.045, -0.296, 0.080).normalized();
    final upperDirR = const Vec3(-0.045, -0.296, 0.080).normalized();
    final lElbow = t.leftShoulder + upperDirL * _upperArmLen;
    final rElbow = t.rightShoulder + upperDirR * _upperArmLen;

    // Hands start close at Y-rope knot and flare outward beside hips on anatomical 176° lockout
    // (foreAngle +0.30 -> -1.24 rad avoids backward elbow hyperextension past upperDir's -1.307 rad!).
    final dxFlare = -0.12 + 0.16 * rep;
    final rForeYZ = math.sqrt(_forearmLen * _forearmLen - dxFlare * dxFlare);
    final foreAngle = 0.30 - 1.54 * rep; // +0.30 -> -1.24 rad
    final lHand = lElbow + Vec3(dxFlare, math.sin(foreAngle) * rForeYZ, math.cos(foreAngle) * rForeYZ);
    final rHand = rElbow + Vec3(-dxFlare, math.sin(foreAngle) * rForeYZ, math.cos(foreAngle) * rForeYZ);

    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.0);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, 0.0);
    final lFoot = _plantFoot(0.135, -0.02);
    final rFoot = _plantFoot(-0.135, -0.02);
    final lLeg = _solveTwoBoneIK(
      lHip,
      lFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(0.04, 0.25, 1.0),
    );
    final rLeg = _solveTwoBoneIK(
      rHip,
      rFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(-0.04, 0.25, 1.0),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lElbow,
      leftHand: lHand,
      rightShoulder: t.rightShoulder,
      rightElbow: rElbow,
      rightHand: rHand,
      leftHip: lHip,
      leftKnee: lLeg.mid,
      leftAnkle: lLeg.end,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rLeg.mid,
      rightAnkle: rLeg.end,
      rightToe: rFoot.toe,
    );
  }

  /// 24. Cable Face Pull: slight athletic counterbalance lean (`-0.10`), high-elbow external rotation to temple height.
  static SkeletonPose3D _poseFacePull(double rep) {
    const pelvis = Vec3(0, -0.12, -0.04);
    final t = _torsoChain(pelvis, -0.10);

    final lHandTarget = const Vec3(0.09, 0.56, 0.38).lerp(const Vec3(0.34, 0.68, -0.04), rep);
    final rHandTarget = Vec3(-lHandTarget.x, lHandTarget.y, lHandTarget.z);
    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.85, 0.60, -0.50),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.85, 0.60, -0.50),
    );

    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.02);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, -0.02);
    final lFoot = _plantFoot(0.14, 0.06);
    final rFoot = _plantFoot(-0.14, -0.08);
    final lLeg = _solveTwoBoneIK(
      lHip,
      lFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(0.04, 0.20, 1.0),
    );
    final rLeg = _solveTwoBoneIK(
      rHip,
      rFoot.ankle,
      _thighLen,
      _shinLen,
      const Vec3(-0.04, 0.20, 1.0),
    );

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lLeg.mid,
      leftAnkle: lLeg.end,
      leftToe: lFoot.toe,
      rightHip: rHip,
      rightKnee: rLeg.mid,
      rightAnkle: rLeg.end,
      rightToe: rFoot.toe,
    );
  }

  /// 25. Parallel Bar Dips: hands locked at `(±0.33, 0.12, 0.04)`, athletic chest lean, tucked knees above floor.
  static SkeletonPose3D _poseParallelBarDips(double rep) {
    const lHandTarget = Vec3(0.33, 0.12, 0.04);
    const rHandTarget = Vec3(-0.33, 0.12, 0.04);

    final pelvis = const Vec3(0, 0.14, -0.10).lerp(const Vec3(0, -0.22, -0.16), rep);
    final t = _torsoChain(pelvis, 0.22 + 0.18 * rep);

    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.45, 0.35, -1.0),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.45, 0.35, -1.0),
    );

    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, 0);
    final lLeg = _legChain(lHip, thighAngle: -0.05, shinAngle: -1.20);
    final rLeg = _legChain(rHip, thighAngle: -0.05, shinAngle: -1.20);

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lLeg.knee,
      leftAnkle: lLeg.ankle,
      leftToe: lLeg.toe,
      rightHip: rHip,
      rightKnee: rLeg.knee,
      rightAnkle: rLeg.ankle,
      rightToe: rLeg.toe,
    );
  }

  /// 26. Hanging Leg Raise: dead-hang on pull-up rig (`barY = 1.04`), straight legs sweeping to full L-raise.
  static SkeletonPose3D _poseHangingLegRaise(double rep) {
    const lHandTarget = Vec3(0.33, 1.04, 0.0);
    const rHandTarget = Vec3(-0.33, 1.04, 0.0);

    final pelvis = Vec3(0, 0.00, -0.02 * rep);
    final t = _torsoChain(pelvis, -0.12 * rep);

    final lArm = _solveTwoBoneIK(
      t.leftShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.55, 0.0, 0.40),
    );
    final rArm = _solveTwoBoneIK(
      t.rightShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.55, 0.0, 0.40),
    );

    final thighAngle = 0.06 + 1.66 * rep;
    final shinAngle = -0.10 + 1.62 * rep;
    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, 0);
    final lLeg = _legChain(lHip, thighAngle: thighAngle, shinAngle: shinAngle);
    final rLeg = _legChain(rHip, thighAngle: thighAngle, shinAngle: shinAngle);

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: t.leftShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: t.rightShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: lHip,
      leftKnee: lLeg.knee,
      leftAnkle: lLeg.ankle,
      leftToe: lLeg.toe,
      rightHip: rHip,
      rightKnee: rLeg.knee,
      rightAnkle: rLeg.ankle,
      rightToe: rLeg.toe,
    );
  }

  /// 27. Dumbbell Shrugs: standing upright, scapular elevation (`+0.105 * rep`) lifting neutral hex dumbbells.
  static SkeletonPose3D _poseShrugs(
    double rep, {
    AvatarMorphology morphology = AvatarMorphology.athletic,
  }) {
    final lLeg = _legChain(const Vec3(_hipHalfX, 0, 0), thighAngle: 0.05, shinAngle: -0.03);
    final rLeg = _legChain(const Vec3(-_hipHalfX, 0, 0), thighAngle: 0.05, shinAngle: -0.03);
    final t = _torsoChain(Vec3.zero, 0.02);

    final lift = Vec3(0, 0.105 * rep, -0.015 * rep);
    final lShoulder = t.leftShoulder + lift;
    final rShoulder = t.rightShoulder + lift;

    final handX = morphology == AvatarMorphology.hypertrophy ? 0.335 : 0.315;
    final lHandTarget = Vec3(handX, lShoulder.y - 0.558, lShoulder.z + 0.02);
    final rHandTarget = Vec3(-handX, rShoulder.y - 0.558, rShoulder.z + 0.02);
    final lArm = _solveTwoBoneIK(
      lShoulder,
      lHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(0.45, -0.20, -0.85),
    );
    final rArm = _solveTwoBoneIK(
      rShoulder,
      rHandTarget,
      _upperArmLen,
      _forearmLen,
      const Vec3(-0.45, -0.20, -0.85),
    );

    return _groundPose(SkeletonPose3D(
      pelvis: Vec3.zero,
      torsoMid: t.torsoMid,
      chestCenter: t.chestCenter,
      neck: t.neck,
      head: t.head,
      torsoFrontDir: t.torsoFront,
      leftShoulder: lShoulder,
      leftElbow: lArm.mid,
      leftHand: lArm.end,
      rightShoulder: rShoulder,
      rightElbow: rArm.mid,
      rightHand: rArm.end,
      leftHip: const Vec3(_hipHalfX, 0, 0),
      leftKnee: lLeg.knee,
      leftAnkle: lLeg.ankle,
      leftToe: lLeg.toe,
      rightHip: const Vec3(-_hipHalfX, 0, 0),
      rightKnee: rLeg.knee,
      rightAnkle: rLeg.ankle,
      rightToe: rLeg.toe,
    ));
  }

  // ---------------------------------------------------------------------------
  // Sculpted 3D Mannequin Rendering Over Zero-Stretch 2-Bone IK Skeleton

  static ({
    double torsoX,
    double torsoZ,
    double waistX,
    double delt,
    double arm,
    double glute,
    double leg,
  }) _rigMorphScales(AvatarMorphology morphology) => switch (morphology) {
        AvatarMorphology.athletic => (
            torsoX: 1.0,
            torsoZ: 1.0,
            waistX: 1.0,
            delt: 1.0,
            arm: 1.0,
            glute: 1.0,
            leg: 1.0,
          ),
        AvatarMorphology.hypertrophy => (
            torsoX: 1.11,
            torsoZ: 1.06,
            waistX: 1.05,
            delt: 1.16,
            arm: 1.18,
            glute: 1.06,
            leg: 1.15,
          ),
        AvatarMorphology.fitness => (
            torsoX: 0.90,
            torsoZ: 0.92,
            waistX: 0.84,
            delt: 0.88,
            arm: 0.86,
            glute: 1.08,
            leg: 0.96,
          ),
      };

  /// Singularity-free anatomical upper-arm front hint: prefers the true elbow-flexion plane
  /// (`forearm ⊥ humerus`) whenever the elbow is bent, smoothly falling back to `torsoFront`
  /// (with `spineUp` gimbal guard when `|axis · torsoFront| > 0.85`) for straight-arm lifts.
  static Vec3 _upperArmFrontHint(
    Vec3 shoulder,
    Vec3 elbow,
    Vec3 hand,
    Vec3 torsoFront,
    Vec3 spineUp,
  ) {
    final axis = (elbow - shoulder).normalized();
    final fore = (hand - elbow).normalized();
    final perpFore = fore - axis * fore.dot(axis);
    final foreSin = perpFore.length;
    if (foreSin > 0.08) {
      final foreDir = perpFore / foreSin;
      final w = _smoothstep((foreSin - 0.08) / 0.14);
      if (w >= 0.999) return foreDir;
      final perpFront = torsoFront - axis * torsoFront.dot(axis);
      final baseDir = perpFront.lengthSquared > 1e-4 ? perpFront.normalized() : spineUp;
      final mixed = baseDir * (1.0 - w) + foreDir * w;
      if (mixed.lengthSquared > 1e-4) return mixed.normalized();
      return foreDir;
    }
    final align = axis.dot(torsoFront).abs();
    if (align > 0.85) {
      final blend = _smoothstep((align - 0.85) / 0.15);
      final mixed = torsoFront * (1.0 - blend) + spineUp * blend;
      if (mixed.lengthSquared > 1e-4) return mixed.normalized();
    }
    return torsoFront;
  }

  static void _addMannequinGeometry(
    List<MeshFace3D> out, {
    required SkeletonPose3D pose,
    required String primaryMuscle,
    required List<String> secondaryMuscles,
    required double contraction,
    required Color primaryAccent,
    required Color secondaryAccent,
    AvatarMorphology morphology = AvatarMorphology.athletic,
  }) {
    final normPrimary = AnatomyMuscleGroups.normalize(primaryMuscle);
    final normSecondary = {for (final m in secondaryMuscles) AnatomyMuscleGroups.normalize(m)};
    final ms = _rigMorphScales(morphology);
    final spineUp = (pose.chestCenter - pose.pelvis).normalized();

    ({Color base, Color emissive, double intensity, bool halo}) styleFor(String mg) {
      if (mg == normPrimary) {
        final inten = (0.45 + 0.55 * contraction).clamp(0.0, 1.0);
        return (
          base: Color.lerp(primaryAccent, Colors.white, 0.14 * contraction)!,
          emissive: primaryAccent,
          intensity: inten,
          halo: true,
        );
      }
      if (normSecondary.contains(mg)) {
        final inten = (0.24 + 0.44 * contraction).clamp(0.0, 1.0);
        return (
          base: secondaryAccent,
          emissive: secondaryAccent,
          intensity: inten,
          halo: contraction > 0.5,
        );
      }
      return (
        base: _inactiveMuscleColor,
        emissive: Colors.transparent,
        intensity: 0.0,
        halo: false,
      );
    }

    // 1. Sculpted 10-segment V-Taper Athletic Torso (with pectoral/sternal/lat/spinal relief + closed caps).
    _addSculptedTorso(
      out,
      pose: pose,
      styleFor: styleFor,
      torsoXScale: ms.torsoX,
      torsoZScale: ms.torsoZ,
      waistXScale: ms.waistX,
    );

    const chassisStyle = (
      base: _chassisColor,
      emissive: Colors.transparent,
      intensity: 0.0,
      halo: false,
    );

    // 2. Sculpted Athletic Head + Neck (dark obsidian front throat, traps posterior collar) + Cyber-Visor.
    _addMuscularSegment(
      out,
      pose.chestCenter.lerp(pose.neck, 0.45),
      pose.neck,
      rStart: 0.068,
      rMid: 0.060,
      rEnd: 0.058,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      frontStyle: chassisStyle,
      backStyle: styleFor('TRAPS'),
      backMuscle: 'TRAPS',
    );
    _addSculptedHead(out, pose.neck, pose.head, pose.torsoFrontDir, primaryAccent);

    // 3. Smooth 2-Latitude Ellipsoid Deltoid Shoulder Caps (`SHOULDERS`).
    final shStyle = styleFor('SHOULDERS');
    _addSphereCluster(
      out,
      pose.leftShoulder,
      radius: 0.088 * ms.delt,
      style: shStyle,
      muscleGroup: 'SHOULDERS',
      detailed: true,
    );
    _addSphereCluster(
      out,
      pose.rightShoulder,
      radius: 0.088 * ms.delt,
      style: shStyle,
      muscleGroup: 'SHOULDERS',
      detailed: true,
    );

    // 4. Sculpted Upper Arms (Front = `BICEPS`, Back = `TRICEPS`; Gram-Schmidt gimbal guard for forward cable reaches!).
    final biStyle = styleFor('BICEPS');
    final triStyle = styleFor('TRICEPS');
    final lArmFrontHint = _upperArmFrontHint(
      pose.leftShoulder,
      pose.leftElbow,
      pose.leftHand,
      pose.torsoFrontDir,
      spineUp,
    );
    final rArmFrontHint = _upperArmFrontHint(
      pose.rightShoulder,
      pose.rightElbow,
      pose.rightHand,
      pose.torsoFrontDir,
      spineUp,
    );
    _addMuscularSegment(
      out,
      pose.leftShoulder,
      pose.leftElbow,
      rStart: 0.060 * ms.arm,
      rMid: 0.070 * ms.arm,
      rEnd: 0.048 * ms.arm,
      segments: 6,
      frontHint: lArmFrontHint,
      frontStyle: biStyle,
      backStyle: triStyle,
      frontMuscle: 'BICEPS',
      backMuscle: 'TRICEPS',
    );
    _addMuscularSegment(
      out,
      pose.rightShoulder,
      pose.rightElbow,
      rStart: 0.060 * ms.arm,
      rMid: 0.070 * ms.arm,
      rEnd: 0.048 * ms.arm,
      segments: 6,
      frontHint: rArmFrontHint,
      frontStyle: biStyle,
      backStyle: triStyle,
      frontMuscle: 'BICEPS',
      backMuscle: 'TRICEPS',
    );

    // Sculpted elbow joint caps.
    _addJointCap(out, pose.leftElbow, 0.050 * ms.arm);
    _addJointCap(out, pose.rightElbow, 0.050 * ms.arm);

    // 5. Sculpted Forearms (`FOREARMS`) + Athletic Fists.
    final foreStyle = styleFor('FOREARMS');
    _addMuscularSegment(
      out,
      pose.leftElbow,
      pose.leftHand,
      rStart: 0.052 * ms.arm,
      rMid: 0.054 * ms.arm,
      rEnd: 0.036 * ms.arm,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      frontStyle: foreStyle,
      backStyle: foreStyle,
      frontMuscle: 'FOREARMS',
      backMuscle: 'FOREARMS',
    );
    _addMuscularSegment(
      out,
      pose.rightElbow,
      pose.rightHand,
      rStart: 0.052 * ms.arm,
      rMid: 0.054 * ms.arm,
      rEnd: 0.036 * ms.arm,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      frontStyle: foreStyle,
      backStyle: foreStyle,
      frontMuscle: 'FOREARMS',
      backMuscle: 'FOREARMS',
    );
    _addJointCap(out, pose.leftHand, 0.044);
    _addJointCap(out, pose.rightHand, 0.044);

    // 6. Sculpted Smooth Ellipsoid Pelvis & Glutes (`GLUTES`).
    final gluteStyle = styleFor('GLUTES');
    final gluteCenterL = pose.leftHip - pose.torsoFrontDir * 0.055;
    final gluteCenterR = pose.rightHip - pose.torsoFrontDir * 0.055;
    _addSphereCluster(
      out,
      gluteCenterL,
      radius: 0.095 * ms.glute,
      style: gluteStyle,
      muscleGroup: 'GLUTES',
      detailed: true,
    );
    _addSphereCluster(
      out,
      gluteCenterR,
      radius: 0.095 * ms.glute,
      style: gluteStyle,
      muscleGroup: 'GLUTES',
      detailed: true,
    );

    // 7. Sculpted Thighs (Front = `QUADS`, Back = `HAMSTRINGS`; sagittal sideHint prevents legCurl flips).
    final quadStyle = styleFor('QUADS');
    final hamStyle = styleFor('HAMSTRINGS');
    _addMuscularSegment(
      out,
      pose.leftHip,
      pose.leftKnee,
      rStart: 0.092 * ms.leg,
      rMid: 0.096 * ms.leg,
      rEnd: 0.064 * ms.leg,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      sideHint: Vec3.unitX,
      frontStyle: quadStyle,
      backStyle: hamStyle,
      frontMuscle: 'QUADS',
      backMuscle: 'HAMSTRINGS',
    );
    _addMuscularSegment(
      out,
      pose.rightHip,
      pose.rightKnee,
      rStart: 0.092 * ms.leg,
      rMid: 0.096 * ms.leg,
      rEnd: 0.064 * ms.leg,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      sideHint: Vec3.unitX,
      frontStyle: quadStyle,
      backStyle: hamStyle,
      frontMuscle: 'QUADS',
      backMuscle: 'HAMSTRINGS',
    );

    // Knee joint caps.
    _addJointCap(out, pose.leftKnee, 0.062 * ms.leg);
    _addJointCap(out, pose.rightKnee, 0.062 * ms.leg);

    // 8. Sculpted Shins & Gastrocnemius Calves (`CALVES`).
    final calfStyle = styleFor('CALVES');
    _addMuscularSegment(
      out,
      pose.leftKnee,
      pose.leftAnkle,
      rStart: 0.058 * ms.leg,
      rMid: 0.070 * ms.leg,
      rEnd: 0.040 * ms.leg,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      sideHint: Vec3.unitX,
      frontStyle: chassisStyle,
      backStyle: calfStyle,
      frontMuscle: null,
      backMuscle: 'CALVES',
    );
    _addMuscularSegment(
      out,
      pose.rightKnee,
      pose.rightAnkle,
      rStart: 0.058 * ms.leg,
      rMid: 0.070 * ms.leg,
      rEnd: 0.040 * ms.leg,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      sideHint: Vec3.unitX,
      frontStyle: chassisStyle,
      backStyle: calfStyle,
      frontMuscle: null,
      backMuscle: 'CALVES',
    );

    // Ankle joint caps.
    _addJointCap(out, pose.leftAnkle, 0.042);
    _addJointCap(out, pose.rightAnkle, 0.042);

    // 9. Flat-Soled Sculpted Athletic Shoes.
    _addAthleticShoe(out, pose.leftAnkle, pose.leftToe);
    _addAthleticShoe(out, pose.rightAnkle, pose.rightToe);
  }

  /// Sculpted 10-segment V-taper 3D torso loft with pectoral/sternal/lat/spinal relief,
  /// closed watertight top/bottom caps, and non-dead anatomical sector mapping for all 7 torso muscles.
  static void _addSculptedTorso(
    List<MeshFace3D> out, {
    required SkeletonPose3D pose,
    required ({Color base, Color emissive, double intensity, bool halo}) Function(String) styleFor,
    double torsoXScale = 1.0,
    double torsoZScale = 1.0,
    double waistXScale = 1.0,
  }) {
    final spineAxis = (pose.chestCenter - pose.pelvis).normalized();
    if (spineAxis.lengthSquared < 0.5) return;
    final front = pose.torsoFrontDir.normalized();
    var side = front.cross(spineAxis).normalized();
    if (side.lengthSquared < 0.5) side = Vec3.unitX;
    final orthoFront = spineAxis.cross(side).normalized();
    final fDir = orthoFront.dot(front) >= 0 ? orthoFront : -orthoFront;

    final centers = [
      pose.pelvis,
      pose.torsoMid,
      pose.chestCenter,
      pose.chestCenter + spineAxis * 0.08,
    ];
    final rxList = [
      0.155 * (waistXScale * 0.4 + torsoXScale * 0.6),
      0.148 * waistXScale,
      0.215 * torsoXScale,
      0.145 * torsoXScale,
    ];
    final rzList = [
      0.105 * torsoZScale,
      0.108 * torsoZScale,
      0.132 * torsoZScale,
      0.095 * torsoZScale,
    ];
    const segs = 10;

    final rings = <List<Vec3>>[];
    for (var i = 0; i < centers.length; i++) {
      final pts = <Vec3>[];
      for (var s = 0; s < segs; s++) {
        final ang = (s / segs) * math.pi * 2;
        final cosA = math.cos(ang);
        final sinA = math.sin(ang);
        var rx = rxList[i];
        var rz = rzList[i];

        // Organic anatomical relief: pectoral mounds + sternal cleft, lat V-flare, spinal furrow.
        if (i == 2) {
          if (sinA > 0.35) {
            final pecPeak = math.sin(cosA.abs() * math.pi).clamp(0.0, 1.0);
            final cleft = (1.0 - cosA.abs() * 3.0).clamp(0.0, 1.0) * 0.06;
            rz *= 1.0 + 0.07 * pecPeak - cleft;
          } else if (sinA < -0.70 && cosA.abs() < 0.35) {
            rz *= 0.94; // spinal furrow
          } else if (cosA.abs() > 0.70 && sinA < 0.10) {
            rx *= 1.05; // lat V-flare
          }
        } else if (i == 1) {
          if (sinA < -0.70 && cosA.abs() < 0.35) {
            rz *= 0.94; // lumbar spinal furrow
          } else if (sinA > 0.55) {
            rz *= 1.04; // upper rectus abdominis relief
          }
        }

        pts.add(centers[i] + side * (cosA * rx) + fDir * (sinA * rz));
      }
      rings.add(pts);
    }

    for (var band = 0; band < rings.length - 1; band++) {
      final r0 = rings[band];
      final r1 = rings[band + 1];
      final midCenter = centers[band].lerp(centers[band + 1], 0.5);
      for (var s = 0; s < segs; s++) {
        final next = (s + 1) % segs;
        final angMid = ((s + 0.5) / segs) * math.pi * 2;
        final sinA = math.sin(angMid);
        final cosA = math.cos(angMid).abs();

        // Exact 10-sector anatomical mapping (zero dead branches: CORE & lower LATS active!).
        final String mg;
        if (band == 2) {
          mg = sinA > 0.50 ? 'CHEST' : 'TRAPS';
        } else if (band == 1) {
          if (sinA > 0.50) {
            mg = 'CHEST';
          } else if (sinA >= 0.0) {
            mg = 'CORE';
          } else if (sinA > -0.60) {
            mg = 'LATS';
          } else {
            mg = 'BACK';
          }
        } else {
          if (sinA > 0.50) {
            mg = 'ABS';
          } else if (sinA >= 0.0) {
            mg = 'CORE';
          } else if (sinA > -0.60) {
            mg = 'LATS';
          } else {
            mg = 'LOWER_BACK';
          }
        }

        // Recessed crevice AO in sternal cleft and spinal furrow.
        var faceAo = 1.0;
        if ((sinA > 0.90 || sinA < -0.90) && cosA < 0.25) {
          faceAo = 0.72;
        }

        final st = styleFor(mg);
        final raw = [r0[s], r0[next], r1[next], r1[s]];
        final centroid = computeFaceCentroid(raw);
        final verts = _orientOutward(raw, centroid - midCenter);
        out.add(MeshFace3D(
          vertices: verts,
          baseColor: st.base,
          emissiveColor: st.emissive,
          emissiveIntensity: st.intensity,
          muscleGroup: mg,
          metallic: st.intensity > 0.1 ? 0.25 : 0.20,
          roughness: st.intensity > 0.1 ? 0.24 : 0.36,
          ao: faceAo,
          castHalo: st.halo,
        ));
      }
    }

    // Watertight multi-quad bottom (pelvis) & top (clavicle) end caps (4 convex quads each for 10-gon).
    void capDecagon(List<Vec3> ring, Vec3 outDir, Color color) {
      for (final quad in [
        [ring[0], ring[1], ring[2], ring[9]],
        [ring[2], ring[3], ring[8], ring[9]],
        [ring[3], ring[4], ring[7], ring[8]],
        [ring[4], ring[5], ring[6], ring[7]],
      ]) {
        out.add(MeshFace3D(
          vertices: _orientOutward(quad, outDir),
          baseColor: color,
          metallic: 0.22,
          roughness: 0.38,
          ao: 0.76,
        ));
      }
    }

    capDecagon(rings.first, -spineAxis, _chassisColor);
    capDecagon(rings.last, spineAxis, _chassisColor);
  }

  static void _addSculptedHead(
    List<MeshFace3D> out,
    Vec3 neck,
    Vec3 headCenter,
    Vec3 frontDir,
    Color accentColor,
  ) {
    final up = (headCenter - neck).normalized();
    final safeUp = up.lengthSquared > 0.5 ? up : Vec3.unitY;
    var side = frontDir.cross(safeUp).normalized();
    if (side.lengthSquared < 0.5) side = Vec3.unitX;
    final fwd = safeUp.cross(side).normalized();
    final f = fwd.dot(frontDir) >= 0 ? fwd : -fwd;

    const style = (
      base: Color(0xFF252940),
      emissive: Colors.transparent,
      intensity: 0.0,
      halo: false,
    );
    _addMuscularSegment(
      out,
      headCenter - safeUp * 0.10,
      headCenter + safeUp * 0.11,
      rStart: 0.066,
      rMid: 0.096,
      rEnd: 0.062,
      segments: 6,
      frontHint: f,
      frontStyle: style,
      backStyle: style,
      capEnds: true,
    );

    // Flush curved 2-quad cyber-athlete visor strip hugging the front brow.
    final vCenter = headCenter + f * 0.099 + safeUp * 0.012;
    final vSideL = headCenter + f * 0.072 + side * 0.068 + safeUp * 0.014;
    final vSideR = headCenter + f * 0.072 - side * 0.068 + safeUp * 0.014;
    final halfH = safeUp * 0.017;

    for (final vQuad in [
      (
        verts: [vCenter - halfH, vSideL - halfH, vSideL + halfH, vCenter + halfH],
        outDir: (f * 0.85 + side * 0.52).normalized(),
      ),
      (
        verts: [vSideR - halfH, vCenter - halfH, vCenter + halfH, vSideR + halfH],
        outDir: (f * 0.85 - side * 0.52).normalized(),
      ),
    ]) {
      out.add(MeshFace3D(
        vertices: _orientOutward(vQuad.verts, vQuad.outDir),
        baseColor: Color.lerp(const Color(0xFF252940), accentColor, 0.65)!,
        emissiveColor: accentColor,
        emissiveIntensity: 0.72,
        metallic: 0.72,
        roughness: 0.12,
        castHalo: true,
        sortKey: 4,
      ));
    }
  }

  /// Renders a sculpted 3-ring bulging 3D muscular capsule between [a] and [b] with front/back muscle sectoring.
  static void _addMuscularSegment(
    List<MeshFace3D> out,
    Vec3 a,
    Vec3 b, {
    required double rStart,
    required double rMid,
    required double rEnd,
    required int segments,
    required Vec3 frontHint,
    Vec3? sideHint,
    required ({Color base, Color emissive, double intensity, bool halo}) frontStyle,
    required ({Color base, Color emissive, double intensity, bool halo}) backStyle,
    String? frontMuscle,
    String? backMuscle,
    bool capEnds = false,
  }) {
    final delta = b - a;
    final len = delta.length;
    if (len < 1e-5 || !len.isFinite) return;
    final axis = delta / len;

    Vec3 side;
    Vec3 front;
    if (sideHint != null && axis.dot(sideHint).abs() < 0.85) {
      // Singularity-free sagittal limb frame (used for legs to avoid legCurl vertical crossing flips).
      side = (sideHint - axis * axis.dot(sideHint)).normalized();
      front = axis.cross(side).normalized();
    } else {
      // Continuous Gram-Schmidt projection of frontHint onto normal plane of axis (zero snap in lateralRaise!).
      final projFront = frontHint - axis * frontHint.dot(axis);
      if (projFront.lengthSquared > 1e-4) {
        front = projFront.normalized();
        side = front.cross(axis).normalized();
      } else {
        final fallback = axis.x.abs() < 0.8 ? Vec3.unitX : Vec3.unitY;
        side = (fallback - axis * axis.dot(fallback)).normalized();
        front = axis.cross(side).normalized();
      }
    }

    final centers = [a, a.lerp(b, 0.48), b];
    final radii = [rStart, rMid, rEnd];
    final rings = <List<Vec3>>[];
    for (var i = 0; i < 3; i++) {
      final r = radii[i];
      final c = centers[i];
      final pts = <Vec3>[];
      for (var s = 0; s < segments; s++) {
        final ang = (s / segments) * math.pi * 2;
        pts.add(c + side * (math.cos(ang) * r) + front * (math.sin(ang) * r));
      }
      rings.add(pts);
    }

    for (var band = 0; band < 2; band++) {
      final r0 = rings[band];
      final r1 = rings[band + 1];
      final midC = centers[band].lerp(centers[band + 1], 0.5);
      for (var s = 0; s < segments; s++) {
        final next = (s + 1) % segments;
        final midAng = ((s + 0.5) / segments) * math.pi * 2;
        final isFront = math.sin(midAng) >= 0;
        final st = isFront ? frontStyle : backStyle;
        final mg = isFront ? frontMuscle : backMuscle;

        final raw = [r0[s], r0[next], r1[next], r1[s]];
        final verts = _orientOutward(raw, computeFaceCentroid(raw) - midC);
        out.add(MeshFace3D(
          vertices: verts,
          baseColor: st.base,
          emissiveColor: st.emissive,
          emissiveIntensity: st.intensity,
          muscleGroup: mg,
          metallic: st.intensity > 0.1 ? 0.26 : 0.20,
          roughness: st.intensity > 0.1 ? 0.24 : 0.36,
          castHalo: st.halo,
        ));
      }
    }

    if (capEnds) {
      if (segments == 6) {
        for (final pair in [
          (ring: rings.first, dir: -axis),
          (ring: rings.last, dir: axis),
        ]) {
          for (final quad in [
            [pair.ring[0], pair.ring[1], pair.ring[2], pair.ring[3]],
            [pair.ring[0], pair.ring[3], pair.ring[4], pair.ring[5]],
          ]) {
            out.add(MeshFace3D(
              vertices: _orientOutward(quad, pair.dir),
              baseColor: frontStyle.base,
              emissiveColor: frontStyle.emissive,
              emissiveIntensity: frontStyle.intensity,
            ));
          }
        }
      } else {
        for (var s = 0; s < segments; s++) {
          final next = (s + 1) % segments;
          out.add(MeshFace3D(
            vertices: _orientOutward([a, rings.first[next], rings.first[s]], -axis),
            baseColor: frontStyle.base,
            emissiveColor: frontStyle.emissive,
            emissiveIntensity: frontStyle.intensity,
          ));
          out.add(MeshFace3D(
            vertices: _orientOutward([b, rings.last[s], rings.last[next]], axis),
            baseColor: frontStyle.base,
            emissiveColor: frontStyle.emissive,
            emissiveIntensity: frontStyle.intensity,
          ));
        }
      }
    }
  }

  /// Smooth 2-latitude sculpted ellipsoid cluster (eliminates diamond pinch on deltoids, glutes & joints).
  static void _addSphereCluster(
    List<MeshFace3D> out,
    Vec3 center, {
    required double radius,
    required ({Color base, Color emissive, double intensity, bool halo}) style,
    String? muscleGroup,
    bool detailed = false,
  }) {
    const segs = 6;
    final List<({double yOff, double rScale})> latRings = detailed
        ? const [
            (yOff: -0.84, rScale: 0.54),
            (yOff: 0.0, rScale: 1.0),
            (yOff: 0.84, rScale: 0.54),
          ]
        : const [
            (yOff: -0.58, rScale: 0.82),
            (yOff: 0.58, rScale: 0.82),
          ];

    final rings = <List<Vec3>>[];
    for (final lr in latRings) {
      final y = center.y + lr.yOff * radius;
      final r = lr.rScale * radius;
      rings.add([
        for (var s = 0; s < segs; s++)
          Vec3(
            center.x + math.cos((s / segs) * math.pi * 2) * r,
            y,
            center.z + math.sin((s / segs) * math.pi * 2) * r,
          ),
      ]);
    }

    final metal = style.intensity > 0.1 ? 0.28 : 0.20;
    final rough = style.intensity > 0.1 ? 0.24 : 0.36;

    for (var b = 0; b < rings.length - 1; b++) {
      final r0 = rings[b];
      final r1 = rings[b + 1];
      for (var s = 0; s < segs; s++) {
        final next = (s + 1) % segs;
        final raw = [r0[s], r0[next], r1[next], r1[s]];
        out.add(MeshFace3D(
          vertices: _orientOutward(raw, computeFaceCentroid(raw) - center),
          baseColor: style.base,
          emissiveColor: style.emissive,
          emissiveIntensity: style.intensity,
          muscleGroup: muscleGroup,
          metallic: metal,
          roughness: rough,
          castHalo: style.halo,
        ));
      }
    }

    // Smooth planar top & bottom caps (2 quads each).
    for (final cap in [
      (ring: rings.first, dir: -Vec3.unitY),
      (ring: rings.last, dir: Vec3.unitY),
    ]) {
      for (final quad in [
        [cap.ring[0], cap.ring[1], cap.ring[2], cap.ring[3]],
        [cap.ring[0], cap.ring[3], cap.ring[4], cap.ring[5]],
      ]) {
        out.add(MeshFace3D(
          vertices: _orientOutward(quad, cap.dir),
          baseColor: style.base,
          emissiveColor: style.emissive,
          emissiveIntensity: style.intensity,
          muscleGroup: muscleGroup,
          metallic: metal,
          roughness: rough,
          castHalo: style.halo,
        ));
      }
    }
  }

  static void _addJointCap(List<MeshFace3D> out, Vec3 center, double radius) {
    _addSphereCluster(
      out,
      center,
      radius: radius,
      style: const (
        base: _jointColor,
        emissive: Colors.transparent,
        intensity: 0.0,
        halo: false,
      ),
    );
  }

  /// Flat-soled sculpted athletic sneaker aligned cleanly from [ankle] to [toe]
  /// with strictly level sole at `toe.y - 0.036` on grounded feet and zero floor penetration
  /// when plantarflexed or poised on the balls of the toes.
  static void _addAthleticShoe(List<MeshFace3D> out, Vec3 ankle, Vec3 toe) {
    final delta = toe - ankle;
    final len = delta.length;
    if (len < 1e-4 || !len.isFinite) return;

    final horizLenSq = delta.x * delta.x + delta.z * delta.z;
    final dyAnkleToe = ankle.y - toe.y;
    final isFlatPlanted = horizLenSq > 0.010 && dyAnkleToe >= 0.015 && dyAnkleToe <= 0.050;

    final Vec3 fwd;
    final Vec3 side;
    final Vec3 uDir;
    final Vec3 b0;
    final Vec3 b1;
    final Vec3 b2;
    final Vec3 b3;
    final Vec3 t0;
    final Vec3 t1;
    final Vec3 t2;
    final Vec3 t3;

    if (isFlatPlanted) {
      // Flat planted athletic shoe: sole lies 100% level at soleY = toe.y - 0.036 (0mm heel float, 0mm toe clip).
      fwd = Vec3(delta.x, 0.0, delta.z).normalized();
      var s = Vec3.unitY.cross(fwd).normalized();
      if (s.lengthSquared < 0.25) s = Vec3.unitX;
      side = s;
      uDir = Vec3.unitY;

      final soleY = toe.y - 0.036;
      final heelBase = Vec3(ankle.x, soleY, ankle.z) - fwd * 0.042;
      final toeBase = Vec3(toe.x, soleY, toe.z) + fwd * 0.042;
      final collarY = ankle.y + 0.014;
      final vampToeY = soleY + 0.042;

      b0 = heelBase - side * 0.040;
      b1 = heelBase + side * 0.040;
      b2 = toeBase + side * 0.046;
      b3 = toeBase - side * 0.046;

      final heelTop = Vec3(ankle.x, collarY, ankle.z) - fwd * 0.032;
      final toeTop = Vec3(toe.x, vampToeY, toe.z) + fwd * 0.040;
      t0 = heelTop - side * 0.038;
      t1 = heelTop + side * 0.038;
      t2 = toeTop + side * 0.040;
      t3 = toeTop - side * 0.040;
    } else {
      fwd = delta / len;
      var s = Vec3.unitY.cross(fwd).normalized();
      if (s.lengthSquared < 0.25) s = Vec3.unitX;
      side = s;
      final up = fwd.cross(side).normalized();
      uDir = up.y >= 0 ? up : -up;

      // Shorten forward toe-cap overhang when steeply pitched downward so ball-of-foot pivots
      // stay cleanly above floor / calf block instead of stabbing downward through the ground.
      final toeExt = fwd.y < -0.25 ? 0.044 * (1.0 + fwd.y).clamp(0.18, 1.0) : 0.044;
      final heelBack = ankle - fwd * 0.040;
      final toeFront = toe + fwd * toeExt;
      const heelSoleOff = -0.046;
      const toeSoleOff = -0.034;

      final minSoleY = toe.y - 0.036;
      Vec3 clampGrounded(Vec3 p) =>
          (fwd.y < -0.25 && p.y < minSoleY) ? Vec3(p.x, minSoleY, p.z) : p;

      b0 = clampGrounded(heelBack - side * 0.040 + uDir * heelSoleOff);
      b1 = clampGrounded(heelBack + side * 0.040 + uDir * heelSoleOff);
      b2 = clampGrounded(toeFront + side * 0.046 + uDir * toeSoleOff);
      b3 = clampGrounded(toeFront - side * 0.046 + uDir * toeSoleOff);

      t0 = ankle - side * 0.038 + uDir * 0.016 - fwd * 0.030;
      t1 = ankle + side * 0.038 + uDir * 0.016 - fwd * 0.030;
      t2 = toeFront + side * 0.040 + uDir * 0.008;
      t3 = toeFront - side * 0.040 + uDir * 0.008;
    }

    final shoeQuads = [
      (verts: [b0, b1, b2, b3], outDir: -uDir, color: _rubberColor, rough: 0.72), // flat sole
      (verts: [t0, t3, t2, t1], outDir: uDir, color: const Color(0xFF252A42), rough: 0.30), // vamp top
      (verts: [b1, t1, t2, b2], outDir: side, color: _chassisColor, rough: 0.34), // lateral upper
      (verts: [b3, t3, t0, b0], outDir: -side, color: _chassisColor, rough: 0.34), // medial upper
      (verts: [b2, t2, t3, b3], outDir: fwd, color: const Color(0xFF2B314E), rough: 0.28), // toe bumper
      (verts: [b0, t0, t1, b1], outDir: -fwd, color: _jointColor, rough: 0.36), // heel counter
    ];

    for (final q in shoeQuads) {
      out.add(MeshFace3D(
        vertices: _orientOutward(q.verts, q.outDir),
        baseColor: q.color,
        metallic: 0.34,
        roughness: q.rough,
      ));
    }
  }

  // ---------------------------------------------------------------------------
  // Flagship 3D Gym Equipment Props (Face-Budget Neutral!)

  static void _addEquipmentProps(
    List<MeshFace3D> out, {
    required ExerciseAnimationType type,
    required SkeletonPose3D pose,
    required double rep,
    required Color accentColor,
    required Color secondaryAccent,
  }) {
    switch (type.equipment) {
      case ExerciseEquipment.barbell:
        _addBarbell(out, pose.leftHand, pose.rightHand, accentColor, secondaryAccent);
      case ExerciseEquipment.benchBarbell:
        if (type == ExerciseAnimationType.hipThrust) {
          _addTransverseHipThrustBench(out, accentColor: secondaryAccent);
        } else {
          _addGymBench(out, accentColor: secondaryAccent, withRackStanchions: true);
        }
        _addBarbell(out, pose.leftHand, pose.rightHand, accentColor, secondaryAccent);
      case ExerciseEquipment.dumbbells:
        if (type == ExerciseAnimationType.calfRaise) {
          _addBox(
            out,
            center: const Vec3(0, floorY + 0.033, 0.10),
            halfExtents: const Vec3(0.32, 0.033, 0.12),
            color: _steelFrameColor,
            metallic: 0.55,
            roughness: 0.28,
            capBottom: false,
          );
          // Non-slip rubber tread strip on top of calf block (top dead-flush at -0.930 == toeY - 0.036).
          _addBox(
            out,
            center: const Vec3(0, floorY + 0.068, 0.10),
            halfExtents: const Vec3(0.30, 0.002, 0.105),
            color: _rubberColor,
            metallic: 0.12,
            roughness: 0.78,
            capBottom: false,
          );
        }
        final lAxis = _dumbbellAxis(type);
        final rAxis = _dumbbellAxis(type);
        _addHexDumbbell(out, pose.leftHand, lAxis, accentColor);
        _addHexDumbbell(out, pose.rightHand, rAxis, accentColor);
      case ExerciseEquipment.pullUpRig:
        _addPullUpRig(out, accentColor: accentColor);
      case ExerciseEquipment.bench:
        if (type == ExerciseAnimationType.legExtension) {
          _addLegExtensionMachine(
            out,
            pose: pose,
            accentColor: accentColor,
            secondaryAccent: secondaryAccent,
          );
        } else {
          _addGymBench(out, accentColor: secondaryAccent, withRackStanchions: false);
          _addLegCurlRoller(out, pose: pose, accentColor: accentColor);
        }
      case ExerciseEquipment.bodyweight:
        _addExerciseMat(out, accentColor: accentColor);
      case ExerciseEquipment.inclineBenchDumbbells:
        _addInclineBench(out, accentColor: secondaryAccent);
        final incAxis = _dumbbellAxis(type);
        _addHexDumbbell(out, pose.leftHand, incAxis, accentColor);
        _addHexDumbbell(out, pose.rightHand, incAxis, accentColor);
      case ExerciseEquipment.benchDumbbells:
        _addCompactElevationBench(out, accentColor: secondaryAccent);
        final bAxis = _dumbbellAxis(type);
        _addHexDumbbell(out, pose.leftHand, bAxis, accentColor);
        _addHexDumbbell(out, pose.rightHand, bAxis, accentColor);
      case ExerciseEquipment.cableMachine:
        _addCableMachine(
          out,
          type: type,
          pose: pose,
          rep: rep,
          accentColor: accentColor,
          secondaryAccent: secondaryAccent,
        );
      case ExerciseEquipment.dipStation:
        _addDipStation(out, accentColor: accentColor);
    }
  }

  /// Singularity-free anatomical dumbbell grip axis per movement plane.
  static Vec3 _dumbbellAxis(ExerciseAnimationType type) => switch (type) {
        ExerciseAnimationType.bicepCurl ||
        ExerciseAnimationType.tricepExtension ||
        ExerciseAnimationType.inclineBenchPress =>
          Vec3.unitX,
        _ => Vec3.unitZ,
      };

  /// Flagship 3D Olympic Barbell: knurl grip bands, 50mm chrome sleeve flanges, lockjaw collars,
  /// dual-tone IWF bumper stripes (20kg + 10kg), and chrome plate hub discs!
  static void _addBarbell(
    List<MeshFace3D> out,
    Vec3 leftHand,
    Vec3 rightHand,
    Color accentColor,
    Color secondaryAccent,
  ) {
    final center = leftHand.lerp(rightHand, 0.5);
    var axis = (leftHand - rightHand).normalized();
    if (axis.lengthSquared < 0.2) axis = Vec3.unitX;
    final halfSpan = math.max(leftHand.distanceTo(rightHand) * 0.5 + 0.34, 0.74);
    final pA = center - axis * halfSpan;
    final pB = center + axis * halfSpan;

    // 6-segment chrome shaft with darker knurl grip zones (segments 1 & 4) for Z-sort + realism.
    const barSegments = 6;
    for (var i = 0; i < barSegments; i++) {
      final isKnurl = i == 1 || i == 4;
      _addCylinder(
        out,
        pA.lerp(pB, i / barSegments),
        pA.lerp(pB, (i + 1) / barSegments),
        radius: 0.018,
        segments: 6,
        color: isKnurl ? _knurlColor : _chromeColor,
        metallic: isKnurl ? 0.52 : 0.90,
        roughness: isKnurl ? 0.46 : 0.12,
      );
    }

    for (final sign in const [-1.0, 1.0]) {
      final dir = axis * sign;
      final flangePos = center + dir * (halfSpan - 0.235);
      final platePos1 = center + dir * (halfSpan - 0.180);
      final platePos2 = center + dir * (halfSpan - 0.105);
      final collarPos = center + dir * (halfSpan - 0.048);

      // 50mm machined chrome sleeve flange.
      _addCylinder(
        out,
        flangePos - dir * 0.014,
        flangePos + dir * 0.014,
        radius: 0.038,
        segments: 6,
        color: _chromeColor,
        metallic: 0.92,
        roughness: 0.12,
        capEnds: true,
      );

      // Primary 20kg dark bumper plate.
      _addCylinder(
        out,
        platePos1 - dir * 0.030,
        platePos1 + dir * 0.030,
        radius: 0.168,
        segments: 8,
        color: _bumperColor,
        metallic: 0.28,
        roughness: 0.42,
        capEnds: true,
      );
      // Glowing IWF accent bumper stripe around 20kg plate.
      _addCylinder(
        out,
        platePos1 - dir * 0.008,
        platePos1 + dir * 0.008,
        radius: 0.172,
        segments: 8,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.68,
        metallic: 0.55,
        roughness: 0.18,
      );

      // Secondary 10kg bumper plate + dual-tone IWF stripe.
      _addCylinder(
        out,
        platePos2 - dir * 0.022,
        platePos2 + dir * 0.022,
        radius: 0.132,
        segments: 8,
        color: const Color(0xFF24283D),
        metallic: 0.36,
        roughness: 0.34,
        capEnds: true,
      );
      _addCylinder(
        out,
        platePos2 - dir * 0.006,
        platePos2 + dir * 0.006,
        radius: 0.136,
        segments: 8,
        color: secondaryAccent,
        emissiveColor: secondaryAccent,
        emissiveIntensity: 0.45,
        metallic: 0.48,
        roughness: 0.22,
      );

      // Chrome plate hub disc + lockjaw chrome collar.
      _addCylinder(
        out,
        platePos2 + dir * 0.021,
        platePos2 + dir * 0.029,
        radius: 0.052,
        segments: 6,
        color: _chromeColor,
        metallic: 0.92,
        roughness: 0.12,
        capEnds: true,
      );
      _addCylinder(
        out,
        collarPos - dir * 0.015,
        collarPos + dir * 0.015,
        radius: 0.035,
        segments: 6,
        color: _chromeColor,
        metallic: 0.90,
        roughness: 0.14,
        capEnds: true,
      );
    }
  }

  /// Flagship 3D Hex Dumbbell with knurled chrome handle, chamfered bevels & glowing emblem cap.
  static void _addHexDumbbell(
    List<MeshFace3D> out,
    Vec3 handPos,
    Vec3 axis,
    Color accentColor,
  ) {
    final dir = axis.normalized();
    // Knurled chrome handle.
    _addCylinder(
      out,
      handPos - dir * 0.095,
      handPos + dir * 0.095,
      radius: 0.017,
      segments: 6,
      color: _chromeColor,
      metallic: 0.88,
      roughness: 0.16,
    );
    // Twin chamfered hexagonal weight bells + neon outer emblem.
    for (final sign in const [-1.0, 1.0]) {
      final d = dir * sign;
      final bellInner = handPos + d * 0.068;
      final bellOuter = handPos + d * 0.136;
      final bevelTip = handPos + d * 0.150;

      // Main hex body.
      _addCylinder(
        out,
        bellInner,
        bellOuter,
        radius: 0.072,
        segments: 6,
        color: _bumperColor,
        metallic: 0.36,
        roughness: 0.34,
        capEnds: true,
      );
      // Chamfered outer hex bevel taper.
      _addTaperedFrustum(
        out,
        bellOuter,
        bevelTip,
        rA: 0.072,
        rB: 0.052,
        segments: 6,
        color: const Color(0xFF252A40),
        metallic: 0.45,
        roughness: 0.28,
        capB: true,
      );
      // Glowing neon center emblem plate.
      _addCylinder(
        out,
        bevelTip - d * 0.002,
        bevelTip + d * 0.005,
        radius: 0.038,
        segments: 6,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.62,
        capEnds: true,
      );
    }
  }

  /// Flagship 3D Flat Gym Bench (`benchTopY = -0.48`): Z-subdivided beveled leather pad
  /// with culled internal walls, rubber foot caps, diagonal steel gussets & optional J-cup rack stanchions!
  static void _addGymBench(
    List<MeshFace3D> out, {
    required Color accentColor,
    bool withRackStanchions = false,
  }) {
    const topY = benchTopY;
    const padHalfZ = 0.58;
    const padSegs = 8;
    const segHalfZ = padHalfZ / padSegs;

    // Subdivided beveled leather bench pad + neon sub-rails (culling 34+ hidden internal divider walls!).
    for (var i = 0; i < padSegs; i++) {
      final cz = -padHalfZ + (i + 0.5) * (2.0 * segHalfZ);
      final isBack = i == 0;
      final isFront = i == padSegs - 1;

      // Upper beveled leather cushion top.
      _addBox(
        out,
        center: Vec3(0, topY - 0.012, cz),
        halfExtents: const Vec3(0.162, 0.012, segHalfZ),
        color: const Color(0xFF22253B),
        metallic: 0.20,
        roughness: 0.40,
        capFront: isFront,
        capBack: isBack,
        capBottom: false,
      );
      // Main leather pad chassis.
      _addBox(
        out,
        center: Vec3(0, topY - 0.048, cz),
        halfExtents: const Vec3(0.175, 0.024, segHalfZ),
        color: _benchPadColor,
        metallic: 0.18,
        roughness: 0.46,
        capFront: isFront,
        capBack: isBack,
        capTop: false,
      );
      // Glowing neon sub-rail strip.
      _addBox(
        out,
        center: Vec3(0, topY - 0.078, cz),
        halfExtents: const Vec3(0.155, 0.007, segHalfZ * 0.96),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.42,
        metallic: 0.55,
        roughness: 0.22,
        capFront: isFront,
        capBack: isBack,
        capTop: false,
      );
    }

    // Front & rear steel support legs, stabilizer bars, rubber foot caps & diagonal gussets.
    const legTopY = topY - 0.084;
    const legH = (legTopY - floorY) * 0.5;
    const legCenterY = floorY + legH;
    for (final zPos in const [-0.42, 0.42]) {
      _addBox(
        out,
        center: Vec3(0, legCenterY, zPos),
        halfExtents: const Vec3(0.034, legH, 0.034),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capTop: false,
        capBottom: false,
      );
      // Grounded stabilizer cross-bar.
      _addBox(
        out,
        center: Vec3(0, floorY + 0.020, zPos),
        halfExtents: const Vec3(0.22, 0.020, 0.036),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capBottom: false,
      );
      // Dark non-slip rubber foot caps on both ends.
      for (final xSign in const [-1.0, 1.0]) {
        _addBox(
          out,
          center: Vec3(xSign * 0.24, floorY + 0.022, zPos),
          halfExtents: const Vec3(0.024, 0.022, 0.042),
          color: _rubberColor,
          metallic: 0.14,
          roughness: 0.78,
          capBottom: false,
        );
      }
      // Diagonal steel gusset bracing upright to lower spine rail.
      final gussetZ = zPos > 0 ? zPos - 0.14 : zPos + 0.14;
      _addCylinder(
        out,
        Vec3(0, legTopY - 0.04, zPos),
        Vec3(0, floorY + 0.14, gussetZ),
        radius: 0.018,
        segments: 4,
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.26,
      );
    }

    // Subdivided lower spine steel rail (internal Z walls culled).
    const spineSegs = 4;
    const spineHalfZ = 0.42;
    const spineStep = spineHalfZ / spineSegs;
    for (var i = 0; i < spineSegs; i++) {
      final cz = -spineHalfZ + (i + 0.5) * (2.0 * spineStep);
      _addBox(
        out,
        center: Vec3(0, floorY + 0.14, cz),
        halfExtents: const Vec3(0.024, 0.024, spineStep),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.26,
        capFront: i == spineSegs - 1,
        capBack: i == 0,
      );
    }

    // Dedicated bench-press J-cup rack stanchions at z = -0.46 (zero torso/chest occlusion!).
    if (withRackStanchions) {
      const rackZ = -0.46;
      const rackTopY = topY + 0.42;
      const rackH = (rackTopY - floorY) * 0.5;
      const rackMidY = floorY + rackH;
      for (final xSign in const [-1.0, 1.0]) {
        final rx = xSign * 0.46;
        // Slim dark steel stanchion upright.
        _addBox(
          out,
          center: Vec3(rx, rackMidY, rackZ),
          halfExtents: const Vec3(0.024, rackH, 0.024),
          color: _steelFrameColor,
          metallic: 0.72,
          roughness: 0.24,
          capBottom: false,
        );
        // Grounded cross-tie arm from bench rear stabilizer to rack base.
        _addBox(
          out,
          center: Vec3(xSign * 0.34, floorY + 0.020, rackZ),
          halfExtents: const Vec3(0.14, 0.018, 0.026),
          color: _steelFrameColor,
          metallic: 0.68,
          roughness: 0.26,
          capBottom: false,
        );
        // Chrome J-cup barbell cradle + neon accent cap.
        _addBox(
          out,
          center: Vec3(rx, rackTopY - 0.04, rackZ + 0.038),
          halfExtents: const Vec3(0.026, 0.024, 0.024),
          color: _chromeColor,
          metallic: 0.88,
          roughness: 0.16,
        );
        _addBox(
          out,
          center: Vec3(rx, rackTopY + 0.012, rackZ),
          halfExtents: const Vec3(0.028, 0.010, 0.028),
          color: accentColor,
          emissiveColor: accentColor,
          emissiveIntensity: 0.55,
          metallic: 0.60,
          roughness: 0.18,
          capBottom: false,
        );
      }
    }
  }

  /// Dedicated Seated Leg Extension Machine: seat ends cleanly at `z = +0.34` behind knees
  /// (`+0.40`), angled backrest at `z = -0.18`, side grip handles, and animated shin roller lever!
  static void _addLegExtensionMachine(
    List<MeshFace3D> out, {
    required SkeletonPose3D pose,
    required Color accentColor,
    required Color secondaryAccent,
  }) {
    const seatTopY = benchTopY;
    const seatStartZ = -0.14;
    const seatEndZ = 0.34;
    const seatSegs = 4;
    const segLen = (seatEndZ - seatStartZ) / seatSegs;

    // Subdivided seat pad ending cleanly at z = +0.34 (zero shin clip!).
    for (var i = 0; i < seatSegs; i++) {
      final cz = seatStartZ + (i + 0.5) * segLen;
      _addBox(
        out,
        center: Vec3(0, seatTopY - 0.038, cz),
        halfExtents: Vec3(0.185, 0.038, segLen * 0.5),
        color: _benchPadColor,
        metallic: 0.18,
        roughness: 0.44,
        capFront: i == seatSegs - 1,
        capBack: i == 0,
      );
      _addBox(
        out,
        center: Vec3(0, seatTopY - 0.080, cz),
        halfExtents: Vec3(0.165, 0.007, segLen * 0.48),
        color: secondaryAccent,
        emissiveColor: secondaryAccent,
        emissiveIntensity: 0.42,
        metallic: 0.55,
        roughness: 0.22,
        capFront: i == seatSegs - 1,
        capBack: i == 0,
        capTop: false,
      );
    }

    // Angled backrest pad flush behind seated torso (front face z = -0.196..-0.271, zero back clipping)
    // plus angled steel spine strut anchoring it cleanly to the rear frame.
    const backBot = Vec3(0, seatTopY + 0.02, -0.23);
    const backTop = Vec3(0, seatTopY + 0.62, -0.305);
    _addOrientedPad(
      out,
      a: backBot,
      b: backTop,
      halfWidth: 0.165,
      halfThick: 0.034,
      color: _benchPadColor,
      metallic: 0.18,
      roughness: 0.44,
    );
    _addCylinder(
      out,
      const Vec3(0, seatTopY - 0.06, -0.20),
      const Vec3(0, seatTopY + 0.34, -0.31),
      radius: 0.022,
      segments: 4,
      color: _steelFrameColor,
      metallic: 0.70,
      roughness: 0.24,
    );

    // Steel base pedestal + stabilizer legs + rubber foot caps.
    const legH = (seatTopY - 0.084 - floorY) * 0.5;
    const legMidY = floorY + legH;
    for (final zPos in const [-0.20, 0.24]) {
      _addBox(
        out,
        center: Vec3(0, legMidY, zPos),
        halfExtents: const Vec3(0.036, legH, 0.036),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capTop: false,
        capBottom: false,
      );
      _addBox(
        out,
        center: Vec3(0, floorY + 0.020, zPos),
        halfExtents: const Vec3(0.24, 0.020, 0.038),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capBottom: false,
      );
    }
    _addBox(
      out,
      center: const Vec3(0, floorY + 0.12, 0.02),
      halfExtents: const Vec3(0.026, 0.026, 0.22),
      color: _steelFrameColor,
      metallic: 0.68,
      roughness: 0.24,
    );

    // Side stability grip handles at (±0.24, benchTopY + 0.08, 0.04).
    for (final xSign in const [-1.0, 1.0]) {
      final hx = xSign * 0.24;
      _addCylinder(
        out,
        Vec3(xSign * 0.17, seatTopY - 0.04, 0.04),
        Vec3(hx, seatTopY + 0.08, 0.04),
        radius: 0.015,
        segments: 4,
        color: _steelFrameColor,
        metallic: 0.72,
        roughness: 0.24,
      );
      _addCylinder(
        out,
        Vec3(hx, seatTopY + 0.08, -0.04),
        Vec3(hx, seatTopY + 0.08, 0.12),
        radius: 0.019,
        segments: 6,
        color: _rubberColor,
        metallic: 0.14,
        roughness: 0.78,
        capEnds: true,
      );
    }

    // Animated coaxial-pivot shin lever arm (0% stretch!) + foam roller flush against anterior shins.
    final kneeMid = pose.leftKnee.lerp(pose.rightKnee, 0.5);
    final ankleMid = pose.leftAnkle.lerp(pose.rightAnkle, 0.5);
    final shinDir = (ankleMid - kneeMid).normalized();
    // -unitX × (0, sin(e), cos(e)) = (0, cos(e), -sin(e)) -> strictly anterior (+Y/+Z) across full ROM.
    final frontOfShin = (-Vec3.unitX.cross(shinDir)).normalized();
    final rollerCenter = ankleMid - shinDir * 0.04 + frontOfShin * 0.086;

    for (final xSign in const [-1.0, 1.0]) {
      final px = xSign * 0.20;
      final camPivot = Vec3(px, kneeMid.y, kneeMid.z);
      // Steel cam mount connecting seat edge to coaxial knee pivot.
      _addCylinder(
        out,
        Vec3(px, seatTopY - 0.06, 0.34),
        camPivot,
        radius: 0.018,
        segments: 4,
        color: _steelFrameColor,
        metallic: 0.72,
        roughness: 0.24,
      );
      // Rigid constant-length chrome lever arm from knee pivot to shin roller.
      _addCylinder(
        out,
        camPivot,
        Vec3(px, rollerCenter.y, rollerCenter.z),
        radius: 0.016,
        segments: 4,
        color: _chromeColor,
        metallic: 0.88,
        roughness: 0.16,
      );
    }
    // Cushioned foam shin roller + neon end-caps.
    _addCylinder(
      out,
      rollerCenter - const Vec3(0.21, 0, 0),
      rollerCenter + const Vec3(0.21, 0, 0),
      radius: 0.044,
      segments: 6,
      color: _rubberColor,
      metallic: 0.16,
      roughness: 0.68,
      capEnds: true,
    );
    for (final xSign in const [-1.0, 1.0]) {
      _addCylinder(
        out,
        rollerCenter + Vec3(xSign * 0.205, 0, 0),
        rollerCenter + Vec3(xSign * 0.220, 0, 0),
        radius: 0.046,
        segments: 6,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.62,
        capEnds: true,
      );
    }
  }

  /// Animated pivoting ankle roller pad & front handles for Lying Leg Curl.
  static void _addLegCurlRoller(
    List<MeshFace3D> out, {
    required SkeletonPose3D pose,
    required Color accentColor,
  }) {
    // Front stability grip handles at (±0.20, benchTopY - 0.04, 0.54).
    for (final xSign in const [-1.0, 1.0]) {
      _addCylinder(
        out,
        Vec3(xSign * 0.15, benchTopY - 0.04, 0.54),
        Vec3(xSign * 0.24, benchTopY - 0.04, 0.54),
        radius: 0.018,
        segments: 6,
        color: _rubberColor,
        metallic: 0.16,
        roughness: 0.76,
        capEnds: true,
      );
    }

    final kneeMid = pose.leftKnee.lerp(pose.rightKnee, 0.5);
    final ankleMid = pose.leftAnkle.lerp(pose.rightAnkle, 0.5);
    final shinDir = (ankleMid - kneeMid).normalized();
    // unitX × (0, sin(c), -cos(c)) = (0, cos(c), sin(c)) -> continuous Achilles/posterior normal
    // across the entire 0.08..2.18 rad curl sweep (zero 180° flip past vertical!).
    final backDir = Vec3.unitX.cross(shinDir).normalized();
    final rollerCenter = ankleMid - shinDir * 0.03 + backDir * 0.084;

    for (final xSign in const [-1.0, 1.0]) {
      final px = xSign * 0.20;
      final camPivot = Vec3(px, kneeMid.y, kneeMid.z);
      // Steel cam mount from bench side to coaxial knee pivot.
      _addCylinder(
        out,
        Vec3(px, benchTopY - 0.05, -0.58),
        camPivot,
        radius: 0.017,
        segments: 4,
        color: _steelFrameColor,
        metallic: 0.72,
        roughness: 0.24,
      );
      // Rigid constant-length chrome lever arm from knee pivot to ankle roller.
      _addCylinder(
        out,
        camPivot,
        Vec3(px, rollerCenter.y, rollerCenter.z),
        radius: 0.015,
        segments: 4,
        color: _chromeColor,
        metallic: 0.88,
        roughness: 0.16,
      );
    }
    _addCylinder(
      out,
      rollerCenter - const Vec3(0.20, 0, 0),
      rollerCenter + const Vec3(0.20, 0, 0),
      radius: 0.042,
      segments: 6,
      color: _rubberColor,
      metallic: 0.16,
      roughness: 0.68,
      capEnds: true,
    );
    for (final xSign in const [-1.0, 1.0]) {
      _addCylinder(
        out,
        rollerCenter + Vec3(xSign * 0.195, 0, 0),
        rollerCenter + Vec3(xSign * 0.210, 0, 0),
        radius: 0.044,
        segments: 6,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.62,
        capEnds: true,
      );
    }
  }

  /// Flagship 3D Pull-Up Power Rig (`barY = 1.04`): culled upright dividers, 45° corner gussets,
  /// dark rubber grips at `x = ±0.35`, and gleaming chrome crossbar!
  static void _addPullUpRig(List<MeshFace3D> out, {required Color accentColor}) {
    const barY = 1.04;
    const halfW = 0.64;
    const totalH = (barY + 0.06) - floorY;
    const uprightSegs = 4;
    const segHalfH = (totalH / uprightSegs) * 0.5;

    for (final xSign in const [-1.0, 1.0]) {
      final x = xSign * halfW;
      // Vertical upright stanchion (12 hidden internal horizontal divider faces culled!).
      for (var i = 0; i < uprightSegs; i++) {
        final cy = floorY + (i + 0.5) * (2.0 * segHalfH);
        _addBox(
          out,
          center: Vec3(x, cy, 0.0),
          halfExtents: const Vec3(0.032, segHalfH, 0.032),
          color: _steelFrameColor,
          metallic: 0.70,
          roughness: 0.24,
          capTop: i == uprightSegs - 1,
          capBottom: i == 0,
        );
      }
      // Grounded base sled + rubber end bumpers.
      _addBox(
        out,
        center: Vec3(x, floorY + 0.020, 0.0),
        halfExtents: const Vec3(0.056, 0.020, 0.36),
        color: _steelFrameColor,
        metallic: 0.70,
        roughness: 0.24,
        capBottom: false,
      );
      // 45° corner steel gusset bracing upright to overhead bar.
      _addCylinder(
        out,
        Vec3(x, barY - 0.18, 0.0),
        Vec3(x - xSign * 0.18, barY, 0.0),
        radius: 0.018,
        segments: 4,
        color: _steelFrameColor,
        metallic: 0.72,
        roughness: 0.24,
      );
      // Glowing neon top cap.
      _addBox(
        out,
        center: Vec3(x, barY + 0.075, 0.0),
        halfExtents: const Vec3(0.038, 0.015, 0.038),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.72,
        metallic: 0.62,
        roughness: 0.18,
        capBottom: false,
      );
    }

    // Subdivided overhead chrome pull-up bar.
    const barSegs = 4;
    const barStart = Vec3(-halfW, barY, 0.0);
    const barEnd = Vec3(halfW, barY, 0.0);
    for (var i = 0; i < barSegs; i++) {
      _addCylinder(
        out,
        barStart.lerp(barEnd, i / barSegs),
        barStart.lerp(barEnd, (i + 1) / barSegs),
        radius: 0.022,
        segments: 6,
        color: _chromeColor,
        metallic: 0.92,
        roughness: 0.12,
      );
    }

    // Dark rubber grip sleeves centered right where hands grip at x = ±0.35.
    for (final xSign in const [-1.0, 1.0]) {
      final gx = xSign * 0.35;
      _addCylinder(
        out,
        Vec3(gx - 0.075, barY, 0.0),
        Vec3(gx + 0.075, barY, 0.0),
        radius: 0.026,
        segments: 6,
        color: _rubberColor,
        metallic: 0.14,
        roughness: 0.80,
        capEnds: true,
      );
    }
  }

  /// 6-segment Z-subdivided obsidian exercise mat rendered strictly on `renderLayer: -1`
  /// so floor polygons NEVER occlude the athlete at 3/4, Perfil, or Frente cameras!
  static void _addExerciseMat(List<MeshFace3D> out, {required Color accentColor}) {
    const matSegs = 6;
    const zStart = -0.86;
    const zEnd = 0.82;
    const segLen = (zEnd - zStart) / matSegs;

    // 6-segment Z-subdivided mat body (internal Z divider walls & bottom culled; renderLayer = -1).
    for (var i = 0; i < matSegs; i++) {
      final cz = zStart + (i + 0.5) * segLen;
      _addBox(
        out,
        center: Vec3(0, floorY + 0.006, cz),
        halfExtents: Vec3(0.42, 0.006, segLen * 0.5),
        color: const Color(0xFF171A2B),
        metallic: 0.14,
        roughness: 0.68,
        capFront: i == matSegs - 1,
        capBack: i == 0,
        capBottom: false,
        renderLayer: -1,
      );
    }
    // Twin subtle neon end-trim bars on renderLayer: -1.
    for (final zTrim in const [-0.85, 0.81]) {
      _addBox(
        out,
        center: Vec3(0, floorY + 0.007, zTrim),
        halfExtents: const Vec3(0.42, 0.006, 0.014),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.44,
        metallic: 0.50,
        roughness: 0.24,
        capBottom: false,
        capLeft: false,
        capRight: false,
        renderLayer: -1,
      );
    }
  }

  /// 35° Incline Gym Bench: 4-seg subdivided backrest pad (internal dividers culled),
  /// angled seat pan (`topY = -0.49`), neon trim, and steel uprights/stabilizers.
  static void _addInclineBench(List<MeshFace3D> out, {required Color accentColor}) {
    const rad = 35.0 * math.pi / 180.0;
    final spineUp = Vec3(0, math.sin(rad), -math.cos(rad)).normalized();
    const backStart = Vec3(0, -0.482, 0.042);
    final backEnd = backStart + spineUp * 0.82;

    // 4-seg Z-subdivided 35° angled backrest pad (internal divider walls culled!).
    const backSegs = 4;
    for (var i = 0; i < backSegs; i++) {
      final segA = backStart.lerp(backEnd, i / backSegs);
      final segB = backStart.lerp(backEnd, (i + 1) / backSegs);
      _addOrientedPad(
        out,
        a: segA,
        b: segB,
        halfWidth: 0.165,
        halfThick: 0.032,
        color: _benchPadColor,
        metallic: 0.18,
        roughness: 0.44,
        capA: i == 0,
        capB: i == backSegs - 1,
      );
    }

    // Seat pan (`topY ≈ -0.49`) + neon accent sub-rail.
    _addBox(
      out,
      center: const Vec3(0, -0.520, 0.18),
      halfExtents: const Vec3(0.168, 0.030, 0.145),
      color: _benchPadColor,
      metallic: 0.18,
      roughness: 0.44,
    );
    _addBox(
      out,
      center: const Vec3(0, -0.556, 0.18),
      halfExtents: const Vec3(0.150, 0.007, 0.135),
      color: accentColor,
      emissiveColor: accentColor,
      emissiveIntensity: 0.44,
      metallic: 0.55,
      roughness: 0.22,
      capTop: false,
    );

    // Steel support uprights, angled backrest ladder strut, spine rail & floor stabilizers.
    const frontLegH = (-0.56 - floorY) * 0.5;
    _addBox(
      out,
      center: const Vec3(0, floorY + frontLegH, 0.24),
      halfExtents: const Vec3(0.032, frontLegH, 0.032),
      color: _steelFrameColor,
      metallic: 0.68,
      roughness: 0.24,
      capTop: false,
      capBottom: false,
    );
    _addCylinder(
      out,
      const Vec3(0, floorY + 0.04, -0.44),
      backStart.lerp(backEnd, 0.62) - const Vec3(0, 0.04, 0.02),
      radius: 0.024,
      segments: 4,
      color: _steelFrameColor,
      metallic: 0.70,
      roughness: 0.24,
    );
    _addBox(
      out,
      center: const Vec3(0, floorY + 0.14, -0.10),
      halfExtents: const Vec3(0.024, 0.024, 0.34),
      color: _steelFrameColor,
      metallic: 0.68,
      roughness: 0.26,
    );
    for (final zPos in const [-0.44, 0.24]) {
      _addBox(
        out,
        center: Vec3(0, floorY + 0.020, zPos),
        halfExtents: const Vec3(0.22, 0.020, 0.036),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capBottom: false,
      );
    }
  }

  /// Compact Rear Elevation Bench (`z ∈ [-0.74, -0.38], topY = -0.48`) for Bulgarian Split Squat.
  static void _addCompactElevationBench(List<MeshFace3D> out, {required Color accentColor}) {
    const topY = benchTopY;
    const zStart = -0.74;
    const zEnd = -0.38;
    const segs = 2;
    const segLen = (zEnd - zStart) / segs;

    for (var i = 0; i < segs; i++) {
      final cz = zStart + (i + 0.5) * segLen;
      _addBox(
        out,
        center: Vec3(0, topY - 0.034, cz),
        halfExtents: Vec3(0.185, 0.034, segLen * 0.5),
        color: _benchPadColor,
        metallic: 0.18,
        roughness: 0.44,
        capFront: i == segs - 1,
        capBack: i == 0,
      );
      _addBox(
        out,
        center: Vec3(0, topY - 0.074, cz),
        halfExtents: Vec3(0.165, 0.007, segLen * 0.48),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.44,
        metallic: 0.55,
        roughness: 0.22,
        capFront: i == segs - 1,
        capBack: i == 0,
        capTop: false,
      );
    }

    const legTop = topY - 0.080;
    const legH = (legTop - floorY) * 0.5;
    for (final zPos in const [-0.66, -0.46]) {
      _addBox(
        out,
        center: Vec3(0, floorY + legH, zPos),
        halfExtents: const Vec3(0.032, legH, 0.032),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capTop: false,
        capBottom: false,
      );
      _addBox(
        out,
        center: Vec3(0, floorY + 0.020, zPos),
        halfExtents: const Vec3(0.20, 0.020, 0.032),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capBottom: false,
      );
    }
  }

  /// Transverse 4-seg X-subdivided Bench (`x ∈ [-0.52, 0.52], z ∈ [-0.50, -0.20], topY = -0.48`,
  /// NO rack stanchions) dedicated to Barbell Hip Thrust.
  static void _addTransverseHipThrustBench(List<MeshFace3D> out, {required Color accentColor}) {
    const topY = benchTopY;
    const padSegs = 4;
    const xStart = -0.52;
    const xEnd = 0.52;
    const segW = (xEnd - xStart) / padSegs;

    for (var i = 0; i < padSegs; i++) {
      final cx = xStart + (i + 0.5) * segW;
      _addBox(
        out,
        center: Vec3(cx, topY - 0.036, -0.35),
        halfExtents: Vec3(segW * 0.5, 0.036, 0.15),
        color: _benchPadColor,
        metallic: 0.18,
        roughness: 0.44,
        capLeft: i == 0,
        capRight: i == padSegs - 1,
      );
      _addBox(
        out,
        center: Vec3(cx, topY - 0.078, -0.35),
        halfExtents: Vec3(segW * 0.48, 0.007, 0.135),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.44,
        metallic: 0.55,
        roughness: 0.22,
        capLeft: i == 0,
        capRight: i == padSegs - 1,
        capTop: false,
      );
    }

    const legTop = topY - 0.084;
    const legH = (legTop - floorY) * 0.5;
    for (final xPos in const [-0.36, 0.36]) {
      _addBox(
        out,
        center: Vec3(xPos, floorY + legH, -0.35),
        halfExtents: const Vec3(0.034, legH, 0.034),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capTop: false,
        capBottom: false,
      );
      _addBox(
        out,
        center: Vec3(xPos, floorY + 0.020, -0.35),
        halfExtents: const Vec3(0.036, 0.020, 0.22),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.24,
        capBottom: false,
      );
    }
    _addBox(
      out,
      center: const Vec3(0, floorY + 0.14, -0.35),
      halfExtents: const Vec3(0.36, 0.024, 0.024),
      color: _steelFrameColor,
      metallic: 0.68,
      roughness: 0.24,
    );
  }

  /// Modular 3D Cable Machine System: steel stanchion(s), live rising weight stack (`+0.34 * rep`),
  /// pulley wheel disc(s), and dynamic taut 4-segment steel cable (`r = 0.008`) to live handles.
  static void _addCableMachine(
    List<MeshFace3D> out, {
    required ExerciseAnimationType type,
    required SkeletonPose3D pose,
    required double rep,
    required Color accentColor,
    required Color secondaryAccent,
  }) {
    void addTower({
      required double tx,
      required double tz,
      required double topY,
      required double stackZDir,
    }) {
      // 4-segment subdivided rear steel stanchion column (culled internal horizontal dividers
      // prevent Painter's Z-overlap with the rising weight stack!).
      const colSegs = 4;
      final totalColH = topY - floorY;
      final segHalfH = (totalColH / colSegs) * 0.5;
      for (var i = 0; i < colSegs; i++) {
        final cy = floorY + (i + 0.5) * (2.0 * segHalfH);
        _addBox(
          out,
          center: Vec3(tx, cy, tz + stackZDir * 0.08),
          halfExtents: Vec3(0.038, segHalfH, 0.038),
          color: _steelFrameColor,
          metallic: 0.70,
          roughness: 0.24,
          capTop: i == colSegs - 1,
          capBottom: false,
        );
      }
      // Grounded base sled + top beam header cap.
      _addBox(
        out,
        center: Vec3(tx, floorY + 0.020, tz),
        halfExtents: const Vec3(0.18, 0.020, 0.18),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.26,
        capBottom: false,
      );
      _addBox(
        out,
        center: Vec3(tx, topY + 0.015, tz),
        halfExtents: const Vec3(0.15, 0.015, 0.12),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.52,
        metallic: 0.60,
        roughness: 0.20,
      );
      // Twin slender chrome weight-stack guide rods.
      for (final xOff in const [-0.085, 0.085]) {
        _addCylinder(
          out,
          Vec3(tx + xOff, floorY + 0.04, tz),
          Vec3(tx + xOff, topY, tz),
          radius: 0.010,
          segments: 4,
          color: _chromeColor,
          metallic: 0.90,
          roughness: 0.14,
        );
      }
      // Stationary lower weight stack base block.
      _addBox(
        out,
        center: Vec3(tx, floorY + 0.12, tz),
        halfExtents: const Vec3(0.115, 0.08, 0.068),
        color: _bumperColor,
        metallic: 0.34,
        roughness: 0.38,
        capBottom: false,
      );
      // Live rising selected weight stack (+0.34 * rep!) with glowing selector plate stripe.
      final stackCenterY = floorY + 0.32 + 0.34 * rep;
      _addBox(
        out,
        center: Vec3(tx, stackCenterY, tz),
        halfExtents: const Vec3(0.118, 0.105, 0.072),
        color: const Color(0xFF23283F),
        metallic: 0.42,
        roughness: 0.32,
      );
      _addBox(
        out,
        center: Vec3(tx, stackCenterY + 0.095, tz),
        halfExtents: const Vec3(0.122, 0.012, 0.076),
        color: secondaryAccent,
        emissiveColor: secondaryAccent,
        emissiveIntensity: 0.62,
        metallic: 0.55,
        roughness: 0.20,
      );
    }

    void addPulleyBracket(Vec3 pulleyCenter, Vec3 towerAnchor) {
      _addCylinder(
        out,
        towerAnchor,
        pulleyCenter,
        radius: 0.018,
        segments: 4,
        color: _steelFrameColor,
        metallic: 0.72,
        roughness: 0.24,
      );
    }

    void addPulleyWheel(Vec3 center, Vec3 axis) {
      final dir = axis.normalized();
      _addCylinder(
        out,
        center - dir * 0.014,
        center + dir * 0.014,
        radius: 0.048,
        segments: 8,
        color: _bumperColor,
        metallic: 0.52,
        roughness: 0.28,
        capEnds: true,
      );
      _addCylinder(
        out,
        center - dir * 0.019,
        center + dir * 0.019,
        radius: 0.020,
        segments: 6,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.60,
        capEnds: true,
      );
    }

    void addLiveCable(Vec3 from, Vec3 to) {
      const cableSegs = 4;
      for (var i = 0; i < cableSegs; i++) {
        _addCylinder(
          out,
          from.lerp(to, i / cableSegs),
          from.lerp(to, (i + 1) / cableSegs),
          radius: 0.008,
          segments: 4,
          color: _chromeColor,
          metallic: 0.88,
          roughness: 0.16,
        );
      }
    }

    final midHand = pose.leftHand.lerp(pose.rightHand, 0.5);

    switch (type) {
      case ExerciseAnimationType.latPulldown:
        addTower(tx: 0.0, tz: 0.50, topY: 1.06, stackZDir: 1.0);
        // Overhead boom arm projecting back to pulley over athlete's hands.
        _addBox(
          out,
          center: const Vec3(0, 1.05, 0.32),
          halfExtents: const Vec3(0.032, 0.028, 0.20),
          color: _steelFrameColor,
          metallic: 0.70,
          roughness: 0.24,
        );
        const pulleyPos = Vec3(0, 1.01, 0.14);
        addPulleyWheel(pulleyPos, Vec3.unitX);
        addLiveCable(pulleyPos, midHand);

        // Low seat (`y = -0.58`) + steel pedestal.
        _addBox(
          out,
          center: const Vec3(0, -0.614, 0.02),
          halfExtents: const Vec3(0.175, 0.034, 0.16),
          color: _benchPadColor,
          metallic: 0.18,
          roughness: 0.44,
        );
        const seatLegH = (-0.648 - floorY) * 0.5;
        _addBox(
          out,
          center: const Vec3(0, floorY + seatLegH, 0.02),
          halfExtents: const Vec3(0.034, seatLegH, 0.034),
          color: _steelFrameColor,
          metallic: 0.68,
          roughness: 0.24,
          capTop: false,
          capBottom: false,
        );
        // Thigh lock-down roller at `y = -0.40, z = 0.36`.
        _addBox(
          out,
          center: const Vec3(0, -0.70, 0.36),
          halfExtents: const Vec3(0.026, 0.30, 0.026),
          color: _steelFrameColor,
          metallic: 0.68,
          roughness: 0.24,
          capBottom: false,
        );
        _addCylinder(
          out,
          const Vec3(-0.22, -0.40, 0.36),
          const Vec3(0.22, -0.40, 0.36),
          radius: 0.044,
          segments: 6,
          color: _rubberColor,
          metallic: 0.16,
          roughness: 0.72,
          capEnds: true,
        );
        // Wide chrome lat pulldown bar spanning hands + angled wing tips.
        final lTip = pose.leftHand + const Vec3(0.14, -0.05, 0.0);
        final rTip = pose.rightHand + const Vec3(-0.14, -0.05, 0.0);
        _addCylinder(
          out,
          pose.rightHand,
          pose.leftHand,
          radius: 0.017,
          segments: 6,
          color: _chromeColor,
          metallic: 0.90,
          roughness: 0.12,
        );
        _addCylinder(
          out,
          pose.leftHand,
          lTip,
          radius: 0.019,
          segments: 6,
          color: _rubberColor,
          metallic: 0.18,
          roughness: 0.76,
          capEnds: true,
        );
        _addCylinder(
          out,
          pose.rightHand,
          rTip,
          radius: 0.019,
          segments: 6,
          color: _rubberColor,
          metallic: 0.18,
          roughness: 0.76,
          capEnds: true,
        );

      case ExerciseAnimationType.seatedCableRow:
        addTower(tx: 0.0, tz: 0.74, topY: 0.90, stackZDir: 1.0);
        const pulleyPos = Vec3(0, -0.12, 0.64);
        addPulleyBracket(pulleyPos, const Vec3(0, -0.12, 0.80));
        addPulleyWheel(pulleyPos, Vec3.unitX);

        // Long seated cable row bench pad (`topY = benchTopY`) + lower rail to tower.
        for (var i = 0; i < 3; i++) {
          final cz = -0.50 + (i + 0.5) * 0.20;
          _addBox(
            out,
            center: Vec3(0, benchTopY - 0.036, cz),
            halfExtents: const Vec3(0.17, 0.036, 0.10),
            color: _benchPadColor,
            metallic: 0.18,
            roughness: 0.44,
            capFront: i == 2,
            capBack: i == 0,
          );
        }
        const rowLegH = (benchTopY - 0.072 - floorY) * 0.5;
        _addBox(
          out,
          center: const Vec3(0, floorY + rowLegH, -0.32),
          halfExtents: const Vec3(0.034, rowLegH, 0.034),
          color: _steelFrameColor,
          metallic: 0.68,
          roughness: 0.24,
          capTop: false,
          capBottom: false,
        );
        _addBox(
          out,
          center: const Vec3(0, floorY + 0.024, 0.20),
          halfExtents: const Vec3(0.032, 0.024, 0.54),
          color: _steelFrameColor,
          metallic: 0.68,
          roughness: 0.24,
          capBottom: false,
        );
        // Angled steel footplates at `(±0.14, -0.44, 0.56)`.
        for (final xSign in const [-1.0, 1.0]) {
          _addOrientedPad(
            out,
            a: Vec3(xSign * 0.14, -0.54, 0.53),
            b: Vec3(xSign * 0.14, -0.32, 0.62),
            halfWidth: 0.075,
            halfThick: 0.014,
            color: _steelFrameColor,
            metallic: 0.72,
            roughness: 0.26,
          );
        }
        // Chrome V-grip handle + live taut cable to low pulley.
        final vApex = midHand + const Vec3(0, 0, 0.075);
        addLiveCable(pulleyPos, vApex);
        _addCylinder(
          out,
          vApex,
          pose.leftHand,
          radius: 0.016,
          segments: 6,
          color: _chromeColor,
          metallic: 0.90,
          roughness: 0.14,
          capEnds: true,
        );
        _addCylinder(
          out,
          vApex,
          pose.rightHand,
          radius: 0.016,
          segments: 6,
          color: _chromeColor,
          metallic: 0.90,
          roughness: 0.14,
          capEnds: true,
        );
        _addCylinder(
          out,
          pose.leftHand,
          pose.rightHand,
          radius: 0.014,
          segments: 6,
          color: _knurlColor,
          metallic: 0.55,
          roughness: 0.42,
        );

      case ExerciseAnimationType.cableChestFly:
        // Twin cable crossover gantry towers at `x = ±0.88, z = -0.28`, pulleys at `y = 0.48`.
        addTower(tx: -0.88, tz: -0.28, topY: 1.00, stackZDir: -1.0);
        addTower(tx: 0.88, tz: -0.28, topY: 1.00, stackZDir: -1.0);
        // Overhead steel crossbeam bridging the twin towers.
        _addBox(
          out,
          center: const Vec3(0, 1.00, -0.28),
          halfExtents: const Vec3(0.88, 0.028, 0.032),
          color: _steelFrameColor,
          metallic: 0.70,
          roughness: 0.24,
        );
        const lPulley = Vec3(0.84, 0.48, -0.24);
        const rPulley = Vec3(-0.84, 0.48, -0.24);
        addPulleyBracket(lPulley, const Vec3(0.88, 0.48, -0.34));
        addPulleyBracket(rPulley, const Vec3(-0.88, 0.48, -0.34));
        addPulleyWheel(lPulley, Vec3.unitZ);
        addPulleyWheel(rPulley, Vec3.unitZ);
        addLiveCable(lPulley, pose.leftHand);
        addLiveCable(rPulley, pose.rightHand);
        // Dual chrome D-handles in athlete's hands.
        for (final h in [pose.leftHand, pose.rightHand]) {
          _addCylinder(
            out,
            h - const Vec3(0, 0.065, 0),
            h + const Vec3(0, 0.065, 0),
            radius: 0.017,
            segments: 6,
            color: _rubberColor,
            metallic: 0.18,
            roughness: 0.78,
            capEnds: true,
          );
        }

      case ExerciseAnimationType.cableTricepPushdown:
        addTower(tx: 0.0, tz: 0.68, topY: 0.98, stackZDir: 1.0);
        const pulleyPos = Vec3(0, 0.92, 0.58);
        addPulleyBracket(pulleyPos, const Vec3(0, 0.92, 0.74));
        addPulleyWheel(pulleyPos, Vec3.unitX);
        // Constant-length braided Y-rope (0% rope stretch!) aligned collinearly along pull vector.
        final pushHalfSpan = (pose.leftHand - pose.rightHand).length * 0.5;
        const pushRopeLen = 0.33;
        final pushToPulley = pulleyPos - midHand;
        final pushPullDir = pushToPulley.length > 1e-4 ? pushToPulley.normalized() : Vec3.unitY;
        final pushRopeStem = math.min(
          math.sqrt(math.max(0.0036, pushRopeLen * pushRopeLen - pushHalfSpan * pushHalfSpan)),
          math.max(0.06, pushToPulley.length - 0.06),
        );
        final knot = midHand + pushPullDir * pushRopeStem;
        addLiveCable(pulleyPos, knot);
        // Braided dark Y-rope arms + neon stopper knobs.
        for (final h in [pose.leftHand, pose.rightHand]) {
          _addCylinder(
            out,
            knot,
            h,
            radius: 0.016,
            segments: 6,
            color: _rubberColor,
            metallic: 0.14,
            roughness: 0.80,
          );
          _addSphereCluster(
            out,
            h + (h - knot).normalized() * 0.025,
            radius: 0.028,
            style: (
              base: accentColor,
              emissive: accentColor,
              intensity: 0.58,
              halo: false,
            ),
          );
        }

      case ExerciseAnimationType.facePull:
        addTower(tx: 0.0, tz: 0.76, topY: 0.98, stackZDir: 1.0);
        const pulleyPos = Vec3(0, 0.74, 0.68);
        addPulleyBracket(pulleyPos, const Vec3(0, 0.74, 0.82));
        addPulleyWheel(pulleyPos, Vec3.unitX);
        // Collinear taut Y-rope knot along eye-level pull vector toward pulley wheel.
        final fpToPulley = pulleyPos - midHand;
        final fpPullDir = fpToPulley.length > 1e-4 ? fpToPulley.normalized() : Vec3.unitZ;
        final fpStem = math.min(0.18, math.max(0.06, fpToPulley.length * 0.52));
        final knot = midHand + fpPullDir * fpStem;
        addLiveCable(pulleyPos, knot);
        for (final h in [pose.leftHand, pose.rightHand]) {
          _addCylinder(
            out,
            knot,
            h,
            radius: 0.016,
            segments: 6,
            color: _rubberColor,
            metallic: 0.14,
            roughness: 0.80,
          );
          _addSphereCluster(
            out,
            h + (h - knot).normalized() * 0.025,
            radius: 0.028,
            style: (
              base: accentColor,
              emissive: accentColor,
              intensity: 0.58,
              halo: false,
            ),
          );
        }

      default:
        break;
    }
  }

  /// Parallel Bar Dip Station: twin bars at `x = ±0.33, y = 0.12`, steel uprights, floor sleds & rubber grips.
  static void _addDipStation(List<MeshFace3D> out, {required Color accentColor}) {
    const barY = 0.12;
    const barHalfX = 0.33;
    const upH = (barY + 0.02 - floorY) * 0.5;

    for (final xSign in const [-1.0, 1.0]) {
      final bx = xSign * barHalfX;
      // Rear vertical steel upright stanchion.
      _addBox(
        out,
        center: Vec3(bx, floorY + upH, -0.34),
        halfExtents: const Vec3(0.030, upH, 0.030),
        color: _steelFrameColor,
        metallic: 0.70,
        roughness: 0.24,
        capBottom: false,
      );
      // Grounded steel floor sled.
      _addBox(
        out,
        center: Vec3(bx, floorY + 0.020, -0.06),
        halfExtents: const Vec3(0.048, 0.020, 0.38),
        color: _steelFrameColor,
        metallic: 0.70,
        roughness: 0.24,
        capBottom: false,
      );
      // Diagonal forward brace strut.
      _addCylinder(
        out,
        Vec3(bx, floorY + 0.04, 0.16),
        Vec3(bx, barY - 0.02, -0.26),
        radius: 0.018,
        segments: 4,
        color: _steelFrameColor,
        metallic: 0.70,
        roughness: 0.26,
      );
      // Subdivided parallel chrome dip handle bar (`z ∈ [-0.36, 0.32]`).
      const barSegs = 3;
      final bA = Vec3(bx, barY, -0.36);
      final bB = Vec3(bx, barY, 0.32);
      for (var i = 0; i < barSegs; i++) {
        _addCylinder(
          out,
          bA.lerp(bB, i / barSegs),
          bA.lerp(bB, (i + 1) / barSegs),
          radius: 0.021,
          segments: 6,
          color: _chromeColor,
          metallic: 0.90,
          roughness: 0.14,
        );
      }
      // Dark rubber grip sleeve around hand lock position (`z = 0.04`).
      _addCylinder(
        out,
        Vec3(bx, barY, -0.08),
        Vec3(bx, barY, 0.16),
        radius: 0.026,
        segments: 6,
        color: _rubberColor,
        metallic: 0.14,
        roughness: 0.80,
        capEnds: true,
      );
      // Neon accent front end-cap.
      _addCylinder(
        out,
        Vec3(bx, barY, 0.315),
        Vec3(bx, barY, 0.340),
        radius: 0.025,
        segments: 6,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.64,
        capEnds: true,
      );
    }

    // Rear lower cross-tie stabilizer bar connecting left & right uprights.
    _addBox(
      out,
      center: const Vec3(0, floorY + 0.28, -0.34),
      halfExtents: const Vec3(barHalfX, 0.024, 0.024),
      color: _steelFrameColor,
      metallic: 0.70,
      roughness: 0.24,
    );
  }

  // ---------------------------------------------------------------------------
  // Low-Level Solid Primitives (Cylinder, Frustum, Oriented Pad & Culled Box)

  static void _addCylinder(
    List<MeshFace3D> out,
    Vec3 a,
    Vec3 b, {
    required double radius,
    required int segments,
    required Color color,
    Color emissiveColor = Colors.transparent,
    double emissiveIntensity = 0.0,
    double metallic = 0.5,
    double roughness = 0.28,
    bool capEnds = false,
  }) {
    _addTaperedFrustum(
      out,
      a,
      b,
      rA: radius,
      rB: radius,
      segments: segments,
      color: color,
      emissiveColor: emissiveColor,
      emissiveIntensity: emissiveIntensity,
      metallic: metallic,
      roughness: roughness,
      capA: capEnds,
      capB: capEnds,
    );
  }

  static void _addTaperedFrustum(
    List<MeshFace3D> out,
    Vec3 a,
    Vec3 b, {
    required double rA,
    required double rB,
    required int segments,
    required Color color,
    Color emissiveColor = Colors.transparent,
    double emissiveIntensity = 0.0,
    double metallic = 0.5,
    double roughness = 0.28,
    bool capA = false,
    bool capB = false,
  }) {
    final delta = b - a;
    final len = delta.length;
    if (len < 1e-5 || !len.isFinite) return;
    final axis = delta / len;
    final ref = axis.y.abs() < 0.9 ? Vec3.unitY : Vec3.unitZ;
    final u = ref.cross(axis).normalized();
    final v = axis.cross(u).normalized();
    final mid = a.lerp(b, 0.5);

    final ringA = <Vec3>[];
    final ringB = <Vec3>[];
    for (var s = 0; s < segments; s++) {
      final ang = (s / segments) * math.pi * 2;
      final dir = u * math.cos(ang) + v * math.sin(ang);
      ringA.add(a + dir * rA);
      ringB.add(b + dir * rB);
    }

    for (var s = 0; s < segments; s++) {
      final next = (s + 1) % segments;
      final raw = [ringA[s], ringA[next], ringB[next], ringB[s]];
      out.add(MeshFace3D(
        vertices: _orientOutward(raw, computeFaceCentroid(raw) - mid),
        baseColor: color,
        emissiveColor: emissiveColor,
        emissiveIntensity: emissiveIntensity,
        metallic: metallic,
        roughness: roughness,
        castHalo: emissiveIntensity > 0.5,
      ));
    }

    void addCap(List<Vec3> ring, Vec3 center, Vec3 outDir) {
      if (segments == 6) {
        for (final quad in [
          [ring[0], ring[1], ring[2], ring[3]],
          [ring[0], ring[3], ring[4], ring[5]],
        ]) {
          out.add(MeshFace3D(
            vertices: _orientOutward(quad, outDir),
            baseColor: color,
            emissiveColor: emissiveColor,
            emissiveIntensity: emissiveIntensity,
            metallic: metallic,
            roughness: roughness,
          ));
        }
      } else if (segments == 8) {
        for (final quad in [
          [ring[0], ring[1], ring[2], ring[7]],
          [ring[2], ring[3], ring[6], ring[7]],
          [ring[3], ring[4], ring[5], ring[6]],
        ]) {
          out.add(MeshFace3D(
            vertices: _orientOutward(quad, outDir),
            baseColor: color,
            emissiveColor: emissiveColor,
            emissiveIntensity: emissiveIntensity,
            metallic: metallic,
            roughness: roughness,
          ));
        }
      } else {
        for (var s = 0; s < segments; s++) {
          final next = (s + 1) % segments;
          out.add(MeshFace3D(
            vertices: _orientOutward([center, ring[s], ring[next]], outDir),
            baseColor: color,
            emissiveColor: emissiveColor,
            emissiveIntensity: emissiveIntensity,
            metallic: metallic,
            roughness: roughness,
          ));
        }
      }
    }

    if (capA) addCap(ringA, a, -axis);
    if (capB) addCap(ringB, b, axis);
  }

  static void _addOrientedPad(
    List<MeshFace3D> out, {
    required Vec3 a,
    required Vec3 b,
    required double halfWidth,
    required double halfThick,
    required Color color,
    double metallic = 0.20,
    double roughness = 0.44,
    bool capA = true,
    bool capB = true,
  }) {
    final delta = b - a;
    final len = delta.length;
    if (len < 1e-5) return;
    final axis = delta / len;
    const right = Vec3.unitX;
    final normal = axis.cross(right).normalized();

    final a0 = a - right * halfWidth - normal * halfThick;
    final a1 = a + right * halfWidth - normal * halfThick;
    final a2 = a + right * halfWidth + normal * halfThick;
    final a3 = a - right * halfWidth + normal * halfThick;
    final b0 = b - right * halfWidth - normal * halfThick;
    final b1 = b + right * halfWidth - normal * halfThick;
    final b2 = b + right * halfWidth + normal * halfThick;
    final b3 = b - right * halfWidth + normal * halfThick;

    final quads = [
      (verts: [a3, a2, b2, b3], outDir: normal),
      (verts: [a1, a0, b0, b1], outDir: -normal),
      (verts: [a2, a1, b1, b2], outDir: right),
      (verts: [a0, a3, b3, b0], outDir: -right),
      if (capB) (verts: [b0, b1, b2, b3], outDir: axis),
      if (capA) (verts: [a3, a2, a1, a0], outDir: -axis),
    ];

    for (final q in quads) {
      out.add(MeshFace3D(
        vertices: _orientOutward(q.verts, q.outDir),
        baseColor: color,
        metallic: metallic,
        roughness: roughness,
      ));
    }
  }

  static void _addBox(
    List<MeshFace3D> out, {
    required Vec3 center,
    required Vec3 halfExtents,
    required Color color,
    Color emissiveColor = Colors.transparent,
    double emissiveIntensity = 0.0,
    double metallic = 0.4,
    double roughness = 0.34,
    double ao = 1.0,
    bool capFront = true,
    bool capBack = true,
    bool capLeft = true,
    bool capRight = true,
    bool capTop = true,
    bool capBottom = true,
    int renderLayer = 0,
  }) {
    final hx = halfExtents.x;
    final hy = halfExtents.y;
    final hz = halfExtents.z;
    final cx = center.x;
    final cy = center.y;
    final cz = center.z;

    final v000 = Vec3(cx - hx, cy - hy, cz - hz);
    final v100 = Vec3(cx + hx, cy - hy, cz - hz);
    final v110 = Vec3(cx + hx, cy + hy, cz - hz);
    final v010 = Vec3(cx - hx, cy + hy, cz - hz);
    final v001 = Vec3(cx - hx, cy - hy, cz + hz);
    final v101 = Vec3(cx + hx, cy - hy, cz + hz);
    final v111 = Vec3(cx + hx, cy + hy, cz + hz);
    final v011 = Vec3(cx - hx, cy + hy, cz + hz);

    final quads = [
      if (capFront) (verts: [v001, v101, v111, v011], outDir: Vec3.unitZ),
      if (capBack) (verts: [v100, v000, v010, v110], outDir: -Vec3.unitZ),
      if (capRight) (verts: [v101, v100, v110, v111], outDir: Vec3.unitX),
      if (capLeft) (verts: [v000, v001, v011, v010], outDir: -Vec3.unitX),
      if (capTop) (verts: [v011, v111, v110, v010], outDir: Vec3.unitY),
      if (capBottom) (verts: [v000, v100, v101, v001], outDir: -Vec3.unitY),
    ];

    for (final q in quads) {
      out.add(MeshFace3D(
        vertices: _orientOutward(q.verts, q.outDir),
        baseColor: color,
        emissiveColor: emissiveColor,
        emissiveIntensity: emissiveIntensity,
        metallic: metallic,
        roughness: roughness,
        ao: ao,
        castHalo: emissiveIntensity > 0.5,
        renderLayer: renderLayer,
      ));
    }
  }

  static List<Vec3> _orientOutward(List<Vec3> verts, Vec3 expectedOutward) {
    final n = computeFaceNormal(verts);
    if (n.dot(expectedOutward) < 0) {
      return verts.reversed.toList(growable: false);
    }
    return verts;
  }
}
