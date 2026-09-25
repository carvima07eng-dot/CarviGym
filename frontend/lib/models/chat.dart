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
    id: json['id'], senderId: json['senderId'],
    senderUsername: json['senderUsername'] ?? '',
    receiverId: json['receiverId'], content: json['content'],
    isRead: json['isRead'] ?? false, createdAt: json['createdAt'] ?? '',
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
    required this.userId, required this.username, this.displayName,
    this.profileImageUrl, this.lastMessage, this.lastMessageAt,
    this.unreadCount = 0, this.isOnline = false,
  });

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
    userId: json['userId'], username: json['username'],
    displayName: json['displayName'], profileImageUrl: json['profileImageUrl'],
    lastMessage: json['lastMessage'], lastMessageAt: json['lastMessageAt'],
    unreadCount: json['unreadCount'] ?? 0, isOnline: json['isOnline'] ?? false,
  );
}
