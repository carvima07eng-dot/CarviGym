class Post {
  final int id;
  final int userId;
  final String username;
  final String? userProfileImage;
  final String type;
  final String? content;
  final String? imageUrl;
  final int? workoutId;
  final String visibility;
  final int likesCount;
  final int commentsCount;
  final bool likedByMe;
  final String createdAt;

  Post({
    required this.id, required this.userId, required this.username,
    this.userProfileImage, required this.type, this.content,
    this.imageUrl, this.workoutId, required this.visibility,
    this.likesCount = 0, this.commentsCount = 0, this.likedByMe = false,
    required this.createdAt,
  });

  factory Post.fromJson(Map<String, dynamic> json) => Post(
    id: json['id'], userId: json['userId'], username: json['username'],
    userProfileImage: json['userProfileImage'],
    type: json['type'] ?? 'TEXT', content: json['content'],
    imageUrl: json['imageUrl'], workoutId: json['workoutId'],
    visibility: json['visibility'] ?? 'PUBLIC',
    likesCount: json['likesCount'] ?? 0,
    commentsCount: json['commentsCount'] ?? 0,
    likedByMe: json['likedByMe'] ?? false,
    createdAt: json['createdAt'] ?? '',
  );
}

class Comment {
  final int id;
  final int userId;
  final String username;
  final String? userProfileImage;
  final String content;
  final String createdAt;

  Comment({required this.id, required this.userId, required this.username,
    this.userProfileImage, required this.content, required this.createdAt});

  factory Comment.fromJson(Map<String, dynamic> json) => Comment(
    id: json['id'], userId: json['userId'], username: json['username'],
    userProfileImage: json['userProfileImage'],
    content: json['content'], createdAt: json['createdAt'] ?? '',
  );
}
