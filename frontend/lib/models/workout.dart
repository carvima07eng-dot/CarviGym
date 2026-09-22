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
  final List<WorkoutSet> sets;

  Workout({
    required this.id, required this.userId, this.startedAt, this.finishedAt,
    this.notes, this.isLive = false, this.durationMinutes,
    this.totalVolume = 0, this.sets = const [],
  });

  factory Workout.fromJson(Map<String, dynamic> json) => Workout(
    id: json['id'], userId: json['userId'],
    startedAt: json['startedAt'], finishedAt: json['finishedAt'],
    notes: json['notes'], isLive: json['isLive'] ?? false,
    durationMinutes: json['durationMinutes'],
    totalVolume: (json['totalVolume'] ?? 0).toDouble(),
    sets: (json['sets'] as List?)?.map((s) => WorkoutSet.fromJson(s)).toList() ?? [],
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

  WorkoutSummary({
    required this.id, this.startedAt, this.finishedAt,
    this.durationMinutes, this.totalVolume = 0,
    this.totalSets = 0, this.exerciseCount = 0,
  });

  factory WorkoutSummary.fromJson(Map<String, dynamic> json) => WorkoutSummary(
    id: json['id'], startedAt: json['startedAt'], finishedAt: json['finishedAt'],
    durationMinutes: json['durationMinutes'],
    totalVolume: (json['totalVolume'] ?? 0).toDouble(),
    totalSets: json['totalSets'] ?? 0, exerciseCount: json['exerciseCount'] ?? 0,
  );
}
