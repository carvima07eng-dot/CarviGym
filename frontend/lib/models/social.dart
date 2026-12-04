class Post {
  final int id;
  final int authorId;
  final String authorUsername;
  final String? authorDisplayName;
  final String? authorProfileImageUrl;
  final String postType;
  final String? content;
  final String? imageUrl;
  final int? referenceId;
  final String visibility;
  final int likesCount;
  final int commentsCount;
  final bool likedByMe;
  final String createdAt;

  Post({
    required this.id, required this.authorId, required this.authorUsername,
    this.authorDisplayName, this.authorProfileImageUrl, required this.postType,
    this.content, this.imageUrl, this.referenceId, required this.visibility,
    this.likesCount = 0, this.commentsCount = 0, this.likedByMe = false,
    required this.createdAt,
  });

  String get authorName => (authorDisplayName != null && authorDisplayName!.trim().isNotEmpty)
      ? authorDisplayName! : authorUsername;

  factory Post.fromJson(Map<String, dynamic> json) => Post(
        id: (json['id'] as num?)?.toInt() ?? 0,
        authorId: (json['authorId'] as num?)?.toInt() ?? 0,
        authorUsername: json['authorUsername']?.toString() ?? '',
        authorDisplayName: json['authorDisplayName']?.toString(),
        authorProfileImageUrl: json['authorProfileImageUrl']?.toString(),
        postType: json['postType']?.toString() ?? 'GENERAL',
        content: json['content']?.toString(),
        imageUrl: json['imageUrl']?.toString(),
        referenceId: (json['referenceId'] as num?)?.toInt(),
        visibility: json['visibility']?.toString() ?? 'PUBLIC',
        likesCount: (json['likesCount'] as num?)?.toInt() ?? 0,
        commentsCount: (json['commentsCount'] as num?)?.toInt() ?? 0,
        likedByMe: json['likedByMe'] as bool? ?? false,
        createdAt: json['createdAt']?.toString() ?? '',
      );
}

class Comment {
  final int id;
  final int authorId;
  final String authorUsername;
  final String? authorDisplayName;
  final String? authorProfileImageUrl;
  final String content;
  final String createdAt;

  Comment({
    required this.id,
    required this.authorId,
    required this.authorUsername,
    this.authorDisplayName,
    this.authorProfileImageUrl,
    required this.content,
    required this.createdAt,
  });

  String get authorName => (authorDisplayName != null && authorDisplayName!.trim().isNotEmpty)
      ? authorDisplayName! : authorUsername;

  factory Comment.fromJson(Map<String, dynamic> json) => Comment(
        id: (json['id'] as num?)?.toInt() ?? 0,
        authorId: (json['authorId'] as num?)?.toInt() ?? 0,
        authorUsername: json['authorUsername']?.toString() ?? '',
        authorDisplayName: json['authorDisplayName']?.toString(),
        authorProfileImageUrl: json['authorProfileImageUrl']?.toString(),
        content: json['content']?.toString() ?? '',
        createdAt: json['createdAt']?.toString() ?? '',
      );
}
