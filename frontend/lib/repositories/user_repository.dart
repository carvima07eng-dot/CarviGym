import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../models/user.dart';
import 'api_client.dart';

final userRepositoryProvider = Provider((ref) => UserRepository(ref.read(dioProvider)));

class UserRepository {
  final Dio _dio;
  UserRepository(this._dio);

  Future<UserProfile> getMyProfile() async {
    final response = await _dio.get('/users/me');
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return UserProfile.fromJson(map);
  }

  Future<UserProfile> getUserProfile(int userId) async {
    final response = await _dio.get('/users/$userId');
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return UserProfile.fromJson(map);
  }

  /// Updates profile details, privacy (`profileVisibility`, `allowDmsFrom`),
  /// and 3D avatar preferences (`avatarMorphology`).
  Future<UserProfile> updateProfile(Map<String, dynamic> data) async {
    final response = await _dio.put('/users/me', data: data);
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return UserProfile.fromJson(map);
  }

  Future<String> updateAvatar(XFile file) async {
    final formData = FormData.fromMap({
      'file': await multipartImageFromXFile(file),
    });
    final response = await _dio.post('/users/me/avatar', data: formData);
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return map['profileImageUrl']?.toString() ?? '';
  }

  Future<List<UserSummary>> searchUsers(String query) async {
    final response = await _dio.get('/users/search', queryParameters: {'q': query});
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    final content = expectJsonList(
      map['content'] ?? const <dynamic>[],
      requestOptions: response.requestOptions,
    );
    return content
        .whereType<Map>()
        .map((e) => UserSummary.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// GDPR portability export (`GET /api/users/me/export`).
  Future<Map<String, dynamic>> exportMyData() async {
    final response = await _dio.get('/users/me/export');
    return expectJsonMap(response.data, requestOptions: response.requestOptions);
  }

  /// GDPR right to erasure (`DELETE /api/users/me`), password-confirmed.
  Future<void> deleteMyAccount(String password) async {
    final response = await _dio.delete('/users/me', data: {'password': password});
    final data = response.data;
    if (data is String && data.trim().isNotEmpty) {
      // Guard against captive-portal 200 OK HTML masquerading as deletion success.
      expectJsonMap(data, requestOptions: response.requestOptions);
    }
  }
}
