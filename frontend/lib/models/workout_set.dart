class WorkoutSet {
  final int id;
  final int exerciseId;
  final String exerciseName;
  final String muscleGroup;
  final int setNumber;
  final double weight;
  final int reps;
  final int? rpe;
  final double? estimated1RM;
  final int? formScore;
  final bool verified;
  final double? avgVelocity;
  final String? formFeedback;
  final String? completedAt;

  WorkoutSet({
    required this.id,
    required this.exerciseId,
    required this.exerciseName,
    this.muscleGroup = '',
    required this.setNumber,
    required this.weight,
    required this.reps,
    this.rpe,
    this.estimated1RM,
    this.formScore,
    this.verified = false,
    this.avgVelocity,
    this.formFeedback,
    this.completedAt,
  });

  factory WorkoutSet.fromJson(Map<String, dynamic> json) => WorkoutSet(
        id: (json['id'] as num?)?.toInt() ?? 0,
        exerciseId: (json['exerciseId'] as num?)?.toInt() ?? 0,
        exerciseName: json['exerciseName']?.toString() ?? '',
        muscleGroup: json['muscleGroup']?.toString() ?? '',
        setNumber: (json['setNumber'] as num?)?.toInt() ?? 0,
        weight: (json['weight'] as num?)?.toDouble() ?? 0.0,
        reps: (json['reps'] as num?)?.toInt() ?? 0,
        rpe: (json['rpe'] as num?)?.round(),
        estimated1RM: (json['estimated1RM'] as num?)?.toDouble(),
        formScore: (json['formScore'] as num?)?.toInt(),
        verified: json['verified'] as bool? ?? false,
        avgVelocity: (json['avgVelocity'] as num?)?.toDouble(),
        formFeedback: json['formFeedback']?.toString(),
        completedAt: json['completedAt']?.toString(),
      );
}

class WorkoutSetRequest {
  final int exerciseId;
  final double weight;
  final int reps;
  final int? rpe;
  final int? formScore;
  final double? avgVelocity;
  final String? formFeedback;

  WorkoutSetRequest({
    required this.exerciseId,
    required this.weight,
    required this.reps,
    this.rpe,
    this.formScore,
    this.avgVelocity,
    this.formFeedback,
  });

  Map<String, dynamic> toJson() => {
        'exerciseId': exerciseId,
        'weight': weight,
        'reps': reps,
        if (rpe != null) 'rpe': rpe,
        if (formScore != null) 'formScore': formScore,
        if (avgVelocity != null) 'avgVelocity': avgVelocity,
        if (formFeedback != null && formFeedback!.isNotEmpty) 'formFeedback': formFeedback,
      };
}
