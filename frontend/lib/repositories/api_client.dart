import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../config/api_config.dart';
import '../providers/auth_provider.dart';

final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(BaseOptions(
    baseUrl: ApiConfig.baseUrl,
    connectTimeout: ApiConfig.connectTimeout,
    receiveTimeout: ApiConfig.receiveTimeout,
    headers: {'Content-Type': 'application/json'},
  ));

  dio.interceptors.add(AuthInterceptor(ref));
  return dio;
});

final secureStorageProvider = Provider((_) => const FlutterSecureStorage());

const sessionKeys = ['access_token', 'refresh_token', 'user_id', 'username'];

Future<void> clearSession(FlutterSecureStorage storage) async {
  for (final key in sessionKeys) {
    await storage.delete(key: key);
  }
}

class AuthInterceptor extends Interceptor {
  final Ref ref;
  AuthInterceptor(this.ref);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    options.baseUrl = ApiConfig.baseUrl;
    final storage = ref.read(secureStorageProvider);
    final token = await storage.read(key: 'access_token');
    if (token != null) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    final isAuthCall = options.path.startsWith('/auth/');
    if (err.response?.statusCode != 401 || isAuthCall || options.extra['retried'] == true) {
      return handler.next(err);
    }
    final storage = ref.read(secureStorageProvider);
    final refreshToken = await storage.read(key: 'refresh_token');
    if (refreshToken != null) {
      try {
        final dio = Dio(BaseOptions(baseUrl: ApiConfig.baseUrl));
        final response = await dio.post('/auth/refresh', data: {'refreshToken': refreshToken});
        await storage.write(key: 'access_token', value: response.data['accessToken']);
        await storage.write(key: 'refresh_token', value: response.data['refreshToken']);
        options.headers['Authorization'] = 'Bearer ${response.data['accessToken']}';
        options.extra['retried'] = true;
        return handler.resolve(await ref.read(dioProvider).fetch(options));
      } catch (_) {
        // fall through to logout
      }
    }
    await clearSession(storage);
    ref.read(authStateProvider.notifier).sessionExpired();
    handler.next(err);
  }
}

String apiErrorMessage(Object error) {
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map) {
      final details = data['details'];
      if (details is Map && details.isNotEmpty) return details.values.first.toString();
      if (data['error'] != null) return data['error'].toString();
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

  PagedResponse({required this.content, required this.page, required this.size,
    required this.totalElements, required this.totalPages, required this.last});

  factory PagedResponse.fromJson(
      Map<String, dynamic> json, T Function(Map<String, dynamic>) fromJson) =>
      PagedResponse(
        content: (json['content'] as List).map((e) => fromJson(e)).toList(),
        page: json['page'] ?? 0, size: json['size'] ?? 20,
        totalElements: json['totalElements'] ?? 0,
        totalPages: json['totalPages'] ?? 0,
        last: json['last'] ?? true,
      );
}
