class UserMuscleRank {
  final int id;
  final int userId;
  final String username;
  final String muscleGroup;
  final String currentRank;
  final int rankPoints;
  final double best1RM;
  final double totalVolume;

  UserMuscleRank({
    required this.id, required this.userId, required this.username,
    required this.muscleGroup, required this.currentRank,
    required this.rankPoints, required this.best1RM, required this.totalVolume,
  });

  factory UserMuscleRank.fromJson(Map<String, dynamic> json) => UserMuscleRank(
    id: json['id'] ?? 0, userId: json['userId'],
    username: json['username'] ?? '',
    muscleGroup: json['muscleGroup'], currentRank: json['currentRank'],
    rankPoints: json['rankPoints'] ?? 0,
    best1RM: (json['best1RM'] ?? 0).toDouble(),
    totalVolume: (json['totalVolume'] ?? 0).toDouble(),
  );
}
