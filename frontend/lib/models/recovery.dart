class MuscleRecovery {
  final String muscleGroup;
  /// 0 = just trained hard, 100 = fully fresh.
  final int recovery;
  /// FRESH, RECOVERING or FATIGUED.
  final String status;
  final int hoursUntilFresh;
  final int recentSets;
  final DateTime? lastTrainedAt;

  const MuscleRecovery({required this.muscleGroup, required this.recovery, required this.status,
    required this.hoursUntilFresh, required this.recentSets, this.lastTrainedAt});

  factory MuscleRecovery.fromJson(Map<String, dynamic> json) => MuscleRecovery(
    muscleGroup: json['muscleGroup'],
    recovery: json['recovery'] ?? 100,
    status: json['status'] ?? 'FRESH',
    hoursUntilFresh: json['hoursUntilFresh'] ?? 0,
    recentSets: json['recentSets'] ?? 0,
    lastTrainedAt: json['lastTrainedAt'] != null ? DateTime.tryParse(json['lastTrainedAt']) : null,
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

  const SuggestedExercise({required this.exerciseId, required this.name, required this.muscleGroup,
    required this.category, required this.sets, required this.reps, required this.restSeconds});

  factory SuggestedExercise.fromJson(Map<String, dynamic> json) => SuggestedExercise(
    exerciseId: json['exerciseId'],
    name: json['name'] ?? '',
    muscleGroup: json['muscleGroup'] ?? '',
    category: json['category'] ?? '',
    sets: json['sets'] ?? 3,
    reps: json['reps'] ?? 10,
    restSeconds: json['restSeconds'] ?? 90,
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

  const WorkoutSuggestion({required this.type, required this.title, required this.reason,
    required this.readiness, required this.muscles, required this.exercises});

  bool get isRest => type == 'REST';

  factory WorkoutSuggestion.fromJson(Map<String, dynamic> json) => WorkoutSuggestion(
    type: json['type'] ?? 'REST',
    title: json['title'] ?? '',
    reason: json['reason'] ?? '',
    readiness: json['readiness'] ?? 0,
    muscles: ((json['muscles'] ?? []) as List).cast<String>(),
    exercises: ((json['exercises'] ?? []) as List).map((e) => SuggestedExercise.fromJson(e)).toList(),
  );
}

class Recovery {
  final int overall;
  final List<MuscleRecovery> muscles;
  final WorkoutSuggestion? suggestion;

  const Recovery({required this.overall, required this.muscles, this.suggestion});

  Map<String, MuscleRecovery> get byMuscle => {for (final m in muscles) m.muscleGroup: m};

  factory Recovery.fromJson(Map<String, dynamic> json) => Recovery(
    overall: json['overall'] ?? 100,
    muscles: ((json['muscles'] ?? []) as List).map((e) => MuscleRecovery.fromJson(e)).toList(),
    suggestion: json['suggestion'] != null ? WorkoutSuggestion.fromJson(json['suggestion']) : null,
  );
}
