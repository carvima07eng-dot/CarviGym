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
  final int workingSetsCount;
  final int warmupSetsCount;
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
    int? workingSetsCount,
    int? warmupSetsCount,
    this.routineId,
    this.routineName,
    this.sets = const [],
  })  : workingSetsCount =
            workingSetsCount ?? sets.where((s) => s.isWorking).length,
        warmupSetsCount =
            warmupSetsCount ?? sets.where((s) => !s.isWorking).length;

  factory Workout.fromJson(Map<String, dynamic> json) {
    final parsedSets = (json['sets'] as List?)
            ?.whereType<Map>()
            .map((s) => WorkoutSet.fromJson(Map<String, dynamic>.from(s)))
            .toList() ??
        const <WorkoutSet>[];
    return Workout(
      id: (json['id'] as num?)?.toInt() ?? 0,
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      startedAt: json['startedAt']?.toString(),
      finishedAt: json['finishedAt']?.toString(),
      notes: json['notes']?.toString(),
      isLive: json['isLive'] as bool? ?? false,
      durationMinutes: (json['durationMinutes'] as num?)?.toInt(),
      totalVolume: (json['totalVolume'] as num?)?.toDouble() ?? 0.0,
      workingSetsCount: (json['workingSetsCount'] as num?)?.toInt(),
      warmupSetsCount: (json['warmupSetsCount'] as num?)?.toInt(),
      routineId: (json['routineId'] as num?)?.toInt(),
      routineName: json['routineName']?.toString(),
      sets: parsedSets,
    );
  }
}

class WorkoutSummary {
  final int id;
  final String? startedAt;
  final String? finishedAt;
  final int? durationMinutes;
  final double totalVolume;
  final int totalSets;
  final int workingSetsCount;
  final int warmupSetsCount;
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
    int? workingSetsCount,
    this.warmupSetsCount = 0,
    this.exerciseCount = 0,
    this.routineId,
    this.routineName,
  }) : workingSetsCount = workingSetsCount ?? (totalSets - warmupSetsCount).clamp(0, totalSets);

  factory WorkoutSummary.fromJson(Map<String, dynamic> json) {
    final total = (json['totalSets'] as num?)?.toInt() ?? 0;
    final warmup = (json['warmupSetsCount'] as num?)?.toInt() ?? 0;
    final working = (json['workingSetsCount'] as num?)?.toInt();
    return WorkoutSummary(
      id: (json['id'] as num?)?.toInt() ?? 0,
      startedAt: json['startedAt']?.toString(),
      finishedAt: json['finishedAt']?.toString(),
      durationMinutes: (json['durationMinutes'] as num?)?.toInt(),
      totalVolume: (json['totalVolume'] as num?)?.toDouble() ?? 0.0,
      totalSets: total,
      workingSetsCount: working,
      warmupSetsCount: warmup,
      exerciseCount: (json['exerciseCount'] as num?)?.toInt() ?? 0,
      routineId: (json['routineId'] as num?)?.toInt(),
      routineName: json['routineName']?.toString(),
    );
  }
}

/// Single set recorded inside an [ExerciseSessionHistory] snapshot.
///
/// Mirrors backend `ExerciseSessionSetDTO`.
class ExerciseSessionSet {
  final int id;
  final int setNumber;
  final double weight;
  final int reps;
  final double? rpe;
  final SetType setType;
  final double? estimated1RM;
  final String? supersetGroup;
  final String? notes;
  final bool verified;
  final int? formScore;

  const ExerciseSessionSet({
    required this.id,
    required this.setNumber,
    required this.weight,
    required this.reps,
    this.rpe,
    this.setType = SetType.normal,
    this.estimated1RM,
    this.supersetGroup,
    this.notes,
    this.verified = false,
    this.formScore,
  });

  bool get isWorking => setType != SetType.warmup;

  factory ExerciseSessionSet.fromJson(Map<String, dynamic> json) =>
      ExerciseSessionSet(
        id: (json['id'] as num?)?.toInt() ?? 0,
        setNumber: (json['setNumber'] as num?)?.toInt() ?? 0,
        weight: (json['weight'] as num?)?.toDouble() ?? 0.0,
        reps: (json['reps'] as num?)?.toInt() ?? 0,
        rpe: (json['rpe'] as num?)?.toDouble(),
        setType: SetType.parse(json['setType']),
        estimated1RM: (json['estimated1RM'] as num?)?.toDouble(),
        supersetGroup: json['supersetGroup']?.toString(),
        notes: json['notes']?.toString(),
        verified: json['verified'] as bool? ?? false,
        formScore: (json['formScore'] as num?)?.toInt(),
      );
}

/// Lifetime records for one exercise, attached to its most recent session.
class ExerciseRecords {
  final int ghostWorkoutId;
  final DateTime? ghostDate;
  final double ghostVolume;
  final double ghostBest1RM;
  final double best1RM;

  ExerciseRecords.fromJson(Map<String, dynamic> json)
      : ghostWorkoutId = (json['ghostWorkoutId'] as num).toInt(),
        ghostDate = DateTime.tryParse(json['ghostDate'].toString()),
        ghostVolume = (json['ghostVolume'] as num).toDouble(),
        ghostBest1RM = (json['ghostBest1RM'] as num?)?.toDouble() ?? 0,
        best1RM = (json['best1RM'] as num?)?.toDouble() ?? 0;
}

/// One historical workout session for a specific exercise (last N sessions).
class ExerciseSessionHistory {
  final ExerciseRecords? records;
  final int workoutId;
  final DateTime? date;
  final String? workoutNotes;
  final double? bestWorking1RM;
  final double workingVolume;
  final List<ExerciseSessionSet> sets;

  const ExerciseSessionHistory({
    this.records,
    required this.workoutId,
    this.date,
    this.workoutNotes,
    this.bestWorking1RM,
    this.workingVolume = 0.0,
    this.sets = const [],
  });

  List<ExerciseSessionSet> get workingSets =>
      sets.where((s) => s.isWorking).toList();

  ExerciseSessionSet? get topWorkingSet {
    final w = workingSets;
    if (w.isEmpty) return null;
    return w.reduce((a, b) {
      if (a.weight != b.weight) return a.weight > b.weight ? a : b;
      return a.reps >= b.reps ? a : b;
    });
  }

  factory ExerciseSessionHistory.fromJson(Map<String, dynamic> json) =>
      ExerciseSessionHistory(
        records: json['records'] is Map
            ? ExerciseRecords.fromJson(Map<String, dynamic>.from(json['records']))
            : null,
        workoutId: (json['workoutId'] as num?)?.toInt() ?? 0,
        date: json['date'] != null
            ? DateTime.tryParse(json['date'].toString())
            : null,
        workoutNotes: json['workoutNotes']?.toString(),
        bestWorking1RM: (json['bestWorking1RM'] as num?)?.toDouble(),
        workingVolume: (json['workingVolume'] as num?)?.toDouble() ?? 0.0,
        sets: (json['sets'] as List?)
                ?.whereType<Map>()
                .map((s) =>
                    ExerciseSessionSet.fromJson(Map<String, dynamic>.from(s)))
                .toList() ??
            const [],
      );
}
