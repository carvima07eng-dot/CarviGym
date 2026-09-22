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
  final String? senderProfileImage;
  final String status;
  final String createdAt;

  FriendRequest({required this.id, required this.senderId,
    required this.senderUsername, this.senderProfileImage,
    required this.status, required this.createdAt});

  factory FriendRequest.fromJson(Map<String, dynamic> json) => FriendRequest(
    id: json['id'], senderId: json['senderId'],
    senderUsername: json['senderUsername'] ?? '',
    senderProfileImage: json['senderProfileImage'],
    status: json['status'] ?? 'PENDING',
    createdAt: json['createdAt'] ?? '',
  );
}

class FriendsRepository {
  final Dio _dio;
  FriendsRepository(this._dio);

  Future<List<UserSummary>> getFriends() async {
    final response = await _dio.get('/friends');
    return (response.data as List).map((e) => UserSummary.fromJson(e)).toList();
  }

  Future<void> sendFriendRequest(int userId) async {
    await _dio.post('/friends/request/$userId');
  }

  Future<List<FriendRequest>> getPendingRequests() async {
    final response = await _dio.get('/friends/requests/pending');
    return (response.data as List).map((e) => FriendRequest.fromJson(e)).toList();
  }

  Future<void> acceptRequest(int requestId) async {
    await _dio.put('/friends/requests/$requestId/accept');
  }

  Future<void> rejectRequest(int requestId) async {
    await _dio.put('/friends/requests/$requestId/reject');
  }

  Future<void> removeFriend(int userId) async {
    await _dio.delete('/friends/$userId');
  }
}
