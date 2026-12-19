import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import '../config/api_config.dart';
import '../providers/auth_provider.dart';
import '../services/safe_storage.dart';

typedef RefreshDioFactory = Dio Function();

const String captivePortalErrorMessage =
    'Respuesta inesperada del servidor (comprueba si tu Wi-Fi requiere inicio de sesión)';

DioException _unexpectedPayloadException(RequestOptions? requestOptions) {
  final req = requestOptions ?? RequestOptions(path: '');
  return DioException(
    requestOptions: req,
    type: DioExceptionType.badResponse,
    response: Response<Map<String, dynamic>>(
      requestOptions: req,
      statusCode: 200,
      data: const {'error': captivePortalErrorMessage},
    ),
    error: captivePortalErrorMessage,
    message: captivePortalErrorMessage,
  );
}

/// Strictly validates that an API payload is a JSON object (`Map<String, dynamic>`).
///
/// Guards against Wi-Fi captive portals returning `200 OK` HTML login pages
/// instead of JSON by throwing a typed [DioException] (`badResponse`) with a
/// clear Spanish message.
Map<String, dynamic> expectJsonMap(
  dynamic data, {
  RequestOptions? requestOptions,
}) {
  if (data is Map<String, dynamic>) return data;
  if (data is Map) return Map<String, dynamic>.from(data);
  if (data is String) {
    final trimmed = data.trim();
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
  }
  throw _unexpectedPayloadException(requestOptions);
}

/// Strictly validates that an API payload is a JSON array (`List<dynamic>`).
///
/// Guards against Wi-Fi captive portals returning `200 OK` HTML login pages
/// instead of JSON by throwing a typed [DioException] (`badResponse`).
List<dynamic> expectJsonList(
  dynamic data, {
  RequestOptions? requestOptions,
}) {
  if (data is List<dynamic>) return data;
  if (data is String) {
    final trimmed = data.trim();
    if (trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is List) return decoded;
      } catch (_) {}
    }
  }
  throw _unexpectedPayloadException(requestOptions);
}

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
  dio.interceptors.add(TransientRetryInterceptor(dio: dio));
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
/// gym Wi-Fi drops, timeouts, captive-portal HTML, and 5xx errors return
/// [RefreshStatus.transientError] so the user is never logged out mid-workout.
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
    // Persist rotated refresh_token FIRST so a crash/Keystore fault between writes
    // never strands the client with an already-revoked single-use refresh token.
    if (newRefresh != null && newRefresh.isNotEmpty) {
      await storage.write(key: 'refresh_token', value: newRefresh);
    }
    await storage.write(key: 'access_token', value: newAccess);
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

/// Jittered exponential retry interceptor for idempotent `GET`/`HEAD` requests on
/// transient network timeouts, connection drops, and gateway errors (502/503/504).
class TransientRetryInterceptor extends Interceptor {
  final Dio dio;
  final int maxRetries;
  final Duration baseDelay;
  final Random _random;

  TransientRetryInterceptor({
    required this.dio,
    this.maxRetries = 2,
    this.baseDelay = const Duration(milliseconds: 300),
    Random? random,
  }) : _random = random ?? Random();

  static bool _isIdempotent(RequestOptions options) {
    final method = options.method.toUpperCase();
    return method == 'GET' || method == 'HEAD';
  }

  static bool _isTransientError(DioException err) {
    switch (err.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return true;
      case DioExceptionType.badResponse:
        final status = err.response?.statusCode;
        return status == 502 || status == 503 || status == 504;
      default:
        return false;
    }
  }

  Duration _computeJitteredDelay(int attempt) {
    final expMs = baseDelay.inMilliseconds * (1 << attempt);
    final jitter = 0.75 + _random.nextDouble() * 0.5; // [0.75, 1.25)
    return Duration(milliseconds: max(1, (expMs * jitter).round()));
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    if (!_isIdempotent(options) ||
        !_isTransientError(err) ||
        options.extra['disableRetry'] == true) {
      return handler.next(err);
    }

    final cancelToken = options.cancelToken;
    if (cancelToken?.isCancelled ?? false) {
      return handler.next(err);
    }

    final attempt = (options.extra['_retryAttempt'] as int?) ?? 0;
    if (attempt >= maxRetries) {
      return handler.next(err);
    }

    final delay = _computeJitteredDelay(attempt);
    try {
      if (cancelToken != null) {
        await Future.any<void>([
          Future<void>.delayed(delay),
          cancelToken.whenCancel.then((_) {}),
        ]);
      } else {
        await Future<void>.delayed(delay);
      }
    } catch (_) {}

    if (cancelToken?.isCancelled ?? false) {
      return handler.next(err);
    }

    options.extra['_retryAttempt'] = attempt + 1;
    try {
      final response = await dio.fetch<dynamic>(options);
      return handler.resolve(response);
    } on DioException catch (retryErr) {
      return handler.next(retryErr);
    } catch (_) {
      return handler.next(err);
    }
  }
}

class AuthInterceptor extends Interceptor {
  static const Set<String> _publicAuthPaths = {
    '/auth/login',
    '/auth/register',
    '/auth/refresh',
    '/auth/logout',
  };

  static const Set<String> _noBearerPaths = {
    '/auth/login',
    '/auth/register',
    '/auth/refresh',
    '/health',
  };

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

  static String _normalizedPath(RequestOptions options) {
    var raw = options.path.trim();
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      final parsed = Uri.tryParse(raw);
      if (parsed != null) raw = parsed.path;
    }
    raw = raw.split('?').first.split('#').first;
    if (!raw.startsWith('/')) raw = '/$raw';
    if (raw.length > 1) {
      raw = raw.replaceFirst(RegExp(r'/+$'), '');
    }
    if (raw == '/api') {
      return '/';
    }
    if (raw.startsWith('/api/')) {
      raw = raw.substring(4);
    }
    return raw;
  }

  /// True when a 401 response on a password-gated endpoint (`/auth/change-password`
  /// or `DELETE /users/me`) signals an incorrect current password rather than an
  /// expired/revoked JWT, so we never rotate tokens or log the user out on a typo.
  static bool _isPasswordVerificationError(DioException err) {
    if (err.response?.statusCode != 401) return false;
    final path = _normalizedPath(err.requestOptions);
    final method = err.requestOptions.method.toUpperCase();
    final isPasswordGatedRoute =
        (path == '/auth/change-password' && method == 'POST') ||
            (path == '/users/me' && method == 'DELETE');
    if (!isPasswordGatedRoute) return false;

    dynamic data = err.response?.data;
    if (data is String && data.trim().startsWith('{')) {
      try {
        data = jsonDecode(data.trim());
      } catch (_) {}
    }
    if (data is Map) {
      final text =
          '${data['error'] ?? ''} ${data['message'] ?? ''}'.toLowerCase();
      return text.contains('contraseña') ||
          text.contains('contrasena') ||
          text.contains('password');
    }
    return false;
  }

  Future<RefreshResult>? get _activeRefreshFuture =>
      _localRefreshInFlight ?? ref.read(authRefreshCoordinatorProvider).inFlight;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    options.baseUrl = ApiConfig.baseUrl;
    if (options.extra['retried'] == true) {
      return handler.next(options);
    }

    final path = _normalizedPath(options);
    if (_noBearerPaths.contains(path)) {
      // Never leak Authorization headers onto unauthenticated auth or health routes.
      options.headers.remove('Authorization');
      return handler.next(options);
    }

    final inFlight = _activeRefreshFuture;
    if (inFlight != null && !_publicAuthPaths.contains(path)) {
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
    if (_publicAuthPaths.contains(p)) return true;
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
    final isPublicAuthCall = _publicAuthPaths.contains(_normalizedPath(options));
    if (err.response?.statusCode != 401 ||
        isPublicAuthCall ||
        options.extra['retried'] == true ||
        _isPasswordVerificationError(err)) {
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
      // Transient refresh failure (timeout/network/5xx or missing access token in
      // the refresh response): preserve the session and do NOT surface the
      // original 401 to the UI.
      return handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          error: err,
          message:
              'Sesión no refrescada por un fallo transitorio; inténtalo de nuevo',
        ),
      );
    }

    // Re-check account identity after async refresh before retrying.
    final latestUserId = ref.read(currentUserIdProvider)?.toString() ??
        await storage.read(key: 'user_id');
    if (origUserId != null &&
        latestUserId != null &&
        latestUserId != origUserId) {
      return handler.next(err);
    }

    // Retry with the new access token.
    options.headers['Authorization'] = 'Bearer ${refresh.accessToken}';
    options.extra['retried'] = true;
    if (options.data is FormData) {
      final form = options.data as FormData;
      if (form.isFinalized) options.data = form.clone();
    }
    try {
      final retryDio = _dio ?? ref.read<Dio>(dioProvider);
      final response = await retryDio.fetch<dynamic>(options);
      return handler.resolve(response);
    } on DioException catch (retryErr) {
      // If even the freshly-refreshed token returns 401, verify no newer login
      // replaced it, then clear session and expire auth state cleanly.
      if (retryErr.response?.statusCode == 401 &&
          !_isPasswordVerificationError(retryErr)) {
        final latestAccess = await storage.read(key: 'access_token');
        if (latestAccess == refresh.accessToken) {
          await clearSession(storage);
          ref.read(authStateProvider.notifier).sessionExpired();
        }
      }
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
