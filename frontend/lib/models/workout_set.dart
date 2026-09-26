class WorkoutSet {
  final int id;
  final int exerciseId;
  final String exerciseName;
  final String muscleGroup;
  final int setNumber;
  final double weight;
  final int reps;
  final double? rpe;
  final double? estimated1RM;
  final String? completedAt;

  WorkoutSet({
    required this.id, required this.exerciseId, required this.exerciseName,
    this.muscleGroup = '', required this.setNumber, required this.weight, required this.reps,
    this.rpe, this.estimated1RM, this.completedAt,
  });

  factory WorkoutSet.fromJson(Map<String, dynamic> json) => WorkoutSet(
    id: json['id'], exerciseId: json['exerciseId'],
    exerciseName: json['exerciseName'] ?? '', muscleGroup: json['muscleGroup'] ?? '',
    setNumber: json['setNumber'],
    weight: (json['weight'] ?? 0).toDouble(), reps: json['reps'],
    rpe: json['rpe']?.toDouble(), estimated1RM: json['estimated1RM']?.toDouble(),
    completedAt: json['completedAt'],
  );
}

class WorkoutSetRequest {
  final int exerciseId;
  final double weight;
  final int reps;
  final int? rpe;

  WorkoutSetRequest({required this.exerciseId, required this.weight,
    required this.reps, this.rpe});

  Map<String, dynamic> toJson() => {
    'exerciseId': exerciseId, 'weight': weight, 'reps': reps,
    if (rpe != null) 'rpe': rpe,
  };
}
