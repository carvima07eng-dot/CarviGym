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
  final String name;
  final String description;
  final String category;
  final String iconUrl;
  final bool earned;
  final String? earnedAt;

  Badge({required this.id, required this.name, required this.description,
    required this.category, required this.iconUrl,
    this.earned = false, this.earnedAt});

  factory Badge.fromJson(Map<String, dynamic> json) => Badge(
    id: json['id'], name: json['name'], description: json['description'],
    category: json['category'] ?? '', iconUrl: json['iconUrl'] ?? '',
    earned: json['earned'] ?? false, earnedAt: json['earnedAt'],
  );
}

class Challenge {
  final int id;
  final String title;
  final String description;
  final String type;
  final String scope;
  final double targetValue;
  final String? startDate;
  final String? endDate;
  final bool isActive;
  final int participantCount;
  final bool joined;
  final double? currentProgress;

  Challenge({
    required this.id, required this.title, required this.description,
    required this.type, required this.scope, required this.targetValue,
    this.startDate, this.endDate, this.isActive = true,
    this.participantCount = 0, this.joined = false, this.currentProgress,
  });

  factory Challenge.fromJson(Map<String, dynamic> json) => Challenge(
    id: json['id'], title: json['title'], description: json['description'],
    type: json['type'] ?? '', scope: json['scope'] ?? '',
    targetValue: (json['targetValue'] ?? 0).toDouble(),
    startDate: json['startDate'], endDate: json['endDate'],
    isActive: json['isActive'] ?? true,
    participantCount: json['participantCount'] ?? 0,
    joined: json['joined'] ?? false,
    currentProgress: json['currentProgress']?.toDouble(),
  );
}

class WeeklySummary {
  final int workoutsThisWeek;
  final double volumeThisWeek;
  final double volumeLastWeek;
  final double volumeChange;
  final int currentStreak;
  final int badgesEarned;

  WeeklySummary({
    required this.workoutsThisWeek, required this.volumeThisWeek,
    required this.volumeLastWeek, required this.volumeChange,
    required this.currentStreak, required this.badgesEarned,
  });

  factory WeeklySummary.fromJson(Map<String, dynamic> json) => WeeklySummary(
    workoutsThisWeek: json['workoutsThisWeek'] ?? 0,
    volumeThisWeek: (json['volumeThisWeek'] ?? 0).toDouble(),
    volumeLastWeek: (json['volumeLastWeek'] ?? 0).toDouble(),
    volumeChange: (json['volumeChange'] ?? 0).toDouble(),
    currentStreak: json['currentStreak'] ?? 0,
    badgesEarned: json['badgesEarned'] ?? 0,
  );
}
