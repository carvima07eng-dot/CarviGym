class CoachStatus {
  final bool configured;
  final String provider;
  final String model;
  const CoachStatus({required this.configured, required this.provider, required this.model});

  factory CoachStatus.fromJson(Map<String, dynamic> json) => CoachStatus(
        configured: json['configured'] as bool? ?? false,
        provider: json['provider']?.toString() ?? '',
        model: json['model']?.toString() ?? '',
      );
}

/// One saved chat with the coach.
class CoachConversation {
  final int id;
  final String title;
  final DateTime? updatedAt;
  const CoachConversation({required this.id, required this.title, this.updatedAt});

  factory CoachConversation.fromJson(Map<String, dynamic> json) => CoachConversation(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: json['title']?.toString() ?? '',
        updatedAt: json['updatedAt'] != null
            ? DateTime.tryParse(json['updatedAt'].toString())
            : null,
      );
}

class CoachMessage {
  final int? id;
  final int? conversationId;
  /// "user" or "assistant".
  final String role;
  final String content;
  final DateTime? createdAt;
  /// Set on a question whose answer failed, so it can be retried.
  final bool failed;

  const CoachMessage({
    this.id,
    this.conversationId,
    required this.role,
    required this.content,
    this.createdAt,
    this.failed = false,
  });

  bool get fromUser => role == 'user';

  factory CoachMessage.fromJson(Map<String, dynamic> json) => CoachMessage(
        id: (json['id'] as num?)?.toInt(),
        conversationId: (json['conversationId'] as num?)?.toInt(),
        role: json['role']?.toString() ?? 'assistant',
        content: json['content']?.toString() ?? '',
        createdAt: json['createdAt'] != null
            ? DateTime.tryParse(json['createdAt'].toString())
            : null,
      );
}
