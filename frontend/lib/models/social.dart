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

  factory Post.fromJson(Map<String, dynamic> json) => Post(
    id: json['id'], authorId: json['authorId'],
    authorUsername: json['authorUsername'] ?? '',
    authorDisplayName: json['authorDisplayName'],
    authorProfileImageUrl: json['authorProfileImageUrl'],
    postType: json['postType'] ?? 'GENERAL', content: json['content'],
    imageUrl: json['imageUrl'], referenceId: json['referenceId'],
    visibility: json['visibility'] ?? 'PUBLIC',
    likesCount: json['likesCount'] ?? 0,
    commentsCount: json['commentsCount'] ?? 0,
    likedByMe: json['likedByMe'] ?? false,
    createdAt: json['createdAt'] ?? '',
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

  Comment({required this.id, required this.authorId, required this.authorUsername,
    this.authorDisplayName, this.authorProfileImageUrl,
    required this.content, required this.createdAt});

  factory Comment.fromJson(Map<String, dynamic> json) => Comment(
    id: json['id'], authorId: json['authorId'],
    authorUsername: json['authorUsername'] ?? '',
    authorDisplayName: json['authorDisplayName'],
    authorProfileImageUrl: json['authorProfileImageUrl'],
    content: json['content'], createdAt: json['createdAt'] ?? '',
  );
}
