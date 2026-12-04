class WrappedRecord {
  final int exerciseId;
  final String exerciseName;
  final double oneRM;
  final double previous;
  const WrappedRecord(this.exerciseId, this.exerciseName, this.oneRM, this.previous);

  factory WrappedRecord.fromJson(Map<String, dynamic> json) => WrappedRecord(
        (json['exerciseId'] as num?)?.toInt() ?? 0,
        json['exerciseName']?.toString() ?? '',
        (json['oneRM'] as num?)?.toDouble() ?? 0.0,
        (json['previous'] as num?)?.toDouble() ?? 0.0,
      );
}

class WrappedMuscle {
  final String muscleGroup;
  final int sets;
  const WrappedMuscle(this.muscleGroup, this.sets);

  factory WrappedMuscle.fromJson(Map<String, dynamic> json) => WrappedMuscle(
        json['muscleGroup']?.toString() ?? '',
        (json['sets'] as num?)?.toInt() ?? 0,
      );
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
        year: (json['year'] as num?)?.toInt() ?? DateTime.now().year,
        month: (json['month'] as num?)?.toInt() ?? DateTime.now().month,
        monthLabel: json['monthLabel']?.toString() ?? '',
        workouts: (json['workouts'] as num?)?.toInt() ?? 0,
        activeDays: (json['activeDays'] as num?)?.toInt() ?? 0,
        minutes: (json['minutes'] as num?)?.toInt() ?? 0,
        volume: (json['volume'] as num?)?.toDouble() ?? 0.0,
        sets: (json['sets'] as num?)?.toInt() ?? 0,
        reps: (json['reps'] as num?)?.toInt() ?? 0,
        longestWorkoutMinutes: (json['longestWorkoutMinutes'] as num?)?.toInt() ?? 0,
        previousWorkouts: (json['previousWorkouts'] as num?)?.toInt() ?? 0,
        previousVolume: (json['previousVolume'] as num?)?.toDouble() ?? 0.0,
        volumeChangePct: (json['volumeChangePct'] as num?)?.toInt(),
        topExerciseId: (json['topExerciseId'] as num?)?.toInt(),
        topExercise: json['topExercise']?.toString(),
        topExerciseSets: (json['topExerciseSets'] as num?)?.toInt() ?? 0,
        topExerciseVolume: (json['topExerciseVolume'] as num?)?.toDouble() ?? 0.0,
        topMuscles: ((json['topMuscles'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => WrappedMuscle.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        favoriteDay: json['favoriteDay']?.toString(),
        favoriteTime: json['favoriteTime']?.toString(),
        records: ((json['records'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => WrappedRecord.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        longestStreak: (json['longestStreak'] as num?)?.toInt() ?? 0,
        xpEarned: (json['xpEarned'] as num?)?.toInt() ?? 0,
        level: (json['level'] as num?)?.toInt() ?? 1,
        volumePercentile: (json['volumePercentile'] as num?)?.toInt() ?? 0,
        archetype: json['archetype']?.toString() ?? '',
        archetypeDescription: json['archetypeDescription']?.toString() ?? '',
      );
}
