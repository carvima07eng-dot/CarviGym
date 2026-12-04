import 'workout_set.dart';

class Workout {
  final int id;
  final int userId;
  final String? startedAt;
  final String? finishedAt;
  final String? notes;
  final bool isLive;
  final int? durationMinutes;
  final double totalVolume;
  final int? routineId;
  final String? routineName;
  final List<WorkoutSet> sets;

  Workout({
    required this.id,
    required this.userId,
    this.startedAt,
    this.finishedAt,
    this.notes,
    this.isLive = false,
    this.durationMinutes,
    this.totalVolume = 0,
    this.routineId,
    this.routineName,
    this.sets = const [],
  });

  factory Workout.fromJson(Map<String, dynamic> json) => Workout(
        id: (json['id'] as num?)?.toInt() ?? 0,
        userId: (json['userId'] as num?)?.toInt() ?? 0,
        startedAt: json['startedAt']?.toString(),
        finishedAt: json['finishedAt']?.toString(),
        notes: json['notes']?.toString(),
        isLive: json['isLive'] as bool? ?? false,
        durationMinutes: (json['durationMinutes'] as num?)?.toInt(),
        totalVolume: (json['totalVolume'] as num?)?.toDouble() ?? 0.0,
        routineId: (json['routineId'] as num?)?.toInt(),
        routineName: json['routineName']?.toString(),
        sets: (json['sets'] as List?)
                ?.whereType<Map>()
                .map((s) => WorkoutSet.fromJson(Map<String, dynamic>.from(s)))
                .toList() ??
            const [],
      );
}

class WorkoutSummary {
  final int id;
  final String? startedAt;
  final String? finishedAt;
  final int? durationMinutes;
  final double totalVolume;
  final int totalSets;
  final int exerciseCount;
  final int? routineId;
  final String? routineName;

  WorkoutSummary({
    required this.id,
    this.startedAt,
    this.finishedAt,
    this.durationMinutes,
    this.totalVolume = 0,
    this.totalSets = 0,
    this.exerciseCount = 0,
    this.routineId,
    this.routineName,
  });

  factory WorkoutSummary.fromJson(Map<String, dynamic> json) => WorkoutSummary(
        id: (json['id'] as num?)?.toInt() ?? 0,
        startedAt: json['startedAt']?.toString(),
        finishedAt: json['finishedAt']?.toString(),
        durationMinutes: (json['durationMinutes'] as num?)?.toInt(),
        totalVolume: (json['totalVolume'] as num?)?.toDouble() ?? 0.0,
        totalSets: (json['totalSets'] as num?)?.toInt() ?? 0,
        exerciseCount: (json['exerciseCount'] as num?)?.toInt() ?? 0,
        routineId: (json['routineId'] as num?)?.toInt(),
        routineName: json['routineName']?.toString(),
      );
}
