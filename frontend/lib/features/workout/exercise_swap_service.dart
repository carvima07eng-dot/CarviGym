import '../../models/exercise.dart';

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

  const SwapCandidate({
    required this.exercise,
    required this.equipment,
    required this.suggestedWeight,
    required this.conversionNote,
  });
}

/// Smart exercise substitution & load converter for the "Máquina Ocupada" quick-swap flow.
class ExerciseSwapService {
  static EquipmentType inferEquipment(String exerciseName) {
    final n = exerciseName.toLowerCase();
    if (n.contains('mancuerna') ||
        n.contains('dumbbell') ||
        n.contains('arnold') ||
        n.contains('martillo') ||
        n.contains('hammer') ||
        n.contains('concentrad')) {
      return EquipmentType.dumbbell;
    }
    if (n.contains('polea') ||
        n.contains('cable') ||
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

  static double _roundToStep(double value, double step) =>
      ((value / step).round() * step).clamp(0.0, 500.0);

  static double? convertWeight(double? currentWeight, EquipmentType from, EquipmentType to) {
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

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  static List<SwapCandidate> findCandidates({
    required String currentName,
    required String currentMuscleGroup,
    required List<Exercise> catalog,
    required Set<int> excludeIds,
    double? currentWeight,
    int limit = 8,
  }) {
    final fromEq = inferEquipment(currentName);
    final sameMuscle = catalog
        .where((e) => e.muscleGroup == currentMuscleGroup && !excludeIds.contains(e.id))
        .toList();

    sameMuscle.sort((a, b) {
      final eqA = inferEquipment(a.name);
      final eqB = inferEquipment(b.name);
      // Prefer different equipment first (since the current station is occupied)
      final diffA = eqA != fromEq ? 0 : 1;
      final diffB = eqB != fromEq ? 0 : 1;
      if (diffA != diffB) return diffA.compareTo(diffB);
      final compA = a.category == 'COMPOUND' ? 0 : 1;
      final compB = b.category == 'COMPOUND' ? 0 : 1;
      if (compA != compB) return compA.compareTo(compB);
      return a.name.compareTo(b.name);
    });

    return sameMuscle.take(limit).map((e) {
      final toEq = inferEquipment(e.name);
      final converted = convertWeight(currentWeight, fromEq, toEq);
      String note;
      if (toEq == EquipmentType.bodyweight) {
        note = 'Sin carga externa · Peso corporal';
      } else if (converted != null && currentWeight != null && currentWeight > 0) {
        final unit = toEq == EquipmentType.dumbbell ? 'kg/mano' : 'kg';
        note = '${_fmt(currentWeight)} kg (${fromEq.label}) → ~${_fmt(converted)} $unit';
      } else {
        note = '${toEq.label} · Mismo grupo muscular';
      }
      return SwapCandidate(
        exercise: e,
        equipment: toEq,
        suggestedWeight: converted,
        conversionNote: note,
      );
    }).toList();
  }
}
