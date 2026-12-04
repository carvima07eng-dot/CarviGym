import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/coach.dart';
import '../models/routine.dart';
import 'api_client.dart';

final coachRepositoryProvider = Provider((ref) => CoachRepository(ref.read(dioProvider)));

class CoachRepository {
  final Dio _dio;
  CoachRepository(this._dio);

  // The AI can take a while to think; allow it more than the default timeout.
  static final _slow = Options(receiveTimeout: const Duration(seconds: 100));

  Map<String, dynamic> _asMap(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : const <String, dynamic>{};

  Future<CoachStatus> getStatus() async {
    final response = await _dio.get('/coach/status');
    return CoachStatus.fromJson(_asMap(response.data));
  }

  /// Only accepted by the server when sent from its own PC.
  Future<CoachStatus> saveKey(String key) async {
    final response = await _dio.put('/coach/key', data: {'key': key}, options: _slow);
    return CoachStatus.fromJson(_asMap(response.data));
  }

  /// Saved chats, most recently used first.
  Future<List<CoachConversation>> getConversations() async {
    final response = await _dio.get('/coach/conversations');
    if (response.data is! List) return const [];
    return (response.data as List)
        .whereType<Map>()
        .map((e) => CoachConversation.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Messages of one chat; without an id, of the most recent one.
  Future<List<CoachMessage>> getMessages({int? conversationId}) async {
    final response = await _dio.get(
      '/coach/messages',
      queryParameters: conversationId == null ? null : {'conversationId': conversationId},
    );
    if (response.data is! List) return const [];
    return (response.data as List)
        .whereType<Map>()
        .map((e) => CoachMessage.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Without a conversationId the server starts a new chat; the answer says which one.
  Future<CoachMessage> ask(String content, {int? conversationId}) async {
    final response = await _dio.post(
      '/coach/messages',
      data: {'content': content, if (conversationId != null) 'conversationId': conversationId},
      options: _slow,
    );
    return CoachMessage.fromJson(_asMap(response.data));
  }

  Future<void> deleteConversation(int id) => _dio.delete('/coach/conversations/$id');

  Future<Routine> generateRoutine(String goal) async {
    final response = await _dio.post('/coach/routine', data: {'goal': goal}, options: _slow);
    return Routine.fromJson(_asMap(response.data));
  }

  Future<({String reply, String source, String? suggestedAction})> spotterChat({
    required String question,
    required String exerciseName,
    required String profile,
    int? reps,
    int? formScore,
    double? primaryAngle,
    double? secondaryAngle,
    double? minAngleReached,
    double? currentVelocity,
    double? avgVelocity,
    double? velocityLossPct,
    int? estimatedRir,
    List<String> recentIssues = const [],
    List<String> recentExchanges = const [],
    CancelToken? cancelToken,
    Duration receiveTimeout = const Duration(milliseconds: 4500),
  }) async {
    final response = await _dio.post(
      '/coach/spotter-chat',
      cancelToken: cancelToken,
      data: {
        'question': question,
        'exerciseName': exerciseName,
        'profile': profile,
        if (reps != null) 'reps': reps,
        if (formScore != null) 'formScore': formScore,
        if (primaryAngle != null) 'primaryAngle': primaryAngle,
        if (secondaryAngle != null) 'secondaryAngle': secondaryAngle,
        if (minAngleReached != null) 'minAngleReached': minAngleReached,
        if (currentVelocity != null) 'currentVelocity': currentVelocity,
        if (avgVelocity != null) 'avgVelocity': avgVelocity,
        if (velocityLossPct != null) 'velocityLossPct': velocityLossPct,
        if (estimatedRir != null) 'estimatedRir': estimatedRir,
        if (recentIssues.isNotEmpty) 'recentIssues': recentIssues,
        if (recentExchanges.isNotEmpty) 'recentExchanges': recentExchanges,
      },
      options: Options(
        sendTimeout: const Duration(milliseconds: 4000),
        receiveTimeout: receiveTimeout,
      ),
    );
    final data = _asMap(response.data);
    return (
      reply: (data['reply']?.toString() ?? '').trim(),
      source: data['source']?.toString() ?? 'BIOMECHANICS_ENGINE',
      suggestedAction: data['suggestedAction']?.toString(),
    );
  }
}
