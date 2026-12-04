class NutritionEntry {
  final int id;
  final String logDate;
  final String mealType;
  final String name;
  final int calories;
  final int proteinG;
  final int carbsG;
  final int fatG;
  final DateTime? createdAt;

  const NutritionEntry({
    required this.id,
    required this.logDate,
    required this.mealType,
    required this.name,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    this.createdAt,
  });

  factory NutritionEntry.fromJson(Map<String, dynamic> j) => NutritionEntry(
        id: (j['id'] as num?)?.toInt() ?? 0,
        logDate: j['logDate']?.toString() ?? '',
        mealType: j['mealType']?.toString() ?? 'LUNCH',
        name: j['name']?.toString() ?? '',
        calories: (j['calories'] as num?)?.toInt() ?? 0,
        proteinG: (j['proteinG'] as num?)?.toInt() ?? 0,
        carbsG: (j['carbsG'] as num?)?.toInt() ?? 0,
        fatG: (j['fatG'] as num?)?.toInt() ?? 0,
        createdAt: j['createdAt'] != null
            ? DateTime.tryParse(j['createdAt'].toString())
            : null,
      );
}

class DailyWellness {
  final String date;
  final int caloriesConsumed;
  final int caloriesTarget;
  final int proteinG;
  final int proteinTargetG;
  final int carbsG;
  final int carbsTargetG;
  final int fatG;
  final int fatTargetG;
  final int waterMl;
  final int waterTargetMl;
  final double sleepHours;
  final int energyLevel;
  final int stressLevel;
  final int? sorenessLevel;
  final bool wellbeingCheckInLogged;
  final double? bodyWeightKg;
  final int steps;
  final String? notes;
  final int readinessScore;
  final String readinessLabel;
  final int wellnessXpEarnedToday;

  const DailyWellness({
    required this.date,
    required this.caloriesConsumed,
    required this.caloriesTarget,
    required this.proteinG,
    required this.proteinTargetG,
    required this.carbsG,
    required this.carbsTargetG,
    required this.fatG,
    required this.fatTargetG,
    required this.waterMl,
    required this.waterTargetMl,
    required this.sleepHours,
    required this.energyLevel,
    required this.stressLevel,
    this.sorenessLevel,
    this.wellbeingCheckInLogged = false,
    this.bodyWeightKg,
    required this.steps,
    this.notes,
    required this.readinessScore,
    required this.readinessLabel,
    this.wellnessXpEarnedToday = 0,
  });

  double get caloriesProgress =>
      caloriesTarget <= 0 ? 0 : (caloriesConsumed / caloriesTarget).clamp(0.0, 1.0);
  double get proteinProgress =>
      proteinTargetG <= 0 ? 0 : (proteinG / proteinTargetG).clamp(0.0, 1.0);
  double get carbsProgress =>
      carbsTargetG <= 0 ? 0 : (carbsG / carbsTargetG).clamp(0.0, 1.0);
  double get fatProgress =>
      fatTargetG <= 0 ? 0 : (fatG / fatTargetG).clamp(0.0, 1.0);
  double get waterProgress =>
      waterTargetMl <= 0 ? 0 : (waterMl / waterTargetMl).clamp(0.0, 1.0);

  factory DailyWellness.fromJson(Map<String, dynamic> j) => DailyWellness(
        date: j['date']?.toString() ?? '',
        caloriesConsumed: (j['caloriesConsumed'] as num?)?.toInt() ?? 0,
        caloriesTarget: (j['caloriesTarget'] as num?)?.toInt() ?? 2300,
        proteinG: (j['proteinG'] as num?)?.toInt() ?? 0,
        proteinTargetG: (j['proteinTargetG'] as num?)?.toInt() ?? 155,
        carbsG: (j['carbsG'] as num?)?.toInt() ?? 0,
        carbsTargetG: (j['carbsTargetG'] as num?)?.toInt() ?? 240,
        fatG: (j['fatG'] as num?)?.toInt() ?? 0,
        fatTargetG: (j['fatTargetG'] as num?)?.toInt() ?? 70,
        waterMl: (j['waterMl'] as num?)?.toInt() ?? 0,
        waterTargetMl: (j['waterTargetMl'] as num?)?.toInt() ?? 2800,
        sleepHours: (j['sleepHours'] as num?)?.toDouble() ?? 0.0,
        energyLevel: (j['energyLevel'] as num?)?.toInt() ?? 3,
        stressLevel: (j['stressLevel'] as num?)?.toInt() ?? 2,
        sorenessLevel: (j['sorenessLevel'] as num?)?.toInt(),
        wellbeingCheckInLogged: j['wellbeingCheckInLogged'] as bool? ?? false,
        bodyWeightKg: (j['bodyWeightKg'] as num?)?.toDouble(),
        steps: (j['steps'] as num?)?.toInt() ?? 0,
        notes: j['notes']?.toString(),
        readinessScore: (j['readinessScore'] as num?)?.toInt() ?? 70,
        readinessLabel: j['readinessLabel']?.toString() ?? '',
        wellnessXpEarnedToday: (j['wellnessXpEarnedToday'] as num?)?.toInt() ?? 0,
      );
}

class WellnessOverview {
  final DailyWellness today;
  final List<NutritionEntry> meals;
  final List<DailyWellness> recentDays;
  final String coachInsight;

  const WellnessOverview({
    required this.today,
    required this.meals,
    required this.recentDays,
    required this.coachInsight,
  });

  factory WellnessOverview.fromJson(Map<String, dynamic> j) => WellnessOverview(
        today: DailyWellness.fromJson(
          j['today'] is Map ? Map<String, dynamic>.from(j['today'] as Map) : const {},
        ),
        meals: ((j['meals'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => NutritionEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        recentDays: ((j['recentDays'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => DailyWellness.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        coachInsight: j['coachInsight']?.toString() ?? '',
      );
}
