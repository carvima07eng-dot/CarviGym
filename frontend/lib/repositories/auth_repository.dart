import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../config/api_config.dart';
import '../models/auth.dart';
import '../services/safe_storage.dart';
import 'api_client.dart';

final authRepositoryProvider = Provider((ref) => AuthRepository(
      ref.read(dioProvider),
      ref.read(secureStorageProvider),
    ));

class AuthRepository {
  static const Duration _logoutTimeout = Duration(milliseconds: 2500);

  final Dio _dio;
  final SafeStorage _storage;

  AuthRepository(this._dio, FlutterSecureStorage storage)
      : _storage = storage is SafeStorage ? storage : SafeStorage(storage);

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

  /// Captures the current `refresh_token` and clears the local session FIRST so
  /// a slow or failing `/auth/logout` request can never wipe a subsequent login.
  Future<String?> clearLocalSession() async {
    final refreshToken = await _storage.read(key: 'refresh_token');
    await clearSession(_storage);
    return refreshToken;
  }

  /// Best-effort server token revocation capped to 2.5s; never mutates local storage.
  Future<void> revokeRefreshToken(String? refreshToken, {String? baseUrl}) async {
    if (refreshToken == null || refreshToken.isEmpty) return;
    final targetBaseUrl = baseUrl ?? ApiConfig.baseUrl;
    final dio = Dio(BaseOptions(
      baseUrl: targetBaseUrl,
      connectTimeout: _logoutTimeout,
      receiveTimeout: _logoutTimeout,
      sendTimeout: _logoutTimeout,
      headers: {'Content-Type': 'application/json'},
    ));
    try {
      await dio
          .post('/auth/logout', data: {'refreshToken': refreshToken})
          .timeout(_logoutTimeout);
    } catch (_) {
      // Best-effort revocation; local session is already cleared.
    } finally {
      dio.close(force: true);
    }
  }

  Future<void> logout() async {
    final origin = ApiConfig.baseUrl;
    final refreshToken = await clearLocalSession();
    await revokeRefreshToken(refreshToken, baseUrl: origin);
  }

  Future<String?> getToken() => _storage.read(key: 'access_token');
  Future<String?> getRefreshToken() => _storage.read(key: 'refresh_token');
  Future<String?> getUsername() => _storage.read(key: 'username');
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
