class WrappedRecord {
  final int exerciseId;
  final String exerciseName;
  final double oneRM;
  final double previous;
  const WrappedRecord(this.exerciseId, this.exerciseName, this.oneRM, this.previous);

  factory WrappedRecord.fromJson(Map<String, dynamic> json) => WrappedRecord(
    json['exerciseId'], json['exerciseName'] ?? '',
    ((json['oneRM'] ?? 0) as num).toDouble(), ((json['previous'] ?? 0) as num).toDouble());
}

class WrappedMuscle {
  final String muscleGroup;
  final int sets;
  const WrappedMuscle(this.muscleGroup, this.sets);

  factory WrappedMuscle.fromJson(Map<String, dynamic> json) =>
      WrappedMuscle(json['muscleGroup'] ?? '', json['sets'] ?? 0);
}

/// A month of training condensed into story-sized facts.
class Wrapped {
  final int year;
  final int month;
  final String monthLabel;
  final int workouts;
  final int activeDays;
  final int minutes;
  final double volume;
  final int sets;
  final int reps;
  final int longestWorkoutMinutes;
  final int previousWorkouts;
  final double previousVolume;
  final int? volumeChangePct;
  final int? topExerciseId;
  final String? topExercise;
  final int topExerciseSets;
  final double topExerciseVolume;
  final List<WrappedMuscle> topMuscles;
  final String? favoriteDay;
  final String? favoriteTime;
  final List<WrappedRecord> records;
  final int longestStreak;
  final int xpEarned;
  final int level;
  final int volumePercentile;
  final String archetype;
  final String archetypeDescription;

  const Wrapped({required this.year, required this.month, required this.monthLabel,
    required this.workouts, required this.activeDays, required this.minutes, required this.volume,
    required this.sets, required this.reps, required this.longestWorkoutMinutes,
    required this.previousWorkouts, required this.previousVolume, this.volumeChangePct,
    this.topExerciseId, this.topExercise, required this.topExerciseSets, required this.topExerciseVolume,
    required this.topMuscles, this.favoriteDay, this.favoriteTime, required this.records,
    required this.longestStreak, required this.xpEarned, required this.level,
    required this.volumePercentile, required this.archetype, required this.archetypeDescription});

  /// Just the month name, e.g. "octubre".
  String get monthName => monthLabel.split(' ').first;

  factory Wrapped.fromJson(Map<String, dynamic> json) => Wrapped(
    year: json['year'],
    month: json['month'],
    monthLabel: json['monthLabel'] ?? '',
    workouts: json['workouts'] ?? 0,
    activeDays: json['activeDays'] ?? 0,
    minutes: json['minutes'] ?? 0,
    volume: ((json['volume'] ?? 0) as num).toDouble(),
    sets: json['sets'] ?? 0,
    reps: json['reps'] ?? 0,
    longestWorkoutMinutes: json['longestWorkoutMinutes'] ?? 0,
    previousWorkouts: json['previousWorkouts'] ?? 0,
    previousVolume: ((json['previousVolume'] ?? 0) as num).toDouble(),
    volumeChangePct: json['volumeChangePct'],
    topExerciseId: json['topExerciseId'],
    topExercise: json['topExercise'],
    topExerciseSets: json['topExerciseSets'] ?? 0,
    topExerciseVolume: ((json['topExerciseVolume'] ?? 0) as num).toDouble(),
    topMuscles: ((json['topMuscles'] ?? []) as List).map((e) => WrappedMuscle.fromJson(e)).toList(),
    favoriteDay: json['favoriteDay'],
    favoriteTime: json['favoriteTime'],
    records: ((json['records'] ?? []) as List).map((e) => WrappedRecord.fromJson(e)).toList(),
    longestStreak: json['longestStreak'] ?? 0,
    xpEarned: ((json['xpEarned'] ?? 0) as num).toInt(),
    level: json['level'] ?? 1,
    volumePercentile: json['volumePercentile'] ?? 0,
    archetype: json['archetype'] ?? '',
    archetypeDescription: json['archetypeDescription'] ?? '',
  );
}
