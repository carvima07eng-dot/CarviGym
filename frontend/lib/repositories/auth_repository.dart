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
  String? _pendingRevokeAccessToken;

  AuthRepository(this._dio, FlutterSecureStorage storage)
      : _storage = storage is SafeStorage ? storage : SafeStorage(storage);

  Future<AuthResponse> login(LoginRequest request) async {
    final response = await _dio.post('/auth/login', data: request.toJson());
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    final auth = AuthResponse.fromJson(map);
    await _saveTokens(auth);
    return auth;
  }

  Future<AuthResponse> register(RegisterRequest request) async {
    final response = await _dio.post('/auth/register', data: request.toJson());
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    final auth = AuthResponse.fromJson(map);
    await _saveTokens(auth);
    return auth;
  }

  /// Captures the current `refresh_token` (and optionally `access_token` when
  /// [captureAccessForRevoke] is true for immediate `/auth/logout` revocation)
  /// and clears the local session FIRST so a slow or failing `/auth/logout`
  /// request can never wipe a subsequent login.
  Future<String?> clearLocalSession({bool captureAccessForRevoke = false}) async {
    final accessToken =
        captureAccessForRevoke ? await _storage.read(key: 'access_token') : null;
    final refreshToken = await _storage.read(key: 'refresh_token');
    _pendingRevokeAccessToken =
        (captureAccessForRevoke && accessToken != null && accessToken.isNotEmpty)
            ? accessToken
            : null;
    await clearSession(_storage);
    return refreshToken;
  }

  /// Explicitly clears any in-memory access token captured for logout revocation
  /// so no JWT ever lingers in RAM (even if a test subclass overrides
  /// [revokeRefreshToken] without calling `super`).
  void clearPendingRevokeToken() {
    _pendingRevokeAccessToken = null;
  }

  static void _rejectCaptivePortalPayload(Response<dynamic> response) {
    final data = response.data;
    if (data is String && data.trim().isNotEmpty) {
      // 204 endpoints should return empty body or valid JSON object, never HTML.
      expectJsonMap(data, requestOptions: response.requestOptions);
    }
  }

  /// Returns `true` if any persisted session key currently exists in storage.
  Future<bool> hasAnySessionKey() async {
    for (final key in sessionKeys) {
      final value = await _storage.read(key: key);
      if (value != null && value.isNotEmpty) return true;
    }
    return false;
  }

  /// Best-effort server token revocation capped to 2.5s; never mutates local
  /// storage. Signature preserved for subclass compatibility; automatically
  /// attaches the captured `Authorization: Bearer` header when available.
  Future<void> revokeRefreshToken(String? refreshToken, {String? baseUrl}) {
    final accessToken = _pendingRevokeAccessToken;
    _pendingRevokeAccessToken = null;
    return revokeSessionTokens(
      refreshToken: refreshToken,
      accessToken: accessToken,
      baseUrl: baseUrl,
    );
  }

  /// Revokes both refresh family and active access JWT `jti` on `/auth/logout`.
  /// Refresh token is optional: when missing/not provided, send no JSON body and
  /// still revoke the presented access token when available.
  Future<void> revokeSessionTokens({
    String? refreshToken,
    String? accessToken,
    String? baseUrl,
  }) async {
    final normalizedRefreshToken = refreshToken?.trim();
    final hasRefresh =
        normalizedRefreshToken != null && normalizedRefreshToken.isNotEmpty;
    final hasAccess = accessToken != null && accessToken.isNotEmpty;
    if (!hasRefresh && !hasAccess) return;
    final targetBaseUrl = baseUrl ?? ApiConfig.baseUrl;
    final dio = Dio(BaseOptions(
      baseUrl: targetBaseUrl,
      connectTimeout: _logoutTimeout,
      receiveTimeout: _logoutTimeout,
      sendTimeout: _logoutTimeout,
      headers: {
        if (hasRefresh) 'Content-Type': 'application/json',
        if (hasAccess) 'Authorization': 'Bearer $accessToken',
      },
    ));
    try {
      await dio
          .post(
            '/auth/logout',
            data: hasRefresh ? {'refreshToken': normalizedRefreshToken} : null,
          )
          .timeout(_logoutTimeout);
    } catch (_) {
      // Best-effort revocation; local session is already cleared.
    } finally {
      dio.close(force: true);
    }
  }

  Future<void> logout() async {
    final origin = ApiConfig.baseUrl;
    final refreshToken = await clearLocalSession(captureAccessForRevoke: true);
    try {
      await revokeRefreshToken(refreshToken, baseUrl: origin);
    } finally {
      clearPendingRevokeToken();
    }
  }

  /// Revokes every refresh token family and increments `tokenVersion` on server.
  Future<void> logoutAll() async {
    final response = await _dio.post('/auth/logout-all');
    _rejectCaptivePortalPayload(response);
  }

  /// Updates account password and invalidates all existing sessions on server.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final response = await _dio.post(
      '/auth/change-password',
      data: {
        'currentPassword': currentPassword,
        'newPassword': newPassword,
      },
    );
    _rejectCaptivePortalPayload(response);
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
