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

/// 3D gym apparatus rendered with the animated athlete.
enum ExerciseEquipment {
  barbell,
  dumbbells,
  benchBarbell,
  pullUpRig,
  bench,
  bodyweight,
}

/// 15 biomechanically articulated 3D exercise animations covering CarviGym's full catalog.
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
    if (_hasAny(s, ['zancada', 'lunge', 'bulgara', 'bulgarian', 'split squat', 'step up', 'step-up'])) {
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
    if (_hasAny(s, ['peso muerto', 'deadlift', 'rdl', 'rumano', 'romanian', 'buenos dias', 'good morning', 'hip thrust', 'puente de gluteo', 'glute bridge', 'patada de gluteo', 'glute kickback'])) {
      return ExerciseAnimationType.deadlift;
    }
    if (_hasAny(s, ['sentadilla', 'squat', 'prensa de piernas', 'press de piernas', 'leg press', 'hack', 'abduccion', 'abductor'])) {
      return ExerciseAnimationType.squat;
    }
    if (_hasAny(s, ['press militar', 'militar', 'overhead press', 'shoulder press', 'ohp', 'press hombro', 'press de hombro', 'press arnold', 'arnold'])) {
      return ExerciseAnimationType.overheadPress;
    }
    // Check lateral / rear-delt raises BEFORE generic 'fly' / 'flyes' in benchPress.
    if (_hasAny(s, ['elevaciones laterales', 'elevacion lateral', 'lateral raise', 'side raise', 'elevaciones frontales', 'front raise', 'pajaros', 'reverse fly', 'rear delt'])) {
      return ExerciseAnimationType.lateralRaise;
    }
    if (_hasAny(s, ['press frances', 'skullcrusher', 'skull crusher', 'tricep', 'patada de tricep', 'extensiones en polea', 'pushdown', 'extension mancuerna sobre cabeza', 'fondos en banco', 'bench dip', 'press cerrado', 'close grip bench', 'close-grip bench', 'close grip press', 'close-grip press', 'kickback'])) {
      return ExerciseAnimationType.tricepExtension;
    }
    // Check bicep/wrist curls before generic 'flexion' so 'Flexión de Bíceps' never matches pushUp.
    if (_hasAny(s, ['curl', 'bicep', 'scott', 'preacher', 'martillo', 'hammer', 'concentrado', 'muneca', 'wrist'])) {
      return ExerciseAnimationType.bicepCurl;
    }
    if (_hasAny(s, ['dominada', 'pull-up', 'pullup', 'pull up', 'chin-up', 'chinup', 'chin up', 'jalon', 'pulldown', 'lat pull'])) {
      return ExerciseAnimationType.pullUp;
    }
    if (_hasAny(s, ['remo', 'row', 'face pull', 'encogimiento', 'shrug', 'farmer'])) {
      return ExerciseAnimationType.barbellRow;
    }
    if (_hasAny(s, ['flexiones', 'flexion de pecho', 'flexion de brazo', 'push-up', 'pushup', 'push up', 'fondos', 'chest dip', 'dips', 'dip'])) {
      return ExerciseAnimationType.pushUp;
    }
    if (_hasAny(s, ['press banca', 'bench press', 'press inclinado', 'incline press', 'press declinado', 'decline press', 'press en maquina', 'chest press', 'aperturas', 'flyes', 'fly', 'cruces en polea', 'cable crossover', 'pectoral', 'pullover'])) {
      return ExerciseAnimationType.benchPress;
    }
    if (_hasAny(s, ['crunch', 'plancha', 'plank', 'ab wheel', 'ab roller', 'elevacion de piernas', 'leg raise', 'woodchop', 'wood chop', 'abdominal', 'sit-up', 'situp', 'sit up', 'dead bug', 'hollow', 'core', 'russian twist'])) {
      return ExerciseAnimationType.corePlankCrunch;
    }

    // Fallback to muscleGroup when name is unfamiliar or generic.
    if (muscleGroup != null && muscleGroup.trim().isNotEmpty) {
      final norm = AnatomyMuscleGroups.normalize(muscleGroup);
      return switch (norm) {
        'CHEST' => ExerciseAnimationType.benchPress,
        'QUADS' => ExerciseAnimationType.squat,
        'HAMSTRINGS' || 'GLUTES' || 'LOWER_BACK' => ExerciseAnimationType.deadlift,
        'LATS' => ExerciseAnimationType.pullUp,
        'BACK' || 'TRAPS' => ExerciseAnimationType.barbellRow,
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
}

/// Complete 3D geometry & biomechanical telemetry for one animated exercise frame.
class ExerciseFrame3D {
  final List<MeshFace3D> faces;
  final SkeletonPose3D pose;
  final double contraction;
  final ExercisePhase phase;
  final String primaryMuscle;
  final List<String> secondaryMuscles;

  const ExerciseFrame3D({
    required this.faces,
    required this.pose,
    required this.contraction,
    required this.phase,
    required this.primaryMuscle,
    required this.secondaryMuscles,
  });
}

/// Hierarchical 3D Forward-Kinematics Exercise Rig & Sculpted Athletic Mannequin Builder.
class ExerciseRig3D {
  static const double floorY = -1.00;
  static const double _torsoLen = 0.56;
  static const double _upperArmLen = 0.31;
  static const double _forearmLen = 0.28;
  static const double _thighLen = 0.44;
  static const double _shinLen = 0.42;
  static const double _hipHalfX = 0.115;
  static const double _shoulderHalfX = 0.225;

  static const Color _chassisColor = Color(0xFF1F2338);
  static const Color _jointColor = Color(0xFF151828);
  static const Color _inactiveMuscleColor = Color(0xFF2D3250);
  static const Color _chromeColor = Color(0xFFD2DCED);
  static const Color _bumperColor = Color(0xFF181B2C);
  static const Color _benchPadColor = Color(0xFF1B1D30);
  static const Color _steelFrameColor = Color(0xFF2C3147);

  /// Generates a complete sculpted 3D mannequin + equipment props frame for [type] at cycle [t] (`0.0..1.0`).
  static ExerciseFrame3D buildFrame(
    ExerciseAnimationType type,
    double t, {
    Color primaryAccent = const Color(0xFF00D9FF),
    Color secondaryAccent = const Color(0xFF7C5CFF),
  }) {
    final cycle = t.isFinite ? (t % 1.0 + 1.0) % 1.0 : 0.0;
    final wave = _computeBiomechanicalWave(cycle, _startsConcentric(type));
    final rep = wave.rep; // 0 = neutral/extended start, 1 = peak depth/flexion
    final contraction = wave.contraction;
    final phase = wave.phase;

    final pose = _evaluatePose(type, rep);
    final faces = <MeshFace3D>[];

    // 1. Sculpted 3D gym equipment props (bench / pull-up rig / calf block / barbell / dumbbells).
    _addEquipmentProps(
      faces,
      type: type,
      pose: pose,
      accentColor: primaryAccent,
      secondaryAccent: secondaryAccent,
    );

    // 2. Sculpted 3D athletic mannequin built over hierarchical FK skeleton.
    _addMannequinGeometry(
      faces,
      pose: pose,
      primaryMuscle: type.primaryMuscle,
      secondaryMuscles: type.secondaryMuscles,
      contraction: contraction,
      primaryAccent: primaryAccent,
      secondaryAccent: secondaryAccent,
    );

    return ExerciseFrame3D(
      faces: faces,
      pose: pose,
      contraction: contraction,
      phase: phase,
      primaryMuscle: type.primaryMuscle,
      secondaryMuscles: type.secondaryMuscles,
    );
  }

  /// Exercises that start from rest and contract upward/inward first.
  static bool _startsConcentric(ExerciseAnimationType type) => switch (type) {
        ExerciseAnimationType.bicepCurl ||
        ExerciseAnimationType.pullUp ||
        ExerciseAnimationType.barbellRow ||
        ExerciseAnimationType.lateralRaise ||
        ExerciseAnimationType.legCurl ||
        ExerciseAnimationType.legExtension ||
        ExerciseAnimationType.corePlankCrunch ||
        ExerciseAnimationType.calfRaise ||
        ExerciseAnimationType.overheadPress =>
          true,
        ExerciseAnimationType.squat ||
        ExerciseAnimationType.benchPress ||
        ExerciseAnimationType.deadlift ||
        ExerciseAnimationType.tricepExtension ||
        ExerciseAnimationType.pushUp ||
        ExerciseAnimationType.lunge =>
          false,
      };

  static double _smoothstep(double x) {
    final c = x.clamp(0.0, 1.0);
    return c * c * (3.0 - 2.0 * c);
  }

  static ({double rep, double contraction, ExercisePhase phase}) _computeBiomechanicalWave(
    double t,
    bool concentricFirst,
  ) {
    if (concentricFirst) {
      // 0.00..0.40: Concentric drive -> 0.40..0.54: Isometric Peak Squeeze -> 0.54..0.94: Eccentric lower -> 0.94..1.00: Reset Pause
      if (t < 0.40) {
        final u = _smoothstep(t / 0.40);
        return (rep: u, contraction: 0.25 + 0.75 * u, phase: ExercisePhase.concentric);
      } else if (t < 0.54) {
        return (rep: 1.0, contraction: 1.0, phase: ExercisePhase.pause);
      } else if (t < 0.94) {
        final u = 1.0 - _smoothstep((t - 0.54) / 0.40);
        return (rep: u, contraction: 0.18 + 0.62 * u, phase: ExercisePhase.eccentric);
      } else {
        return (rep: 0.0, contraction: 0.18, phase: ExercisePhase.pause);
      }
    } else {
      // 0.00..0.44: Controlled Eccentric descent -> 0.44..0.54: Bottom Pause -> 0.54..0.92: Concentric drive -> 0.92..1.00: Lockout Pause
      if (t < 0.44) {
        final u = _smoothstep(t / 0.44);
        return (rep: u, contraction: 0.22 + 0.58 * u, phase: ExercisePhase.eccentric);
      } else if (t < 0.54) {
        return (rep: 1.0, contraction: 0.94, phase: ExercisePhase.pause);
      } else if (t < 0.92) {
        final u = 1.0 - _smoothstep((t - 0.54) / 0.38);
        // Peak muscle tension during explosive concentric drive out of the hole.
        final drive = math.sin(((t - 0.54) / 0.38) * math.pi);
        return (
          rep: u,
          contraction: (0.45 + 0.55 * math.max(u, drive)).clamp(0.0, 1.0),
          phase: ExercisePhase.concentric,
        );
      } else {
        return (rep: 0.0, contraction: 0.25, phase: ExercisePhase.pause);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 15 Biomechanically Articulated Forward-Kinematics Pose Evaluators

  static SkeletonPose3D _evaluatePose(ExerciseAnimationType type, double rep) {
    return switch (type) {
      ExerciseAnimationType.squat => _poseSquat(rep),
      ExerciseAnimationType.benchPress => _poseBenchPress(rep),
      ExerciseAnimationType.deadlift => _poseDeadlift(rep),
      ExerciseAnimationType.overheadPress => _poseOverheadPress(rep),
      ExerciseAnimationType.pullUp => _posePullUp(rep),
      ExerciseAnimationType.barbellRow => _poseBarbellRow(rep),
      ExerciseAnimationType.bicepCurl => _poseBicepCurl(rep),
      ExerciseAnimationType.tricepExtension => _poseTricepExtension(rep),
      ExerciseAnimationType.pushUp => _posePushUp(rep),
      ExerciseAnimationType.lunge => _poseLunge(rep),
      ExerciseAnimationType.lateralRaise => _poseLateralRaise(rep),
      ExerciseAnimationType.legCurl => _poseLegCurl(rep),
      ExerciseAnimationType.legExtension => _poseLegExtension(rep),
      ExerciseAnimationType.corePlankCrunch => _poseCorePlankCrunch(rep),
      ExerciseAnimationType.calfRaise => _poseCalfRaise(rep),
    };
  }

  /// Helper: computes standing/hinged leg from fixed ankle up to pelvis, or pelvis down to toe.
  static SkeletonPose3D _groundPose(SkeletonPose3D pose, {double targetFloorY = floorY}) {
    final minY = math.min(
      math.min(pose.leftAnkle.y, pose.leftToe.y),
      math.min(pose.rightAnkle.y, pose.rightToe.y),
    );
    final shift = targetFloorY - (minY - 0.05);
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

  /// Evaluates a leg chain from hip given hip pitch (positive = thigh swings forward toward +Z)
  /// and knee flexion (positive = shin bends backward toward -Z).
  static ({Vec3 knee, Vec3 ankle, Vec3 toe}) _legChain(
    Vec3 hip, {
    required double thighAngle, // 0 = straight down (-Y), +pi/2 = horizontal forward (+Z)
    required double shinAngle, // 0 = straight down (-Y), -pi/2 = horizontal back (-Z)
    double flareX = 0.0,
  }) {
    final knee = hip +
        Vec3(
          flareX,
          -math.cos(thighAngle) * _thighLen,
          math.sin(thighAngle) * _thighLen,
        );
    final ankle = knee +
        Vec3(
          flareX * 0.3,
          -math.cos(shinAngle) * _shinLen,
          math.sin(shinAngle) * _shinLen,
        );
    final toe = ankle + const Vec3(0, -0.04, 0.14);
    return (knee: knee, ankle: ankle, toe: toe);
  }

  /// 1. Barbell Back Squat: deep hip drop, knees track over toes, bar sits across traps.
  static SkeletonPose3D _poseSquat(double rep) {
    final shinLean = 0.06 + 0.44 * rep; // knees track forward
    final thighTilt = 0.08 + 1.38 * rep; // descends past parallel
    final torsoLean = 0.06 + 0.48 * rep; // athletic chest-up lean

    const lAnkle = Vec3(0.16, floorY + 0.05, 0.0);
    const rAnkle = Vec3(-0.16, floorY + 0.05, 0.0);
    final lKnee = lAnkle + Vec3(0.03 * rep, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final rKnee = rAnkle + Vec3(-0.03 * rep, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final lHip = lKnee + Vec3(-0.03 * rep, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final rHip = rKnee + Vec3(0.03 * rep, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final pelvis = lHip.lerp(rHip, 0.5);

    final t = _torsoChain(pelvis, torsoLean);
    // Hands gripping barbell resting on upper traps behind neck.
    final barY = t.neck.y - 0.04;
    final barZ = t.neck.z - 0.10;
    final lHand = Vec3(0.38, barY, barZ);
    final rHand = Vec3(-0.38, barY, barZ);
    final lElbow = Vec3(0.36, barY - 0.22, barZ - 0.06);
    final rElbow = Vec3(-0.36, barY - 0.22, barZ - 0.06);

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
      leftToe: lAnkle + const Vec3(0.02, -0.04, 0.14),
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: rAnkle + const Vec3(-0.02, -0.04, 0.14),
    );
  }

  /// 2. Barbell Bench Press: athlete lies supine along Z on 3D flat bench, pressing bar upward (+Y).
  static SkeletonPose3D _poseBenchPress(double rep) {
    const benchY = -0.34;
    // Glutes sit 0.055 below hip center with radius 0.095 -> bodyY = benchY + 0.150 rests flush on bench top!
    const bodyY = benchY + 0.150;
    // Supine along Z: head at -Z, hips at +Z, chest facing +Y!
    const pelvis = Vec3(0, bodyY, 0.24);
    const torsoMid = Vec3(0, bodyY + 0.015, -0.02);
    const chestCenter = Vec3(0, bodyY + 0.025, -0.26);
    const neck = Vec3(0, bodyY + 0.015, -0.38);
    const head = Vec3(0, bodyY + 0.035, -0.53);

    const lShoulder = Vec3(_shoulderHalfX, bodyY + 0.025, -0.25);
    const rShoulder = Vec3(-_shoulderHalfX, bodyY + 0.025, -0.25);

    // Bar travels smoothly from full lockout (y = +0.38) down to chest touch (y = -0.01).
    final barY = 0.38 - 0.39 * rep;
    final barZ = -0.22 + 0.04 * rep;
    final lHand = Vec3(0.36, barY, barZ);
    final rHand = Vec3(-0.36, barY, barZ);

    // Elbows flare slightly outward and drop cleanly beside torso at bottom of rep.
    final elbowY = 0.10 - 0.34 * rep;
    final elbowX = 0.30 + 0.12 * rep;
    final elbowZ = -0.18 + 0.06 * rep;
    final lElbow = Vec3(elbowX, elbowY, elbowZ);
    final rElbow = Vec3(-elbowX, elbowY, elbowZ);

    // Feet planted firmly on floor on either side of bench.
    const lHip = Vec3(_hipHalfX, bodyY, 0.25);
    const rHip = Vec3(-_hipHalfX, bodyY, 0.25);
    const lKnee = Vec3(0.18, bodyY - 0.08, 0.62);
    const rKnee = Vec3(-0.18, bodyY - 0.08, 0.62);
    const lAnkle = Vec3(0.20, floorY + 0.05, 0.56);
    const rAnkle = Vec3(-0.20, floorY + 0.05, 0.56);

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: torsoMid,
      chestCenter: chestCenter,
      neck: neck,
      head: head,
      torsoFrontDir: Vec3.unitY,
      leftShoulder: lShoulder,
      leftElbow: lElbow,
      leftHand: lHand,
      rightShoulder: rShoulder,
      rightElbow: rElbow,
      rightHand: rHand,
      leftHip: lHip,
      leftKnee: lKnee,
      leftAnkle: lAnkle,
      leftToe: lAnkle + const Vec3(0.02, -0.04, 0.14),
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: rAnkle + const Vec3(-0.02, -0.04, 0.14),
    );
  }

  /// 3. Conventional Barbell Deadlift: deep hip hinge, straight arms tracking shins down to floor plates!
  static SkeletonPose3D _poseDeadlift(double rep) {
    final shinLean = 0.04 + 0.32 * rep;
    final thighTilt = 0.06 + 1.08 * rep;
    final torsoLean = 0.05 + 1.05 * rep; // strong neutral hip hinge down to floor pull

    const lAnkle = Vec3(0.14, floorY + 0.05, 0.0);
    const rAnkle = Vec3(-0.14, floorY + 0.05, 0.0);
    final lKnee = lAnkle + Vec3(0, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final rKnee = rAnkle + Vec3(0, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final lHip = lKnee + Vec3(0, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final rHip = rKnee + Vec3(0, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final pelvis = lHip.lerp(rHip, 0.5);

    final t = _torsoChain(pelvis, torsoLean);
    // Arms hang straight beneath shoulders, bringing Olympic bumper plates cleanly down to floor height.
    final barZ = 0.14 + 0.07 * rep;
    const armDrop = _upperArmLen + _forearmLen;
    final barY = math.max(floorY + 0.175, t.leftShoulder.y - armDrop + 0.02);
    final lHand = Vec3(0.28, barY, barZ);
    final rHand = Vec3(-0.28, barY, barZ);
    final lElbow = t.leftShoulder.lerp(lHand, 0.52) + const Vec3(0.01, 0, -0.02);
    final rElbow = t.rightShoulder.lerp(rHand, 0.52) + const Vec3(-0.01, 0, -0.02);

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
      leftToe: lAnkle + const Vec3(0, -0.04, 0.14),
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: rAnkle + const Vec3(0, -0.04, 0.14),
    );
  }

  /// 4. Overhead Press (Press Militar): strict vertical barbell drive from clavicle to overhead lockout.
  static SkeletonPose3D _poseOverheadPress(double rep) {
    final lLeg = _legChain(const Vec3(_hipHalfX, 0, 0), thighAngle: 0.05, shinAngle: -0.04);
    final rLeg = _legChain(const Vec3(-_hipHalfX, 0, 0), thighAngle: 0.05, shinAngle: -0.04);
    final t = _torsoChain(Vec3.zero, -0.04 * rep); // slight chest lift at lockout

    // Bar rises from clavicles (y = 0.54) to overhead lockout (y = 1.08).
    final barY = 0.54 + 0.54 * rep;
    final barZ = 0.15 - 0.11 * rep;
    final lHand = Vec3(0.32, barY, barZ);
    final rHand = Vec3(-0.32, barY, barZ);
    final lElbow = Vec3(0.30, 0.34 + 0.44 * rep, 0.18 - 0.14 * rep);
    final rElbow = Vec3(-0.30, 0.34 + 0.44 * rep, 0.18 - 0.14 * rep);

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

  /// 5. Pull-Up (Dominadas): hands locked on overhead rig bar at y = 0.96, body pulls upward!
  static SkeletonPose3D _posePullUp(double rep) {
    const barY = 0.96;
    const lHand = Vec3(0.36, barY, 0.0);
    const rHand = Vec3(-0.36, barY, 0.0);

    // Pelvis rises smoothly by +0.44 units from natural dead-hang until chin clears the bar.
    final pelvisY = -0.14 + 0.44 * rep;
    final pelvis = Vec3(0, pelvisY, -0.04 * rep);
    final t = _torsoChain(pelvis, -0.16 * rep); // chest tilts up toward bar

    // Elbows travel naturally from straight hang down and slightly back while maintaining forearm length.
    final lElbow = Vec3(
      0.30 + 0.13 * rep,
      0.66 + 0.02 * rep,
      -0.06 * rep,
    );
    final rElbow = Vec3(
      -0.30 - 0.13 * rep,
      0.66 + 0.02 * rep,
      -0.06 * rep,
    );

    // Legs hang cleanly with slight athletic knee cross-bend.
    final lLeg = _legChain(pelvis + const Vec3(_hipHalfX, 0, 0), thighAngle: 0.14 * rep, shinAngle: -0.45 - 0.35 * rep);
    final rLeg = _legChain(pelvis + const Vec3(-_hipHalfX, 0, 0), thighAngle: 0.14 * rep, shinAngle: -0.45 - 0.35 * rep);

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

  /// 6. Bent-Over Barbell Row: 48° neutral hip hinge, elbows row bar straight to navel/ribs.
  static SkeletonPose3D _poseBarbellRow(double rep) {
    const shinLean = 0.14;
    const thighTilt = 0.44;
    const torsoLean = 0.92; // classic ~52° bent-over row stance

    const lAnkle = Vec3(0.15, floorY + 0.05, 0.0);
    const rAnkle = Vec3(-0.15, floorY + 0.05, 0.0);
    final lKnee = lAnkle + Vec3(0, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final rKnee = rAnkle + Vec3(0, math.cos(shinLean) * _shinLen, math.sin(shinLean) * _shinLen);
    final lHip = lKnee + Vec3(0, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final rHip = rKnee + Vec3(0, math.cos(thighTilt) * _thighLen, -math.sin(thighTilt) * _thighLen);
    final pelvis = lHip.lerp(rHip, 0.5);

    final t = _torsoChain(pelvis, torsoLean);
    // Bar rows from hanging at shin/knee height up to lower chest/navel.
    final startHandL = Vec3(0.30, t.leftShoulder.y - 0.54, t.leftShoulder.z + 0.05);
    final endHandL = Vec3(0.28, t.torsoMid.y - 0.08, t.torsoMid.z + 0.10);
    final lHand = startHandL.lerp(endHandL, rep);
    final rHand = Vec3(-lHand.x, lHand.y, lHand.z);

    final startElbowL = t.leftShoulder.lerp(startHandL, 0.52);
    final endElbowL = t.leftShoulder + const Vec3(0.08, 0.10, -0.24);
    final lElbow = startElbowL.lerp(endElbowL, rep);
    final rElbow = Vec3(-lElbow.x, lElbow.y, lElbow.z);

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
      leftToe: lAnkle + const Vec3(0, -0.04, 0.14),
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: rAnkle + const Vec3(0, -0.04, 0.14),
    );
  }

  /// 7. Dumbbell Bicep Curl: pinned elbows, strict 135° elbow flexion arc!
  static SkeletonPose3D _poseBicepCurl(double rep) {
    final lLeg = _legChain(const Vec3(_hipHalfX, 0, 0), thighAngle: 0.05, shinAngle: -0.03);
    final rLeg = _legChain(const Vec3(-_hipHalfX, 0, 0), thighAngle: 0.05, shinAngle: -0.03);
    final t = _torsoChain(Vec3.zero, 0.02);

    final lElbow = t.leftShoulder + Vec3(0.05, -_upperArmLen, 0.02 + 0.03 * rep);
    final rElbow = t.rightShoulder + Vec3(-0.05, -_upperArmLen, 0.02 + 0.03 * rep);

    // Forearm swings from straight down (-pi/2) up to near shoulder (+1.15 rad).
    final curlAngle = -math.pi * 0.48 + 2.52 * rep;
    final lHand = lElbow + Vec3(0.01, math.sin(curlAngle) * _forearmLen, math.cos(curlAngle) * _forearmLen);
    final rHand = rElbow + Vec3(-0.01, math.sin(curlAngle) * _forearmLen, math.cos(curlAngle) * _forearmLen);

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

  /// 8. Overhead Tricep Extension: elbows high beside head, dumbbells hinge smoothly behind head -> lockout.
  static SkeletonPose3D _poseTricepExtension(double rep) {
    final lLeg = _legChain(const Vec3(_hipHalfX, 0, 0), thighAngle: 0.06, shinAngle: -0.04);
    final rLeg = _legChain(const Vec3(-_hipHalfX, 0, 0), thighAngle: 0.06, shinAngle: -0.04);
    final t = _torsoChain(Vec3.zero, 0.03);

    // Elbows fixed high overhead beside ears.
    final lElbow = t.leftShoulder + const Vec3(-0.03, _upperArmLen * 0.96, 0.04);
    final rElbow = t.rightShoulder + const Vec3(0.03, _upperArmLen * 0.96, 0.04);

    // rep=0 -> full vertical lockout (+Y); rep=1 -> forearms folded behind head (-Y, -Z).
    final extAngle = math.pi * 0.5 + 2.25 * rep;
    final lHand = lElbow + Vec3(-0.02, math.sin(extAngle) * _forearmLen, math.cos(extAngle) * _forearmLen);
    final rHand = rElbow + Vec3(0.02, math.sin(extAngle) * _forearmLen, math.cos(extAngle) * _forearmLen);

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

  /// 9. Athletic Push-Up: rigid body plank pivoting around grounded toes while chest descends to floor!
  static SkeletonPose3D _posePushUp(double rep) {
    // Pivot point: toes grounded at (x, floorY + 0.04, -0.78). Body extends forward toward +Z!
    final bodyPitch = 0.34 - 0.28 * rep; // drops from high plank (~19°) to low chest hover (~3.5°)
    final axis = Vec3(0, math.sin(bodyPitch), math.cos(bodyPitch)).normalized();
    final downNormal = Vec3(0, -math.cos(bodyPitch), math.sin(bodyPitch)).normalized();

    const pivotZ = -0.78;
    const pivotY = floorY + 0.06;
    Vec3 along(double dist, double x) =>
        Vec3(x, pivotY, pivotZ) + axis * dist;

    final lAnkle = along(0.06, 0.11);
    final rAnkle = along(0.06, -0.11);
    final lKnee = along(0.06 + _shinLen, 0.11);
    final rKnee = along(0.06 + _shinLen, -0.11);
    final lHip = along(0.06 + _shinLen + _thighLen, _hipHalfX);
    final rHip = along(0.06 + _shinLen + _thighLen, -_hipHalfX);
    final pelvis = lHip.lerp(rHip, 0.5);
    final torsoMid = along(0.06 + _shinLen + _thighLen + _torsoLen * 0.48, 0);
    final chestCenter = along(0.06 + _shinLen + _thighLen + _torsoLen * 0.88, 0);
    final neck = along(0.06 + _shinLen + _thighLen + _torsoLen + 0.08, 0);
    final head = along(0.06 + _shinLen + _thighLen + _torsoLen + 0.25, 0);

    final lShoulder = chestCenter + const Vec3(_shoulderHalfX, 0, 0);
    final rShoulder = chestCenter + const Vec3(-_shoulderHalfX, 0, 0);

    // Hands stay planted on floor directly beneath shoulders.
    final handZ = chestCenter.z + 0.02;
    final lHand = Vec3(0.28, floorY + 0.03, handZ);
    final rHand = Vec3(-0.28, floorY + 0.03, handZ);

    // Elbows flare cleanly out and slightly back as chest descends.
    final lElbow = lShoulder.lerp(lHand, 0.5) + Vec3(0.06 + 0.14 * rep, 0.04 * rep, -0.08 - 0.12 * rep);
    final rElbow = rShoulder.lerp(rHand, 0.5) + Vec3(-0.06 - 0.14 * rep, 0.04 * rep, -0.08 - 0.12 * rep);

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: torsoMid,
      chestCenter: chestCenter,
      neck: neck,
      head: head,
      torsoFrontDir: downNormal,
      leftShoulder: lShoulder,
      leftElbow: lElbow,
      leftHand: lHand,
      rightShoulder: rShoulder,
      rightElbow: rElbow,
      rightHand: rHand,
      leftHip: lHip,
      leftKnee: lKnee,
      leftAnkle: lAnkle,
      leftToe: Vec3(0.11, floorY + 0.02, pivotZ - 0.04),
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: Vec3(-0.11, floorY + 0.02, pivotZ - 0.04),
    );
  }

  /// 10. Dumbbell Split Lunge: front foot forward, back knee drops cleanly toward floor, upright torso.
  static SkeletonPose3D _poseLunge(double rep) {
    // Front leg (left) planted forward at z = +0.40; rear leg (right) planted back at z = -0.42.
    final dropY = -0.34 * rep;
    final pelvis = Vec3(0, -0.14 + dropY, 0.0);
    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.02);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, -0.02);

    const lAnkle = Vec3(_hipHalfX + 0.02, floorY + 0.05, 0.40);
    final lKnee = Vec3(_hipHalfX + 0.02, -0.52 - 0.06 * rep, 0.36 + 0.06 * rep);

    final rKnee = Vec3(-_hipHalfX - 0.02, -0.54 - 0.32 * rep, -0.12 - 0.02 * rep);
    final rAnkle = Vec3(-_hipHalfX - 0.02, floorY + 0.10 + 0.06 * rep, -0.46 - 0.04 * rep);

    final t = _torsoChain(pelvis, 0.08 + 0.08 * rep);
    final lElbow = t.leftShoulder + const Vec3(0.06, -_upperArmLen, 0.0);
    final rElbow = t.rightShoulder + const Vec3(-0.06, -_upperArmLen, 0.0);
    final lHand = lElbow + const Vec3(0.02, -_forearmLen, 0.02);
    final rHand = rElbow + const Vec3(-0.02, -_forearmLen, 0.02);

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
      leftToe: lAnkle + const Vec3(0, -0.04, 0.14),
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: Vec3(-_hipHalfX - 0.02, floorY + 0.02, -0.42),
    );
  }

  /// 11. Dumbbell Lateral Raise: smooth wide abduction arc up to shoulder T-pose.
  static SkeletonPose3D _poseLateralRaise(double rep) {
    final lLeg = _legChain(const Vec3(_hipHalfX, 0, 0), thighAngle: 0.06, shinAngle: -0.04);
    final rLeg = _legChain(const Vec3(-_hipHalfX, 0, 0), thighAngle: 0.06, shinAngle: -0.04);
    final t = _torsoChain(Vec3.zero, 0.06);

    // Abduction angle: 0.14 rad (near sides) -> 1.54 rad (shoulder level T-pose).
    final abd = 0.14 + 1.40 * rep;
    final lElbow = t.leftShoulder + Vec3(math.sin(abd) * _upperArmLen, -math.cos(abd) * _upperArmLen, 0.04 * rep);
    final rElbow = t.rightShoulder + Vec3(-math.sin(abd) * _upperArmLen, -math.cos(abd) * _upperArmLen, 0.04 * rep);

    final foreAbd = abd - 0.14; // slight athletic elbow bend
    final lHand = lElbow + Vec3(math.sin(foreAbd) * _forearmLen, -math.cos(foreAbd) * _forearmLen, 0.08 * rep);
    final rHand = rElbow + Vec3(-math.sin(foreAbd) * _forearmLen, -math.cos(foreAbd) * _forearmLen, 0.08 * rep);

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

  /// 12. Lying Leg Curl: athlete lies prone on 3D flat bench, curling ankles toward glutes!
  static SkeletonPose3D _poseLegCurl(double rep) {
    const benchY = -0.34;
    const bodyY = benchY + 0.142;
    // Prone along Z: head at +Z, hips at -0.05, knees at edge (-0.48), chest facing -Y!
    const pelvis = Vec3(0, bodyY + 0.02, -0.04);
    const torsoMid = Vec3(0, bodyY + 0.02, 0.22);
    const chestCenter = Vec3(0, bodyY + 0.04, 0.44);
    const neck = Vec3(0, bodyY + 0.08, 0.55);
    const head = Vec3(0, bodyY + 0.14, 0.68);

    const lShoulder = Vec3(_shoulderHalfX, bodyY + 0.03, 0.44);
    const rShoulder = Vec3(-_shoulderHalfX, bodyY + 0.03, 0.44);
    const lElbow = Vec3(0.24, bodyY - 0.10, 0.56);
    const rElbow = Vec3(-0.24, bodyY - 0.10, 0.56);
    const lHand = Vec3(0.16, benchY - 0.02, 0.60);
    const rHand = Vec3(-0.16, benchY - 0.02, 0.60);

    const lHip = Vec3(_hipHalfX, bodyY + 0.01, -0.05);
    const rHip = Vec3(-_hipHalfX, bodyY + 0.01, -0.05);
    const lKnee = Vec3(_hipHalfX, bodyY - 0.02, -0.48);
    const rKnee = Vec3(-_hipHalfX, bodyY - 0.02, -0.48);

    // Shin curls from horizontal backward (angle = 0) up 125° toward glutes!
    final curlRad = 0.08 + 2.10 * rep;
    final shinOffset = Vec3(0, math.sin(curlRad) * _shinLen, -math.cos(curlRad) * _shinLen);
    final lAnkle = lKnee + shinOffset;
    final rAnkle = rKnee + shinOffset;
    final toeDir = Vec3(0, math.cos(curlRad) * 0.13, math.sin(curlRad) * 0.13);

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: torsoMid,
      chestCenter: chestCenter,
      neck: neck,
      head: head,
      torsoFrontDir: -Vec3.unitY,
      leftShoulder: lShoulder,
      leftElbow: lElbow,
      leftHand: lHand,
      rightShoulder: rShoulder,
      rightElbow: rElbow,
      rightHand: rHand,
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

  /// 13. Seated Leg Extension: athlete seated upright on bench, kicking shins to horizontal quad lockout!
  static SkeletonPose3D _poseLegExtension(double rep) {
    const benchY = -0.34;
    const pelvis = Vec3(0, benchY + 0.10, -0.06);
    final t = _torsoChain(pelvis, -0.08);

    // Hands grip side rails of bench for stability.
    final lElbow = t.leftShoulder + const Vec3(0.06, -0.26, 0.04);
    final rElbow = t.rightShoulder + const Vec3(-0.06, -0.26, 0.04);
    const lHand = Vec3(0.22, benchY + 0.02, 0.04);
    const rHand = Vec3(-0.22, benchY + 0.02, 0.04);

    // Thighs lie horizontally forward along bench to knees at edge.
    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.02);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, 0.02);
    final lKnee = lHip + const Vec3(0.01, -0.02, _thighLen);
    final rKnee = rHip + const Vec3(-0.01, -0.02, _thighLen);

    // Shins swing from hanging down (-pi/2) to full horizontal quad lockout (0 rad)!
    final extRad = -math.pi * 0.48 + 1.48 * rep;
    final shinVec = Vec3(0, math.sin(extRad) * _shinLen, math.cos(extRad) * _shinLen);
    final lAnkle = lKnee + shinVec;
    final rAnkle = rKnee + shinVec;
    final toeVec = Vec3(0, math.cos(extRad) * 0.13, -math.sin(extRad) * 0.13);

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
      leftToe: lAnkle + toeVec,
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: rAnkle + toeVec,
    );
  }

  /// 14. Supine Core Crunch: athlete lies on floor with bent knees and curls torso dynamically upward!
  static SkeletonPose3D _poseCorePlankCrunch(double rep) {
    const pelvis = Vec3(0, floorY + 0.10, 0.06);
    // Torso curls from supine along -Z (angle = 0.08 rad above floor) up to 0.92 rad crunch peak!
    final curlAngle = 0.10 + 0.85 * rep;
    final upDir = Vec3(0, math.sin(curlAngle), -math.cos(curlAngle)).normalized();
    final frontDir = Vec3(0, math.cos(curlAngle), math.sin(curlAngle)).normalized();

    final torsoMid = pelvis + upDir * (_torsoLen * 0.46) + frontDir * (0.04 * rep);
    final chestCenter = pelvis + upDir * (_torsoLen * 0.88) + frontDir * (0.08 * rep);
    final neck = chestCenter + upDir * 0.16 + frontDir * (0.06 * rep);
    final head = neck + upDir * 0.16 + frontDir * (0.10 * rep);

    final lShoulder = chestCenter + const Vec3(_shoulderHalfX, 0, 0);
    final rShoulder = chestCenter + const Vec3(-_shoulderHalfX, 0, 0);

    // Hands tucked cleanly near temples with wide anatomically proportioned elbows.
    final lElbow = lShoulder + upDir * 0.14 + frontDir * 0.10 + const Vec3(0.14, 0.0, 0.0);
    final rElbow = rShoulder + upDir * 0.14 + frontDir * 0.10 + const Vec3(-0.14, 0.0, 0.0);
    final lHand = head + const Vec3(0.11, 0.0, 0.02);
    final rHand = head + const Vec3(-0.11, 0.0, 0.02);

    // Knees bent ~90°, feet planted firmly on floor.
    final lHip = pelvis + const Vec3(_hipHalfX, 0, 0.02);
    final rHip = pelvis + const Vec3(-_hipHalfX, 0, 0.02);
    const lKnee = Vec3(_hipHalfX + 0.02, floorY + 0.42, 0.36);
    const rKnee = Vec3(-_hipHalfX - 0.02, floorY + 0.42, 0.36);
    const lAnkle = Vec3(_hipHalfX + 0.02, floorY + 0.06, 0.62);
    const rAnkle = Vec3(-_hipHalfX - 0.02, floorY + 0.06, 0.62);

    return SkeletonPose3D(
      pelvis: pelvis,
      torsoMid: torsoMid,
      chestCenter: chestCenter,
      neck: neck,
      head: head,
      torsoFrontDir: frontDir,
      leftShoulder: lShoulder,
      leftElbow: lElbow,
      leftHand: lHand,
      rightShoulder: rShoulder,
      rightElbow: rElbow,
      rightHand: rHand,
      leftHip: lHip,
      leftKnee: lKnee,
      leftAnkle: lAnkle,
      leftToe: lAnkle + const Vec3(0, -0.04, 0.14),
      rightHip: rHip,
      rightKnee: rKnee,
      rightAnkle: rAnkle,
      rightToe: rAnkle + const Vec3(0, -0.04, 0.14),
    );
  }

  /// 15. Standing Calf Raise: athlete rises high onto balls of feet atop raised calf plinth!
  static SkeletonPose3D _poseCalfRaise(double rep) {
    final liftY = 0.14 * rep; // dramatic plantarflexion heel rise!
    const toeY = floorY + 0.09; // standing on 0.07m calf raise step block
    const lToe = Vec3(0.13, toeY, 0.10);
    const rToe = Vec3(-0.13, toeY, 0.10);
    final lAnkle = Vec3(0.13, toeY + 0.03 + liftY, -0.02);
    final rAnkle = Vec3(-0.13, toeY + 0.03 + liftY, -0.02);
    final lKnee = lAnkle + const Vec3(0, _shinLen, 0.02);
    final rKnee = rAnkle + const Vec3(0, _shinLen, 0.02);
    final lHip = lKnee + const Vec3(-0.01, _thighLen, -0.01);
    final rHip = rKnee + const Vec3(0.01, _thighLen, -0.01);
    final pelvis = lHip.lerp(rHip, 0.5);

    final t = _torsoChain(pelvis, 0.02);
    final lElbow = t.leftShoulder + const Vec3(0.06, -_upperArmLen, 0.0);
    final rElbow = t.rightShoulder + const Vec3(-0.06, -_upperArmLen, 0.0);
    final lHand = lElbow + const Vec3(0.02, -_forearmLen, 0.02);
    final rHand = rElbow + const Vec3(-0.02, -_forearmLen, 0.02);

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

  // ---------------------------------------------------------------------------
  // Sculpted 3D Mannequin Rendering Over FK Skeleton

  static void _addMannequinGeometry(
    List<MeshFace3D> out, {
    required SkeletonPose3D pose,
    required String primaryMuscle,
    required List<String> secondaryMuscles,
    required double contraction,
    required Color primaryAccent,
    required Color secondaryAccent,
  }) {
    final normPrimary = AnatomyMuscleGroups.normalize(primaryMuscle);
    final normSecondary = {for (final m in secondaryMuscles) AnatomyMuscleGroups.normalize(m)};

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

    // 1. Sculpted V-Taper Athletic Torso (with distinct Chest, Abs, Core, Lats, Back, Lower Back, Traps sectors!)
    _addSculptedTorso(
      out,
      pose: pose,
      styleFor: styleFor,
    );

    const chassisStyle = (
      base: _chassisColor,
      emissive: Colors.transparent,
      intensity: 0.0,
      halo: false,
    );

    // 2. Sculpted Athletic Head + Neck (dark obsidian front throat, traps posterior collar) + Cyber-Visor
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

    // 3. Sculpted Deltoid Shoulder Caps (`SHOULDERS`)
    final shStyle = styleFor('SHOULDERS');
    _addSphereCluster(out, pose.leftShoulder, radius: 0.088, style: shStyle, muscleGroup: 'SHOULDERS');
    _addSphereCluster(out, pose.rightShoulder, radius: 0.088, style: shStyle, muscleGroup: 'SHOULDERS');

    // 4. Sculpted Upper Arms (Front faces = `BICEPS`, Back faces = `TRICEPS`!)
    final biStyle = styleFor('BICEPS');
    final triStyle = styleFor('TRICEPS');
    _addMuscularSegment(
      out,
      pose.leftShoulder,
      pose.leftElbow,
      rStart: 0.060,
      rMid: 0.070,
      rEnd: 0.048,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      sideHint: Vec3.unitX,
      frontStyle: biStyle,
      backStyle: triStyle,
      frontMuscle: 'BICEPS',
      backMuscle: 'TRICEPS',
    );
    _addMuscularSegment(
      out,
      pose.rightShoulder,
      pose.rightElbow,
      rStart: 0.060,
      rMid: 0.070,
      rEnd: 0.048,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      sideHint: Vec3.unitX,
      frontStyle: biStyle,
      backStyle: triStyle,
      frontMuscle: 'BICEPS',
      backMuscle: 'TRICEPS',
    );

    // 5. Sculpted Forearms (`FOREARMS`) + Athletic Fists
    final foreStyle = styleFor('FOREARMS');
    _addMuscularSegment(
      out,
      pose.leftElbow,
      pose.leftHand,
      rStart: 0.052,
      rMid: 0.054,
      rEnd: 0.036,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      sideHint: Vec3.unitX,
      frontStyle: foreStyle,
      backStyle: foreStyle,
      frontMuscle: 'FOREARMS',
      backMuscle: 'FOREARMS',
    );
    _addMuscularSegment(
      out,
      pose.rightElbow,
      pose.rightHand,
      rStart: 0.052,
      rMid: 0.054,
      rEnd: 0.036,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      sideHint: Vec3.unitX,
      frontStyle: foreStyle,
      backStyle: foreStyle,
      frontMuscle: 'FOREARMS',
      backMuscle: 'FOREARMS',
    );
    _addJointCap(out, pose.leftHand, 0.044);
    _addJointCap(out, pose.rightHand, 0.044);

    // 6. Sculpted Pelvis & Glutes (`GLUTES`)
    final gluteStyle = styleFor('GLUTES');
    final gluteCenterL = pose.leftHip - pose.torsoFrontDir * 0.055;
    final gluteCenterR = pose.rightHip - pose.torsoFrontDir * 0.055;
    _addSphereCluster(out, gluteCenterL, radius: 0.095, style: gluteStyle, muscleGroup: 'GLUTES');
    _addSphereCluster(out, gluteCenterR, radius: 0.095, style: gluteStyle, muscleGroup: 'GLUTES');

    // 7. Sculpted Thighs (Front faces = `QUADS`, Back faces = `HAMSTRINGS`!)
    final quadStyle = styleFor('QUADS');
    final hamStyle = styleFor('HAMSTRINGS');
    _addMuscularSegment(
      out,
      pose.leftHip,
      pose.leftKnee,
      rStart: 0.092,
      rMid: 0.096,
      rEnd: 0.064,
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
      rStart: 0.092,
      rMid: 0.096,
      rEnd: 0.064,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      sideHint: Vec3.unitX,
      frontStyle: quadStyle,
      backStyle: hamStyle,
      frontMuscle: 'QUADS',
      backMuscle: 'HAMSTRINGS',
    );

    // Knee joint caps
    _addJointCap(out, pose.leftKnee, 0.062);
    _addJointCap(out, pose.rightKnee, 0.062);

    // 8. Sculpted Shins & Gastrocnemius Calves (`CALVES`)
    final calfStyle = styleFor('CALVES');
    _addMuscularSegment(
      out,
      pose.leftKnee,
      pose.leftAnkle,
      rStart: 0.058,
      rMid: 0.070,
      rEnd: 0.040,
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
      rStart: 0.058,
      rMid: 0.070,
      rEnd: 0.040,
      segments: 6,
      frontHint: pose.torsoFrontDir,
      sideHint: Vec3.unitX,
      frontStyle: chassisStyle,
      backStyle: calfStyle,
      frontMuscle: null,
      backMuscle: 'CALVES',
    );

    // 9. Sculpted Grounded Athletic Feet/Boots
    _addMuscularSegment(
      out,
      pose.leftAnkle,
      pose.leftToe,
      rStart: 0.044,
      rMid: 0.048,
      rEnd: 0.036,
      segments: 6,
      frontHint: Vec3.unitY,
      frontStyle: chassisStyle,
      backStyle: chassisStyle,
    );
    _addMuscularSegment(
      out,
      pose.rightAnkle,
      pose.rightToe,
      rStart: 0.044,
      rMid: 0.048,
      rEnd: 0.036,
      segments: 6,
      frontHint: Vec3.unitY,
      frontStyle: chassisStyle,
      backStyle: chassisStyle,
    );
  }

  /// Sculpted V-taper 3D torso loft with anatomically mapped chest/abs/core/lats/back/lower-back sectors.
  static void _addSculptedTorso(
    List<MeshFace3D> out, {
    required SkeletonPose3D pose,
    required ({Color base, Color emissive, double intensity, bool halo}) Function(String) styleFor,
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
    const rxList = [0.155, 0.148, 0.215, 0.145];
    const rzList = [0.105, 0.108, 0.132, 0.095];
    const segs = 8;

    final rings = <List<Vec3>>[];
    for (var i = 0; i < centers.length; i++) {
      final pts = <Vec3>[];
      for (var s = 0; s < segs; s++) {
        final ang = (s / segs) * math.pi * 2;
        pts.add(
          centers[i] +
              side * (math.cos(ang) * rxList[i]) +
              fDir * (math.sin(ang) * rzList[i]),
        );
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

        // Map each torso band + radial sector to its exact anatomical muscle group!
        final String mg;
        if (band == 2) {
          mg = sinA > 0.2 ? 'CHEST' : 'TRAPS';
        } else if (band == 1) {
          if (sinA > 0.35) {
            mg = 'CHEST';
          } else if (sinA < -0.55) {
            mg = 'BACK';
          } else if (sinA < -0.05) {
            mg = 'LATS';
          } else {
            mg = 'CORE';
          }
        } else {
          if (sinA > 0.45) {
            mg = 'ABS';
          } else if (sinA < -0.45) {
            mg = 'LOWER_BACK';
          } else if (cosA > 0.5) {
            mg = 'CORE';
          } else {
            mg = 'ABS';
          }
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
          castHalo: st.halo,
        ));
      }
    }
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
      headCenter + safeUp * 0.12,
      rStart: 0.068,
      rMid: 0.098,
      rEnd: 0.064,
      segments: 6,
      frontHint: f,
      frontStyle: style,
      backStyle: style,
      capEnds: true,
    );

    // Sleek glowing cyber-athlete visor strip on front of head.
    final vCenter = headCenter + f * 0.104 + safeUp * 0.012;
    final vRaw = [
      vCenter - side * 0.064 - safeUp * 0.018,
      vCenter + side * 0.064 - safeUp * 0.018,
      vCenter + side * 0.058 + safeUp * 0.018,
      vCenter - side * 0.058 + safeUp * 0.018,
    ];
    out.add(MeshFace3D(
      vertices: _orientOutward(vRaw, f),
      baseColor: Color.lerp(const Color(0xFF252940), accentColor, 0.65)!,
      emissiveColor: accentColor,
      emissiveIntensity: 0.72,
      metallic: 0.65,
      roughness: 0.14,
      castHalo: true,
      sortKey: 4,
    ));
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
      // Singularity-free sagittal limb frame: Gram-Schmidt side + continuous anatomical anterior normal.
      side = (sideHint - axis * axis.dot(sideHint)).normalized();
      front = axis.cross(side).normalized();
    } else {
      side = frontHint.cross(axis).normalized();
      if (side.lengthSquared < 0.25) {
        final fallback = axis.x.abs() < 0.8 ? Vec3.unitX : Vec3.unitY;
        side = fallback.cross(axis).normalized();
      }
      front = axis.cross(side).normalized();
      if (front.dot(frontHint) < 0) front = -front;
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

  /// Low-poly sculpted diamond/octahedral muscular cluster (for deltoids & glutes).
  static void _addSphereCluster(
    List<MeshFace3D> out,
    Vec3 center, {
    required double radius,
    required ({Color base, Color emissive, double intensity, bool halo}) style,
    String? muscleGroup,
  }) {
    final top = center + Vec3(0, radius, 0);
    final bot = center + Vec3(0, -radius, 0);
    const segs = 6;
    final eq = [
      for (var s = 0; s < segs; s++)
        center +
            Vec3(
              math.cos((s / segs) * math.pi * 2) * radius,
              0,
              math.sin((s / segs) * math.pi * 2) * radius,
            ),
    ];
    for (var s = 0; s < segs; s++) {
      final next = (s + 1) % segs;
      final tFace = [eq[s], eq[next], top];
      final bFace = [eq[next], eq[s], bot];
      out.add(MeshFace3D(
        vertices: _orientOutward(tFace, computeFaceCentroid(tFace) - center),
        baseColor: style.base,
        emissiveColor: style.emissive,
        emissiveIntensity: style.intensity,
        muscleGroup: muscleGroup,
        metallic: style.intensity > 0.1 ? 0.28 : 0.20,
        roughness: style.intensity > 0.1 ? 0.24 : 0.36,
        castHalo: style.halo,
      ));
      out.add(MeshFace3D(
        vertices: _orientOutward(bFace, computeFaceCentroid(bFace) - center),
        baseColor: style.base,
        emissiveColor: style.emissive,
        emissiveIntensity: style.intensity,
        muscleGroup: muscleGroup,
        metallic: style.intensity > 0.1 ? 0.28 : 0.20,
        roughness: style.intensity > 0.1 ? 0.24 : 0.36,
        castHalo: style.halo,
      ));
    }
  }

  static void _addJointCap(List<MeshFace3D> out, Vec3 center, double radius) {
    _addSphereCluster(
      out,
      center,
      radius: radius,
      style: (
        base: _jointColor,
        emissive: Colors.transparent,
        intensity: 0.0,
        halo: false,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 3D Gym Equipment Props (Barbell, Hex Dumbbells, Flat Bench, Pull-Up Rig)

  static void _addEquipmentProps(
    List<MeshFace3D> out, {
    required ExerciseAnimationType type,
    required SkeletonPose3D pose,
    required Color accentColor,
    required Color secondaryAccent,
  }) {
    switch (type.equipment) {
      case ExerciseEquipment.barbell:
        _addBarbell(out, pose.leftHand, pose.rightHand, accentColor);
      case ExerciseEquipment.benchBarbell:
        _addGymBench(out, accentColor: secondaryAccent);
        _addBarbell(out, pose.leftHand, pose.rightHand, accentColor);
      case ExerciseEquipment.dumbbells:
        if (type == ExerciseAnimationType.calfRaise) {
          _addBox(
            out,
            center: const Vec3(0, floorY + 0.035, 0.10),
            halfExtents: const Vec3(0.32, 0.035, 0.12),
            color: _steelFrameColor,
            metallic: 0.55,
            roughness: 0.28,
          );
        }
        final lAxis = _dumbbellAxis(type);
        final rAxis = _dumbbellAxis(type);
        _addHexDumbbell(out, pose.leftHand, lAxis, accentColor);
        _addHexDumbbell(out, pose.rightHand, rAxis, accentColor);
      case ExerciseEquipment.pullUpRig:
        _addPullUpRig(out, accentColor: accentColor);
      case ExerciseEquipment.bench:
        _addGymBench(out, accentColor: secondaryAccent);
      case ExerciseEquipment.bodyweight:
        break;
    }
  }

  /// Singularity-free anatomical dumbbell grip axis per movement plane.
  static Vec3 _dumbbellAxis(ExerciseAnimationType type) => switch (type) {
        ExerciseAnimationType.bicepCurl ||
        ExerciseAnimationType.tricepExtension =>
          Vec3.unitX, // pronated/supinated bar perpendicular to sagittal curl/extension plane
        _ => Vec3.unitZ, // neutral suitcase grip parallel to torso sides (zero thigh clipping)
      };

  /// 3D Olympic Barbell + Subdivided Chrome Shaft + Beveled Bumper Plates with Glowing Accent Rims.
  static void _addBarbell(
    List<MeshFace3D> out,
    Vec3 leftHand,
    Vec3 rightHand,
    Color accentColor,
  ) {
    final center = leftHand.lerp(rightHand, 0.5);
    var axis = (leftHand - rightHand).normalized();
    if (axis.lengthSquared < 0.2) axis = Vec3.unitX;
    final halfSpan = math.max(leftHand.distanceTo(rightHand) * 0.5 + 0.34, 0.72);
    final pA = center - axis * halfSpan;
    final pB = center + axis * halfSpan;

    // Chrome barbell bar subdivided into 6 segments for artifact-free Painter's Z-sorting across limbs/torso.
    const barSegments = 6;
    for (var i = 0; i < barSegments; i++) {
      final segStart = pA.lerp(pB, i / barSegments);
      final segEnd = pA.lerp(pB, (i + 1) / barSegments);
      _addCylinder(
        out,
        segStart,
        segEnd,
        radius: 0.018,
        segments: 6,
        color: _chromeColor,
        metallic: 0.88,
        roughness: 0.14,
      );
    }

    // Olympic bumper plates on both sleeves
    for (final sign in const [-1.0, 1.0]) {
      final platePos1 = center + axis * (sign * (halfSpan - 0.18));
      final platePos2 = center + axis * (sign * (halfSpan - 0.10));

      // Primary 20kg dark bumper plate
      _addCylinder(
        out,
        platePos1 - axis * 0.032,
        platePos1 + axis * 0.032,
        radius: 0.168,
        segments: 8,
        color: _bumperColor,
        metallic: 0.30,
        roughness: 0.42,
        capEnds: true,
      );
      // Glowing neon accent rim strip around bumper plate
      _addCylinder(
        out,
        platePos1 - axis * 0.008,
        platePos1 + axis * 0.008,
        radius: 0.172,
        segments: 8,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.72,
        metallic: 0.55,
        roughness: 0.18,
      );
      // Outer 10kg bumper plate
      _addCylinder(
        out,
        platePos2 - axis * 0.022,
        platePos2 + axis * 0.022,
        radius: 0.132,
        segments: 8,
        color: const Color(0xFF24283D),
        metallic: 0.38,
        roughness: 0.34,
        capEnds: true,
      );
    }
  }

  /// 3D Hex Dumbbell held dynamically in athlete's hand.
  static void _addHexDumbbell(
    List<MeshFace3D> out,
    Vec3 handPos,
    Vec3 axis,
    Color accentColor,
  ) {
    final dir = axis.normalized();
    // Knurled chrome handle
    _addCylinder(
      out,
      handPos - dir * 0.10,
      handPos + dir * 0.10,
      radius: 0.017,
      segments: 6,
      color: _chromeColor,
      metallic: 0.85,
      roughness: 0.16,
    );
    // Twin hexagonal weight bells + neon rim
    for (final sign in const [-1.0, 1.0]) {
      final bellCenter = handPos + dir * (sign * 0.105);
      _addCylinder(
        out,
        bellCenter - dir * 0.042,
        bellCenter + dir * 0.042,
        radius: 0.072,
        segments: 6,
        color: _bumperColor,
        metallic: 0.38,
        roughness: 0.32,
        capEnds: true,
      );
      _addCylinder(
        out,
        bellCenter + dir * (sign * 0.036),
        bellCenter + dir * (sign * 0.045),
        radius: 0.048,
        segments: 6,
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.62,
        capEnds: true,
      );
    }
  }

  /// 3D Flat Gym Bench with Z-subdivided obsidian leather pad, steel supports, and neon side rails.
  ///
  /// Subdividing along Z prevents single-centroid Painter's Z-sort overlap against supine/prone athletes.
  static void _addGymBench(List<MeshFace3D> out, {required Color accentColor}) {
    const topY = -0.34;
    const padHalfZ = 0.58;
    const padSegs = 8;
    const segHalfZ = padHalfZ / padSegs;

    // Subdivided leather bench pad + glowing neon accent sub-rails
    for (var i = 0; i < padSegs; i++) {
      final cz = -padHalfZ + (i + 0.5) * (2.0 * segHalfZ);
      _addBox(
        out,
        center: Vec3(0, topY - 0.038, cz),
        halfExtents: const Vec3(0.175, 0.038, segHalfZ),
        color: _benchPadColor,
        metallic: 0.18,
        roughness: 0.44,
      );
      _addBox(
        out,
        center: Vec3(0, topY - 0.076, cz),
        halfExtents: const Vec3(0.155, 0.008, segHalfZ * 0.94),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.42,
        metallic: 0.55,
        roughness: 0.22,
      );
    }

    // Front & rear steel support legs down to floor
    const legH = (topY - 0.076 - floorY) * 0.5;
    const legCenterY = floorY + legH;
    for (final zPos in const [-0.42, 0.42]) {
      _addBox(
        out,
        center: Vec3(0, legCenterY, zPos),
        halfExtents: const Vec3(0.035, legH, 0.035),
        color: _steelFrameColor,
        metallic: 0.65,
        roughness: 0.26,
      );
      // Grounded stabilizer foot bar
      _addBox(
        out,
        center: Vec3(0, floorY + 0.02, zPos),
        halfExtents: const Vec3(0.24, 0.02, 0.038),
        color: _steelFrameColor,
        metallic: 0.65,
        roughness: 0.26,
      );
    }
    // Subdivided lower spine steel rail connecting uprights
    const spineSegs = 4;
    const spineHalfZ = 0.42;
    const spineStep = spineHalfZ / spineSegs;
    for (var i = 0; i < spineSegs; i++) {
      final cz = -spineHalfZ + (i + 0.5) * (2.0 * spineStep);
      _addBox(
        out,
        center: Vec3(0, floorY + 0.16, cz),
        halfExtents: const Vec3(0.025, 0.025, spineStep),
        color: _steelFrameColor,
        metallic: 0.65,
        roughness: 0.26,
      );
    }
  }

  /// 3D Pull-Up Power Rig (subdivided twin dark-titanium uprights + overhead chrome pull-up bar).
  static void _addPullUpRig(List<MeshFace3D> out, {required Color accentColor}) {
    const barY = 0.96;
    const halfW = 0.64;
    const totalH = (barY + 0.06) - floorY;
    const uprightSegs = 4;
    const segHalfH = (totalH / uprightSegs) * 0.5;

    for (final xSign in const [-1.0, 1.0]) {
      final x = xSign * halfW;
      // Vertical upright stanchion subdivided into 4 segments for clean Z-sorting around limbs
      for (var i = 0; i < uprightSegs; i++) {
        final cy = floorY + (i + 0.5) * (2.0 * segHalfH);
        _addBox(
          out,
          center: Vec3(x, cy, 0.0),
          halfExtents: const Vec3(0.032, segHalfH, 0.032),
          color: _steelFrameColor,
          metallic: 0.68,
          roughness: 0.26,
        );
      }
      // Grounded base sled
      _addBox(
        out,
        center: Vec3(x, floorY + 0.02, 0.0),
        halfExtents: const Vec3(0.06, 0.02, 0.36),
        color: _steelFrameColor,
        metallic: 0.68,
        roughness: 0.26,
      );
      // Glowing neon top cap
      _addBox(
        out,
        center: Vec3(x, barY + 0.075, 0.0),
        halfExtents: const Vec3(0.038, 0.015, 0.038),
        color: accentColor,
        emissiveColor: accentColor,
        emissiveIntensity: 0.72,
        metallic: 0.6,
        roughness: 0.18,
      );
    }

    // Subdivided overhead chrome pull-up bar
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
        metallic: 0.90,
        roughness: 0.12,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Low-Level Solid Primitives (Cylinder & Box with Guaranteed Outward Normals)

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
      final offset = u * (math.cos(ang) * radius) + v * (math.sin(ang) * radius);
      ringA.add(a + offset);
      ringB.add(b + offset);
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

    if (capEnds) {
      for (var s = 0; s < segments; s++) {
        final next = (s + 1) % segments;
        out.add(MeshFace3D(
          vertices: _orientOutward([a, ringA[next], ringA[s]], -axis),
          baseColor: color,
          emissiveColor: emissiveColor,
          emissiveIntensity: emissiveIntensity,
          metallic: metallic,
          roughness: roughness,
        ));
        out.add(MeshFace3D(
          vertices: _orientOutward([b, ringB[s], ringB[next]], axis),
          baseColor: color,
          emissiveColor: emissiveColor,
          emissiveIntensity: emissiveIntensity,
          metallic: metallic,
          roughness: roughness,
        ));
      }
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
      (verts: [v001, v101, v111, v011], outDir: Vec3.unitZ),
      (verts: [v100, v000, v010, v110], outDir: -Vec3.unitZ),
      (verts: [v101, v100, v110, v111], outDir: Vec3.unitX),
      (verts: [v000, v001, v011, v010], outDir: -Vec3.unitX),
      (verts: [v011, v111, v110, v010], outDir: Vec3.unitY),
      (verts: [v000, v100, v101, v001], outDir: -Vec3.unitY),
    ];

    for (final q in quads) {
      out.add(MeshFace3D(
        vertices: _orientOutward(q.verts, q.outDir),
        baseColor: color,
        emissiveColor: emissiveColor,
        emissiveIntensity: emissiveIntensity,
        metallic: metallic,
        roughness: roughness,
        castHalo: emissiveIntensity > 0.5,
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
