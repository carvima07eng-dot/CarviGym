import '../../models/exercise.dart';
import '../../models/workout.dart';

enum EquipmentType {
  barbell('Barra'),
  dumbbell('Mancuernas'),
  machine('Máquina'),
  cable('Polea'),
  bodyweight('Peso corporal');

  final String label;
  const EquipmentType(this.label);
}

class SwapCandidate {
  final Exercise exercise;
  final EquipmentType equipment;
  final double? suggestedWeight;
  final String conversionNote;
  final int matchScore;
  final bool sameMovementPattern;
  final double? lastWeight;
  final int? lastReps;

  const SwapCandidate({
    required this.exercise,
    required this.equipment,
    required this.suggestedWeight,
    required this.conversionNote,
    this.matchScore = 0,
    this.sameMovementPattern = false,
    this.lastWeight,
    this.lastReps,
  });
}

/// Smart exercise substitution & load converter for the "Máquina Ocupada" quick-swap flow.
///
/// Uses authoritative DB `equipment` and `movementPattern` metadata whenever available,
/// while preserving Spanish/English name-heuristic fallbacks for custom or legacy exercises.
class ExerciseSwapService {
  /// Maps backend `Equipment` enum codes (`BARBELL`, `DUMBBELL`, `CABLE`, `MACHINE`,
  /// `BODYWEIGHT`, `KETTLEBELL`, `BAND`, `OTHER`) to [EquipmentType].
  static EquipmentType? equipmentFromCode(String? code) {
    if (code == null || code.trim().isEmpty) return null;
    return switch (code.trim().toUpperCase()) {
      'BARBELL' => EquipmentType.barbell,
      'DUMBBELL' || 'KETTLEBELL' => EquipmentType.dumbbell,
      'CABLE' || 'BAND' => EquipmentType.cable,
      'MACHINE' || 'OTHER' => EquipmentType.machine,
      'BODYWEIGHT' => EquipmentType.bodyweight,
      _ => null,
    };
  }

  /// Resolves equipment using authoritative DB metadata first, then name heuristics.
  static EquipmentType resolveEquipment(Exercise exercise) =>
      equipmentFromCode(exercise.equipment) ?? inferEquipment(exercise.name);

  static EquipmentType inferEquipment(String exerciseName) {
    final n = exerciseName.toLowerCase();
    if (n.contains('mancuerna') ||
        n.contains('dumbbell') ||
        n.contains('kettlebell') ||
        n.contains('arnold') ||
        n.contains('martillo') ||
        n.contains('hammer') ||
        n.contains('concentrad')) {
      return EquipmentType.dumbbell;
    }
    if (n.contains('polea') ||
        n.contains('cable') ||
        n.contains('banda') ||
        n.contains('jalón') ||
        n.contains('jalon') ||
        n.contains('pulldown') ||
        n.contains('face pull') ||
        n.contains('cruce') ||
        n.contains('crossover') ||
        n.contains('pushdown') ||
        n.contains('cuerda')) {
      return EquipmentType.cable;
    }
    if (n.contains('máquina') ||
        n.contains('maquina') ||
        n.contains('machine') ||
        n.contains('prensa') ||
        n.contains('leg press') ||
        n.contains('hack') ||
        n.contains('extensión de cuádriceps') ||
        n.contains('leg extension') ||
        n.contains('curl femoral') ||
        n.contains('leg curl') ||
        n.contains('abductor') ||
        n.contains('smith') ||
        n.contains('multipower')) {
      return EquipmentType.machine;
    }
    if (n.contains('dominada') ||
        n.contains('pullup') ||
        n.contains('pull-up') ||
        n.contains('flexion') ||
        n.contains('pushup') ||
        n.contains('fondo') ||
        n.contains('dip') ||
        n.contains('plancha') ||
        n.contains('plank') ||
        n.contains('crunch') ||
        n.contains('elevación de piernas')) {
      return EquipmentType.bodyweight;
    }
    if (n.contains('barra') ||
        n.contains('barbell') ||
        n.contains('ez') ||
        n.contains('banca') ||
        n.contains('bench') ||
        n.contains('sentadilla') ||
        n.contains('squat') ||
        n.contains('peso muerto') ||
        n.contains('deadlift') ||
        n.contains('militar') ||
        n.contains('hip thrust') ||
        n.contains('remo')) {
      return EquipmentType.barbell;
    }
    return EquipmentType.machine;
  }

  /// Resolves movement pattern using authoritative DB value first, then heuristics.
  static String? inferMovementPattern(String name, {String? movementPattern}) {
    if (movementPattern != null && movementPattern.trim().isNotEmpty) {
      return movementPattern.trim().toUpperCase();
    }
    final n = name.toLowerCase();
    if (n.contains('banca') ||
        n.contains('bench') ||
        n.contains('flexion') ||
        n.contains('pushup') ||
        n.contains('press de pecho') ||
        n.contains('press inclinado') ||
        n.contains('press declinado') ||
        n.contains('press en máquina') ||
        n.contains('press en maquina')) {
      return 'PUSH_HORIZONTAL';
    }
    if (n.contains('militar') ||
        n.contains('overhead') ||
        n.contains('arnold') ||
        n.contains('press hombro')) {
      return 'PUSH_VERTICAL';
    }
    if (n.contains('remo') || n.contains('row') || n.contains('face pull')) {
      return 'PULL_HORIZONTAL';
    }
    if (n.contains('dominada') ||
        n.contains('pullup') ||
        n.contains('pull-up') ||
        n.contains('jalón') ||
        n.contains('jalon') ||
        n.contains('pulldown')) {
      return 'PULL_VERTICAL';
    }
    if (n.contains('zancada') ||
        n.contains('lunge') ||
        n.contains('búlgara') ||
        n.contains('bulgara')) {
      return 'LUNGE';
    }
    if (n.contains('sentadilla') ||
        n.contains('squat') ||
        n.contains('prensa') ||
        n.contains('hack')) {
      return 'SQUAT';
    }
    if (n.contains('peso muerto') ||
        n.contains('deadlift') ||
        n.contains('hip thrust') ||
        n.contains('puente') ||
        n.contains('buenos días') ||
        n.contains('buenos dias')) {
      return 'HINGE';
    }
    if (n.contains('farmer') || n.contains('paseo')) {
      return 'CARRY';
    }
    if (n.contains('plancha') ||
        n.contains('plank') ||
        n.contains('crunch') ||
        n.contains('ab wheel') ||
        n.contains('woodchop')) {
      return 'CORE';
    }
    if (n.contains('curl') ||
        n.contains('extensión') ||
        n.contains('extension') ||
        n.contains('apertura') ||
        n.contains('cruce') ||
        n.contains('elevacion') ||
        n.contains('elevación') ||
        n.contains('pájaro') ||
        n.contains('pajaro') ||
        n.contains('gemelo') ||
        n.contains('patada')) {
      return 'ISOLATION';
    }
    return null;
  }

  static double _roundToStep(double value, double step) =>
      ((value / step).round() * step).clamp(0.0, 500.0);

  static double? convertWeight(
    double? currentWeight,
    EquipmentType from,
    EquipmentType to,
  ) {
    if (to == EquipmentType.bodyweight) return 0.0;
    if (currentWeight == null || currentWeight <= 0) return null;
    if (from == to) return _roundToStep(currentWeight, 2.5);

    switch ((from, to)) {
      case (EquipmentType.barbell, EquipmentType.dumbbell):
        return _roundToStep(currentWeight * 0.40, 2.0);
      case (EquipmentType.dumbbell, EquipmentType.barbell):
        return _roundToStep(currentWeight * 2.25, 2.5);
      case (EquipmentType.barbell, EquipmentType.machine):
      case (EquipmentType.barbell, EquipmentType.cable):
        return _roundToStep(currentWeight * 0.85, 2.5);
      case (EquipmentType.machine, EquipmentType.barbell):
      case (EquipmentType.cable, EquipmentType.barbell):
        return _roundToStep(currentWeight * 1.12, 2.5);
      case (EquipmentType.dumbbell, EquipmentType.machine):
      case (EquipmentType.dumbbell, EquipmentType.cable):
        return _roundToStep(currentWeight * 2.0, 2.5);
      case (EquipmentType.machine, EquipmentType.dumbbell):
      case (EquipmentType.cable, EquipmentType.dumbbell):
        return _roundToStep(currentWeight * 0.44, 2.0);
      case (EquipmentType.machine, EquipmentType.cable):
      case (EquipmentType.cable, EquipmentType.machine):
        return _roundToStep(currentWeight * 0.90, 2.5);
      case (EquipmentType.bodyweight, _):
        return null;
      default:
        return _roundToStep(currentWeight, 2.5);
    }
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  static List<SwapCandidate> findCandidates({
    required String currentName,
    required String currentMuscleGroup,
    required List<Exercise> catalog,
    required Set<int> excludeIds,
    double? currentWeight,
    Exercise? currentExercise,
    String? currentEquipment,
    String? currentMovementPattern,
    String? currentCategory,
    Map<int, List<ExerciseSessionHistory>>? exerciseHistories,
    int limit = 8,
  }) {
    final fromEq = equipmentFromCode(currentEquipment ?? currentExercise?.equipment) ??
        inferEquipment(currentName);
    final fromPattern = inferMovementPattern(
      currentName,
      movementPattern: currentMovementPattern ?? currentExercise?.movementPattern,
    );
    final fromCategory =
        (currentCategory ?? currentExercise?.category)?.trim().toUpperCase();

    final pool = catalog
        .where((e) => !e.archived && !excludeIds.contains(e.id))
        .where((e) => e.muscleGroup == currentMuscleGroup)
        .toList();

    final scored = <(Exercise exercise, int score, EquipmentType eq, bool samePat)>[];
    for (final e in pool) {
      final toEq = resolveEquipment(e);
      final toPattern =
          inferMovementPattern(e.name, movementPattern: e.movementPattern);
      final samePattern =
          fromPattern != null && toPattern != null && fromPattern == toPattern;
      final sameMuscle = e.muscleGroup == currentMuscleGroup;
      final diffEquipment = toEq != fromEq;
      final sameCategory = fromCategory != null && fromCategory.isNotEmpty
          ? e.category.trim().toUpperCase() == fromCategory
          : e.category.trim().toUpperCase() == 'COMPOUND';

      var score = 0;
      if (samePattern) score += 40;
      if (sameMuscle) score += 25;
      if (diffEquipment) score += 20;
      if (sameCategory) score += 15;
      if (e.isFavorite) score += 5;

      scored.add((e, score, toEq, samePattern));
    }

    scored.sort((a, b) {
      final cmp = b.$2.compareTo(a.$2);
      if (cmp != 0) return cmp;
      return a.$1.name.compareTo(b.$1.name);
    });

    return scored.take(limit).map((item) {
      final e = item.$1;
      final toEq = item.$3;
      final samePat = item.$4;
      final historyTop = exerciseHistories?[e.id]?.isNotEmpty == true
          ? exerciseHistories![e.id]!.first.topWorkingSet
          : null;
      final converted = convertWeight(currentWeight, fromEq, toEq);
      final effectiveSuggested = historyTop != null && historyTop.weight > 0
          ? historyTop.weight
          : converted;

      String note;
      if (historyTop != null) {
        note =
            'Tu última marca: ${_fmt(historyTop.weight)} kg × ${historyTop.reps}'
            '${samePat ? ' · Mismo patrón' : ''}';
      } else if (toEq == EquipmentType.bodyweight) {
        note = samePat
            ? 'Sin carga externa · Mismo patrón'
            : 'Sin carga externa · Peso corporal';
      } else if (converted != null &&
          currentWeight != null &&
          currentWeight > 0) {
        final unit = toEq == EquipmentType.dumbbell ? 'kg/mano' : 'kg';
        note =
            '${_fmt(currentWeight)} kg (${fromEq.label}) → ~${_fmt(converted)} $unit';
      } else {
        note = samePat
            ? '${toEq.label} · Mismo patrón biomecánico'
            : '${toEq.label} · Mismo grupo muscular';
      }

      return SwapCandidate(
        exercise: e,
        equipment: toEq,
        suggestedWeight: effectiveSuggested,
        conversionNote: note,
        matchScore: item.$2,
        sameMovementPattern: samePat,
        lastWeight: historyTop?.weight,
        lastReps: historyTop?.reps,
      );
    }).toList();
  }
}
