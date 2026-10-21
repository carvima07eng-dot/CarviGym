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

  Future<CoachStatus> getStatus() async {
    final response = await _dio.get('/coach/status');
    return CoachStatus.fromJson(response.data);
  }

  /// Only accepted by the server when sent from its own PC.
  Future<CoachStatus> saveKey(String key) async {
    final response = await _dio.put('/coach/key', data: {'key': key}, options: _slow);
    return CoachStatus.fromJson(response.data);
  }

  /// Saved chats, most recently used first.
  Future<List<CoachConversation>> getConversations() async {
    final response = await _dio.get('/coach/conversations');
    return (response.data as List).map((e) => CoachConversation.fromJson(e)).toList();
  }

  /// Messages of one chat; without an id, of the most recent one.
  Future<List<CoachMessage>> getMessages({int? conversationId}) async {
    final response = await _dio.get('/coach/messages',
      queryParameters: conversationId == null ? null : {'conversationId': conversationId});
    return (response.data as List).map((e) => CoachMessage.fromJson(e)).toList();
  }

  /// Without a conversationId the server starts a new chat; the answer says which one.
  Future<CoachMessage> ask(String content, {int? conversationId}) async {
    final response = await _dio.post('/coach/messages',
      data: {'content': content, if (conversationId != null) 'conversationId': conversationId}, options: _slow);
    return CoachMessage.fromJson(response.data);
  }

  Future<void> deleteConversation(int id) => _dio.delete('/coach/conversations/$id');

  Future<Routine> generateRoutine(String goal) async {
    final response = await _dio.post('/coach/routine', data: {'goal': goal}, options: _slow);
    return Routine.fromJson(response.data);
  }
}
