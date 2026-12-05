/// Supported rich emoji reactions matching backend `ReactionType`.
class PostReactionMeta {
  final String type;
  final String emoji;
  final String label;

  const PostReactionMeta({
    required this.type,
    required this.emoji,
    required this.label,
  });

  static const List<PostReactionMeta> all = [
    PostReactionMeta(type: 'FIRE', emoji: '🔥', label: 'Fuego'),
    PostReactionMeta(type: 'MUSCLE', emoji: '💪', label: 'Fuerza'),
    PostReactionMeta(type: 'CLAP', emoji: '👏', label: 'Aplauso'),
    PostReactionMeta(type: 'BOLT', emoji: '⚡', label: 'Energía'),
    PostReactionMeta(type: 'HEART', emoji: '❤️', label: 'Me encanta'),
  ];

  static PostReactionMeta? byType(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final key = raw.trim().toUpperCase();
    for (final item in all) {
      if (item.type == key) return item;
    }
    return null;
  }

  static String emojiFor(String? type) => byType(type)?.emoji ?? '🔥';
}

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
  final String? myReaction;
  final Map<String, int> reactionCounts;
  final String createdAt;

  Post({
    required this.id,
    required this.authorId,
    required this.authorUsername,
    this.authorDisplayName,
    this.authorProfileImageUrl,
    required this.postType,
    this.content,
    this.imageUrl,
    this.referenceId,
    required this.visibility,
    this.likesCount = 0,
    this.commentsCount = 0,
    this.likedByMe = false,
    this.myReaction,
    this.reactionCounts = const {},
    required this.createdAt,
  });

  String get authorName =>
      (authorDisplayName != null && authorDisplayName!.trim().isNotEmpty)
          ? authorDisplayName!
          : authorUsername;

  Post copyWith({
    int? likesCount,
    int? commentsCount,
    bool? likedByMe,
    String? myReaction,
    bool clearMyReaction = false,
    Map<String, int>? reactionCounts,
  }) =>
      Post(
        id: id,
        authorId: authorId,
        authorUsername: authorUsername,
        authorDisplayName: authorDisplayName,
        authorProfileImageUrl: authorProfileImageUrl,
        postType: postType,
        content: content,
        imageUrl: imageUrl,
        referenceId: referenceId,
        visibility: visibility,
        likesCount: likesCount ?? this.likesCount,
        commentsCount: commentsCount ?? this.commentsCount,
        likedByMe: likedByMe ?? this.likedByMe,
        myReaction: clearMyReaction ? null : (myReaction ?? this.myReaction),
        reactionCounts: reactionCounts ?? this.reactionCounts,
        createdAt: createdAt,
      );

  static Map<String, int> _parseReactionCounts(dynamic raw) {
    if (raw is! Map) return const {};
    final out = <String, int>{};
    for (final entry in raw.entries) {
      final k = entry.key.toString().trim().toUpperCase();
      final v = (entry.value as num?)?.toInt() ?? 0;
      if (k.isNotEmpty && v > 0) {
        out[k] = v;
      }
    }
    return Map<String, int>.unmodifiable(out);
  }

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
        myReaction: json['myReaction']?.toString(),
        reactionCounts: _parseReactionCounts(json['reactionCounts']),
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

  String get authorName =>
      (authorDisplayName != null && authorDisplayName!.trim().isNotEmpty)
          ? authorDisplayName!
          : authorUsername;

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

class BlockedUser {
  final int userId;
  final String username;
  final String? displayName;
  final String? profileImageUrl;
  final DateTime? blockedAt;

  const BlockedUser({
    required this.userId,
    required this.username,
    this.displayName,
    this.profileImageUrl,
    this.blockedAt,
  });

  String get name =>
      (displayName != null && displayName!.trim().isNotEmpty)
          ? displayName!
          : username;

  factory BlockedUser.fromJson(Map<String, dynamic> json) => BlockedUser(
        userId: (json['userId'] as num?)?.toInt() ?? 0,
        username: json['username']?.toString() ?? '',
        displayName: json['displayName']?.toString(),
        profileImageUrl: json['profileImageUrl']?.toString(),
        blockedAt: json['blockedAt'] != null
            ? DateTime.tryParse(json['blockedAt'].toString())
            : null,
      );
}

class ContentReport {
  final int id;
  final String targetType;
  final int targetId;
  final String reason;
  final String? details;
  final String status;
  final DateTime? createdAt;

  const ContentReport({
    required this.id,
    required this.targetType,
    required this.targetId,
    required this.reason,
    this.details,
    this.status = 'OPEN',
    this.createdAt,
  });

  factory ContentReport.fromJson(Map<String, dynamic> json) => ContentReport(
        id: (json['id'] as num?)?.toInt() ?? 0,
        targetType: json['targetType']?.toString() ?? '',
        targetId: (json['targetId'] as num?)?.toInt() ?? 0,
        reason: json['reason']?.toString() ?? '',
        details: json['details']?.toString(),
        status: json['status']?.toString() ?? 'OPEN',
        createdAt: json['createdAt'] != null
            ? DateTime.tryParse(json['createdAt'].toString())
            : null,
      );
}
