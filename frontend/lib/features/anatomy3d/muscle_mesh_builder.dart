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

/// Parametric athletic body morphology presets for the 3D anatomical mannequin and exercise rig.
enum AvatarMorphology {
  athletic('Atleta'),
  hypertrophy('Hipertrofia'),
  fitness('Fitness');

  final String label;
  const AvatarMorphology(this.label);
}

class _MorphParams {
  final double upperTorsoX;
  final double upperTorsoZ;
  final double chestX;
  final double chestZ;
  final double waistX;
  final double waistZ;
  final double hipX;
  final double hipZ;
  final double armShiftX;
  final double deltScale;
  final double armScale;
  final double trapZ;
  final double latX;
  final double latZ;
  final double gluteX;
  final double gluteZ;
  final double legScale;
  final double neckScale;

  const _MorphParams({
    required this.upperTorsoX,
    required this.upperTorsoZ,
    required this.chestX,
    required this.chestZ,
    required this.waistX,
    required this.waistZ,
    required this.hipX,
    required this.hipZ,
    required this.armShiftX,
    required this.deltScale,
    required this.armScale,
    required this.trapZ,
    required this.latX,
    required this.latZ,
    required this.gluteX,
    required this.gluteZ,
    required this.legScale,
    required this.neckScale,
  });

  static _MorphParams of(AvatarMorphology m) => switch (m) {
        AvatarMorphology.athletic => const _MorphParams(
            upperTorsoX: 1.0,
            upperTorsoZ: 1.0,
            chestX: 1.0,
            chestZ: 1.0,
            waistX: 1.0,
            waistZ: 1.0,
            hipX: 1.0,
            hipZ: 1.0,
            armShiftX: 0.0,
            deltScale: 1.0,
            armScale: 1.0,
            trapZ: 1.0,
            latX: 1.0,
            latZ: 1.0,
            gluteX: 1.0,
            gluteZ: 1.0,
            legScale: 1.0,
            neckScale: 1.0,
          ),
        AvatarMorphology.hypertrophy => const _MorphParams(
            upperTorsoX: 1.10,
            upperTorsoZ: 1.12,
            chestX: 1.10,
            chestZ: 1.15,
            waistX: 1.06,
            waistZ: 1.07,
            hipX: 1.06,
            hipZ: 1.08,
            armShiftX: 0.022,
            deltScale: 1.18,
            armScale: 1.18,
            trapZ: 1.14,
            latX: 1.12,
            latZ: 1.12,
            gluteX: 1.08,
            gluteZ: 1.12,
            legScale: 1.15,
            neckScale: 1.08,
          ),
        AvatarMorphology.fitness => const _MorphParams(
            upperTorsoX: 0.90,
            upperTorsoZ: 0.90,
            chestX: 0.90,
            chestZ: 0.88,
            waistX: 0.84,
            waistZ: 0.88,
            hipX: 1.07,
            hipZ: 1.08,
            armShiftX: -0.022,
            deltScale: 0.86,
            armScale: 0.86,
            trapZ: 0.90,
            latX: 0.90,
            latZ: 0.90,
            gluteX: 1.10,
            gluteZ: 1.15,
            legScale: 0.96,
            neckScale: 0.93,
          ),
      };
}

class _SurfaceAnchor {
  final Vec3 position;
  final Vec3 normal;
  final double breathWeight;
  final double breathZDir;

  const _SurfaceAnchor({
    required this.position,
    required this.normal,
    this.breathWeight = 0.0,
    this.breathZDir = 1.0,
  });
}

/// Internal immutable face blueprint cached once for zero-allocation 60fps per-frame shading.
class _FaceTemplate {
  final List<Vec3> vertices;
  final Vec3 normal;
  final Vec3 centroid;
  final String? muscleGroup;
  final double breathWeight;
  final double breathZDir;
  final Color? structuralColor;
  final double metallic;
  final double roughness;
  final double ao;
  final int sortKey;
  final bool isVisor;

  _FaceTemplate({
    required this.vertices,
    Vec3? normal,
    Vec3? centroid,
    this.muscleGroup,
    this.breathWeight = 0.0,
    this.breathZDir = 1.0,
    this.structuralColor,
    this.metallic = 0.22,
    this.roughness = 0.34,
    this.ao = 1.0,
    this.sortKey = 0,
    this.isVisor = false,
  })  : normal = normal ?? computeFaceNormal(vertices),
        centroid = centroid ?? computeFaceCentroid(vertices);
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
/// Produces ~680+ watertight, outward-normal sculpted quads & triangles with baked
/// crevice AO covering a dark obsidian-titanium chassis and all 15 CarviGym muscle groups.
class MuscleMeshBuilder {
  static const Color obsidianCore = Color(0xFF1D2033);
  static const Color obsidianJoint = Color(0xFF151828);
  static const Color obsidianHead = Color(0xFF23273E);
  static const Color defaultUntrainedMuscle = Color(0xFF2D314D);

  static final Map<AvatarMorphology, List<_FaceTemplate>> _cachedTemplates = {
    for (final m in AvatarMorphology.values) m: _generateTemplate(m),
  };

  static final Map<AvatarMorphology, Map<String, _SurfaceAnchor>> _cachedAnchors = {
    for (final m in AvatarMorphology.values) m: _computeAnchors(_cachedTemplates[m]!),
  };

  /// Total number of faces in the base anatomical mesh (identical across all 3 morphologies).
  static int get baseFaceCount => _cachedTemplates[AvatarMorphology.athletic]!.length;

  /// Returns the outward-facing 3D surface anchor & unit normal for [muscleGroup]
  /// (supports backend aliases like `QUADRICEPS`) matching [morphology] and [breathPhase].
  static ({Vec3 position, Vec3 normal}) anchorFor(
    String muscleGroup, {
    AvatarMorphology morphology = AvatarMorphology.athletic,
    double breathPhase = 0.0,
  }) {
    final norm = AnatomyMuscleGroups.normalize(muscleGroup);
    final anchor = _cachedAnchors[morphology]![norm];
    if (anchor == null) {
      return (position: const Vec3(0, 0.25, 0.14), normal: Vec3.unitZ);
    }
    final safeBreath = breathPhase.isFinite ? breathPhase : 0.0;
    final breath = math.sin(safeBreath);
    if (anchor.breathWeight != 0.0 && breath != 0.0) {
      final dy = 0.0085 * breath * anchor.breathWeight;
      final dz = 0.0115 * breath * anchor.breathWeight * anchor.breathZDir;
      return (
        position: Vec3(anchor.position.x, anchor.position.y + dy, anchor.position.z + dz),
        normal: anchor.normal,
      );
    }
    return (position: anchor.position, normal: anchor.normal);
  }

  /// Returns the canonical standing [XraySkeleton3D] aligned inside the anatomical mannequin
  /// for [morphology] and [breathPhase].
  static XraySkeleton3D canonicalSkeleton({
    AvatarMorphology morphology = AvatarMorphology.athletic,
    double breathPhase = 0.0,
  }) {
    final p = _MorphParams.of(morphology);
    final safeBreath = breathPhase.isFinite ? breathPhase : 0.0;
    final b = math.sin(safeBreath);
    final chestDy = 0.006 * b;
    final shX = 0.258 + p.armShiftX;
    final elX = 0.308 + p.armShiftX;
    final haX = 0.352 + p.armShiftX;
    final hipX = 0.108 * p.hipX;

    return XraySkeleton3D(
      pelvis: const Vec3(0, -0.145, -0.004),
      torsoMid: Vec3(0, 0.14 + chestDy * 0.4, 0.0),
      chestCenter: Vec3(0, 0.45 + chestDy, 0.0),
      neck: Vec3(0, 0.67 + chestDy * 0.5, 0.0),
      head: Vec3(0, 0.89 + chestDy * 0.3, 0.006),
      torsoFrontDir: Vec3.unitZ,
      leftShoulder: Vec3(shX, 0.53 + chestDy * 0.8, 0.0),
      leftElbow: Vec3(elX, 0.18, -0.002),
      leftHand: Vec3(haX, -0.19, 0.020),
      rightShoulder: Vec3(-shX, 0.53 + chestDy * 0.8, 0.0),
      rightElbow: Vec3(-elX, 0.18, -0.002),
      rightHand: Vec3(-haX, -0.19, 0.020),
      leftHip: Vec3(hipX, -0.145, -0.004),
      leftKnee: const Vec3(0.118, -0.555, 0.008),
      leftAnkle: const Vec3(0.128, -0.945, 0.004),
      leftToe: const Vec3(0.132, -1.005, 0.118),
      rightHip: Vec3(-hipX, -0.145, -0.004),
      rightKnee: const Vec3(-0.118, -0.555, 0.008),
      rightAnkle: const Vec3(-0.128, -0.945, 0.004),
      rightToe: const Vec3(-0.132, -1.005, 0.118),
    );
  }

  static Map<String, _SurfaceAnchor> _computeAnchors(List<_FaceTemplate> faces) {
    // Preferred anatomical callout side & outward direction per canonical muscle group
    // (balanced left/right placement minimizes callout crowding on front & back views).
    const prefDir = <String, Vec3>{
      'CHEST': Vec3(0.25, 0.0, 1.0),
      'SHOULDERS': Vec3(0.95, 0.15, 0.30),
      'BICEPS': Vec3(0.45, 0.0, 0.90),
      'TRICEPS': Vec3(0.45, 0.0, -0.90),
      'FOREARMS': Vec3(0.85, 0.0, 0.50),
      'ABS': Vec3(0.15, 0.0, 1.0),
      'CORE': Vec3(0.85, 0.0, 0.55),
      'TRAPS': Vec3(0.35, 0.35, -0.85),
      'LATS': Vec3(0.75, 0.0, -0.68),
      'BACK': Vec3(0.20, 0.0, -1.0),
      'LOWER_BACK': Vec3(0.20, 0.0, -1.0),
      'GLUTES': Vec3(0.25, 0.0, -1.0),
      'QUADS': Vec3(0.30, 0.0, 0.96),
      'HAMSTRINGS': Vec3(0.25, 0.0, -0.96),
      'CALVES': Vec3(0.25, 0.0, -0.96),
    };
    const rightSideGroups = {
      'SHOULDERS',
      'FOREARMS',
      'ABS',
      'LATS',
      'LOWER_BACK',
      'QUADS',
      'CALVES',
    };

    final anchors = <String, _SurfaceAnchor>{};
    for (final mg in AnatomyMuscleGroups.all) {
      final rawDir = prefDir[mg] ?? Vec3.unitZ;
      final useNegX = rightSideGroups.contains(mg);
      final targetDir = Vec3(useNegX ? -rawDir.x : rawDir.x, rawDir.y, rawDir.z).normalized();

      _FaceTemplate? best;
      var bestScore = double.negativeInfinity;
      for (final f in faces) {
        if (f.muscleGroup != mg) continue;
        // Pick anatomical half so bilateral callouts spread neatly across both sides of the viewport.
        if (useNegX && f.centroid.x > 0.01) continue;
        if (!useNegX && f.centroid.x < -0.01) continue;
        final align = f.normal.dot(targetDir);
        final protrusion = f.centroid.dot(targetDir);
        final score = align * 1.4 + protrusion * 2.2;
        if (score > bestScore) {
          bestScore = score;
          best = f;
        }
      }
      if (best != null) {
        anchors[mg] = _SurfaceAnchor(
          position: best.centroid + best.normal * 0.012,
          normal: best.normal,
          breathWeight: best.breathWeight,
          breathZDir: best.breathZDir,
        );
      }
    }
    return Map.unmodifiable(anchors);
  }

  /// Builds shaded 3D faces for the anatomical mannequin.
  ///
  /// - [muscleColors]: optional color per muscle group (supports aliases like `QUADRICEPS`).
  /// - [muscleIntensity]: optional `0.0..1.0` glow/emissive intensity per muscle group.
  /// - [selectedMuscle]: optional selected muscle group boosted with bright rim + neon halo.
  /// - [breathPhase]: radians (`0..2*pi`) for subtle idle chest/shoulder rise & expansion.
  /// - [accentColor]: subtle glow color for the cyber-athlete visor accent.
  /// - [morphology]: parametric body build (`athletic`, `hypertrophy`, `fitness`).
  static List<MeshFace3D> build({
    Map<String, Color> muscleColors = const {},
    Map<String, double> muscleIntensity = const {},
    String? selectedMuscle,
    double breathPhase = 0.0,
    Color untrainedColor = defaultUntrainedMuscle,
    Color accentColor = const Color(0xFF00D9FF),
    AvatarMorphology morphology = AvatarMorphology.athletic,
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

    final template = _cachedTemplates[morphology]!;
    final faces = <MeshFace3D>[];
    for (final tpl in template) {
      final List<Vec3> verts;
      final Vec3 centroid;
      if (tpl.breathWeight != 0.0 && breath != 0.0) {
        final dy = 0.0085 * breath * tpl.breathWeight;
        final dz = 0.0115 * breath * tpl.breathWeight * tpl.breathZDir;
        verts = [
          for (final v in tpl.vertices) Vec3(v.x, v.y + dy, v.z + dz),
        ];
        centroid = Vec3(tpl.centroid.x, tpl.centroid.y + dy, tpl.centroid.z + dz);
      } else {
        verts = tpl.vertices;
        centroid = tpl.centroid;
      }

      if (tpl.isVisor) {
        faces.add(MeshFace3D(
          vertices: verts,
          normal: tpl.normal,
          centroid: centroid,
          baseColor: Color.lerp(obsidianHead, accentColor, 0.55)!,
          emissiveColor: accentColor,
          emissiveIntensity: 0.65,
          metallic: 0.72,
          roughness: 0.12,
          ao: tpl.ao,
          castHalo: true,
          sortKey: tpl.sortKey,
        ));
        continue;
      }

      final mg = tpl.muscleGroup;
      if (mg == null) {
        faces.add(MeshFace3D(
          vertices: verts,
          normal: tpl.normal,
          centroid: centroid,
          baseColor: tpl.structuralColor ?? obsidianCore,
          emissiveColor: Colors.transparent,
          emissiveIntensity: 0.0,
          metallic: tpl.metallic,
          roughness: tpl.roughness,
          ao: tpl.ao,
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
        normal: tpl.normal,
        centroid: centroid,
        baseColor: effectiveBase,
        emissiveColor: emissiveCol,
        emissiveIntensity: emissiveInten,
        muscleGroup: mg,
        metallic: hasCustomColor || isSelected ? 0.26 : 0.16,
        roughness: hasCustomColor || isSelected ? 0.24 : 0.38,
        ao: tpl.ao,
        castHalo: isSelected || emissiveInten >= 0.48,
        isSelected: isSelected,
        sortKey: tpl.sortKey,
      ));
    }

    return faces;
  }

  // ---------------------------------------------------------------------------
  // Procedural Anatomical Template Construction

  static List<_FaceTemplate> _generateTemplate(AvatarMorphology morphology) {
    final m = _MorphParams.of(morphology);
    final out = <_FaceTemplate>[];

    // 1. Structural obsidian-titanium head, flush visor, neck, inner torso, pelvis, cores, joints, boots.
    _addHeadAndNeck(out, m);
    _addInnerTorsoAndPelvis(out, m);
    _addStructuralLimbs(out, m);

    // 2. All 15 Sculpted CarviGym Muscle Groups (front, side, & back).
    _addChest(out, m);
    _addShoulders(out, m);
    _addBiceps(out, m);
    _addTriceps(out, m);
    _addForearms(out, m);
    _addAbs(out, m);
    _addCoreObliques(out, m);
    _addTraps(out, m);
    _addLats(out, m);
    _addMidBack(out, m);
    _addLowerBack(out, m);
    _addGlutes(out, m);
    _addQuads(out, m);
    _addHamstrings(out, m);
    _addCalves(out, m);

    return List.unmodifiable(out);
  }

  /// Scales pad/block vertices while keeping medial centerline seam vertices (`x <= 0.015`) anchored.
  static List<Vec3> _scalePadRing(
    List<Vec3> pts,
    double sx,
    double sz, {
    double anchorMedialX = 0.015,
  }) {
    if (sx == 1.0 && sz == 1.0) return pts;
    return [
      for (final v in pts)
        Vec3(v.x <= anchorMedialX ? v.x : v.x * sx, v.y, v.z * sz),
    ];
  }

  static void _addHeadAndNeck(List<_FaceTemplate> out, _MorphParams m) {
    // Muscular neck loft buried cleanly inside upper clavicles (y=0.545) and jaw (y=0.775).
    _addLoft(
      out,
      segments: 6,
      capBottom: false,
      capTop: false,
      rings: [
        _LoftRing(
          center: const Vec3(0, 0.545, -0.005),
          rx: 0.072 * m.neckScale,
          rz: 0.068 * m.neckScale,
        ),
        _LoftRing(
          center: const Vec3(0, 0.775, 0.006),
          rx: 0.056 * m.neckScale,
          rz: 0.058 * m.neckScale,
        ),
      ],
      structuralColor: obsidianJoint,
      metallic: 0.30,
      roughness: 0.34,
      ao: 0.80,
      breathWeight: 0.25,
    );

    // Heroic 7.7-head sculpted 8-segment cranium + chiseled jawline (y = 0.755..1.025).
    // Band 1..2 spans 0.852..0.952 (centroid y = 0.902) matching anatomical eye-line for visor Z-sort stability.
    const headRings = [
      _LoftRing(center: Vec3(0, 0.755, 0.020), rx: 0.052, rz: 0.058), // chin/jaw
      _LoftRing(center: Vec3(0, 0.852, 0.011), rx: 0.088, rz: 0.098), // cheekbones
      _LoftRing(center: Vec3(0, 0.952, -0.001), rx: 0.084, rz: 0.096), // upper brow/cranium
      _LoftRing(center: Vec3(0, 1.025, -0.006), rx: 0.042, rz: 0.048), // crown
    ];
    _addLoft(
      out,
      segments: 8,
      capBottom: true,
      capTop: true,
      rings: headRings,
      structuralColor: obsidianHead,
      metallic: 0.38,
      roughness: 0.26,
      breathWeight: 0.15,
    );

    // Flush 4-quad wrap-around cyber-athlete visor (+4 mm directly over the 8-segment brow/temple curve,
    // centered at t = 0.50 -> y = 0.902 so head facets never swallow visor even at pitch = ±0.55!).
    Vec3 headSurfaceAt(double tBand, double ang, double offset) {
      final r0 = headRings[1];
      final r1 = headRings[2];
      final c = r0.center.lerp(r1.center, tBand);
      final rx = r0.rx + (r1.rx - r0.rx) * tBand + offset;
      final rz = r0.rz + (r1.rz - r0.rz) * tBand + offset;
      return Vec3(c.x + math.cos(ang) * rx, c.y, c.z + math.sin(ang) * rz);
    }

    const tBot = 0.34; // y = 0.886
    const tTop = 0.66; // y = 0.918 (centroid y = 0.902 == head band centroid y!)
    const flushOffset = 0.004; // +4 mm flush over 8-segment cranium curve
    const angCenter = math.pi * 0.50;
    const angBrow = math.pi * 0.25;
    const angTemple = math.pi * 0.05;

    final visorFrontL = _ensureOutwardWinding([
      headSurfaceAt(tBot, angCenter, flushOffset),
      headSurfaceAt(tBot, angBrow, flushOffset),
      headSurfaceAt(tTop, angBrow, flushOffset),
      headSurfaceAt(tTop, angCenter, flushOffset),
    ], const Vec3(0.35, 0.0, 0.94));
    final visorTempleL = _ensureOutwardWinding([
      headSurfaceAt(tBot, angBrow, flushOffset),
      headSurfaceAt(tBot, angTemple, flushOffset),
      headSurfaceAt(tTop, angTemple, flushOffset),
      headSurfaceAt(tTop, angBrow, flushOffset),
    ], const Vec3(0.84, 0.0, 0.54));

    final leftVisor = [
      _FaceTemplate(vertices: visorFrontL, isVisor: true, breathWeight: 0.15, sortKey: 4),
      _FaceTemplate(vertices: visorTempleL, isVisor: true, breathWeight: 0.15, sortKey: 4),
    ];
    _addWithMirror(out, leftVisor);
  }

  static void _addInnerTorsoAndPelvis(List<_FaceTemplate> out, _MorphParams m) {
    // Watertight recessed obsidian inner torso chassis (sealed clavicle roof + tapered pelvic floor).
    _addLoft(
      out,
      segments: 6,
      capBottom: true,
      capTop: true,
      rings: [
        _LoftRing(
          center: const Vec3(0, -0.220, -0.008),
          rx: 0.056 * m.hipX,
          rz: 0.058 * m.hipZ,
        ), // tapered pelvic floor
        _LoftRing(
          center: const Vec3(0, -0.150, -0.004),
          rx: 0.126 * m.hipX,
          rz: 0.084 * m.hipZ,
        ), // lower pelvis
        _LoftRing(
          center: const Vec3(0, 0.060, 0.000),
          rx: 0.138 * m.waistX,
          rz: 0.090 * m.waistZ,
        ), // waist core
        _LoftRing(
          center: const Vec3(0, 0.380, 0.000),
          rx: 0.168 * m.upperTorsoX,
          rz: 0.100 * m.upperTorsoZ,
        ), // ribcage
        _LoftRing(
          center: const Vec3(0, 0.585, -0.006),
          rx: 0.205 * m.upperTorsoX,
          rz: 0.082 * m.upperTorsoZ,
        ), // sealed clavicles
      ],
      structuralColor: obsidianCore,
      metallic: 0.28,
      roughness: 0.38,
      ao: 0.88,
      breathWeight: 0.45,
      sortKey: -2,
    );
  }

  static void _addStructuralLimbs(List<_FaceTemplate> out, _MorphParams m) {
    // Left arm & leg structural cores, joints, fists, and sculpted boots, mirrored to right.
    final leftCore = <_FaceTemplate>[];
    final ax = m.armShiftX;
    final aS = m.armScale;
    final lS = m.legScale;

    // Recessed shoulder-socket core bridging torso to deltoid (eliminates armpit gap).
    _addLoft(
      leftCore,
      segments: 6,
      capBottom: false,
      capTop: false,
      rings: [
        _LoftRing(center: Vec3(0.215 + ax, 0.435, -0.002), rx: 0.052 * aS, rz: 0.056 * aS),
        _LoftRing(center: Vec3(0.242 + ax, 0.548, -0.002), rx: 0.056 * aS, rz: 0.058 * aS),
      ],
      structuralColor: obsidianJoint,
      metallic: 0.26,
      roughness: 0.42,
      ao: 0.58,
      breathWeight: 0.45,
      sortKey: -2,
    );

    // Recessed inner humerus shaft inside BICEPS/TRICEPS (seals lateral/medial arm seams).
    _addLoft(
      leftCore,
      segments: 6,
      capBottom: false,
      capTop: false,
      rings: [
        _LoftRing(center: Vec3(0.306 + ax, 0.195, 0.000), rx: 0.036 * aS, rz: 0.036 * aS),
        _LoftRing(center: Vec3(0.274 + ax, 0.455, 0.000), rx: 0.040 * aS, rz: 0.040 * aS),
      ],
      structuralColor: obsidianCore,
      metallic: 0.24,
      roughness: 0.44,
      ao: 0.58,
      sortKey: -2,
    );

    // Sculpted 6-segment elbow joint cap.
    _addLoft(
      leftCore,
      segments: 6,
      capBottom: false,
      capTop: false,
      rings: [
        _LoftRing(center: Vec3(0.312 + ax, 0.145, -0.002), rx: 0.044 * aS, rz: 0.044 * aS),
        _LoftRing(center: Vec3(0.304 + ax, 0.215, -0.004), rx: 0.046 * aS, rz: 0.046 * aS),
      ],
      structuralColor: obsidianJoint,
      metallic: 0.36,
      roughness: 0.30,
      ao: 0.85,
      sortKey: -1,
    );

    // Watertight 6-segment athletic closed fist (capped top & bottom).
    _addLoft(
      leftCore,
      segments: 6,
      capBottom: true,
      capTop: true,
      rings: [
        _LoftRing(center: Vec3(0.354 + ax, -0.250, 0.024), rx: 0.030, rz: 0.036),
        _LoftRing(center: Vec3(0.354 + ax, -0.185, 0.020), rx: 0.040, rz: 0.044),
        _LoftRing(center: Vec3(0.348 + ax, -0.138, 0.015), rx: 0.034, rz: 0.032),
      ],
      structuralColor: obsidianHead,
      metallic: 0.34,
      roughness: 0.30,
    );

    // Recessed inner femur shaft inside QUADS/HAMSTRINGS (seals thigh side seams).
    _addLoft(
      leftCore,
      segments: 6,
      capBottom: false,
      capTop: false,
      rings: [
        _LoftRing(center: const Vec3(0.116, -0.525, 0.000), rx: 0.052 * lS, rz: 0.050 * lS),
        _LoftRing(center: const Vec3(0.108, -0.145, -0.004), rx: 0.062 * lS, rz: 0.058 * lS),
      ],
      structuralColor: obsidianCore,
      metallic: 0.24,
      roughness: 0.44,
      ao: 0.58,
      sortKey: -2,
    );

    // Sculpted 6-segment knee cap.
    _addLoft(
      leftCore,
      segments: 6,
      capBottom: false,
      capTop: false,
      rings: [
        _LoftRing(center: const Vec3(0.118, -0.605, 0.006), rx: 0.058 * lS, rz: 0.062 * lS),
        _LoftRing(center: const Vec3(0.118, -0.555, 0.015), rx: 0.064 * lS, rz: 0.070 * lS),
        _LoftRing(center: const Vec3(0.116, -0.505, 0.008), rx: 0.060 * lS, rz: 0.062 * lS),
      ],
      structuralColor: obsidianJoint,
      metallic: 0.36,
      roughness: 0.28,
      ao: 0.90,
    );

    // Sculpted 6-segment lower-leg inner shin shaft (sits inside CALVES so calves protrude cleanly).
    _addLoft(
      leftCore,
      segments: 6,
      capBottom: false,
      capTop: false,
      rings: [
        _LoftRing(center: const Vec3(0.128, -0.945, -0.004), rx: 0.042 * lS, rz: 0.048 * lS),
        _LoftRing(center: const Vec3(0.120, -0.590, 0.004), rx: 0.052 * lS, rz: 0.054 * lS),
      ],
      structuralColor: obsidianCore,
      metallic: 0.26,
      roughness: 0.38,
      ao: 0.86,
      sortKey: -2,
    );

    // Grounded watertight 8-segment sculpted athletic boot (planted flush at y = -1.040,
    // flat sole, rounded heel, and anatomically widened toe-box).
    _addLoft(
      leftCore,
      segments: 8,
      capBottom: true,
      capTop: true,
      rings: const [
        _LoftRing(center: Vec3(0.132, -1.040, 0.036), rx: 0.056, rz: 0.112), // flat sole
        _LoftRing(center: Vec3(0.131, -0.992, 0.030), rx: 0.054, rz: 0.100), // vamp/toe-box
        _LoftRing(center: Vec3(0.128, -0.935, 0.004), rx: 0.046, rz: 0.058), // ankle collar
      ],
      radiusMod: (ang, ringIdx) {
        // Widen forefoot/toe-box (+Z, sin > 0) and sleekly round heel (-Z, sin < 0).
        final s = math.sin(ang);
        if (ringIdx <= 1) {
          return s > 0.0 ? (1.0 + 0.12 * s) : (1.0 - 0.10 * (-s));
        }
        return 1.0;
      },
      structuralColor: obsidianHead,
      metallic: 0.38,
      roughness: 0.28,
    );

    _addWithMirror(out, leftCore);
  }

  // ---------------------------------------------------------------------------
  // Sculpted 3D Muscles (All 15 CarviGym Muscle Groups)

  static void _addChest(List<_FaceTemplate> out, _MorphParams m) {
    // Domed pectoralis major pad with recessed sternal cleft AO.
    final left = _buildSculptedPad(
      muscleGroup: 'CHEST',
      outerRing: _scalePadRing(
        const [
          Vec3(0.012, 0.545, 0.098), // upper sternum
          Vec3(0.165, 0.555, 0.088), // clavicle lateral
          Vec3(0.212, 0.440, 0.084), // anterior deltoid insertion
          Vec3(0.180, 0.326, 0.104), // lower lateral pec
          Vec3(0.012, 0.324, 0.114), // lower sternum
        ],
        m.chestX,
        m.chestZ,
      ),
      crownRing: _scalePadRing(
        const [
          Vec3(0.032, 0.505, 0.176),
          Vec3(0.140, 0.508, 0.166),
          Vec3(0.172, 0.432, 0.162),
          Vec3(0.145, 0.354, 0.188),
          Vec3(0.030, 0.356, 0.194),
        ],
        m.chestX,
        m.chestZ,
      ),
      centerPeak: Vec3(0.100 * m.chestX, 0.425, 0.205 * m.chestZ),
      outwardSign: 1.0,
      bevelAoByEdge: const [0.84, 0.86, 0.78, 0.76, 0.58], // edge 4->0 is medial sternal cleft
      breathWeight: 1.0,
      breathZDir: 1.0,
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addShoulders(List<_FaceTemplate> out, _MorphParams m) {
    // Full 3D rounded anterior/lateral/posterior deltoid cap (capped top).
    final left = <_FaceTemplate>[];
    final ax = m.armShiftX;
    final ds = m.deltScale;
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: true,
      rings: [
        _LoftRing(center: Vec3(0.278 + ax, 0.418, 0.002), rx: 0.054 * ds, rz: 0.056 * ds),
        _LoftRing(center: Vec3(0.268 + ax, 0.525, 0.001), rx: 0.086 * ds, rz: 0.088 * ds),
        _LoftRing(center: Vec3(0.218 + ax, 0.618, -0.004), rx: 0.048 * ds, rz: 0.050 * ds),
      ],
      muscleGroup: 'SHOULDERS',
      breathWeight: 0.65,
      breathZDir: 0.3,
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addBiceps(List<_FaceTemplate> out, _MorphParams m) {
    // Sculpted anterior upper arm belly (capped top).
    final left = <_FaceTemplate>[];
    final ax = m.armShiftX;
    final s = m.armScale;
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: true,
      muscleGroup: 'BICEPS',
      rings: [
        _LoftRing(center: Vec3(0.304 + ax, 0.195, 0.028 * s), rx: 0.036 * s, rz: 0.034 * s),
        _LoftRing(center: Vec3(0.292 + ax, 0.325, 0.048 * s), rx: 0.054 * s, rz: 0.058 * s),
        _LoftRing(center: Vec3(0.274 + ax, 0.445, 0.026 * s), rx: 0.038 * s, rz: 0.034 * s),
      ],
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addTriceps(List<_FaceTemplate> out, _MorphParams m) {
    // Sculpted posterior horseshoe upper arm belly (capped top).
    final left = <_FaceTemplate>[];
    final ax = m.armShiftX;
    final s = m.armScale;
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: true,
      muscleGroup: 'TRICEPS',
      rings: [
        _LoftRing(center: Vec3(0.306 + ax, 0.195, -0.028 * s), rx: 0.038 * s, rz: 0.036 * s),
        _LoftRing(center: Vec3(0.294 + ax, 0.335, -0.050 * s), rx: 0.056 * s, rz: 0.060 * s),
        _LoftRing(center: Vec3(0.274 + ax, 0.455, -0.026 * s), rx: 0.040 * s, rz: 0.036 * s),
      ],
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addForearms(List<_FaceTemplate> out, _MorphParams m) {
    // Tapered muscular forearm volume (brachioradialis flare tapering to wrist, capped top).
    final left = <_FaceTemplate>[];
    final ax = m.armShiftX;
    final s = m.armScale;
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: true,
      muscleGroup: 'FOREARMS',
      rings: [
        _LoftRing(center: Vec3(0.348 + ax, -0.145, 0.016), rx: 0.032 * s, rz: 0.030 * s),
        _LoftRing(center: Vec3(0.326 + ax, 0.055, 0.010), rx: 0.054 * s, rz: 0.054 * s),
        _LoftRing(center: Vec3(0.312 + ax, 0.165, 0.002), rx: 0.044 * s, rz: 0.044 * s),
      ],
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addAbs(List<_FaceTemplate> out, _MorphParams m) {
    // Chiseled 8-pack rectus abdominis blocks: tapered organic projection (0.146..0.130)
    // + 4th lower-ab V-taper block keeping frontPelvis probe (0.05, -0.11, 0.077) clean!
    final left = <_FaceTemplate>[];
    final rows = [
      (yBot: 0.198, yTop: 0.302, xOutTop: 0.090, xOutBot: 0.088, zBase: 0.104, zPeak: 0.146),
      (yBot: 0.088, yTop: 0.188, xOutTop: 0.086, xOutBot: 0.082, zBase: 0.100, zPeak: 0.144),
      (yBot: -0.042, yTop: 0.076, xOutTop: 0.076, xOutBot: 0.068, zBase: 0.094, zPeak: 0.138),
      (yBot: -0.125, yTop: -0.048, xOutTop: 0.066, xOutBot: 0.028, zBase: 0.088, zPeak: 0.134),
    ];
    for (final row in rows) {
      const xIn = 0.008;
      final xOutTop = row.xOutTop * m.waistX;
      final xOutBot = row.xOutBot * m.waistX;
      final zBase = row.zBase * m.waistZ;
      final zPeak = row.zPeak * m.waistZ;
      final crownXOutTop = math.max(xIn + 0.018, xOutTop - 0.014);
      final crownXOutBot = math.max(xIn + 0.012, xOutBot - 0.010);
      left.addAll(_buildBeveledQuadBlock(
        muscleGroup: 'ABS',
        outerRing: [
          Vec3(xIn, row.yTop, zBase),
          Vec3(xOutTop, row.yTop - 0.005, zBase - 0.010),
          Vec3(xOutBot, row.yBot + 0.005, zBase - 0.012),
          Vec3(xIn, row.yBot, zBase),
        ],
        crownRing: [
          Vec3(xIn + 0.010, row.yTop - 0.014, zPeak),
          Vec3(crownXOutTop, row.yTop - 0.016, zPeak - 0.010),
          Vec3(crownXOutBot, row.yBot + 0.014, zPeak - 0.010),
          Vec3(xIn + 0.010, row.yBot + 0.014, zPeak),
        ],
        outwardSign: 1.0,
        bevelAoByEdge: const [0.72, 0.80, 0.70, 0.62], // edge 3->0 is linea alba furrow
        breathWeight: 0.35,
        breathZDir: 0.6,
        sortKey: 3,
      ));
    }
    _addWithMirror(out, left);
  }

  static void _addCoreObliques(List<_FaceTemplate> out, _MorphParams m) {
    // Sculpted external obliques & serratus wrapping lateral flanks (capped top).
    final left = <_FaceTemplate>[];
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: true,
      muscleGroup: 'CORE',
      rings: [
        _LoftRing(
          center: Vec3(0.118 * m.waistX, -0.025, 0.032 * m.waistZ),
          rx: 0.044 * m.waistX,
          rz: 0.064 * m.waistZ,
        ),
        _LoftRing(
          center: Vec3(0.132 * m.waistX, 0.155, 0.040 * m.waistZ),
          rx: 0.048 * m.waistX,
          rz: 0.072 * m.waistZ,
        ),
        _LoftRing(
          center: Vec3(0.146 * m.upperTorsoX, 0.315, 0.044 * m.upperTorsoZ),
          rx: 0.044 * m.upperTorsoX,
          rz: 0.058 * m.upperTorsoZ,
        ),
      ],
      breathWeight: 0.45,
      breathZDir: 0.4,
      sortKey: 1,
    );
    _addWithMirror(out, left);
  }

  static void _addTraps(List<_FaceTemplate> out, _MorphParams m) {
    // Heroic upper-collar + diamond upper-back trapezius overlapping at z = -0.045 to seal shoulder ridge.
    final left = <_FaceTemplate>[];
    // Posterior upper/mid trap diamond wing (extended forward to z = -0.040 to overlap front collar).
    left.addAll(_buildBeveledQuadBlock(
      muscleGroup: 'TRAPS',
      outerRing: _scalePadRing(
        const [
          Vec3(0.008, 0.708, -0.040), // upper cervical attachment
          Vec3(0.208, 0.578, -0.042), // acromion ridge overlap
          Vec3(0.135, 0.458, -0.108), // mid-scapula
          Vec3(0.010, 0.375, -0.118), // lower trap apex
        ],
        m.upperTorsoX,
        m.trapZ,
      ),
      crownRing: _scalePadRing(
        const [
          Vec3(0.026, 0.652, -0.114),
          Vec3(0.155, 0.556, -0.130),
          Vec3(0.104, 0.478, -0.168),
          Vec3(0.026, 0.422, -0.174),
        ],
        m.upperTorsoX,
        m.trapZ,
      ),
      outwardSign: -1.0,
      bevelAoByEdge: const [0.84, 0.82, 0.80, 0.62],
      breathWeight: 0.55,
      breathZDir: -0.6,
      sortKey: 2,
    ));
    // Upper front-visible collar crest extending cleanly back to z = -0.052 over z = -0.045 ridge.
    left.addAll(_buildBeveledQuadBlock(
      muscleGroup: 'TRAPS',
      outerRing: _scalePadRing(
        const [
          Vec3(0.048, 0.715, -0.052),
          Vec3(0.214, 0.598, -0.052),
          Vec3(0.190, 0.562, 0.066),
          Vec3(0.052, 0.590, 0.068),
        ],
        m.upperTorsoX,
        m.upperTorsoZ,
      ),
      crownRing: _scalePadRing(
        const [
          Vec3(0.072, 0.702, 0.016),
          Vec3(0.180, 0.618, 0.014),
          Vec3(0.168, 0.592, 0.068),
          Vec3(0.072, 0.625, 0.070),
        ],
        m.upperTorsoX,
        m.upperTorsoZ,
      ),
      outwardSign: 1.0,
      bevelAoByEdge: const [0.88, 0.86, 0.78, 0.74],
      breathWeight: 0.6,
      breathZDir: 0.4,
      sortKey: 3,
    ));
    _addWithMirror(out, left);
  }

  static void _addLats(List<_FaceTemplate> out, _MorphParams m) {
    // Wide V-taper latissimus dorsi wings flaring under deltoids to waist.
    final left = _buildSculptedPad(
      muscleGroup: 'LATS',
      outerRing: _scalePadRing(
        const [
          Vec3(0.105, 0.468, -0.095),
          Vec3(0.228, 0.445, -0.042), // wide V-flare under armpit
          Vec3(0.215, 0.265, -0.036), // lateral wing sweep
          Vec3(0.148, 0.115, -0.064), // lower taper
          Vec3(0.092, 0.155, -0.108), // medial lower border
        ],
        m.latX,
        m.latZ,
      ),
      crownRing: _scalePadRing(
        const [
          Vec3(0.122, 0.422, -0.158),
          Vec3(0.195, 0.405, -0.126),
          Vec3(0.185, 0.275, -0.124),
          Vec3(0.142, 0.160, -0.138),
          Vec3(0.114, 0.205, -0.160),
        ],
        m.latX,
        m.latZ,
      ),
      centerPeak: Vec3(0.158 * m.latX, 0.312, -0.174 * m.latZ),
      outwardSign: -1.0,
      bevelAoByEdge: const [0.80, 0.82, 0.80, 0.76, 0.70],
      breathWeight: 0.75,
      breathZDir: -0.9,
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addMidBack(List<_FaceTemplate> out, _MorphParams m) {
    // Domed rhomboids & mid-back posterior plates with recessed spinal furrow AO.
    final left = _buildSculptedPad(
      muscleGroup: 'BACK',
      outerRing: _scalePadRing(
        const [
          Vec3(0.012, 0.468, -0.112),
          Vec3(0.112, 0.445, -0.104),
          Vec3(0.106, 0.242, -0.106),
          Vec3(0.012, 0.232, -0.110),
        ],
        m.upperTorsoX,
        m.upperTorsoZ,
      ),
      crownRing: _scalePadRing(
        const [
          Vec3(0.026, 0.435, -0.174),
          Vec3(0.092, 0.418, -0.168),
          Vec3(0.088, 0.268, -0.168),
          Vec3(0.026, 0.258, -0.174),
        ],
        m.upperTorsoX,
        m.upperTorsoZ,
      ),
      centerPeak: Vec3(0.058 * m.upperTorsoX, 0.346, -0.184 * m.upperTorsoZ),
      outwardSign: -1.0,
      bevelAoByEdge: const [0.80, 0.84, 0.78, 0.60], // edge 3->0 is spinal furrow
      breathWeight: 0.55,
      breathZDir: -0.8,
      sortKey: 3,
    );
    _addWithMirror(out, left);
  }

  static void _addLowerBack(List<_FaceTemplate> out, _MorphParams m) {
    // Domed twin erector spinae lumbar columns with recessed spinal furrow AO.
    final left = _buildSculptedPad(
      muscleGroup: 'LOWER_BACK',
      outerRing: _scalePadRing(
        const [
          Vec3(0.012, 0.225, -0.104),
          Vec3(0.102, 0.215, -0.094),
          Vec3(0.096, -0.010, -0.094),
          Vec3(0.012, -0.015, -0.102),
        ],
        m.waistX,
        m.waistZ,
      ),
      crownRing: _scalePadRing(
        const [
          Vec3(0.024, 0.195, -0.160),
          Vec3(0.082, 0.188, -0.152),
          Vec3(0.078, 0.018, -0.154),
          Vec3(0.024, 0.012, -0.160),
        ],
        m.waistX,
        m.waistZ,
      ),
      centerPeak: Vec3(0.052 * m.waistX, 0.104, -0.168 * m.waistZ),
      outwardSign: -1.0,
      bevelAoByEdge: const [0.78, 0.82, 0.76, 0.60], // edge 3->0 is spinal furrow
      breathWeight: 0.2,
      breathZDir: -0.4,
      sortKey: 3,
    );
    _addWithMirror(out, left);
  }

  static void _addGlutes(List<_FaceTemplate> out, _MorphParams m) {
    // Athletic sculpted gluteus maximus volumes (capped top & bottom).
    final left = <_FaceTemplate>[];
    _addLoft(
      left,
      segments: 6,
      capBottom: true,
      capTop: true,
      muscleGroup: 'GLUTES',
      rings: [
        _LoftRing(
          center: Vec3(0.092 * m.hipX, -0.228, -0.095 * m.gluteZ),
          rx: 0.064 * m.gluteX,
          rz: 0.058 * m.gluteZ,
        ),
        _LoftRing(
          center: Vec3(0.098 * m.hipX, -0.110, -0.120 * m.gluteZ),
          rx: 0.088 * m.gluteX,
          rz: 0.084 * m.gluteZ,
        ),
        _LoftRing(
          center: Vec3(0.088 * m.hipX, 0.018, -0.082 * m.gluteZ),
          rx: 0.062 * m.gluteX,
          rz: 0.050 * m.gluteZ,
        ),
      ],
      aoMod: (ang, ringIdx) {
        // Subtle gluteal cleft crevice AO on medial face (cos < -0.5 on left glute).
        return math.cos(ang) < -0.45 ? 0.66 : 1.0;
      },
      sortKey: 3,
    );
    _addWithMirror(out, left);
  }

  static void _addQuads(List<_FaceTemplate> out, _MorphParams m) {
    // 4-ring x 8-segment sculpted quadriceps: vastus lateralis sweep + medial teardrop near knee.
    final left = <_FaceTemplate>[];
    final lS = m.legScale;
    _addLoft(
      left,
      segments: 8,
      capBottom: false,
      capTop: true,
      muscleGroup: 'QUADS',
      rings: [
        _LoftRing(center: Vec3(0.116, -0.525, 0.042 * lS), rx: 0.058 * lS, rz: 0.056 * lS), // knee insertion
        _LoftRing(center: Vec3(0.118, -0.415, 0.056 * lS), rx: 0.078 * lS, rz: 0.076 * lS), // medial teardrop ring
        _LoftRing(center: Vec3(0.120, -0.275, 0.064 * lS), rx: 0.088 * lS, rz: 0.090 * lS), // vastus lateralis sweep
        _LoftRing(center: Vec3(0.122, -0.112, 0.042 * lS), rx: 0.056 * lS, rz: 0.054 * lS), // anatomical hip-crease origin
      ],
      radiusMod: (ang, ringIdx) {
        final c = math.cos(ang); // +X lateral, -X medial
        final s = math.sin(ang); // +Z anterior
        if (ringIdx == 1 && c < 0.0 && s > 0.0) {
          // Vastus medialis oblique (teardrop) bulge above inner knee.
          return 1.0 + 0.14 * (-c) * s;
        }
        if (ringIdx == 2 && c > 0.0) {
          // Outer vastus lateralis athletic sweep.
          return 1.0 + 0.11 * c;
        }
        return 1.0;
      },
      aoMod: (ang, ringIdx) => math.cos(ang) < -0.55 ? 0.78 : 1.0,
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addHamstrings(List<_FaceTemplate> out, _MorphParams m) {
    // Sculpted posterior thigh hamstring bellies (capped top).
    final left = <_FaceTemplate>[];
    final lS = m.legScale;
    _addLoft(
      left,
      segments: 6,
      capBottom: false,
      capTop: true,
      muscleGroup: 'HAMSTRINGS',
      rings: [
        _LoftRing(center: Vec3(0.118, -0.525, -0.042 * lS), rx: 0.054 * lS, rz: 0.054 * lS),
        _LoftRing(center: Vec3(0.118, -0.345, -0.066 * lS), rx: 0.076 * lS, rz: 0.080 * lS),
        _LoftRing(center: Vec3(0.106, -0.175, -0.048 * lS), rx: 0.058 * lS, rz: 0.054 * lS),
      ],
      aoMod: (ang, ringIdx) => math.cos(ang) < -0.50 ? 0.78 : 1.0,
      sortKey: 2,
    );
    _addWithMirror(out, left);
  }

  static void _addCalves(List<_FaceTemplate> out, _MorphParams m) {
    // 4-ring x 8-segment twin-head diamond gastrocnemius + sleek Achilles taper.
    final left = <_FaceTemplate>[];
    final lS = m.legScale;
    _addLoft(
      left,
      segments: 8,
      capBottom: false,
      capTop: true,
      muscleGroup: 'CALVES',
      rings: [
        _LoftRing(center: Vec3(0.128, -0.915, -0.020 * lS), rx: 0.032 * lS, rz: 0.036 * lS), // Achilles taper
        _LoftRing(center: Vec3(0.124, -0.785, -0.048 * lS), rx: 0.056 * lS, rz: 0.064 * lS), // lower gastroc diamond
        _LoftRing(center: Vec3(0.122, -0.695, -0.058 * lS), rx: 0.064 * lS, rz: 0.076 * lS), // twin-head gastroc peak
        _LoftRing(center: Vec3(0.120, -0.590, -0.034 * lS), rx: 0.048 * lS, rz: 0.048 * lS), // upper tie-in
      ],
      radiusMod: (ang, ringIdx) {
        if (ringIdx == 1 || ringIdx == 2) {
          final s = math.sin(ang); // -1 = posterior center
          final c = math.cos(ang);
          if (s < -0.2) {
            // Twin medial/lateral gastrocnemius heads flanking a subtle central cleft.
            final headPeak = math.sin(c.abs() * math.pi).clamp(0.0, 1.0);
            final cleftDip = (1.0 - c.abs() * 2.4).clamp(0.0, 1.0) * 0.07;
            return 1.0 + 0.12 * headPeak * (-s) - cleftDip * (-s);
          }
        }
        return 1.0;
      },
      aoMod: (ang, ringIdx) {
        if ((ringIdx == 1 || ringIdx == 2) && math.sin(ang) < -0.82 && math.cos(ang).abs() < 0.35) {
          return 0.74;
        }
        return 1.0;
      },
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
        ao: f.ao,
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

  /// Generates a lofted 3D volume with guaranteed outward CCW normals, optional angular
  /// radius/AO modulation, and compact planar multi-quad end caps.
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
    double ao = 1.0,
    double Function(double ang, int ringIndex)? radiusMod,
    double Function(double ang, int ringIndex)? aoMod,
    double breathWeight = 0.0,
    double breathZDir = 1.0,
    int sortKey = 0,
  }) {
    if (rings.length < 2 || segments < 3) return;
    final ringPts = <List<Vec3>>[];
    for (var rIdx = 0; rIdx < rings.length; rIdx++) {
      final r = rings[rIdx];
      final pts = <Vec3>[];
      for (var s = 0; s < segments; s++) {
        final ang = (s / segments) * math.pi * 2;
        final mod = radiusMod != null ? radiusMod(ang, rIdx) : 1.0;
        final lx = math.cos(ang) * r.rx * mod;
        final lz = math.sin(ang) * r.rz * mod;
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
        final midAng = ((s + 0.5) / segments) * math.pi * 2;
        final faceAo = ao * (aoMod != null ? aoMod(midAng, i) : 1.0);
        out.add(_FaceTemplate(
          vertices: _ensureOutwardWinding(raw, outward),
          muscleGroup: muscleGroup,
          structuralColor: structuralColor,
          metallic: metallic,
          roughness: roughness,
          ao: faceAo,
          breathWeight: breathWeight,
          breathZDir: breathZDir,
          sortKey: sortKey,
        ));
      }
    }

    void addRingCap(List<Vec3> ring, Vec3 center, Vec3 outDir) {
      if (segments == 4) {
        out.add(_FaceTemplate(
          vertices: _ensureOutwardWinding([ring[0], ring[1], ring[2], ring[3]], outDir),
          muscleGroup: muscleGroup,
          structuralColor: structuralColor,
          metallic: metallic,
          roughness: roughness,
          ao: ao,
          breathWeight: breathWeight,
          breathZDir: breathZDir,
          sortKey: sortKey,
        ));
      } else if (segments == 6) {
        // 2 watertight planar quads covering full hexagon without pole pinching.
        for (final quad in [
          [ring[0], ring[1], ring[2], ring[3]],
          [ring[0], ring[3], ring[4], ring[5]],
        ]) {
          out.add(_FaceTemplate(
            vertices: _ensureOutwardWinding(quad, outDir),
            muscleGroup: muscleGroup,
            structuralColor: structuralColor,
            metallic: metallic,
            roughness: roughness,
            ao: ao,
            breathWeight: breathWeight,
            breathZDir: breathZDir,
            sortKey: sortKey,
          ));
        }
      } else if (segments == 8) {
        // 3 watertight planar quads covering full octagon cleanly.
        for (final quad in [
          [ring[0], ring[1], ring[2], ring[7]],
          [ring[2], ring[3], ring[6], ring[7]],
          [ring[3], ring[4], ring[5], ring[6]],
        ]) {
          out.add(_FaceTemplate(
            vertices: _ensureOutwardWinding(quad, outDir),
            muscleGroup: muscleGroup,
            structuralColor: structuralColor,
            metallic: metallic,
            roughness: roughness,
            ao: ao,
            breathWeight: breathWeight,
            breathZDir: breathZDir,
            sortKey: sortKey,
          ));
        }
      } else {
        for (var s = 0; s < segments; s++) {
          final next = (s + 1) % segments;
          out.add(_FaceTemplate(
            vertices: _ensureOutwardWinding([center, ring[s], ring[next]], outDir),
            muscleGroup: muscleGroup,
            structuralColor: structuralColor,
            metallic: metallic,
            roughness: roughness,
            ao: ao,
            breathWeight: breathWeight,
            breathZDir: breathZDir,
            sortKey: sortKey,
          ));
        }
      }
    }

    if (capBottom) {
      addRingCap(ringPts.first, rings.first.center, -Vec3.unitY);
    }

    if (capTop) {
      addRingCap(ringPts.last, rings.last.center, Vec3.unitY);
    }
  }

  /// Generates a 5-quad chiseled beveled muscle block (4 angled bevel sides + 1 raised quad face).
  static List<_FaceTemplate> _buildBeveledQuadBlock({
    required String muscleGroup,
    required List<Vec3> outerRing,
    required List<Vec3> crownRing,
    required double outwardSign,
    List<double>? bevelAoByEdge,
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
      final bevelAo = (bevelAoByEdge != null && i < bevelAoByEdge.length) ? bevelAoByEdge[i] : 0.85;
      out.add(_FaceTemplate(
        vertices: _ensureOutwardWinding(bevelRaw, bevelExpected),
        muscleGroup: muscleGroup,
        ao: bevelAo,
        breathWeight: breathWeight,
        breathZDir: breathZDir,
        sortKey: sortKey,
      ));
    }

    out.add(_FaceTemplate(
      vertices: _ensureOutwardWinding(crownRing, mainOutDir),
      muscleGroup: muscleGroup,
      ao: 1.0,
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
    List<double>? bevelAoByEdge,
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
      final bevelAo = (bevelAoByEdge != null && i < bevelAoByEdge.length) ? bevelAoByEdge[i] : 0.86;
      out.add(_FaceTemplate(
        vertices: _ensureOutwardWinding(bevelRaw, bevelExpected),
        muscleGroup: muscleGroup,
        ao: bevelAo,
        breathWeight: breathWeight,
        breathZDir: breathZDir,
        sortKey: sortKey,
      ));

      // Domed crown triangle from crown ridge to central belly peak.
      final crownRaw = [crownRing[i], crownRing[next], centerPeak];
      out.add(_FaceTemplate(
        vertices: _ensureOutwardWinding(crownRaw, mainOutDir),
        muscleGroup: muscleGroup,
        ao: 1.0,
        breathWeight: breathWeight,
        breathZDir: breathZDir,
        sortKey: sortKey,
      ));
    }

    return out;
  }
}
