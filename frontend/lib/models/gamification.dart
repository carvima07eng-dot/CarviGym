class Streak {
  final int currentStreak;
  final int longestStreak;
  final double multiplier;
  final String? lastWorkoutDate;

  Streak({required this.currentStreak, required this.longestStreak,
    required this.multiplier, this.lastWorkoutDate});

  factory Streak.fromJson(Map<String, dynamic> json) => Streak(
    currentStreak: json['currentStreak'] ?? 0,
    longestStreak: json['longestStreak'] ?? 0,
    multiplier: (json['multiplier'] ?? 1.0).toDouble(),
    lastWorkoutDate: json['lastWorkoutDate'],
  );
}

class Badge {
  final int id;
  final String code;
  final String name;
  final String description;
  final String category;
  final bool unlocked;
  final String? unlockedAt;

  Badge({required this.id, required this.code, required this.name,
    required this.description, required this.category,
    this.unlocked = false, this.unlockedAt});

  factory Badge.fromJson(Map<String, dynamic> json) => Badge(
    id: json['id'], code: json['code'] ?? '', name: json['name'],
    description: json['description'] ?? '', category: json['category'] ?? '',
    unlocked: json['unlocked'] ?? false, unlockedAt: json['unlockedAt'],
  );
}

class Challenge {
  final int id;
  final String title;
  final String description;
  final String type;
  final String scope;
  final String? targetMetric;
  final String? targetMuscleGroup;
  final String? targetExerciseName;
  final String? startDate;
  final String? endDate;
  final int participantCount;
  final bool joined;
  final double? myProgress;

  Challenge({
    required this.id, required this.title, required this.description,
    required this.type, required this.scope, this.targetMetric,
    this.targetMuscleGroup, this.targetExerciseName,
    this.startDate, this.endDate, this.participantCount = 0,
    this.joined = false, this.myProgress,
  });

  factory Challenge.fromJson(Map<String, dynamic> json) => Challenge(
    id: json['id'], title: json['title'], description: json['description'] ?? '',
    type: json['type'] ?? '', scope: json['scope'] ?? '',
    targetMetric: json['targetMetric'],
    targetMuscleGroup: json['targetMuscleGroup'],
    targetExerciseName: json['targetExerciseName'],
    startDate: json['startDate'], endDate: json['endDate'],
    participantCount: json['participantCount'] ?? 0,
    joined: json['joined'] ?? false,
    myProgress: (json['myProgress'] as num?)?.toDouble(),
  );
}

class WeeklySummary {
  final int totalWorkouts;
  final double totalVolume;
  final List<String> newPRs;
  final double volumeChangePercent;
  final int currentStreak;

  WeeklySummary({
    required this.totalWorkouts, required this.totalVolume,
    this.newPRs = const [], required this.volumeChangePercent,
    required this.currentStreak,
  });

  factory WeeklySummary.fromJson(Map<String, dynamic> json) => WeeklySummary(
    totalWorkouts: json['totalWorkouts'] ?? 0,
    totalVolume: (json['totalVolume'] ?? 0).toDouble(),
    newPRs: (json['newPRs'] as List?)?.map((e) => e.toString()).toList() ?? [],
    volumeChangePercent: (json['volumeChangePercent'] ?? 0).toDouble(),
    currentStreak: json['currentStreak'] ?? 0,
  );
}
