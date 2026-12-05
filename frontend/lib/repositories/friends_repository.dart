import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/user.dart';
import 'api_client.dart';

final friendsRepositoryProvider = Provider((ref) => FriendsRepository(ref.read(dioProvider)));

class FriendRequest {
  final int id;
  final int senderId;
  final String senderUsername;
  final String? senderDisplayName;
  final String? senderProfileImageUrl;
  final String status;
  final String createdAt;

  FriendRequest({
    required this.id,
    required this.senderId,
    required this.senderUsername,
    this.senderDisplayName,
    this.senderProfileImageUrl,
    required this.status,
    required this.createdAt,
  });

  String get senderName =>
      (senderDisplayName != null && senderDisplayName!.trim().isNotEmpty)
          ? senderDisplayName!
          : senderUsername;

  factory FriendRequest.fromJson(Map<String, dynamic> json) => FriendRequest(
        id: (json['id'] as num?)?.toInt() ?? 0,
        senderId: (json['senderId'] as num?)?.toInt() ?? 0,
        senderUsername: json['senderUsername']?.toString() ?? '',
        senderDisplayName: json['senderDisplayName']?.toString(),
        senderProfileImageUrl: json['senderProfileImageUrl']?.toString(),
        status: json['status']?.toString() ?? 'PENDING',
        createdAt: json['createdAt']?.toString() ?? '',
      );
}

class FriendsRepository {
  final Dio _dio;
  FriendsRepository(this._dio);

  void _guardVoidResponse(Response<dynamic> response) {
    final data = response.data;
    if (data is String && data.trim().isNotEmpty) {
      expectJsonMap(data, requestOptions: response.requestOptions);
    }
  }

  Future<List<Friend>> getFriends() async {
    final response = await _dio.get('/friends');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => Friend.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> sendFriendRequest(int userId) async {
    final response = await _dio.post('/friends/request/$userId');
    _guardVoidResponse(response);
  }

  Future<List<FriendRequest>> getPendingRequests() async {
    final response = await _dio.get('/friends/requests');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => FriendRequest.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> acceptRequest(int requestId) async {
    final response = await _dio.post('/friends/requests/$requestId/accept');
    _guardVoidResponse(response);
  }

  Future<void> rejectRequest(int requestId) async {
    final response = await _dio.post('/friends/requests/$requestId/reject');
    _guardVoidResponse(response);
  }

  Future<void> removeFriend(int userId) async {
    final response = await _dio.delete('/friends/$userId');
    _guardVoidResponse(response);
  }
}
