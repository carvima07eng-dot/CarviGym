import 'dart:convert';

class CoachStatus {
  final bool configured;
  final String provider;
  final String model;
  final bool canWriteLocalKey;

  const CoachStatus({
    required this.configured,
    required this.provider,
    required this.model,
    this.canWriteLocalKey = false,
  });

  /// True when the coach runs via the zero-config built-in LocalAthleteCoach engine.
  bool get isLocalMode {
    final p = provider.trim().toUpperCase();
    return !configured || p == 'LOCAL' || p == 'LOCAL_ATHLETE_ENGINE';
  }

  factory CoachStatus.fromJson(Map<String, dynamic> json) => CoachStatus(
        configured: json['configured'] as bool? ?? false,
        provider: json['provider']?.toString() ?? '',
        model: json['model']?.toString() ?? '',
        canWriteLocalKey: json['canWriteLocalKey'] as bool? ?? false,
      );
}

/// One saved chat with the coach.
class CoachConversation {
  final int id;
  final String title;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const CoachConversation({
    required this.id,
    required this.title,
    this.createdAt,
    this.updatedAt,
  });

  CoachConversation copyWith({
    String? title,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) =>
      CoachConversation(
        id: id,
        title: title ?? this.title,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  factory CoachConversation.fromJson(Map<String, dynamic> json) => CoachConversation(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: json['title']?.toString() ?? '',
        createdAt: json['createdAt'] != null
            ? DateTime.tryParse(json['createdAt'].toString())
            : null,
        updatedAt: json['updatedAt'] != null
            ? DateTime.tryParse(json['updatedAt'].toString())
            : null,
      );
}

/// Interactive action card attached by the backend coach (e.g. generate mesocycle,
/// save routine, open TDEE calculator, inspect recovery).
class CoachActionCard {
  final String type;
  final String title;
  final String description;
  final String? route;
  final Map<String, dynamic> payload;

  const CoachActionCard({
    required this.type,
    required this.title,
    this.description = '',
    this.route,
    this.payload = const {},
  });

  factory CoachActionCard.fromJson(Map<String, dynamic> json) {
    final rawPayload = json['payload'];
    final parsedPayload = rawPayload is Map
        ? Map<String, dynamic>.from(rawPayload)
        : const <String, dynamic>{};
    return CoachActionCard(
      type: json['type']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      route: json['route']?.toString(),
      payload: parsedPayload,
    );
  }
}

class CoachMessage {
  final int? id;
  final int? conversationId;

  /// "user" or "assistant".
  final String role;
  final String content;
  final DateTime? createdAt;

  /// "AI_LLM" or "LOCAL_ATHLETE_ENGINE" when provided by the backend.
  final String? source;

  /// Structured inline action cards attached to assistant replies.
  final List<CoachActionCard> actions;

  /// True while tokens are actively streaming in via SSE.
  final bool streaming;

  /// Set on a question whose answer failed, so it can be retried.
  final bool failed;

  const CoachMessage({
    this.id,
    this.conversationId,
    required this.role,
    required this.content,
    this.createdAt,
    this.source,
    this.actions = const [],
    this.streaming = false,
    this.failed = false,
  });

  bool get fromUser => role == 'user';
  bool get isLocalSource =>
      (source ?? '').trim().toUpperCase() == 'LOCAL_ATHLETE_ENGINE';

  CoachMessage copyWith({
    int? id,
    int? conversationId,
    String? role,
    String? content,
    DateTime? createdAt,
    String? source,
    List<CoachActionCard>? actions,
    bool? streaming,
    bool? failed,
  }) =>
      CoachMessage(
        id: id ?? this.id,
        conversationId: conversationId ?? this.conversationId,
        role: role ?? this.role,
        content: content ?? this.content,
        createdAt: createdAt ?? this.createdAt,
        source: source ?? this.source,
        actions: actions ?? this.actions,
        streaming: streaming ?? this.streaming,
        failed: failed ?? this.failed,
      );

  static List<CoachActionCard> _parseActions(dynamic rawActions, dynamic rawActionsJson) {
    dynamic source = rawActions;
    if (source == null && rawActionsJson is String && rawActionsJson.trim().isNotEmpty) {
      try {
        source = jsonDecode(rawActionsJson.trim());
      } catch (_) {}
    }
    if (source is! List) return const [];
    return source
        .whereType<Map>()
        .map((e) => CoachActionCard.fromJson(Map<String, dynamic>.from(e)))
        .where((c) => c.title.isNotEmpty || c.type.isNotEmpty)
        .toList();
  }

  factory CoachMessage.fromJson(Map<String, dynamic> json) => CoachMessage(
        id: (json['id'] as num?)?.toInt(),
        conversationId: (json['conversationId'] as num?)?.toInt(),
        role: json['role']?.toString() ?? 'assistant',
        content: json['content']?.toString() ?? '',
        createdAt: json['createdAt'] != null
            ? DateTime.tryParse(json['createdAt'].toString())
            : null,
        source: json['source']?.toString(),
        actions: _parseActions(json['actions'], json['actionsJson']),
      );
}

enum CoachStreamEventType { meta, delta, done, error }

/// Parsed SSE frame emitted by `POST /api/coach/messages/stream`.
class CoachStreamEvent {
  final CoachStreamEventType type;
  final String? token;
  final int? conversationId;
  final String? source;
  final String? model;
  final bool reset;
  final CoachMessage? message;
  final String? errorMessage;

  const CoachStreamEvent({
    required this.type,
    this.token,
    this.conversationId,
    this.source,
    this.model,
    this.reset = false,
    this.message,
    this.errorMessage,
  });

  /// Parses one complete SSE frame (`event:` name + joined `data:` payload).
  static CoachStreamEvent? parseSseFrame(String eventName, String rawData) {
    final trimmed = rawData.trim();
    if (trimmed.isEmpty) return null;
    Map<String, dynamic> map;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return null;
      map = Map<String, dynamic>.from(decoded);
    } catch (_) {
      if (eventName == 'delta') {
        return CoachStreamEvent(type: CoachStreamEventType.delta, token: rawData);
      }
      return null;
    }

    final normalizedEvent = eventName.trim().toLowerCase();
    switch (normalizedEvent) {
      case 'meta':
        final rawConvId = (map['conversationId'] as num?)?.toInt();
        return CoachStreamEvent(
          type: CoachStreamEventType.meta,
          conversationId: rawConvId != null && rawConvId > 0 ? rawConvId : null,
          source: map['source']?.toString(),
          model: map['model']?.toString(),
          reset: map['reset'] as bool? ?? false,
        );
      case 'delta':
        return CoachStreamEvent(
          type: CoachStreamEventType.delta,
          token: map['token']?.toString() ?? '',
        );
      case 'done':
        return CoachStreamEvent(
          type: CoachStreamEventType.done,
          message: CoachMessage.fromJson(map),
        );
      case 'error':
        return CoachStreamEvent(
          type: CoachStreamEventType.error,
          errorMessage: map['error']?.toString() ??
              map['message']?.toString() ??
              'Error al transmitir la respuesta del Coach',
        );
      default:
        // Fallback if event header was omitted
        if (map.containsKey('token')) {
          return CoachStreamEvent(
            type: CoachStreamEventType.delta,
            token: map['token']?.toString() ?? '',
          );
        }
        if (map.containsKey('content') && map.containsKey('role')) {
          return CoachStreamEvent(
            type: CoachStreamEventType.done,
            message: CoachMessage.fromJson(map),
          );
        }
        if (map.containsKey('error')) {
          return CoachStreamEvent(
            type: CoachStreamEventType.error,
            errorMessage: map['error']?.toString(),
          );
        }
        return null;
    }
  }
}
