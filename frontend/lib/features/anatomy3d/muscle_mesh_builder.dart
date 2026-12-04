import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'math3d.dart';

/// Canonical CarviGym 3D muscle group codes, alias normalization, and Spanish display labels.
abstract final class AnatomyMuscleGroups {
  static const List<String> all = [
    'CHEST',
    'BACK',
    'LATS',
    'TRAPS',
    'LOWER_BACK',
    'SHOULDERS',
    'BICEPS',
    'TRICEPS',
    'FOREARMS',
    'ABS',
    'CORE',
    'QUADS',
    'HAMSTRINGS',
    'GLUTES',
    'CALVES',
  ];

  static const Set<String> posterior = {
    'BACK',
    'LATS',
    'TRAPS',
    'LOWER_BACK',
    'TRICEPS',
    'GLUTES',
    'HAMSTRINGS',
    'CALVES',
  };

  static const Map<String, String> _aliases = {
    'QUADRICEPS': 'QUADS',
    'QUAD': 'QUADS',
    'PECS': 'CHEST',
    'PECTORALS': 'CHEST',
    'PECTORAL': 'CHEST',
    'DELTS': 'SHOULDERS',
    'DELTOIDS': 'SHOULDERS',
    'OBLIQUES': 'CORE',
    'ABDOMINALS': 'ABS',
    'ABDOMEN': 'ABS',
    'LATISSIMUS': 'LATS',
    'DORSALES': 'LATS',
    'TRAPEZIUS': 'TRAPS',
    'ERECTOR_SPINAE': 'LOWER_BACK',
    'LUMBAR': 'LOWER_BACK',
    'LOWERBACK': 'LOWER_BACK',
    'MID_BACK': 'BACK',
    'RHOMBOIDS': 'BACK',
    'GLUTEALS': 'GLUTES',
    'HAMS': 'HAMSTRINGS',
    'ISQUIOS': 'HAMSTRINGS',
    'GASTROCNEMIUS': 'CALVES',
    'CALF': 'CALVES',
    'BICEP': 'BICEPS',
    'TRICEP': 'TRICEPS',
    'FOREARM': 'FOREARMS',
  };

  static const Map<String, String> labels = {
    'CHEST': 'Pecho',
    'BACK': 'Espalda Media',
    'LATS': 'Dorsales',
    'TRAPS': 'Trapecio',
    'LOWER_BACK': 'Lumbar',
    'SHOULDERS': 'Hombros',
    'BICEPS': 'Bíceps',
    'TRICEPS': 'Tríceps',
    'FOREARMS': 'Antebrazos',
    'ABS': 'Abdomen',
    'CORE': 'Core / Oblicuos',
    'QUADS': 'Cuádriceps',
    'HAMSTRINGS': 'Isquiotibiales',
    'GLUTES': 'Glúteos',
    'CALVES': 'Gemelos',
  };

  /// Normalizes backend or user-supplied muscle group strings to the 15 canonical codes.
  static String normalize(String raw) {
    final upper = raw.trim().toUpperCase().replaceAll(' ', '_');
    return _aliases[upper] ?? upper;
  }

  /// Maps a 3D mesh muscle code to the backend Java `MuscleGroup` enum code.
  ///
  /// Converts `QUADS` -> `QUADRICEPS` and `LOWER_BACK` -> `BACK`; all other codes stay unchanged.
  static String toBackendCode(String code) {
    final norm = normalize(code);
    return switch (norm) {
      'QUADS' => 'QUADRICEPS',
      'LOWER_BACK' => 'BACK',
      _ => norm,
    };
  }

  /// Maps a backend Java `MuscleGroup` enum code to the canonical 3D mesh code.
  ///
  /// Converts `QUADRICEPS` -> `QUADS`; all other canonical codes stay unchanged.
  static String fromBackendCode(String code) {
    final upper = code.trim().toUpperCase().replaceAll(' ', '_');
    if (upper == 'QUADRICEPS') return 'QUADS';
    return normalize(upper);
  }

  /// Spanish display label for any canonical or aliased muscle group code.
  static String label(String code) {
    final norm = normalize(code);
    return labels[norm] ?? norm;
  }

  /// Looks up a value in a map supporting both canonical (`QUADS`) and alias (`QUADRICEPS`) keys.
  static T? lookup<T>(Map<String, T> map, String canonicalCode) {
    final direct = map[canonicalCode];
    if (direct != null) return direct;
    if (canonicalCode == 'QUADS' && map.containsKey('QUADRICEPS')) {
      return map['QUADRICEPS'];
    }
    for (final entry in map.entries) {
      if (normalize(entry.key) == canonicalCode) {
        return entry.value;
      }
    }
    return null;
  }
}

/// Internal immutable face blueprint cached once for zero-allocation 60fps per-frame shading.
class _FaceTemplate {
  final List<Vec3> vertices;
  final String? muscleGroup;
  final double breathWeight;
  final double breathZDir;
  final Color? structuralColor;
  final double metallic;
  final double roughness;
  final int sortKey;
  final bool isVisor;

  const _FaceTemplate({
    required this.vertices,
    this.muscleGroup,
    this.breathWeight = 0.0,
    this.breathZDir = 1.0,
    this.structuralColor,
    this.metallic = 0.22,
    this.roughness = 0.34,
    this.sortKey = 0,
    this.isVisor = false,
  });
}

class _LoftRing {
  final Vec3 center;
  final double rx;
  final double rz;

  const _LoftRing({
    required this.center,
    required this.rx,
    required this.rz,
  });
}

/// Procedural heroic-proportioned 3D anatomical human mannequin mesh generator.
///
/// Produces ~400+ watertight, outward-normal shaded quads & triangles covering
/// a dark obsidian-titanium structural skeleton and all 15 CarviGym muscle groups.
class MuscleMeshBuilder {
  static const Color obsidianCore = Color(0xFF1D2033);
  static const Color obsidianJoint = Color(0xFF151828);
  static const Color obsidianHead = Color(0xFF23273E);
  static const Color defaultUntrainedMuscle = Color(0xFF2D314D);

  static final List<_FaceTemplate> _cachedTemplate = _generateTemplate();

  /// Total number of faces in the base anatomical mesh.
  static int get baseFaceCount => _cachedTemplate.length;

  /// Builds shaded 3D faces for the anatomical mannequin.
  ///
  /// - [muscleColors]: optional color per muscle group (supports aliases like `QUADRICEPS`).
  /// - [muscleIntensity]: optional `0.0..1.0` glow/emissive intensity per muscle group.
  /// - [selectedMuscle]: optional selected muscle group boosted with bright rim + neon halo.
  /// - [breathPhase]: radians (`0..2*pi`) for subtle idle chest/shoulder rise & expansion.
  /// - [accentColor]: subtle glow color for the cyber-athlete visor accent.
  static List<MeshFace3D> build({
    Map<String, Color> muscleColors = const {},
    Map<String, double> muscleIntensity = const {},
    String? selectedMuscle,
    double breathPhase = 0.0,
    Color untrainedColor = defaultUntrainedMuscle,
    Color accentColor = const Color(0xFF00D9FF),
  }) {
    final normSelected =
        selectedMuscle != null ? AnatomyMuscleGroups.normalize(selectedMuscle) : null;
    final safeBreathPhase = breathPhase.isFinite ? breathPhase : 0.0;
    final breath = math.sin(safeBreathPhase);

    // Pre-resolve colors and intensities per canonical group once per build.
    final resolvedColors = <String, Color>{};
    final resolvedIntensity = <String, double>{};
    for (final mg in AnatomyMuscleGroups.all) {
      final c = AnatomyMuscleGroups.lookup(muscleColors, mg);
      if (c != null) resolvedColors[mg] = c;
      final inten = AnatomyMuscleGroups.lookup(muscleIntensity, mg);
      if (inten != null && inten.isFinite) {
        resolvedIntensity[mg] = inten.clamp(0.0, 1.0);
      }
    }

    final faces = <MeshFace3D>[];
    for (final tpl in _cachedTemplate) {
      List<Vec3> verts;
      if (tpl.breathWeight != 0.0 && breath != 0.0) {
        final dy = 0.0085 * breath * tpl.breathWeight;
        final dz = 0.0115 * breath * tpl.breathWeight * tpl.breathZDir;
        verts = [
          for (final v in tpl.vertices) Vec3(v.x, v.y + dy, v.z + dz),
        ];
      } else {
        verts = tpl.vertices;
      }

      if (tpl.isVisor) {
        faces.add(MeshFace3D(
          vertices: verts,
          baseColor: Color.lerp(obsidianHead, accentColor, 0.55)!,
          emissiveColor: accentColor,
          emissiveIntensity: 0.65,
          metallic: 0.65,
          roughness: 0.14,
          castHalo: true,
          sortKey: tpl.sortKey,
        ));
        continue;
      }

      final mg = tpl.muscleGroup;
      if (mg == null) {
        faces.add(MeshFace3D(
          vertices: verts,
          baseColor: tpl.structuralColor ?? obsidianCore,
          emissiveColor: Colors.transparent,
          emissiveIntensity: 0.0,
          metallic: tpl.metallic,
          roughness: tpl.roughness,
          sortKey: tpl.sortKey,
        ));
        continue;
      }

      final isSelected = normSelected == mg;
      final hasCustomColor = resolvedColors.containsKey(mg);
      final baseCol = resolvedColors[mg] ?? untrainedColor;
      final customInten = resolvedIntensity[mg];

      final double emissiveInten;
      if (isSelected) {
        emissiveInten = math.max(customInten ?? 0.68, 0.88);
      } else if (customInten != null) {
        emissiveInten = customInten;
      } else if (hasCustomColor) {
        emissiveInten = 0.42;
      } else {
        emissiveInten = 0.0;
      }

      final effectiveBase = isSelected
          ? Color.lerp(baseCol, Colors.white, 0.18)!
          : (hasCustomColor ? baseCol : untrainedColor);
      final emissiveCol = isSelected
          ? Color.lerp(baseCol, accentColor, hasCustomColor ? 0.25 : 0.85)!
          : (hasCustomColor ? baseCol : Colors.transparent);

      faces.add(MeshFace3D(
        vertices: verts,
        baseColor: effectiveBase,
        emissiveColor: emissiveCol,
        emissiveIntensity: emissiveInten,
        muscleGroup: mg,
        metallic: hasCustomColor || isSelected ? 0.26 : 0.16,
        roughness: hasCustomColor || isSelected ? 0.24 : 0.38,
        castHalo: isSelected || emissiveInten >= 0.48,
        sortKey: tpl.sortKey,
      ));
    }

    return faces;
  }

  // ---------------------------------------------------------------------------
  // Procedural Anatomical Template Construction

  static List<_FaceTemplate> _generateTemplate() {
    final out = <_FaceTemplate>[];

    // 1. Structural obsidian-titanium head, visor, neck, inner torso, pelvis, joints.
    _addHeadAndNeck(out);
    _addInnerTorsoAndPelvis(out);
    _addStructuralLimbs(out);

    // 2. All 15 Sculpted CarviGym Muscle Groups (front, side, & back).
    _addChest(out);
    _addShoulders(out);
    _addBiceps(out);
    _addTriceps(out);
    _addForearms(out);
    _addAbs(out);
    _addCoreObliques(out);
    _addTraps(out);
    _addLats(out);
    _addMidBack(out);
    _addLowerBack(out);
    _addGlutes(out);
    _addQuads(out);
    _addHamstrings(out);
    _addCalves(out);

    return List.unmodifiable(out);
  }

  static void _addHeadAndNeck(List<_FaceTemplate> out) {
    // Muscular neck loft (buried cleanly into torso & head).
    _addLoft(
      out,
      segments: 6,
      capBottom: false,
      capTop: false,
      rings: const [
        _LoftRing(center: Vec3(0, 0.59, -0.005), rx: 0.068, rz: 0.065),
        _LoftRing(center: Vec3(0, 0.745, 0.005), rx: 0.058, rz: 0.060),
      ],
      structuralColor: obsidianJoint,
      metallic: 0.30,
      roughness: 0.34,
      breathWeight: 0.25,
    );

    // Heroic sculpted cranium + chiseled jawline (watertight bottom jaw cap).
    _addLoft(
      out,
      segments: 6,
      capBottom: true,
      capTop: true,
      rings: const [
        _LoftRing(center: Vec3(0, 0.735, 0.022), rx: 0.056, rz: 0.062), // chin/jaw
        _LoftRing(center: Vec3(0, 0.855, 0.010), rx: 0.094, rz: 0.106), // cheekbones/brow
        _LoftRing(center: Vec3(0, 0.985, -0.004), rx: 0.088, rz: 0.100), // cranium
        _LoftRing(center: Vec3(0, 1.055, -0.008), rx: 0.044, rz: 0.050), // crown
      ],
      structuralColor: obsidianHead,
      metallic: 0.38,
      roughness: 0.26,
      breathWeight: 0.15,
    );

    // Subtle futuristic cyber-athlete brow visor bar across front of head.
    const visorL = [
      Vec3(0.0, 0.865, 0.114),
      Vec3(0.072, 0.872, 0.086),
      Vec3(0.070, 0.902, 0.084),
      Vec3(0.0, 0.896, 0.116),
    ];
    final visorRight = _mirrorFaceVerts(visorL);
    out.add(_FaceTemplate(vertices: visorL, isVisor: true, breathWeight: 0.15, sortKey: 4));
    out.add(_FaceTemplate(vertices: visorRight, isVisor: true, breathWeight: 0.15, sortKey: 4));
  }

  static void _addInnerTorsoAndPelvis(List<_FaceTemplate> out) {
    // Recessed obsidian inner torso chassis (watertight bottom pelvic cap).
    _addLoft(
      out,
      segments: 6,
      capBottom: true,
      capTop: false,
      rings: const [
        _LoftRing(center: Vec3(0, -0.17, -0.005), rx: 0.126, rz: 0.082), // lower pelvis
        _LoftRing(center: Vec3(0, 0.06, 0.0), rx: 0.138, rz: 0.090), // waist core
        _LoftRing(center: Vec3(0, 0.38, 0.0), rx: 0.168, rz: 0.100), // ribcage
        _LoftRing(center: Vec3(0, 0.568, -0.006), rx: 0.172, rz: 0.078), // clavicles
      ],
      structuralColor: obsidianCore,
      metallic: 0.28,
      roughness: 0.38,
      breathWeight: 0.45,
      sortKey: -2,
    );
  }

  static void _addStructuralLimbs(List<_FaceTemplate> out) {
    // Left arm core joints + athletic fist, mirrored to right.
    final leftArmCore = <_FaceTemplate>[];
    // Elbow joint cap
    _addLoft(
      leftArmCore,
      segments: 5,
      capBottom: false,
      capTop: false,
      rings: const [
        _LoftRing(center: Vec3(0.312, 0.145, -0.002), rx: 0.044, rz: 0.044),
        _LoftRing(center: Vec3(0.304, 0.215, -0.004), rx: 0.046, rz: 0.046),
      ],
      structuralColor: obsidianJoint,
      metallic: 0.36,
      roughness: 0.30,
      sortKey: -1,
    );
    // Athletic closed hand / fist (watertight bottom cap)
    _addLoft(
      leftArmCore,
      segments: 4,
      capBottom: true,
      capTop: false,
      rings: const [
        _LoftRing(center: Vec3(0.354, -0.250, 0.024), rx: 0.030, rz: 0.036),
        _LoftRing(center: Vec3(0.354, -0.185, 0.020), rx: 0.040, rz: 0.044),
        _LoftRing(center: Vec3(0.348, -0.140, 0.015), rx: 0.034, rz: 0.032),
      ],
      structuralColor: obsidianHead,
      metallic: 0.34,
      roughness: 0.30,
    );

    // Knee cap
    _addLoft(
      leftArmCore,
      segments: 4,
      capBottom: false,
      capTop: false,
      rings: const [
        _LoftRing(center: Vec3(0.118, -0.605, 0.006), rx: 0.058, rz: 0.062),
        _LoftRing(center: Vec3(0.118, -0.555, 0.015), rx: 0.064, rz: 0.070),
        _LoftRing(center: Vec3(0.116, -0.505, 0.008), rx: 0.060, rz: 0.062),
      ],
      structuralColor: obsidianJoint,
      metallic: 0.36,
      roughness: 0.28,
    );
    // Lower leg inner shin shaft (sits inside CALVES so calves protrude cleanly)
    _addLoft(
      leftArmCore,
      segments: 4,
      capBottom: false,
      capTop: false,
      rings: const [
        _LoftRing(center: Vec3(0.128, -0.945, -0.004), rx: 0.042, rz: 0.046),
        _LoftRing(center: Vec3(0.120, -0.595, 0.004), rx: 0.052, rz: 0.054),
      ],
      structuralColor: obsidianCore,
      metallic: 0.26,
      roughness: 0.38,
      sortKey: -2,
    );
    // Grounded watertight sculpted athletic foot / boot (planted cleanly at y = -1.02)
    _addLoft(
      leftArmCore,
      segments: 4,
      capBottom: true,
      capTop: true,
      rings: const [
        _LoftRing(center: Vec3(0.132, -1.022, 0.042), rx: 0.056, rz: 0.106),
        _LoftRing(center: Vec3(0.128, -0.942, 0.008), rx: 0.048, rz: 0.062),
      ],
      structuralColor: obsidianHead,
      metallic: 0.38,
      roughness: 0.28,
    );

    _addWithMirror(out, leftArmCore);
  }

  // ---------------------------------------------------------------------------
  // Sculpted 3D Muscles (All 15 CarviGym Muscle Groups)

  static void _addChest(List<_FaceTemplate> out) {
    // Sculpted pectoralis major plate (beveled 3D cushion tapering from sternum to deltoid).
    final left = _buildSculptedPad(
      muscleGroup: 'CHEST',
      outerRing: const [
        Vec3(0.012, 0.545, 0.098), // upper sternum
        Vec3(0.165, 0.555, 0.088), // clavicle lateral
        Vec3(0.212, 0.440, 0.084), // anterior deltoid insertion
        Vec3(0.180, 0.326, 0.104), // lower lateral pec
        Vec3(0.012, 0.324, 0.114), // lower sternum
      ],
      crownRing: const [
        Vec3(0.032, 0.505, 0.176),
        Vec3(0.140, 0.508, 0.166),
        Vec3(0.172, 0.432, 0.162),
        Vec3(0.145, 0.354, 0.188),
        Vec3(0.030, 0.356, 0.194),
      ],
      centerPeak: const Vec3(0.100, 0.425, 0.205),
      outwardSign: 1.0,
      breathWeight: 1.0,
      breathZDir: 1.0,
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addShoulders(List<_FaceTemplate> out) {
    // Full 3D rounded anterior/lateral/posterior deltoid cap.
    final left = <_FaceTemplate>[];
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: true,
      rings: const [
        _LoftRing(center: Vec3(0.278, 0.418, 0.002), rx: 0.054, rz: 0.056),
        _LoftRing(center: Vec3(0.268, 0.525, 0.001), rx: 0.086, rz: 0.088),
        _LoftRing(center: Vec3(0.218, 0.618, -0.004), rx: 0.048, rz: 0.050),
      ],
      muscleGroup: 'SHOULDERS',
      breathWeight: 0.65,
      breathZDir: 0.3,
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addBiceps(List<_FaceTemplate> out) {
    // Sculpted anterior upper arm belly.
    final left = <_FaceTemplate>[];
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: false,
      muscleGroup: 'BICEPS',
      rings: const [
        _LoftRing(center: Vec3(0.304, 0.195, 0.028), rx: 0.036, rz: 0.034),
        _LoftRing(center: Vec3(0.292, 0.325, 0.048), rx: 0.054, rz: 0.058),
        _LoftRing(center: Vec3(0.274, 0.445, 0.026), rx: 0.038, rz: 0.034),
      ],
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addTriceps(List<_FaceTemplate> out) {
    // Sculpted posterior horseshoe upper arm belly.
    final left = <_FaceTemplate>[];
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: false,
      muscleGroup: 'TRICEPS',
      rings: const [
        _LoftRing(center: Vec3(0.306, 0.195, -0.028), rx: 0.038, rz: 0.036),
        _LoftRing(center: Vec3(0.294, 0.335, -0.050), rx: 0.056, rz: 0.060),
        _LoftRing(center: Vec3(0.274, 0.455, -0.026), rx: 0.040, rz: 0.036),
      ],
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addForearms(List<_FaceTemplate> out) {
    // Tapered muscular forearm volume (brachioradialis flare tapering to wrist).
    final left = <_FaceTemplate>[];
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: false,
      muscleGroup: 'FOREARMS',
      rings: const [
        _LoftRing(center: Vec3(0.348, -0.145, 0.016), rx: 0.032, rz: 0.030),
        _LoftRing(center: Vec3(0.326, 0.055, 0.010), rx: 0.054, rz: 0.054),
        _LoftRing(center: Vec3(0.312, 0.165, 0.002), rx: 0.044, rz: 0.044),
      ],
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addAbs(List<_FaceTemplate> out) {
    // Chiseled 6-pack rectus abdominis blocks (3 paired beveled quad blocks).
    final left = <_FaceTemplate>[];
    final rows = [
      (yBot: 0.198, yTop: 0.302, xOut: 0.090, zBase: 0.104, zPeak: 0.170),
      (yBot: 0.088, yTop: 0.188, xOut: 0.085, zBase: 0.100, zPeak: 0.168),
      (yBot: -0.042, yTop: 0.076, xOut: 0.074, zBase: 0.094, zPeak: 0.156),
    ];
    for (final row in rows) {
      const xIn = 0.008;
      left.addAll(_buildBeveledQuadBlock(
        muscleGroup: 'ABS',
        outerRing: [
          Vec3(xIn, row.yTop, row.zBase),
          Vec3(row.xOut, row.yTop - 0.005, row.zBase - 0.012),
          Vec3(row.xOut, row.yBot + 0.005, row.zBase - 0.014),
          Vec3(xIn, row.yBot, row.zBase),
        ],
        crownRing: [
          Vec3(xIn + 0.012, row.yTop - 0.015, row.zPeak),
          Vec3(row.xOut - 0.014, row.yTop - 0.017, row.zPeak - 0.012),
          Vec3(row.xOut - 0.014, row.yBot + 0.017, row.zPeak - 0.012),
          Vec3(xIn + 0.012, row.yBot + 0.015, row.zPeak),
        ],
        outwardSign: 1.0,
        breathWeight: 0.35,
        breathZDir: 0.6,
        sortKey: 3,
      ));
    }
    _addWithMirror(out, left);
  }

  static void _addCoreObliques(List<_FaceTemplate> out) {
    // Sculpted external obliques & serratus wrapping lateral flanks.
    final left = <_FaceTemplate>[];
    _addLoft(
      left,
      segments: 5,
      capBottom: false,
      capTop: false,
      muscleGroup: 'CORE',
      rings: const [
        _LoftRing(center: Vec3(0.118, -0.025, 0.032), rx: 0.044, rz: 0.064),
        _LoftRing(center: Vec3(0.132, 0.155, 0.040), rx: 0.048, rz: 0.072),
        _LoftRing(center: Vec3(0.146, 0.315, 0.044), rx: 0.044, rz: 0.058),
      ],
      breathWeight: 0.45,
      breathZDir: 0.4,
      sortKey: 1,
    );
    _addWithMirror(out, left);
  }

  static void _addTraps(List<_FaceTemplate> out) {
    // Heroic upper-collar + diamond upper-back trapezius.
    final left = <_FaceTemplate>[];
    // Posterior upper/mid trap diamond wing
    left.addAll(_buildBeveledQuadBlock(
      muscleGroup: 'TRAPS',
      outerRing: const [
        Vec3(0.008, 0.705, -0.048), // upper cervical attachment
        Vec3(0.205, 0.568, -0.068), // acromion
        Vec3(0.135, 0.458, -0.108), // mid-scapula
        Vec3(0.010, 0.375, -0.118), // lower trap apex
      ],
      crownRing: const [
        Vec3(0.026, 0.652, -0.116),
        Vec3(0.155, 0.556, -0.132),
        Vec3(0.104, 0.478, -0.168),
        Vec3(0.026, 0.422, -0.174),
      ],
      outwardSign: -1.0,
      breathWeight: 0.55,
      breathZDir: -0.6,
      sortKey: 2,
    ));
    // Upper front-visible collar crest rising cleanly above clavicles so TRAPS reads heroically from front view too!
    left.addAll(_buildBeveledQuadBlock(
      muscleGroup: 'TRAPS',
      outerRing: const [
        Vec3(0.050, 0.715, -0.020),
        Vec3(0.212, 0.598, -0.022),
        Vec3(0.190, 0.562, 0.066),
        Vec3(0.052, 0.590, 0.068),
      ],
      crownRing: const [
        Vec3(0.072, 0.702, 0.024),
        Vec3(0.180, 0.618, 0.022),
        Vec3(0.168, 0.592, 0.070),
        Vec3(0.072, 0.625, 0.072),
      ],
      outwardSign: 1.0,
      breathWeight: 0.6,
      breathZDir: 0.4,
      sortKey: 3,
    ));
    _addWithMirror(out, left);
  }

  static void _addLats(List<_FaceTemplate> out) {
    // Wide V-taper latissimus dorsi wings flaring under deltoids to waist.
    final left = _buildSculptedPad(
      muscleGroup: 'LATS',
      outerRing: const [
        Vec3(0.105, 0.468, -0.095),
        Vec3(0.228, 0.445, -0.042), // wide V-flare under armpit
        Vec3(0.215, 0.265, -0.036), // lateral wing sweep
        Vec3(0.148, 0.115, -0.064), // lower taper
        Vec3(0.092, 0.155, -0.108), // medial lower border
      ],
      crownRing: const [
        Vec3(0.122, 0.422, -0.158),
        Vec3(0.195, 0.405, -0.126),
        Vec3(0.185, 0.275, -0.124),
        Vec3(0.142, 0.160, -0.138),
        Vec3(0.114, 0.205, -0.160),
      ],
      centerPeak: const Vec3(0.158, 0.312, -0.174),
      outwardSign: -1.0,
      breathWeight: 0.75,
      breathZDir: -0.9,
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addMidBack(List<_FaceTemplate> out) {
    // Sculpted rhomboids & mid-back central posterior plates.
    final left = _buildBeveledQuadBlock(
      muscleGroup: 'BACK',
      outerRing: const [
        Vec3(0.012, 0.468, -0.112),
        Vec3(0.112, 0.445, -0.104),
        Vec3(0.106, 0.242, -0.106),
        Vec3(0.012, 0.232, -0.110),
      ],
      crownRing: const [
        Vec3(0.026, 0.435, -0.178),
        Vec3(0.092, 0.418, -0.172),
        Vec3(0.088, 0.268, -0.170),
        Vec3(0.026, 0.258, -0.176),
      ],
      outwardSign: -1.0,
      breathWeight: 0.55,
      breathZDir: -0.8,
      sortKey: 3,
    );
    _addWithMirror(out, left);
  }

  static void _addLowerBack(List<_FaceTemplate> out) {
    // Twin sculpted erector spinae lumbar columns.
    final left = _buildBeveledQuadBlock(
      muscleGroup: 'LOWER_BACK',
      outerRing: const [
        Vec3(0.012, 0.225, -0.104),
        Vec3(0.102, 0.215, -0.094),
        Vec3(0.096, -0.010, -0.094),
        Vec3(0.012, -0.015, -0.102),
      ],
      crownRing: const [
        Vec3(0.024, 0.195, -0.164),
        Vec3(0.082, 0.188, -0.156),
        Vec3(0.078, 0.018, -0.158),
        Vec3(0.024, 0.012, -0.164),
      ],
      outwardSign: -1.0,
      breathWeight: 0.2,
      breathZDir: -0.4,
      sortKey: 3,
    );
    _addWithMirror(out, left);
  }

  static void _addGlutes(List<_FaceTemplate> out) {
    // Athletic sculpted gluteus maximus volumes.
    final left = <_FaceTemplate>[];
    _addLoft(
      left,
      segments: 6,
      capBottom: true,
      capTop: false,
      muscleGroup: 'GLUTES',
      rings: const [
        _LoftRing(center: Vec3(0.092, -0.228, -0.095), rx: 0.064, rz: 0.058),
        _LoftRing(center: Vec3(0.098, -0.110, -0.120), rx: 0.088, rz: 0.084),
        _LoftRing(center: Vec3(0.088, 0.018, -0.082), rx: 0.062, rz: 0.050),
      ],
      sortKey: 3,
    );
    _addWithMirror(out, left);
  }

  static void _addQuads(List<_FaceTemplate> out) {
    // Sculpted quadriceps with outer vastus lateralis sweep and medial teardrop near knee.
    final left = <_FaceTemplate>[];
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: false,
      muscleGroup: 'QUADS',
      rings: const [
        _LoftRing(center: Vec3(0.116, -0.525, 0.044), rx: 0.060, rz: 0.058), // teardrop
        _LoftRing(center: Vec3(0.120, -0.310, 0.064), rx: 0.088, rz: 0.090), // quad sweep
        _LoftRing(center: Vec3(0.110, -0.085, 0.044), rx: 0.072, rz: 0.066), // hip insertion
      ],
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addHamstrings(List<_FaceTemplate> out) {
    // Sculpted posterior thigh hamstring bellies.
    final left = <_FaceTemplate>[];
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: false,
      muscleGroup: 'HAMSTRINGS',
      rings: const [
        _LoftRing(center: Vec3(0.118, -0.525, -0.042), rx: 0.054, rz: 0.054),
        _LoftRing(center: Vec3(0.118, -0.345, -0.066), rx: 0.076, rz: 0.080),
        _LoftRing(center: Vec3(0.106, -0.175, -0.048), rx: 0.058, rz: 0.054),
      ],
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addCalves(List<_FaceTemplate> out) {
    // Sculpted gastrocnemius diamond lower leg muscles.
    final left = <_FaceTemplate>[];
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: false,
      muscleGroup: 'CALVES',
      rings: const [
        _LoftRing(center: Vec3(0.128, -0.905, -0.022), rx: 0.036, rz: 0.038), // achilles
        _LoftRing(center: Vec3(0.122, -0.715, -0.058), rx: 0.064, rz: 0.076), // gastroc peak
        _LoftRing(center: Vec3(0.120, -0.595, -0.034), rx: 0.048, rz: 0.048), // upper tie-in
      ],
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  // ---------------------------------------------------------------------------
  // Watertight Outward-Normal Geometry Helpers

  static void _addWithMirror(List<_FaceTemplate> dst, List<_FaceTemplate> leftFaces) {
    dst.addAll(leftFaces);
    for (final f in leftFaces) {
      dst.add(_FaceTemplate(
        vertices: _mirrorFaceVerts(f.vertices),
        muscleGroup: f.muscleGroup,
        breathWeight: f.breathWeight,
        breathZDir: f.breathZDir,
        structuralColor: f.structuralColor,
        metallic: f.metallic,
        roughness: f.roughness,
        sortKey: f.sortKey,
        isVisor: f.isVisor,
      ));
    }
  }

  /// Mirrors vertices across X=0 AND reverses winding so outward normals are preserved.
  static List<Vec3> _mirrorFaceVerts(List<Vec3> verts) =>
      [for (var i = verts.length - 1; i >= 0; i--) Vec3(-verts[i].x, verts[i].y, verts[i].z)];

  /// Ensures polygon winding produces a normal aligned with [expectedOutward].
  static List<Vec3> _ensureOutwardWinding(List<Vec3> verts, Vec3 expectedOutward) {
    final n = computeFaceNormal(verts);
    if (n.dot(expectedOutward) < 0) {
      return verts.reversed.toList(growable: false);
    }
    return verts;
  }

  /// Generates a lofted 3D volume with guaranteed outward CCW normals and optional end caps.
  static void _addLoft(
    List<_FaceTemplate> out, {
    required List<_LoftRing> rings,
    required int segments,
    bool capBottom = true,
    bool capTop = true,
    String? muscleGroup,
    Color? structuralColor,
    double metallic = 0.22,
    double roughness = 0.34,
    double breathWeight = 0.0,
    double breathZDir = 1.0,
    int sortKey = 0,
  }) {
    if (rings.length < 2 || segments < 3) return;
    final ringPts = <List<Vec3>>[];
    for (final r in rings) {
      final pts = <Vec3>[];
      for (var s = 0; s < segments; s++) {
        final ang = (s / segments) * math.pi * 2;
        final lx = math.cos(ang) * r.rx;
        final lz = math.sin(ang) * r.rz;
        pts.add(Vec3(r.center.x + lx, r.center.y, r.center.z + lz));
      }
      ringPts.add(pts);
    }

    // Side quads between adjacent rings.
    for (var i = 0; i < rings.length - 1; i++) {
      final r0 = ringPts[i];
      final r1 = ringPts[i + 1];
      final midCenter = rings[i].center.lerp(rings[i + 1].center, 0.5);
      for (var s = 0; s < segments; s++) {
        final next = (s + 1) % segments;
        final raw = [r0[s], r0[next], r1[next], r1[s]];
        final centroid = computeFaceCentroid(raw);
        final outward = centroid - midCenter;
        out.add(_FaceTemplate(
          vertices: _ensureOutwardWinding(raw, outward),
          muscleGroup: muscleGroup,
          structuralColor: structuralColor,
          metallic: metallic,
          roughness: roughness,
          breathWeight: breathWeight,
          breathZDir: breathZDir,
          sortKey: sortKey,
        ));
      }
    }

    if (capBottom) {
      final botRing = ringPts.first;
      if (segments == 4) {
        out.add(_FaceTemplate(
          vertices: _ensureOutwardWinding([botRing[0], botRing[3], botRing[2], botRing[1]], -Vec3.unitY),
          muscleGroup: muscleGroup,
          structuralColor: structuralColor,
          metallic: metallic,
          roughness: roughness,
          breathWeight: breathWeight,
          breathZDir: breathZDir,
          sortKey: sortKey,
        ));
      } else {
        final botCenter = rings.first.center;
        for (var s = 0; s < segments; s++) {
          final next = (s + 1) % segments;
          final raw = [botCenter, botRing[next], botRing[s]];
          out.add(_FaceTemplate(
            vertices: _ensureOutwardWinding(raw, -Vec3.unitY),
            muscleGroup: muscleGroup,
            structuralColor: structuralColor,
            metallic: metallic,
            roughness: roughness,
            breathWeight: breathWeight,
            breathZDir: breathZDir,
            sortKey: sortKey,
          ));
        }
      }
    }

    if (capTop) {
      final topRing = ringPts.last;
      if (segments == 4) {
        out.add(_FaceTemplate(
          vertices: _ensureOutwardWinding([topRing[0], topRing[1], topRing[2], topRing[3]], Vec3.unitY),
          muscleGroup: muscleGroup,
          structuralColor: structuralColor,
          metallic: metallic,
          roughness: roughness,
          breathWeight: breathWeight,
          breathZDir: breathZDir,
          sortKey: sortKey,
        ));
      } else {
        final topCenter = rings.last.center;
        for (var s = 0; s < segments; s++) {
          final next = (s + 1) % segments;
          final raw = [topCenter, topRing[s], topRing[next]];
          out.add(_FaceTemplate(
            vertices: _ensureOutwardWinding(raw, Vec3.unitY),
            muscleGroup: muscleGroup,
            structuralColor: structuralColor,
            metallic: metallic,
            roughness: roughness,
            breathWeight: breathWeight,
            breathZDir: breathZDir,
            sortKey: sortKey,
          ));
        }
      }
    }
  }

  /// Generates a 5-quad chiseled beveled muscle block (4 angled bevel sides + 1 raised quad face).
  static List<_FaceTemplate> _buildBeveledQuadBlock({
    required String muscleGroup,
    required List<Vec3> outerRing,
    required List<Vec3> crownRing,
    required double outwardSign,
    double breathWeight = 0.0,
    double breathZDir = 1.0,
    int sortKey = 2,
  }) {
    assert(outerRing.length == 4 && crownRing.length == 4);
    final out = <_FaceTemplate>[];
    final refBase = computeFaceCentroid(outerRing);
    final mainOutDir = Vec3(0, 0, outwardSign);

    for (var i = 0; i < 4; i++) {
      final next = (i + 1) % 4;
      final bevelRaw = [outerRing[i], outerRing[next], crownRing[next], crownRing[i]];
      final bevelCentroid = computeFaceCentroid(bevelRaw);
      final bevelExpected = (bevelCentroid - refBase) + mainOutDir * 0.4;
      out.add(_FaceTemplate(
        vertices: _ensureOutwardWinding(bevelRaw, bevelExpected),
        muscleGroup: muscleGroup,
        breathWeight: breathWeight,
        breathZDir: breathZDir,
        sortKey: sortKey,
      ));
    }

    out.add(_FaceTemplate(
      vertices: _ensureOutwardWinding(crownRing, mainOutDir),
      muscleGroup: muscleGroup,
      breathWeight: breathWeight,
      breathZDir: breathZDir,
      sortKey: sortKey,
    ));

    return out;
  }

  /// Generates a beveled, domed 3D anatomical muscle pad (side bevel quads + domed crown fan).
  static List<_FaceTemplate> _buildSculptedPad({
    required String muscleGroup,
    required List<Vec3> outerRing,
    required List<Vec3> crownRing,
    required Vec3 centerPeak,
    required double outwardSign, // +1.0 for front (+Z), -1.0 for back (-Z)
    double breathWeight = 0.0,
    double breathZDir = 1.0,
    int sortKey = 2,
  }) {
    assert(outerRing.length == crownRing.length && outerRing.length >= 3);
    final n = outerRing.length;
    final out = <_FaceTemplate>[];
    final refBase = computeFaceCentroid(outerRing);
    final mainOutDir = Vec3(0, 0, outwardSign);

    for (var i = 0; i < n; i++) {
      final next = (i + 1) % n;

      // Bevel side quad connecting base perimeter to raised crown ridge.
      final bevelRaw = [outerRing[i], outerRing[next], crownRing[next], crownRing[i]];
      final bevelCentroid = computeFaceCentroid(bevelRaw);
      final bevelExpected = (bevelCentroid - refBase) + mainOutDir * 0.35;
      out.add(_FaceTemplate(
        vertices: _ensureOutwardWinding(bevelRaw, bevelExpected),
        muscleGroup: muscleGroup,
        breathWeight: breathWeight,
        breathZDir: breathZDir,
        sortKey: sortKey,
      ));

      // Domed crown triangle from crown ridge to central belly peak.
      final crownRaw = [crownRing[i], crownRing[next], centerPeak];
      out.add(_FaceTemplate(
        vertices: _ensureOutwardWinding(crownRaw, mainOutDir),
        muscleGroup: muscleGroup,
        breathWeight: breathWeight,
        breathZDir: breathZDir,
        sortKey: sortKey,
      ));
    }

    return out;
  }
}
