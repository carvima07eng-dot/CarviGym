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
    muscleGroup: json['muscleGroup'], currentRank: json['currentRank'],
    rankPoints: json['rankPoints'] ?? 0,
    best1RM: (json['best1RM'] ?? 0).toDouble(),
    totalVolume: (json['totalVolume'] ?? 0).toDouble(),
    nextRankPoints: json['nextRankPoints'],
    progressToNextRank: (json['progressToNextRank'] ?? 0).toDouble(),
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
    required this.position, required this.userId, required this.username,
    this.displayName, this.profileImageUrl, required this.currentRank,
    required this.rankPoints, required this.best1RM,
  });

  factory LeaderboardEntry.fromJson(Map<String, dynamic> json) => LeaderboardEntry(
    position: json['position'] ?? 0, userId: json['userId'],
    username: json['username'] ?? '', displayName: json['displayName'],
    profileImageUrl: json['profileImageUrl'],
    currentRank: json['currentRank'], rankPoints: json['rankPoints'] ?? 0,
    best1RM: (json['best1RM'] ?? 0).toDouble(),
  );
}
