import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/chat.dart';
import 'api_client.dart';

final chatRepositoryProvider = Provider((ref) => ChatRepository(ref.read(dioProvider)));

class ChatRepository {
  final Dio _dio;
  ChatRepository(this._dio);

  void _guardVoidResponse(Response<dynamic> response) {
    final data = response.data;
    if (data is String && data.trim().isNotEmpty) {
      expectJsonMap(data, requestOptions: response.requestOptions);
    }
  }

  Future<List<Conversation>> getConversations() async {
    final response = await _dio.get('/chat/conversations');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => Conversation.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Newest first.
  Future<List<ChatMessage>> getMessages(
    int otherUserId, {
    int page = 0,
    int size = 50,
  }) async {
    final paged = await getMessagesPaged(otherUserId, page: page, size: size);
    return paged.content;
  }

  /// Paginated chat history (newest first).
  Future<PagedResponse<ChatMessage>> getMessagesPaged(
    int otherUserId, {
    int page = 0,
    int size = 50,
  }) async {
    final response = await _dio.get(
      '/chat/messages/$otherUserId',
      queryParameters: {'page': page, 'size': size},
    );
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return PagedResponse.fromJson(map, ChatMessage.fromJson);
  }

  Future<ChatMessage> sendMessage(int receiverId, String content) async {
    final response = await _dio.post(
      '/chat/messages/$receiverId',
      data: {'content': content},
    );
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return ChatMessage.fromJson(map);
  }

  Future<void> markAsRead(int otherUserId) async {
    final response = await _dio.put('/chat/messages/$otherUserId/read');
    _guardVoidResponse(response);
  }
}
