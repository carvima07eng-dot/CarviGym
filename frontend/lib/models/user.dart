class UserProfile {
  final int id;
  final String username;
  final String email;
  final String? displayName;
  final String? bio;
  final String? profileImageUrl;
  final bool isOnline;
  final String? lastSeen;
  final String createdAt;
  final int totalWorkouts;
  final int currentStreak;
  final int friendsCount;

  UserProfile({
    required this.id, required this.username, required this.email,
    this.displayName, this.bio, this.profileImageUrl,
    this.isOnline = false, this.lastSeen, required this.createdAt,
    this.totalWorkouts = 0, this.currentStreak = 0, this.friendsCount = 0,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
    id: json['id'], username: json['username'], email: json['email'] ?? '',
    displayName: json['displayName'], bio: json['bio'],
    profileImageUrl: json['profileImageUrl'],
    isOnline: json['isOnline'] ?? false, lastSeen: json['lastSeen'],
    createdAt: json['createdAt'] ?? '',
    totalWorkouts: json['totalWorkouts'] ?? 0,
    currentStreak: json['currentStreak'] ?? 0,
    friendsCount: json['friendsCount'] ?? 0,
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
