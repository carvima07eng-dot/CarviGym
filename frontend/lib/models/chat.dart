class ChatMessage {
  final int id;
  final int senderId;
  final String senderUsername;
  final int receiverId;
  final String content;
  final bool isRead;
  final String sentAt;

  ChatMessage({
    required this.id, required this.senderId, required this.senderUsername,
    required this.receiverId, required this.content,
    this.isRead = false, required this.sentAt,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: json['id'], senderId: json['senderId'],
    senderUsername: json['senderUsername'] ?? '',
    receiverId: json['receiverId'], content: json['content'],
    isRead: json['isRead'] ?? false, sentAt: json['sentAt'] ?? '',
  );
}

class Conversation {
  final int otherUserId;
  final String otherUsername;
  final String? otherProfileImage;
  final String? lastMessage;
  final String? lastMessageAt;
  final int unreadCount;

  Conversation({
    required this.otherUserId, required this.otherUsername,
    this.otherProfileImage, this.lastMessage, this.lastMessageAt,
    this.unreadCount = 0,
  });

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
    otherUserId: json['otherUserId'], otherUsername: json['otherUsername'],
    otherProfileImage: json['otherProfileImage'],
    lastMessage: json['lastMessage'], lastMessageAt: json['lastMessageAt'],
    unreadCount: json['unreadCount'] ?? 0,
  );
}
