class MuscleRecovery {
  final String muscleGroup;

  /// 0 = just trained hard, 100 = fully fresh.
  final int recovery;

  /// FRESH, RECOVERING or FATIGUED.
  final String status;
  final int hoursUntilFresh;
  final int? hoursUntilFull;
  final String? readyAtIso;
  final int recentSets;
  final DateTime? lastTrainedAt;

  const MuscleRecovery({
    required this.muscleGroup,
    required this.recovery,
    required this.status,
    required this.hoursUntilFresh,
    this.hoursUntilFull,
    this.readyAtIso,
    required this.recentSets,
    this.lastTrainedAt,
  });

  int get effectiveHoursUntilFull => hoursUntilFull ?? hoursUntilFresh;
  DateTime? get parsedReadyAt =>
      readyAtIso != null ? DateTime.tryParse(readyAtIso!) : null;

  factory MuscleRecovery.fromJson(Map<String, dynamic> json) => MuscleRecovery(
        muscleGroup: json['muscleGroup']?.toString() ?? '',
        recovery: (json['recovery'] as num?)?.toInt() ?? 100,
        status: json['status']?.toString() ?? 'FRESH',
        hoursUntilFresh: (json['hoursUntilFresh'] as num?)?.toInt() ?? 0,
        hoursUntilFull: (json['hoursUntilFull'] as num?)?.toInt(),
        readyAtIso: json['readyAtIso']?.toString(),
        recentSets: (json['recentSets'] as num?)?.toInt() ?? 0,
        lastTrainedAt: json['lastTrainedAt'] != null
            ? DateTime.tryParse(json['lastTrainedAt'].toString())
            : null,
      );
}

class RecoverySummary {
  final int readyMuscles;
  final int recoveringSoonMuscles;
  final int fatiguedMuscles;

  const RecoverySummary({
    this.readyMuscles = 0,
    this.recoveringSoonMuscles = 0,
    this.fatiguedMuscles = 0,
  });

  factory RecoverySummary.fromJson(Map<String, dynamic> json) => RecoverySummary(
        readyMuscles: (json['readyMuscles'] as num?)?.toInt() ?? 0,
        recoveringSoonMuscles: (json['recoveringSoonMuscles'] as num?)?.toInt() ?? 0,
        fatiguedMuscles: (json['fatiguedMuscles'] as num?)?.toInt() ?? 0,
      );
}

class SuggestedExercise {
  final int exerciseId;
  final String name;
  final String muscleGroup;
  final String category;
  final int sets;
  final int reps;
  final int restSeconds;

  const SuggestedExercise({
    required this.exerciseId,
    required this.name,
    required this.muscleGroup,
    required this.category,
    required this.sets,
    required this.reps,
    required this.restSeconds,
  });

  factory SuggestedExercise.fromJson(Map<String, dynamic> json) => SuggestedExercise(
        exerciseId: (json['exerciseId'] as num?)?.toInt() ?? 0,
        name: json['name']?.toString() ?? '',
        muscleGroup: json['muscleGroup']?.toString() ?? '',
        category: json['category']?.toString() ?? '',
        sets: (json['sets'] as num?)?.toInt() ?? 3,
        reps: (json['reps'] as num?)?.toInt() ?? 10,
        restSeconds: (json['restSeconds'] as num?)?.toInt() ?? 90,
      );
}

class WorkoutSuggestion {
  /// PUSH, PULL, LEGS, ARMS_CORE or REST.
  final String type;
  final String title;
  final String reason;
  final int readiness;
  final List<String> muscles;
  final List<SuggestedExercise> exercises;

  const WorkoutSuggestion({
    required this.type,
    required this.title,
    required this.reason,
    required this.readiness,
    required this.muscles,
    required this.exercises,
  });

  bool get isRest => type == 'REST';

  factory WorkoutSuggestion.fromJson(Map<String, dynamic> json) => WorkoutSuggestion(
        type: json['type']?.toString() ?? 'REST',
        title: json['title']?.toString() ?? '',
        reason: json['reason']?.toString() ?? '',
        readiness: (json['readiness'] as num?)?.toInt() ?? 0,
        muscles: (json['muscles'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        exercises: (json['exercises'] as List?)
                ?.whereType<Map>()
                .map((e) => SuggestedExercise.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
      );
}

class BiomechanicsReport {
  final int pushSets;
  final int pullSets;
  final double pushPullRatio;
  final int upperSets;
  final int lowerSets;
  final double upperLowerRatio;
  final int setsLast7Days;
  final int balanceScore;
  final List<String> alerts;
  final bool deloadRecommended;
  final bool deloadShieldActive;
  final String? deloadShieldUntil;
  final int deloadCooldownDays;

  const BiomechanicsReport({
    required this.pushSets,
    required this.pullSets,
    required this.pushPullRatio,
    required this.upperSets,
    required this.lowerSets,
    required this.upperLowerRatio,
    required this.setsLast7Days,
    required this.balanceScore,
    this.alerts = const [],
    this.deloadRecommended = false,
    this.deloadShieldActive = false,
    this.deloadShieldUntil,
    this.deloadCooldownDays = 0,
  });

  factory BiomechanicsReport.fromJson(Map<String, dynamic> json) => BiomechanicsReport(
        pushSets: (json['pushSets'] as num?)?.toInt() ?? 0,
        pullSets: (json['pullSets'] as num?)?.toInt() ?? 0,
        pushPullRatio: (json['pushPullRatio'] as num?)?.toDouble() ?? 1.0,
        upperSets: (json['upperSets'] as num?)?.toInt() ?? 0,
        lowerSets: (json['lowerSets'] as num?)?.toInt() ?? 0,
        upperLowerRatio: (json['upperLowerRatio'] as num?)?.toDouble() ?? 1.0,
        setsLast7Days: (json['setsLast7Days'] as num?)?.toInt() ?? 0,
        balanceScore: (json['balanceScore'] as num?)?.toInt() ?? 100,
        alerts: (json['alerts'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        deloadRecommended: json['deloadRecommended'] as bool? ?? false,
        deloadShieldActive: json['deloadShieldActive'] as bool? ?? false,
        deloadShieldUntil: json['deloadShieldUntil']?.toString(),
        deloadCooldownDays: (json['deloadCooldownDays'] as num?)?.toInt() ?? 0,
      );
}

class Recovery {
  final int overall;
  final RecoverySummary? readinessSummary;
  final List<MuscleRecovery> muscles;
  final WorkoutSuggestion? suggestion;
  final BiomechanicsReport? biomechanics;

  const Recovery({
    required this.overall,
    this.readinessSummary,
    required this.muscles,
    this.suggestion,
    this.biomechanics,
  });

  Map<String, MuscleRecovery> get byMuscle => {for (final m in muscles) m.muscleGroup: m};

  factory Recovery.fromJson(Map<String, dynamic> json) => Recovery(
        overall: (json['overall'] as num?)?.toInt() ?? 100,
        readinessSummary: json['readinessSummary'] is Map
            ? RecoverySummary.fromJson(Map<String, dynamic>.from(json['readinessSummary'] as Map))
            : null,
        muscles: (json['muscles'] as List?)
                ?.whereType<Map>()
                .map((e) => MuscleRecovery.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
        suggestion: json['suggestion'] is Map
            ? WorkoutSuggestion.fromJson(Map<String, dynamic>.from(json['suggestion'] as Map))
            : null,
        biomechanics: json['biomechanics'] is Map
            ? BiomechanicsReport.fromJson(Map<String, dynamic>.from(json['biomechanics'] as Map))
            : null,
      );
}
