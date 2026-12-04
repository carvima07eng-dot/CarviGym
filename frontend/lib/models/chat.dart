class ChatMessage {
  final int id;
  final int senderId;
  final String senderUsername;
  final int receiverId;
  final String content;
  final bool isRead;
  final String createdAt;

  ChatMessage({
    required this.id, required this.senderId, required this.senderUsername,
    required this.receiverId, required this.content,
    this.isRead = false, required this.createdAt,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: (json['id'] as num?)?.toInt() ?? 0,
        senderId: (json['senderId'] as num?)?.toInt() ?? 0,
        senderUsername: json['senderUsername']?.toString() ?? '',
        receiverId: (json['receiverId'] as num?)?.toInt() ?? 0,
        content: json['content']?.toString() ?? '',
        isRead: json['isRead'] as bool? ?? false,
        createdAt: json['createdAt']?.toString() ?? '',
      );
}

class Conversation {
  final int userId;
  final String username;
  final String? displayName;
  final String? profileImageUrl;
  final String? lastMessage;
  final String? lastMessageAt;
  final int unreadCount;
  final bool isOnline;

  Conversation({
    required this.userId,
    required this.username,
    this.displayName,
    this.profileImageUrl,
    this.lastMessage,
    this.lastMessageAt,
    this.unreadCount = 0,
    this.isOnline = false,
  });

  String get name => (displayName != null && displayName!.trim().isNotEmpty) ? displayName! : username;

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
        userId: (json['userId'] as num?)?.toInt() ?? 0,
        username: json['username']?.toString() ?? '',
        displayName: json['displayName']?.toString(),
        profileImageUrl: json['profileImageUrl']?.toString(),
        lastMessage: json['lastMessage']?.toString(),
        lastMessageAt: json['lastMessageAt']?.toString(),
        unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
        isOnline: json['isOnline'] as bool? ?? false,
      );
}
