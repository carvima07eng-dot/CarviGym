import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import '../config/api_config.dart';
import '../providers/auth_provider.dart';
import '../services/safe_storage.dart';

typedef RefreshDioFactory = Dio Function();

final refreshDioFactoryProvider =
    Provider<RefreshDioFactory>((_) => AuthInterceptor.defaultRefreshDio);

/// Shared single-flight token refresh coordinator scoped to a [ProviderContainer].
/// Both [AuthInterceptor] and [WebSocketService] use this so REST 401 retries and
/// WebSocket reconnects never fire competing `/auth/refresh` requests.
class AuthRefreshCoordinator {
  final SafeStorage _storage;
  final RefreshDioFactory _dioFactory;
  Future<RefreshResult>? _inFlight;

  AuthRefreshCoordinator(this._storage, this._dioFactory);

  Future<RefreshResult>? get inFlight => _inFlight;

  Future<RefreshResult> refresh() {
    return _inFlight ??=
        refreshSessionTokens(_storage, dioFactory: _dioFactory)
            .whenComplete(() {
      _inFlight = null;
    });
  }
}

final authRefreshCoordinatorProvider = Provider<AuthRefreshCoordinator>((ref) {
  return AuthRefreshCoordinator(
    ref.read(secureStorageProvider),
    ref.read(refreshDioFactoryProvider),
  );
});

final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(BaseOptions(
    baseUrl: ApiConfig.baseUrl,
    connectTimeout: ApiConfig.connectTimeout,
    receiveTimeout: ApiConfig.receiveTimeout,
    sendTimeout: ApiConfig.sendTimeout,
    headers: {'Content-Type': 'application/json'},
  ));

  dio.interceptors.add(
    AuthInterceptor(
      ref,
      dio: dio,
      refreshDioFactory: ref.read(refreshDioFactoryProvider),
    ),
  );
  return dio;
});

final secureStorageProvider = Provider<SafeStorage>((_) => SafeStorage.instance);

const sessionKeys = ['access_token', 'refresh_token', 'user_id', 'username'];

Future<void> clearSession(FlutterSecureStorage storage) async {
  final safe = storage is SafeStorage ? storage : SafeStorage(storage);
  for (final key in sessionKeys) {
    await safe.delete(key: key);
  }
  safe.clearCache();
}

enum RefreshStatus { ok, unauthorized, transientError }

class RefreshResult {
  final RefreshStatus status;
  final String? accessToken;
  final String? attemptedRefreshToken;

  const RefreshResult._(
    this.status, {
    this.accessToken,
    this.attemptedRefreshToken,
  });

  const RefreshResult.ok(String token)
      : this._(RefreshStatus.ok, accessToken: token);

  const RefreshResult.unauthorized([String? refreshToken])
      : this._(RefreshStatus.unauthorized, attemptedRefreshToken: refreshToken);

  const RefreshResult.transientError() : this._(RefreshStatus.transientError);
}

/// Calls `/auth/refresh` using a standalone [Dio] and returns a typed [RefreshResult].
///
/// Only explicit HTTP 401/403 responses return [RefreshStatus.unauthorized];
/// gym Wi-Fi drops, timeouts, and 5xx errors return [RefreshStatus.transientError]
/// so the user is never logged out mid-workout.
Future<RefreshResult> refreshSessionTokens(
  SafeStorage storage, {
  RefreshDioFactory? dioFactory,
}) async {
  final refreshToken = await storage.read(key: 'refresh_token');
  if (refreshToken == null || refreshToken.isEmpty) {
    return const RefreshResult.unauthorized();
  }

  final dio = (dioFactory ?? AuthInterceptor.defaultRefreshDio)();
  try {
    final response = await dio.post(
      '/auth/refresh',
      data: {'refreshToken': refreshToken},
    );
    final data = response.data;
    final newAccess = data is Map ? data['accessToken'] as String? : null;
    final newRefresh = data is Map ? data['refreshToken'] as String? : null;
    if (newAccess == null || newAccess.isEmpty) {
      return const RefreshResult.transientError();
    }
    // Avoid restoring tokens if the user logged out or switched accounts while refresh was in flight.
    if (await storage.read(key: 'refresh_token') != refreshToken) {
      return const RefreshResult.transientError();
    }
    await storage.write(key: 'access_token', value: newAccess);
    if (newRefresh != null && newRefresh.isNotEmpty) {
      await storage.write(key: 'refresh_token', value: newRefresh);
    }
    return RefreshResult.ok(newAccess);
  } on DioException catch (e) {
    final status = e.response?.statusCode;
    if (status == 401 || status == 403) {
      return RefreshResult.unauthorized(refreshToken);
    }
    return const RefreshResult.transientError();
  } catch (_) {
    return const RefreshResult.transientError();
  } finally {
    dio.close(force: true);
  }
}

class AuthInterceptor extends Interceptor {
  final Ref ref;
  final Dio? _dio;
  final RefreshDioFactory? _customRefreshDioFactory;
  Future<RefreshResult>? _localRefreshInFlight;

  AuthInterceptor(
    this.ref, {
    Dio? dio,
    RefreshDioFactory? refreshDioFactory,
  })  : _dio = dio,
        _customRefreshDioFactory = refreshDioFactory;

  static Dio defaultRefreshDio() => Dio(BaseOptions(
        baseUrl: ApiConfig.baseUrl,
        connectTimeout: ApiConfig.connectTimeout,
        receiveTimeout: ApiConfig.receiveTimeout,
        sendTimeout: ApiConfig.sendTimeout,
        headers: {'Content-Type': 'application/json'},
      ));

  static String _normalizedPath(RequestOptions options) =>
      options.path.startsWith('/') ? options.path : '/${options.path}';

  Future<RefreshResult>? get _activeRefreshFuture =>
      _localRefreshInFlight ?? ref.read(authRefreshCoordinatorProvider).inFlight;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    options.baseUrl = ApiConfig.baseUrl;
    if (options.extra['retried'] == true) {
      return handler.next(options);
    }

    final path = _normalizedPath(options);
    final inFlight = _activeRefreshFuture;
    if (inFlight != null && !path.startsWith('/auth/')) {
      try {
        await inFlight;
      } catch (_) {}
    }

    final storage = ref.read(secureStorageProvider);
    final token = await storage.read(key: 'access_token');
    if (token != null && token.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $token';
      options.extra['auth_user_id'] =
          ref.read(currentUserIdProvider)?.toString() ??
              await storage.read(key: 'user_id');
    } else if (!_isPublicEndpoint(options)) {
      return handler.reject(DioException(
        requestOptions: options,
        type: DioExceptionType.cancel,
        error: 'Sin sesión activa',
      ));
    }
    handler.next(options);
  }

  static bool _isPublicEndpoint(RequestOptions options) {
    final p = _normalizedPath(options);
    if (p.startsWith('/auth/')) return true;
    if (options.method.toUpperCase() == 'GET' &&
        (p == '/health' ||
            p == '/exercises' ||
            p.startsWith('/exercises/') ||
            p == '/routines/public')) {
      return true;
    }
    return false;
  }

  Future<RefreshResult> _refreshAccessToken(SafeStorage storage) {
    final providerFactory = ref.read(refreshDioFactoryProvider);
    if (_customRefreshDioFactory == null ||
        identical(_customRefreshDioFactory, providerFactory)) {
      return ref.read(authRefreshCoordinatorProvider).refresh();
    }
    return _localRefreshInFlight ??=
        refreshSessionTokens(storage, dioFactory: _customRefreshDioFactory)
            .whenComplete(() {
      _localRefreshInFlight = null;
    });
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    final isAuthCall = _normalizedPath(options).startsWith('/auth/');
    if (err.response?.statusCode != 401 ||
        isAuthCall ||
        options.extra['retried'] == true) {
      return handler.next(err);
    }

    final storage = ref.read(secureStorageProvider);
    final origUserId = options.extra['auth_user_id'] as String?;
    final currentUserId = ref.read(currentUserIdProvider)?.toString() ??
        await storage.read(key: 'user_id');
    if (origUserId != null &&
        currentUserId != null &&
        currentUserId != origUserId) {
      // User switched accounts while this request was in flight; never replay under the new account.
      return handler.next(err);
    }

    final sentAuth = options.headers['Authorization'] as String?;
    final currentAccess = await storage.read(key: 'access_token');

    final RefreshResult refresh;
    if (currentAccess != null &&
        currentAccess.isNotEmpty &&
        sentAuth != 'Bearer $currentAccess') {
      refresh = RefreshResult.ok(currentAccess);
    } else {
      refresh = await _refreshAccessToken(storage);
    }

    if (refresh.status == RefreshStatus.unauthorized) {
      // Only wipe session when the refresh token is still the one that failed,
      // preventing a stale refresh error from clearing a brand-new login.
      final latestRefresh = await storage.read(key: 'refresh_token');
      final unchanged = refresh.attemptedRefreshToken == null
          ? (latestRefresh == null || latestRefresh.isEmpty)
          : latestRefresh == refresh.attemptedRefreshToken;
      if (unchanged) {
        await clearSession(storage);
        ref.read(authStateProvider.notifier).sessionExpired();
      }
      return handler.next(err);
    }

    if (refresh.status != RefreshStatus.ok || refresh.accessToken == null) {
      // Transient Wi-Fi / timeout / 5xx error: preserve session and surface error.
      return handler.next(err);
    }

    // Re-check account identity after async refresh before retrying.
    final latestUserId = ref.read(currentUserIdProvider)?.toString() ??
        await storage.read(key: 'user_id');
    if (origUserId != null &&
        latestUserId != null &&
        latestUserId != origUserId) {
      return handler.next(err);
    }

    // Retry with the new access token; never log out if the retried business call returns 4xx/5xx.
    options.headers['Authorization'] = 'Bearer ${refresh.accessToken}';
    options.extra['retried'] = true;
    if (options.data is FormData) {
      final form = options.data as FormData;
      if (form.isFinalized) options.data = form.clone();
    }
    try {
      final retryDio = _dio ?? ref.read<Dio>(dioProvider);
      final response = await retryDio.fetch(options);
      return handler.resolve(response);
    } on DioException catch (retryErr) {
      return handler.next(retryErr);
    } catch (_) {
      return handler.next(err);
    }
  }
}

/// Detects image MIME type directly from file magic bytes, falling back to [mimeType] or [filename].
DioMediaType? detectImageMediaType(Uint8List bytes,
    {String? mimeType, String? filename}) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return DioMediaType('image', 'jpeg');
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return DioMediaType('image', 'png');
  }
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38 &&
      (bytes[4] == 0x37 || bytes[4] == 0x39) &&
      bytes[5] == 0x61) {
    return DioMediaType('image', 'gif');
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return DioMediaType('image', 'webp');
  }
  if (mimeType != null && mimeType.startsWith('image/')) {
    final parts = mimeType.split(';').first.trim().toLowerCase().split('/');
    if (parts.length == 2) {
      return DioMediaType(parts[0], parts[1] == 'jpg' ? 'jpeg' : parts[1]);
    }
  }
  final lower = (filename ?? '').toLowerCase();
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
    return DioMediaType('image', 'jpeg');
  }
  if (lower.endsWith('.png')) return DioMediaType('image', 'png');
  if (lower.endsWith('.gif')) return DioMediaType('image', 'gif');
  if (lower.endsWith('.webp')) return DioMediaType('image', 'webp');
  return null;
}

Future<MultipartFile> multipartImageFromXFile(XFile file) async {
  final bytes = await file.readAsBytes();
  final contentType =
      detectImageMediaType(bytes, mimeType: file.mimeType, filename: file.name);
  return MultipartFile.fromBytes(bytes,
      filename: file.name, contentType: contentType);
}

String apiErrorMessage(Object error) {
  if (error is DioException) {
    if (error.type == DioExceptionType.cancel) {
      final reason = error.error;
      if (reason is String && reason.trim().isNotEmpty) return reason.trim();
      return 'Solicitud cancelada';
    }

    dynamic data = error.response?.data;
    if (data is String && data.trim().isNotEmpty) {
      final trimmed = data.trim();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          data = jsonDecode(trimmed);
        } catch (_) {}
      }
    }
    if (data is Map) {
      final details = data['details'];
      if (details is Map && details.isNotEmpty) {
        final first = details.values.first?.toString().trim();
        if (first != null && first.isNotEmpty) return first;
      }
      final errMsg = data['error']?.toString().trim();
      if (errMsg != null && errMsg.isNotEmpty) return errMsg;
      final msg = data['message']?.toString().trim();
      if (msg != null && msg.isNotEmpty) return msg;
    }

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'Tiempo de espera agotado. Revisa tu conexión e inténtalo de nuevo';
      case DioExceptionType.connectionError:
        return 'Sin conexión con el servidor. Comprueba tu Wi-Fi o datos';
      case DioExceptionType.badCertificate:
        return 'Certificado de seguridad no válido';
      default:
        break;
    }

    if (error.response == null) return 'No se pudo conectar con el servidor';
  }
  return 'Ha ocurrido un error inesperado';
}

class PagedResponse<T> {
  final List<T> content;
  final int page;
  final int size;
  final int totalElements;
  final int totalPages;
  final bool last;

  PagedResponse({
    required this.content,
    required this.page,
    required this.size,
    required this.totalElements,
    required this.totalPages,
    required this.last,
  });

  factory PagedResponse.fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic>) fromJson,
  ) =>
      PagedResponse(
        content: ((json['content'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        page: (json['page'] as num?)?.toInt() ?? 0,
        size: (json['size'] as num?)?.toInt() ?? 20,
        totalElements: (json['totalElements'] as num?)?.toInt() ?? 0,
        totalPages: (json['totalPages'] as num?)?.toInt() ?? 0,
        last: json['last'] as bool? ?? true,
      );
}
