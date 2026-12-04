class Streak {
  final int currentStreak;
  final int longestStreak;
  final double multiplier;
  final String? lastWorkoutDate;
  final bool frozenByWellness;

  Streak({
    required this.currentStreak,
    required this.longestStreak,
    required this.multiplier,
    this.lastWorkoutDate,
    this.frozenByWellness = false,
  });

  factory Streak.fromJson(Map<String, dynamic> json) => Streak(
        currentStreak: (json['currentStreak'] as num?)?.toInt() ?? 0,
        longestStreak: (json['longestStreak'] as num?)?.toInt() ?? 0,
        multiplier: (json['multiplier'] as num?)?.toDouble() ?? 1.0,
        lastWorkoutDate: json['lastWorkoutDate']?.toString(),
        frozenByWellness: json['frozenByWellness'] as bool? ?? false,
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

  Badge({
    required this.id,
    required this.code,
    required this.name,
    required this.description,
    required this.category,
    this.unlocked = false,
    this.unlockedAt,
  });

  factory Badge.fromJson(Map<String, dynamic> json) => Badge(
        id: (json['id'] as num?)?.toInt() ?? 0,
        code: json['code']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
        category: json['category']?.toString() ?? '',
        unlocked: json['unlocked'] as bool? ?? false,
        unlockedAt: json['unlockedAt']?.toString(),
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
  final int? organizationId;
  final String? organizationName;
  final String? teamMode;
  final double? targetValue;
  final int? rewardXp;
  final bool rewardClaimed;

  Challenge({
    required this.id,
    required this.title,
    required this.description,
    required this.type,
    required this.scope,
    this.targetMetric,
    this.targetMuscleGroup,
    this.targetExerciseName,
    this.startDate,
    this.endDate,
    this.participantCount = 0,
    this.joined = false,
    this.myProgress,
    this.organizationId,
    this.organizationName,
    this.teamMode,
    this.targetValue,
    this.rewardXp,
    this.rewardClaimed = false,
  });

  bool get isDepartmentTeamMode => teamMode?.toUpperCase() == 'DEPARTMENT';

  factory Challenge.fromJson(Map<String, dynamic> json) => Challenge(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: json['title']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
        type: json['type']?.toString() ?? '',
        scope: json['scope']?.toString() ?? '',
        targetMetric: json['targetMetric']?.toString(),
        targetMuscleGroup: json['targetMuscleGroup']?.toString(),
        targetExerciseName: json['targetExerciseName']?.toString(),
        startDate: json['startDate']?.toString(),
        endDate: json['endDate']?.toString(),
        participantCount: (json['participantCount'] as num?)?.toInt() ?? 0,
        joined: json['joined'] as bool? ?? false,
        myProgress: (json['myProgress'] as num?)?.toDouble(),
        organizationId: (json['organizationId'] as num?)?.toInt(),
        organizationName: json['organizationName']?.toString(),
        teamMode: json['teamMode']?.toString(),
        targetValue: (json['targetValue'] as num?)?.toDouble(),
        rewardXp: (json['rewardXp'] as num?)?.toInt(),
        rewardClaimed: json['rewardClaimed'] as bool? ?? false,
      );
}

class WeeklySummary {
  final int totalWorkouts;
  final double totalVolume;
  final List<String> newPRs;
  final double volumeChangePercent;
  final int currentStreak;

  WeeklySummary({
    required this.totalWorkouts,
    required this.totalVolume,
    this.newPRs = const [],
    required this.volumeChangePercent,
    required this.currentStreak,
  });

  factory WeeklySummary.fromJson(Map<String, dynamic> json) => WeeklySummary(
        totalWorkouts: (json['totalWorkouts'] as num?)?.toInt() ?? 0,
        totalVolume: (json['totalVolume'] as num?)?.toDouble() ?? 0.0,
        newPRs: (json['newPRs'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        volumeChangePercent: (json['volumeChangePercent'] as num?)?.toDouble() ?? 0.0,
        currentStreak: (json['currentStreak'] as num?)?.toInt() ?? 0,
      );
}
