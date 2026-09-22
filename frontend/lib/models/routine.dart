class Routine {
  final int id;
  final int creatorId;
  final String creatorUsername;
  final String name;
  final String? description;
  final bool isPublic;
  final int timesImported;
  final String? createdAt;
  final List<RoutineExercise> exercises;

  Routine({
    required this.id, required this.creatorId, required this.creatorUsername,
    required this.name, this.description, this.isPublic = false,
    this.timesImported = 0, this.createdAt, this.exercises = const [],
  });

  factory Routine.fromJson(Map<String, dynamic> json) => Routine(
    id: json['id'], creatorId: json['creatorId'],
    creatorUsername: json['creatorUsername'] ?? '', name: json['name'],
    description: json['description'], isPublic: json['isPublic'] ?? false,
    timesImported: json['timesImported'] ?? 0, createdAt: json['createdAt'],
    exercises: (json['exercises'] as List?)
        ?.map((e) => RoutineExercise.fromJson(e)).toList() ?? [],
  );
}

class RoutineExercise {
  final int? id;
  final int exerciseId;
  final String exerciseName;
  final String muscleGroup;
  final int orderIndex;
  final int targetSets;
  final String targetReps;
  final double? targetWeight;
  final int restSeconds;
  final String? notes;

  RoutineExercise({
    this.id, required this.exerciseId, required this.exerciseName,
    required this.muscleGroup, required this.orderIndex,
    required this.targetSets, required this.targetReps,
    this.targetWeight, this.restSeconds = 90, this.notes,
  });

  factory RoutineExercise.fromJson(Map<String, dynamic> json) => RoutineExercise(
    id: json['id'], exerciseId: json['exerciseId'],
    exerciseName: json['exerciseName'] ?? '',
    muscleGroup: json['muscleGroup'] ?? '', orderIndex: json['orderIndex'] ?? 0,
    targetSets: json['targetSets'] ?? 3, targetReps: json['targetReps'] ?? '10',
    targetWeight: json['targetWeight']?.toDouble(),
    restSeconds: json['restSeconds'] ?? 90, notes: json['notes'],
  );
}
