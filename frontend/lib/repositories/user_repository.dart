import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/user.dart';
import 'api_client.dart';

final userRepositoryProvider = Provider((ref) => UserRepository(ref.read(dioProvider)));

class UserRepository {
  final Dio _dio;
  UserRepository(this._dio);

  Future<UserProfile> getMyProfile() async {
    final response = await _dio.get('/users/me');
    return UserProfile.fromJson(response.data);
  }

  Future<UserProfile> getUserProfile(int userId) async {
    final response = await _dio.get('/users/$userId');
    return UserProfile.fromJson(response.data);
  }

  Future<UserProfile> updateProfile(Map<String, dynamic> data) async {
    final response = await _dio.put('/users/me', data: data);
    return UserProfile.fromJson(response.data);
  }

  Future<String> updateAvatar(File file) async {
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(file.path, filename: file.path.split('/').last),
    });
    final response = await _dio.post('/users/me/avatar', data: formData);
    return response.data['profileImageUrl'];
  }

  Future<List<UserSummary>> searchUsers(String query) async {
    final response = await _dio.get('/users/search', queryParameters: {'query': query});
    return (response.data as List).map((e) => UserSummary.fromJson(e)).toList();
  }
}
