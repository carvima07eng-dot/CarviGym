import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/chat.dart';
import 'api_client.dart';

final chatRepositoryProvider = Provider((ref) =>
    ChatRepository(ref.read(dioProvider)));

class ChatRepository {
  final Dio _dio;
  ChatRepository(this._dio);

  Future<List<Conversation>> getConversations() async {
    final response = await _dio.get('/chat/conversations');
    return (response.data as List).map((e) => Conversation.fromJson(e)).toList();
  }

  /// Newest first.
  Future<List<ChatMessage>> getMessages(int otherUserId, {int page = 0, int size = 50}) async {
    final response = await _dio.get('/chat/messages/$otherUserId',
        queryParameters: {'page': page, 'size': size});
    return (response.data['content'] as List)
        .map((e) => ChatMessage.fromJson(e)).toList();
  }

  Future<ChatMessage> sendMessage(int receiverId, String content) async {
    final response = await _dio.post('/chat/messages/$receiverId', data: {'content': content});
    return ChatMessage.fromJson(response.data);
  }

  Future<void> markAsRead(int otherUserId) async {
    await _dio.put('/chat/messages/$otherUserId/read');
  }
}
