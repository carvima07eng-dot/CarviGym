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
  final String? deloadShieldUntil;
  final String profileVisibility;
  final String allowDmsFrom;
  final String avatarMorphology;

  UserProfile({
    required this.id,
    required this.username,
    this.displayName,
    this.bio,
    this.profileImageUrl,
    this.isOnline = false,
    this.lastSeen,
    required this.createdAt,
    this.totalWorkouts = 0,
    this.followersCount = 0,
    this.followingCount = 0,
    this.followedByMe = false,
    this.fitnessGoal,
    this.experienceLevel,
    this.weeklyGoal = 3,
    this.onboardingCompleted = false,
    this.deloadShieldUntil,
    this.profileVisibility = 'PUBLIC',
    this.allowDmsFrom = 'EVERYONE',
    this.avatarMorphology = 'ATHLETIC',
  });

  String get name => (displayName != null && displayName!.isNotEmpty) ? displayName! : username;

  static String _stringOrDefault(dynamic value, String fallback) {
    final s = value?.toString().trim();
    return (s != null && s.isNotEmpty) ? s : fallback;
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: (json['id'] as num?)?.toInt() ?? 0,
        username: json['username']?.toString() ?? '',
        displayName: json['displayName']?.toString(),
        bio: json['bio']?.toString(),
        profileImageUrl: json['profileImageUrl']?.toString(),
        isOnline: json['isOnline'] as bool? ?? false,
        lastSeen: json['lastSeen']?.toString(),
        createdAt: json['createdAt']?.toString() ?? '',
        totalWorkouts: (json['totalWorkouts'] as num?)?.toInt() ?? 0,
        followersCount: (json['followersCount'] as num?)?.toInt() ?? 0,
        followingCount: (json['followingCount'] as num?)?.toInt() ?? 0,
        followedByMe: json['followedByMe'] as bool? ?? false,
        fitnessGoal: json['fitnessGoal']?.toString(),
        experienceLevel: json['experienceLevel']?.toString(),
        weeklyGoal: (json['weeklyGoal'] as num?)?.toInt() ?? 3,
        onboardingCompleted: json['onboardingCompleted'] as bool? ?? false,
        deloadShieldUntil: json['deloadShieldUntil']?.toString(),
        profileVisibility: _stringOrDefault(json['profileVisibility'], 'PUBLIC'),
        allowDmsFrom: _stringOrDefault(json['allowDmsFrom'], 'EVERYONE'),
        avatarMorphology: _stringOrDefault(json['avatarMorphology'], 'ATHLETIC'),
      );
}

class UserSummary {
  final int id;
  final String username;
  final String? displayName;
  final String? profileImageUrl;

  UserSummary({
    required this.id,
    required this.username,
    this.displayName,
    this.profileImageUrl,
  });

  String get name => (displayName != null && displayName!.trim().isNotEmpty) ? displayName! : username;

  factory UserSummary.fromJson(Map<String, dynamic> json) => UserSummary(
        id: (json['id'] as num?)?.toInt() ?? 0,
        username: json['username']?.toString() ?? '',
        displayName: json['displayName']?.toString(),
        profileImageUrl: json['profileImageUrl']?.toString(),
      );
}

class Friend {
  final int userId;
  final String username;
  final String? displayName;
  final String? profileImageUrl;
  final bool isOnline;

  Friend({
    required this.userId,
    required this.username,
    this.displayName,
    this.profileImageUrl,
    this.isOnline = false,
  });

  String get name => (displayName != null && displayName!.trim().isNotEmpty) ? displayName! : username;

  factory Friend.fromJson(Map<String, dynamic> json) => Friend(
        userId: (json['userId'] as num?)?.toInt() ?? 0,
        username: json['username']?.toString() ?? '',
        displayName: json['displayName']?.toString(),
        profileImageUrl: json['profileImageUrl']?.toString(),
        isOnline: json['isOnline'] as bool? ?? false,
      );
}
