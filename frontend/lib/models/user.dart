class UserProfile {
  final int id;
  final String username;
  final String? displayName;
  final String? bio;
  final String? profileImageUrl;
  final bool isOnline;
  final String? lastSeen;
  final String createdAt;
  final int totalWorkouts;
  final int followersCount;
  final int followingCount;
  final bool followedByMe;
  final String? fitnessGoal;
  final String? experienceLevel;
  final int weeklyGoal;
  final bool onboardingCompleted;

  UserProfile({
    required this.id, required this.username,
    this.displayName, this.bio, this.profileImageUrl,
    this.isOnline = false, this.lastSeen, required this.createdAt,
    this.totalWorkouts = 0, this.followersCount = 0, this.followingCount = 0,
    this.followedByMe = false, this.fitnessGoal, this.experienceLevel,
    this.weeklyGoal = 3, this.onboardingCompleted = false,
  });

  String get name => (displayName != null && displayName!.isNotEmpty) ? displayName! : username;

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
    id: json['id'], username: json['username'],
    displayName: json['displayName'], bio: json['bio'],
    profileImageUrl: json['profileImageUrl'],
    isOnline: json['isOnline'] ?? false, lastSeen: json['lastSeen'],
    createdAt: json['createdAt'] ?? '',
    totalWorkouts: json['totalWorkouts'] ?? 0,
    followersCount: json['followersCount'] ?? 0,
    followingCount: json['followingCount'] ?? 0,
    followedByMe: json['followedByMe'] ?? false,
    fitnessGoal: json['fitnessGoal'],
    experienceLevel: json['experienceLevel'],
    weeklyGoal: json['weeklyGoal'] ?? 3,
    onboardingCompleted: json['onboardingCompleted'] ?? false,
  );
}

class UserSummary {
  final int id;
  final String username;
  final String? displayName;
  final String? profileImageUrl;

  UserSummary({required this.id, required this.username,
    this.displayName, this.profileImageUrl});

  factory UserSummary.fromJson(Map<String, dynamic> json) => UserSummary(
    id: json['id'], username: json['username'],
    displayName: json['displayName'], profileImageUrl: json['profileImageUrl'],
  );
}

class Friend {
  final int userId;
  final String username;
  final String? displayName;
  final String? profileImageUrl;
  final bool isOnline;

  Friend({required this.userId, required this.username,
    this.displayName, this.profileImageUrl, this.isOnline = false});

  factory Friend.fromJson(Map<String, dynamic> json) => Friend(
    userId: json['userId'], username: json['username'],
    displayName: json['displayName'], profileImageUrl: json['profileImageUrl'],
    isOnline: json['isOnline'] ?? false,
  );
}
