import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../models/user.dart';
import 'api_client.dart';

final userRepositoryProvider = Provider((ref) => UserRepository(ref.read(dioProvider)));

class UserRepository {
  final Dio _dio;
  UserRepository(this._dio);

  Map<String, dynamic> _asMap(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : const <String, dynamic>{};

  Future<UserProfile> getMyProfile() async {
    final response = await _dio.get('/users/me');
    return UserProfile.fromJson(_asMap(response.data));
  }

  Future<UserProfile> getUserProfile(int userId) async {
    final response = await _dio.get('/users/$userId');
    return UserProfile.fromJson(_asMap(response.data));
  }

  Future<UserProfile> updateProfile(Map<String, dynamic> data) async {
    final response = await _dio.put('/users/me', data: data);
    return UserProfile.fromJson(_asMap(response.data));
  }

  Future<String> updateAvatar(XFile file) async {
    final formData = FormData.fromMap({
      'file': await multipartImageFromXFile(file),
    });
    final response = await _dio.post('/users/me/avatar', data: formData);
    final map = _asMap(response.data);
    return map['profileImageUrl']?.toString() ?? '';
  }

  Future<List<UserSummary>> searchUsers(String query) async {
    final response = await _dio.get('/users/search', queryParameters: {'q': query});
    final map = _asMap(response.data);
    final content = map['content'];
    if (content is! List) return const [];
    return content
        .whereType<Map>()
        .map((e) => UserSummary.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }
}
