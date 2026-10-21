import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/auth.dart';
import 'api_client.dart';

final authRepositoryProvider = Provider((ref) => AuthRepository(
  ref.read(dioProvider), ref.read(secureStorageProvider)));

class AuthRepository {
  final Dio _dio;
  final FlutterSecureStorage _storage;
  AuthRepository(this._dio, this._storage);

  Future<AuthResponse> login(LoginRequest request) async {
    final response = await _dio.post('/auth/login', data: request.toJson());
    final auth = AuthResponse.fromJson(response.data);
    await _saveTokens(auth);
    return auth;
  }

  Future<AuthResponse> register(RegisterRequest request) async {
    final response = await _dio.post('/auth/register', data: request.toJson());
    final auth = AuthResponse.fromJson(response.data);
    await _saveTokens(auth);
    return auth;
  }

  Future<void> logout() async {
    final refreshToken = await _storage.read(key: 'refresh_token');
    try { await _dio.post('/auth/logout', data: {'refreshToken': refreshToken}); } catch (_) {}
    await clearSession(_storage);
  }

  Future<String?> getToken() => _storage.read(key: 'access_token');
  Future<int?> getUserId() async {
    final id = await _storage.read(key: 'user_id');
    return id != null ? int.tryParse(id) : null;
  }

  Future<void> _saveTokens(AuthResponse auth) async {
    await _storage.write(key: 'access_token', value: auth.accessToken);
    await _storage.write(key: 'refresh_token', value: auth.refreshToken);
    await _storage.write(key: 'user_id', value: auth.userId.toString());
    await _storage.write(key: 'username', value: auth.username);
  }
}
