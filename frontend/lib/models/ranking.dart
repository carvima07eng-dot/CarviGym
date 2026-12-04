class UserRank {
  final String muscleGroup;
  final String currentRank;
  final int rankPoints;
  final double best1RM;
  final double totalVolume;
  final int? nextRankPoints;
  final double progressToNextRank;

  UserRank({
    required this.muscleGroup, required this.currentRank, required this.rankPoints,
    required this.best1RM, required this.totalVolume, this.nextRankPoints,
    this.progressToNextRank = 0,
  });

  factory UserRank.fromJson(Map<String, dynamic> json) => UserRank(
        muscleGroup: json['muscleGroup']?.toString() ?? '',
        currentRank: json['currentRank']?.toString() ?? 'UNRANKED',
        rankPoints: (json['rankPoints'] as num?)?.toInt() ?? 0,
        best1RM: (json['best1RM'] as num?)?.toDouble() ?? 0.0,
        totalVolume: (json['totalVolume'] as num?)?.toDouble() ?? 0.0,
        nextRankPoints: (json['nextRankPoints'] as num?)?.toInt(),
        progressToNextRank: (json['progressToNextRank'] as num?)?.toDouble() ?? 0.0,
      );
}

class LeaderboardEntry {
  final int position;
  final int userId;
  final String username;
  final String? displayName;
  final String? profileImageUrl;
  final String currentRank;
  final int rankPoints;
  final double best1RM;

  LeaderboardEntry({
    required this.position,
    required this.userId,
    required this.username,
    this.displayName,
    this.profileImageUrl,
    required this.currentRank,
    required this.rankPoints,
    required this.best1RM,
  });

  String get name => (displayName != null && displayName!.trim().isNotEmpty) ? displayName! : username;

  factory LeaderboardEntry.fromJson(Map<String, dynamic> json) => LeaderboardEntry(
        position: (json['position'] as num?)?.toInt() ?? 0,
        userId: (json['userId'] as num?)?.toInt() ?? 0,
        username: json['username']?.toString() ?? '',
        displayName: json['displayName']?.toString(),
        profileImageUrl: json['profileImageUrl']?.toString(),
        currentRank: json['currentRank']?.toString() ?? 'UNRANKED',
        rankPoints: (json['rankPoints'] as num?)?.toInt() ?? 0,
        best1RM: (json['best1RM'] as num?)?.toDouble() ?? 0.0,
      );
}
