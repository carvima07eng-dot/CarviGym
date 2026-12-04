import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/user.dart';
import 'api_client.dart';

final friendsRepositoryProvider = Provider((ref) =>
    FriendsRepository(ref.read(dioProvider)));

class FriendRequest {
  final int id;
  final int senderId;
  final String senderUsername;
  final String? senderDisplayName;
  final String? senderProfileImageUrl;
  final String status;
  final String createdAt;

  FriendRequest({required this.id, required this.senderId,
    required this.senderUsername, this.senderDisplayName, this.senderProfileImageUrl,
    required this.status, required this.createdAt});

  String get senderName => (senderDisplayName != null && senderDisplayName!.trim().isNotEmpty)
      ? senderDisplayName! : senderUsername;

  factory FriendRequest.fromJson(Map<String, dynamic> json) => FriendRequest(
    id: json['id'], senderId: json['senderId'],
    senderUsername: json['senderUsername'] ?? '',
    senderDisplayName: json['senderDisplayName'],
    senderProfileImageUrl: json['senderProfileImageUrl'],
    status: json['status'] ?? 'PENDING',
    createdAt: json['createdAt'] ?? '',
  );
}

class FriendsRepository {
  final Dio _dio;
  FriendsRepository(this._dio);

  Future<List<Friend>> getFriends() async {
    final response = await _dio.get('/friends');
    return (response.data as List).map((e) => Friend.fromJson(e)).toList();
  }

  Future<void> sendFriendRequest(int userId) async {
    await _dio.post('/friends/request/$userId');
  }

  Future<List<FriendRequest>> getPendingRequests() async {
    final response = await _dio.get('/friends/requests');
    return (response.data as List).map((e) => FriendRequest.fromJson(e)).toList();
  }

  Future<void> acceptRequest(int requestId) async {
    await _dio.post('/friends/requests/$requestId/accept');
  }

  Future<void> rejectRequest(int requestId) async {
    await _dio.post('/friends/requests/$requestId/reject');
  }

  Future<void> removeFriend(int userId) async {
    await _dio.delete('/friends/$userId');
  }
}
