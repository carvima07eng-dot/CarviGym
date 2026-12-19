import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:carvigym/config/api_config.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/services/local_server.dart';
import 'package:carvigym/services/report_exporter.dart';
import 'package:carvigym/services/report_exporter_io.dart' as report_exporter_io;
import 'package:carvigym/services/safe_storage.dart';
import 'package:carvigym/services/server_discovery.dart';
import 'package:carvigym/services/websocket_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> data;
  int readCalls = 0;
  int writeCalls = 0;
  int deleteCalls = 0;
  int deleteAllCalls = 0;
  Object? throwOnRead;
  Object? throwOnWrite;

  _InMemorySecureStorage([Map<String, String>? initial])
      : data = Map<String, String>.from(initial ?? const {});

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    readCalls++;
    if (throwOnRead != null) throw throwOnRead!;
    return data[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    writeCalls++;
    if (throwOnWrite != null) throw throwOnWrite!;
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deleteCalls++;
    data.remove(key);
  }

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deleteAllCalls++;
    data.clear();
  }
}

typedef _AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class _MockHttpAdapter implements HttpClientAdapter {
  final _AdapterHandler handler;
  _MockHttpAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, dynamic> body, int statusCode) =>
    ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

String _buildFakeJwt(Map<String, dynamic> payload) {
  final header = base64Url
      .encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})))
      .replaceAll('=', '');
  final body = base64Url
      .encode(utf8.encode(jsonEncode(payload)))
      .replaceAll('=', '');
  return '$header.$body.signature';
}

void main() {
  group('SafeStorage', () {
    test('recovers from corrupted keystore PlatformException by wiping store and returning null', () async {
      final raw = _InMemorySecureStorage({'access_token': 'corrupted'})
        ..throwOnRead = PlatformException(code: 'DecryptionError', message: 'BadPaddingException');
      final safe = SafeStorage(raw);

      final result = await safe.read(key: 'access_token');
      expect(result, isNull);
      expect(raw.deleteAllCalls, 1);
      expect(raw.data, isEmpty);
    });

    test('handles MissingPluginException and non-HTTPS Web errors gracefully', () async {
      final rawMissing = _InMemorySecureStorage()
        ..throwOnRead = MissingPluginException('No plugin registered');
      final safeMissing = SafeStorage(rawMissing);
      expect(await safeMissing.read(key: 'access_token'), isNull);
      expect(rawMissing.deleteAllCalls, 0);

      final rawWeb = _InMemorySecureStorage()
        ..throwOnRead = StateError('crypto.subtle is undefined');
      final safeWeb = SafeStorage(rawWeb);
      expect(await safeWeb.read(key: 'access_token'), isNull);
      expect(rawWeb.deleteAllCalls, 1);
    });

    test('filters flutter_secure_storage 9.2.4 "Data has been reset" sentinel as null', () async {
      final raw = _InMemorySecureStorage({
        'access_token': 'Data has been reset',
        'refresh_token': '  Data has been reset  ',
      });
      final safe = SafeStorage(raw);

      expect(await safe.read(key: 'access_token'), isNull);
      expect(await safe.read(key: 'refresh_token'), isNull);
      expect(raw.data.containsKey('access_token'), isFalse);
      expect(raw.data.containsKey('refresh_token'), isFalse);
    });

    test('caches access_token in memory and invalidates on write, delete and clearSession', () async {
      final raw = _InMemorySecureStorage({
        'access_token': 'tok-1',
        'refresh_token': 'ref-1',
        'user_id': '42',
        'username': 'carlos',
      });
      final safe = SafeStorage(raw);

      // 10 consecutive reads hit underlying storage only ONCE.
      for (var i = 0; i < 10; i++) {
        expect(await safe.read(key: 'access_token'), 'tok-1');
      }
      expect(raw.readCalls, 1);

      // Writing a new access_token immediately updates the cache.
      await safe.write(key: 'access_token', value: 'tok-2');
      expect(await safe.read(key: 'access_token'), 'tok-2');
      expect(raw.readCalls, 1);

      // Deleting clears the cache.
      await safe.delete(key: 'access_token');
      expect(await safe.read(key: 'access_token'), isNull);
      expect(raw.readCalls, 2);

      // clearSession wipes all session keys and clears the cache.
      await safe.write(key: 'access_token', value: 'tok-3');
      expect(await safe.read(key: 'access_token'), 'tok-3');
      await clearSession(safe);
      expect(await safe.read(key: 'access_token'), isNull);
      expect(raw.data, isEmpty);
    });

    test('recovers from PlatformException on write and never persists reset sentinel', () async {
      final raw = _InMemorySecureStorage({'access_token': 'old-tok'});
      var failOnce = true;
      final flaky = _FlakyWriteStorage(raw, shouldThrow: () {
        if (failOnce) {
          failOnce = false;
          return true;
        }
        return false;
      });
      final safe = SafeStorage(flaky);

      await safe.write(key: 'access_token', value: 'fresh-tok');
      expect(raw.deleteAllCalls, 1);
      expect(await safe.read(key: 'access_token'), 'fresh-tok');

      // Writing the reset sentinel must delete instead of persisting it.
      await safe.write(key: 'access_token', value: SafeStorage.resetSentinel);
      expect(await safe.read(key: 'access_token'), isNull);
      expect(raw.data.containsKey('access_token'), isFalse);
    });

    test('concurrent delete/clearCache during slow write never resurrects stale access_token', () async {
      final writeGate = Completer<void>();
      final raw = _DelayedWriteStorage(writeGate);
      final safe = SafeStorage(raw);

      final pendingWrite = safe.write(key: 'access_token', value: 'stale-tok');
      await Future<void>.delayed(const Duration(milliseconds: 5));

      // Logout clears the token while the earlier write is still in flight.
      await safe.delete(key: 'access_token');
      writeGate.complete();
      await pendingWrite;

      // In-memory cache MUST stay null rather than resurrecting 'stale-tok'.
      raw.data.remove('access_token');
      expect(await safe.read(key: 'access_token'), isNull);
    });

    test('failing non-access read where deleteAll also fails preserves RAM access_token', () async {
      final raw = _WebHttpBrokenStorage();
      final safe = SafeStorage(raw);

      await safe.write(key: 'access_token', value: 'ram-only-tok');
      expect(await safe.read(key: 'server_host'), isNull);
      expect(await safe.read(key: 'access_token'), 'ram-only-tok');
    });
  });

  group('apiErrorMessage', () {
    final req = RequestOptions(path: '/organizations/1/export/report.html');

    test('decodes JSON string payloads returned on ResponseType.plain endpoints', () {
      final err1 = DioException(
        requestOptions: req,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: req,
          statusCode: 403,
          data: '{"error":"Solo administradores del club pueden exportar informes"}',
        ),
      );
      expect(apiErrorMessage(err1), 'Solo administradores del club pueden exportar informes');

      final err2 = DioException(
        requestOptions: req,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: req,
          statusCode: 400,
          data: '{"details":{"email":"Formato de email no válido"}}',
        ),
      );
      expect(apiErrorMessage(err2), 'Formato de email no válido');

      final errHtml = DioException(
        requestOptions: req,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: req,
          statusCode: 502,
          data: '<html><body>Bad Gateway</body></html>',
        ),
      );
      expect(apiErrorMessage(errHtml), 'Ha ocurrido un error inesperado');

      final errEmptyErrorField = DioException(
        requestOptions: req,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: req,
          statusCode: 400,
          data: '{"error":"   ","message":"Mensaje real del servidor"}',
        ),
      );
      expect(apiErrorMessage(errEmptyErrorField), 'Mensaje real del servidor');
    });

    test('differentiates cancel, timeout and offline connection errors', () {
      final cancelWithReason = DioException(
        requestOptions: req,
        type: DioExceptionType.cancel,
        error: 'Sin sesión activa',
      );
      final cancelBare = DioException(
        requestOptions: req,
        type: DioExceptionType.cancel,
      );
      final connTimeout = DioException(
        requestOptions: req,
        type: DioExceptionType.connectionTimeout,
      );
      final recvTimeout = DioException(
        requestOptions: req,
        type: DioExceptionType.receiveTimeout,
      );
      final sendTimeout = DioException(
        requestOptions: req,
        type: DioExceptionType.sendTimeout,
      );
      final offline = DioException(
        requestOptions: req,
        type: DioExceptionType.connectionError,
      );

      expect(apiErrorMessage(cancelWithReason), 'Sin sesión activa');
      expect(apiErrorMessage(cancelBare), 'Solicitud cancelada');
      expect(apiErrorMessage(connTimeout), contains('Tiempo de espera agotado'));
      expect(apiErrorMessage(recvTimeout), contains('Tiempo de espera agotado'));
      expect(apiErrorMessage(sendTimeout), contains('Tiempo de espera agotado'));
      expect(apiErrorMessage(offline), contains('Sin conexión'));
      expect(apiErrorMessage(Exception('boom')), 'Ha ocurrido un error inesperado');
    });
  });

  group('AuthInterceptor resilient gym Wi-Fi refresh', () {
    Future<({ProviderContainer container, SafeStorage storage, Dio dio})> setupAuthTest({
      required _AdapterHandler apiHandler,
      required _AdapterHandler refreshHandler,
      Map<String, String>? initialTokens,
    }) async {
      final raw = _InMemorySecureStorage(initialTokens ?? {
        'access_token': 'expired-access',
        'refresh_token': 'valid-refresh',
        'user_id': '7',
        'username': 'atleta',
      });
      final safe = SafeStorage(raw);

      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        refreshDioFactoryProvider.overrideWithValue(() {
          final d = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'));
          d.httpClientAdapter = _MockHttpAdapter(refreshHandler);
          return d;
        }),
      ]);

      final dio = container.read(dioProvider);
      dio.httpClientAdapter = _MockHttpAdapter(apiHandler);

      // Initialize AuthNotifier so it loads the existing logged-in session.
      container.read(authStateProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(currentUserIdProvider), 7);

      return (container: container, storage: safe, dio: dio);
    }

    test('transient gym Wi-Fi timeout on refresh does NOT log the user out', () async {
      final env = await setupAuthTest(
        apiHandler: (opts) async => _jsonBody({'error': 'Token expirado'}, 401),
        refreshHandler: (opts) async {
          throw DioException(
            requestOptions: opts,
            type: DioExceptionType.connectionTimeout,
          );
        },
      );
      addTearDown(env.container.dispose);

      await expectLater(env.dio.get('/workouts'), throwsA(isA<DioException>()));

      // Session MUST remain intact after a transient Wi-Fi timeout.
      expect(env.container.read(currentUserIdProvider), 7);
      expect(await env.storage.read(key: 'access_token'), 'expired-access');
      expect(await env.storage.read(key: 'refresh_token'), 'valid-refresh');
    });

    test('transient HTTP 503 on refresh does NOT log the user out', () async {
      final env = await setupAuthTest(
        apiHandler: (opts) async => _jsonBody({'error': 'Token expirado'}, 401),
        refreshHandler: (opts) async => _jsonBody({'error': 'Servicio ocupado'}, 503),
      );
      addTearDown(env.container.dispose);

      await expectLater(env.dio.get('/workouts'), throwsA(isA<DioException>()));

      expect(env.container.read(currentUserIdProvider), 7);
      expect(await env.storage.read(key: 'refresh_token'), 'valid-refresh');
    });

    test('explicit HTTP 401 on refresh DOES clear session and expire auth state', () async {
      final env = await setupAuthTest(
        apiHandler: (opts) async => _jsonBody({'error': 'Token expirado'}, 401),
        refreshHandler: (opts) async => _jsonBody({'error': 'Refresh inválido'}, 401),
      );
      addTearDown(env.container.dispose);

      await expectLater(env.dio.get('/workouts'), throwsA(isA<DioException>()));

      expect(env.container.read(currentUserIdProvider), isNull);
      expect(await env.storage.read(key: 'access_token'), isNull);
      expect(await env.storage.read(key: 'refresh_token'), isNull);
    });

    test('explicit HTTP 403 on refresh DOES clear session and expire auth state', () async {
      final env = await setupAuthTest(
        apiHandler: (opts) async => _jsonBody({'error': 'Token expirado'}, 401),
        refreshHandler: (opts) async => _jsonBody({'error': 'Cuenta bloqueada'}, 403),
      );
      addTearDown(env.container.dispose);

      await expectLater(env.dio.get('/workouts'), throwsA(isA<DioException>()));

      expect(env.container.read(currentUserIdProvider), isNull);
      expect(await env.storage.read(key: 'access_token'), isNull);
      expect(await env.storage.read(key: 'refresh_token'), isNull);
    });

    test('allows unauthenticated GET /health and /exercises but cancels private endpoints', () async {
      final raw = _InMemorySecureStorage();
      final safe = SafeStorage(raw);
      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
      ]);
      addTearDown(container.dispose);

      final dio = container.read(dioProvider);
      dio.httpClientAdapter = _MockHttpAdapter((opts) async => _jsonBody({'ok': true}, 200));

      final healthRes = await dio.get('/health');
      final exRes = await dio.get('/exercises');
      expect(healthRes.statusCode, 200);
      expect(exRes.statusCode, 200);

      await expectLater(
        dio.get('/workouts'),
        throwsA(isA<DioException>()
            .having((e) => e.type, 'type', DioExceptionType.cancel)
            .having((e) => apiErrorMessage(e), 'message', 'Sin sesión activa')),
      );
    });

    test('stale 401 refresh does NOT wipe a newer login whose refresh_token changed', () async {
      final refreshGate = Completer<void>();
      late SafeStorage storageRef;

      final env = await setupAuthTest(
        apiHandler: (opts) async => _jsonBody({'error': 'Token expirado'}, 401),
        refreshHandler: (opts) async {
          await refreshGate.future;
          return _jsonBody({'error': 'Revoked old token'}, 401);
        },
      );
      storageRef = env.storage;
      addTearDown(env.container.dispose);

      final pending = env.dio.get('/workouts').then<Object?>(
            (v) => v,
            onError: (Object e) => e,
          );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Simulate user signing into a fresh session before the old refresh returns 401.
      await storageRef.write(key: 'access_token', value: 'brand-new-access');
      await storageRef.write(key: 'refresh_token', value: 'brand-new-refresh');
      refreshGate.complete();

      final outcome = await pending;
      expect(outcome, isA<DioException>());
      expect(env.container.read(currentUserIdProvider), 7);
      expect(await storageRef.read(key: 'access_token'), 'brand-new-access');
      expect(await storageRef.read(key: 'refresh_token'), 'brand-new-refresh');
    });

    test('successful refresh retries original request and queues parallel requests until refreshed', () async {
      final refreshGate = Completer<void>();
      var refreshCalls = 0;
      final seenAuthHeaders = <String?>[];

      final env = await setupAuthTest(
        apiHandler: (opts) async {
          final auth = opts.headers['Authorization'] as String?;
          seenAuthHeaders.add(auth);
          if (auth == 'Bearer fresh-access') {
            return _jsonBody({'ok': true, 'path': opts.path}, 200);
          }
          return _jsonBody({'error': 'Expired'}, 401);
        },
        refreshHandler: (opts) async {
          refreshCalls++;
          await refreshGate.future;
          return _jsonBody({
            'accessToken': 'fresh-access',
            'refreshToken': 'rotated-refresh',
          }, 200);
        },
      );
      addTearDown(env.container.dispose);

      // Fire first request (hits 401 -> starts refresh).
      final req1 = env.dio.get('/workouts');
      await Future<void>.delayed(const Duration(milliseconds: 15));

      // Fire second parallel request while refresh is in flight; onRequest must await refresh.
      final req2 = env.dio.get('/stats');
      await Future<void>.delayed(const Duration(milliseconds: 15));

      refreshGate.complete();
      final responses = await Future.wait([req1, req2]);

      expect(refreshCalls, 1);
      expect(responses[0].statusCode, 200);
      expect(responses[1].statusCode, 200);
      // Only req1 sent the expired token once; req2 waited and went directly with fresh-access.
      expect(seenAuthHeaders.where((h) => h == 'Bearer expired-access').length, 1);
      expect(seenAuthHeaders.where((h) => h == 'Bearer fresh-access').length, 2);
      expect(await env.storage.read(key: 'refresh_token'), 'rotated-refresh');
    });

    test('never replays a stale 401 request under a different logged-in account', () async {
      final apiGate = Completer<void>();
      final seenHeaders = <String?>[];
      late ProviderContainer container;
      late SafeStorage storage;

      final raw = _InMemorySecureStorage({
        'access_token': 'user-7-tok',
        'refresh_token': 'user-7-ref',
        'user_id': '7',
        'username': 'user7',
      });
      storage = SafeStorage(raw);

      late _MutableAuthNotifier authNotifier;

      container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(storage),
        authStateProvider.overrideWith((ref) {
          authNotifier = _MutableAuthNotifier(
            ref,
            storage,
            AuthResponse(
              accessToken: 'user-7-tok',
              refreshToken: 'user-7-ref',
              userId: 7,
              username: 'user7',
            ),
          );
          return authNotifier;
        }),
      ]);
      addTearDown(container.dispose);
      container.read(authStateProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final dio = container.read(dioProvider);
      dio.httpClientAdapter = _MockHttpAdapter((opts) async {
        seenHeaders.add(opts.headers['Authorization'] as String?);
        await apiGate.future;
        return _jsonBody({'error': 'Unauthorized'}, 401);
      });

      final pending = dio.delete('/posts/99').then<Object?>(
            (v) => v,
            onError: (Object e) => e,
          );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Switch account to User 99 before User 7's 401 response arrives.
      await storage.write(key: 'access_token', value: 'user-99-tok');
      await storage.write(key: 'refresh_token', value: 'user-99-ref');
      await storage.write(key: 'user_id', value: '99');
      authNotifier.setAuth(AuthResponse(
        accessToken: 'user-99-tok',
        refreshToken: 'user-99-ref',
        userId: 99,
        username: 'user99',
      ));

      apiGate.complete();
      final result = await pending;
      expect(result, isA<DioException>());
      // Must NOT have replayed DELETE /posts/99 with User 99's token!
      expect(seenHeaders, ['Bearer user-7-tok']);
    });

    test('shares single-flight refresh coordinator between AuthInterceptor and WebSocketService', () async {
      final refreshGate = Completer<void>();
      var refreshCalls = 0;

      final env = await setupAuthTest(
        apiHandler: (opts) async {
          if (opts.headers['Authorization'] == 'Bearer shared-fresh') {
            return _jsonBody({'ok': true}, 200);
          }
          return _jsonBody({'error': 'Expired'}, 401);
        },
        refreshHandler: (opts) async {
          refreshCalls++;
          await refreshGate.future;
          return _jsonBody({
            'accessToken': 'shared-fresh',
            'refreshToken': 'valid-refresh',
          }, 200);
        },
      );
      addTearDown(env.container.dispose);

      // Trigger REST 401 refresh AND coordinator refresh concurrently (simulating WS + REST).
      final restCall = env.dio.get('/workouts');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final wsRefresh = env.container.read(authRefreshCoordinatorProvider).refresh();
      await Future<void>.delayed(const Duration(milliseconds: 10));

      refreshGate.complete();
      final restRes = await restCall;
      final wsRes = await wsRefresh;

      expect(refreshCalls, 1);
      expect(restRes.statusCode, 200);
      expect(wsRes.status, RefreshStatus.ok);
      expect(wsRes.accessToken, 'shared-fresh');
    });
  });

  group('AuthRepository & AuthNotifier logout ordering', () {
    test('clears local tokens and auth state immediately before remote revocation', () async {
      final raw = _InMemorySecureStorage({
        'access_token': 'tok-abc',
        'refresh_token': 'ref-abc',
        'user_id': '9',
        'username': 'maria',
      });
      final safe = SafeStorage(raw);
      final revokeStarted = Completer<void>();
      final revokeRelease = Completer<void>();
      var stateAtRevokeStart = -1;
      String? tokenAtRevokeStart = 'not-checked';

      late ProviderContainer container;
      final repo = _TrackingLogoutAuthRepository(
        Dio(),
        safe,
        onRevoke: (token, {String? baseUrl}) async {
          tokenAtRevokeStart = await safe.read(key: 'access_token');
          stateAtRevokeStart = container.read(currentUserIdProvider) ?? -999;
          revokeStarted.complete();
          await revokeRelease.future;
        },
      );

      container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        authRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(container.dispose);

      container.read(authStateProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(currentUserIdProvider), 9);

      final logoutFuture = container.read(authStateProvider.notifier).logout();
      await revokeStarted.future;

      // Before remote /auth/logout completes, local storage and auth state MUST already be cleared.
      expect(tokenAtRevokeStart, isNull);
      expect(stateAtRevokeStart, -999);
      expect(container.read(currentUserIdProvider), isNull);

      revokeRelease.complete();
      await logoutFuture;
    });

    test('revokes against explicit revokeBaseUrl even after ApiConfig host changed', () async {
      final raw = _InMemorySecureStorage({
        'access_token': 'tok-1',
        'refresh_token': 'ref-1',
        'user_id': '9',
        'username': 'maria',
      });
      final safe = SafeStorage(raw);
      String? revokedBaseUrl;
      String? revokedToken;

      final repo = _TrackingLogoutAuthRepository(
        Dio(),
        safe,
        onRevoke: (token, {String? baseUrl}) async {
          revokedToken = token;
          revokedBaseUrl = baseUrl;
        },
      );

      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        authRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(container.dispose);

      container.read(authStateProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      await container
          .read(authStateProvider.notifier)
          .logout(revokeBaseUrl: 'http://192.168.1.50:8080/api');

      expect(revokedToken, 'ref-1');
      expect(revokedBaseUrl, 'http://192.168.1.50:8080/api');
      expect(container.read(currentUserIdProvider), isNull);
    });
  });

  group('LocalServer virtual / VPN NIC filter', () {
    test('identifies VPN, tunnel, hypervisor and container adapters as virtual', () {
      expect(LocalServer.isVirtualInterface('NordLynx', '10.5.0.2'), isTrue);
      expect(LocalServer.isVirtualInterface('Tailscale', '100.80.12.4'), isTrue);
      expect(LocalServer.isVirtualInterface('WireGuard Tunnel', '10.0.0.2'), isTrue);
      expect(LocalServer.isVirtualInterface('ZeroTier One [abc]', '10.147.20.5'), isTrue);
      expect(LocalServer.isVirtualInterface('OpenVPN TAP-Windows6', '10.8.0.6'), isTrue);
      expect(LocalServer.isVirtualInterface('tun0', '10.9.0.1'), isTrue);
      expect(LocalServer.isVirtualInterface('tap0', '192.168.100.2'), isTrue);
      expect(LocalServer.isVirtualInterface('docker0', '172.17.0.1'), isTrue);
      expect(LocalServer.isVirtualInterface('vEthernet (Default Switch)', '172.24.16.1'), isTrue);
      expect(LocalServer.isVirtualInterface('vEthernet (WSL)', '172.28.112.1'), isTrue);
      expect(LocalServer.isVirtualInterface('VMware Network Adapter VMnet8', '192.168.133.1'), isTrue);
      expect(LocalServer.isVirtualInterface('Ethernet 2', '192.168.56.1'), isTrue);
      // CGNAT 100.64.0.0/10 boundaries
      expect(LocalServer.isVirtualInterface('Unknown NIC', '100.64.0.1'), isTrue);
      expect(LocalServer.isVirtualInterface('Unknown NIC', '100.127.255.254'), isTrue);
      // Docker/Hyper-V 172.17-31.x.x boundaries
      expect(LocalServer.isVirtualInterface('Unknown NIC', '172.17.0.1'), isTrue);
      expect(LocalServer.isVirtualInterface('Unknown NIC', '172.31.255.1'), isTrue);
    });

    test('keeps genuine Wi-Fi and Ethernet LAN interfaces', () {
      expect(LocalServer.isVirtualInterface('Wi-Fi', '192.168.1.45'), isFalse);
      expect(LocalServer.isVirtualInterface('Ethernet', '192.168.0.102'), isFalse);
      expect(LocalServer.isVirtualInterface('en0', '10.0.1.25'), isFalse);
      expect(LocalServer.isVirtualInterface('Ethernet', '172.16.5.20'), isFalse);
      expect(LocalServer.isVirtualInterface('Ethernet', '100.63.1.1'), isFalse);
      expect(LocalServer.isVirtualInterface('Ethernet', '100.128.1.1'), isFalse);
    });

    test('extracts Spring Boot FailureAnalysisReporter Description from stdout ring buffer', () {
      const springOut = [
        '***************************',
        'APPLICATION FAILED TO START',
        '***************************',
        'Description:',
        'Web server failed to start. Port 8080 was already in use.',
        'Action:',
        'Identify and stop the process that is listening on port 8080.',
      ];
      expect(
        LocalServer.extractFailureReason(springOut, 1),
        'Web server failed to start. Port 8080 was already in use.',
      );
      expect(
        LocalServer.extractFailureReason(const ['Error', 'Caused by: java.io.IOException: disk full'], 1),
        'Caused by: java.io.IOException: disk full',
      );
      expect(
        LocalServer.extractFailureReason(const [], 137),
        contains('137'),
      );
    });
  });

  group('ServerDiscovery live UDP + HTTP verification', () {
    test('rejects unverified/dead UDP responder and accepts HTTP-verified CarviGym server', () async {
      // 1. Healthy HTTP server speaking /api/health (bound to 0.0.0.0 like Spring Boot)
      final goodHttp = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      addTearDown(goodHttp.close);
      goodHttp.listen((req) {
        req.response
          ..statusCode = req.uri.path == '/api/health' ? 200 : 404
          ..write('{"status":"UP","service":"carvigym"}')
          ..close();
      });

      // 2. Bogus HTTP server returning 404 on both /api/health and /api/exercises
      final badHttp = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      addTearDown(badHttp.close);
      badHttp.listen((req) {
        req.response
          ..statusCode = 404
          ..close();
      });

      // 3. UDP responder on ephemeral port that replies with BOTH bogus + healthy back-to-back
      final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      addTearDown(udp.close);
      Future<void> sendReply(String text, InternetAddress address, int port) async {
        final bytes = utf8.encode(text);
        // On Windows a non-blocking UDP send can return 0 when issued immediately
        // after another send; retry until the datagram is actually accepted.
        for (var attempt = 0; attempt < 50; attempt++) {
          if (udp.send(bytes, address, port) == bytes.length) return;
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
      }
      udp.listen((event) async {
        if (event != RawSocketEvent.read) return;
        final dg = udp.receive();
        if (dg == null) return;
        if (utf8.decode(dg.data).trim() == 'CARVIGYM?') {
          await sendReply('CARVIGYM:${badHttp.port}', dg.address, dg.port);
          await sendReply('CARVIGYM:${goodHttp.port}', dg.address, dg.port);
        }
      });

      final found = await ServerDiscovery.find(
        timeout: const Duration(seconds: 3),
        port: udp.port,
        targetAddresses: const ['127.0.0.1'],
      );
      expect(found, '127.0.0.1:${goodHttp.port}');
    });
  });

  group('WebSocketService utilities & safety', () {
    test('detects expired, soon-to-expire and malformed JWTs accurately', () {
      final now = DateTime.utc(2026, 6, 1, 12, 0, 0);
      final validJwt = _buildFakeJwt({
        'sub': '1',
        'exp': now.add(const Duration(minutes: 10)).millisecondsSinceEpoch ~/ 1000,
      });
      final soonExpiringJwt = _buildFakeJwt({
        'sub': '1',
        'exp': now.add(const Duration(seconds: 20)).millisecondsSinceEpoch ~/ 1000,
      });
      final expiredJwt = _buildFakeJwt({
        'sub': '1',
        'exp': now.subtract(const Duration(seconds: 5)).millisecondsSinceEpoch ~/ 1000,
      });
      final noExpJwt = _buildFakeJwt({'sub': '1'});

      expect(WebSocketService.isJwtExpiringSoon(validJwt, now: now), isFalse);
      expect(WebSocketService.isJwtExpiringSoon(soonExpiringJwt, now: now), isTrue);
      expect(WebSocketService.isJwtExpiringSoon(expiredJwt, now: now), isTrue);
      expect(WebSocketService.isJwtExpiringSoon(noExpJwt, now: now), isTrue);
      expect(WebSocketService.isJwtExpiringSoon('not-a-jwt', now: now), isTrue);
    });

    test('computes bounded exponential backoff with jitter between 2s and 30s', () {
      final rng = Random(42);
      final d0 = WebSocketService.computeBackoff(0, random: rng);
      final d1 = WebSocketService.computeBackoff(1, random: rng);
      final d2 = WebSocketService.computeBackoff(2, random: rng);
      final d5 = WebSocketService.computeBackoff(5, random: rng);

      expect(d0.inMilliseconds, inInclusiveRange(2000, 2400));
      expect(d1.inMilliseconds, inInclusiveRange(3200, 4800));
      expect(d2.inMilliseconds, inInclusiveRange(6400, 9600));
      expect(d5.inMilliseconds, inInclusiveRange(24000, 30000));
    });

    test('acts as safe no-op in tests and when unauthenticated', () {
      final container = ProviderContainer(overrides: [
        authStateProvider.overrideWith((ref) => _StaticAuthNotifier(ref, null)),
      ]);
      addTearDown(container.dispose);

      final ws = container.read(webSocketServiceProvider);
      final unsub = ws.subscribe('/topic/boss', (_) {});
      expect(ws.isConnected, isFalse);
      ws.send(destination: '/app/test', body: '{}');
      unsub();
    });

    test('live STOMP transport: proactive JWT refresh, ref-counted topics, drop/reconnect + onReconnect, STOMP ERROR refresh, pause/resume', () async {
      final server = await _FakeStompServer.start();
      addTearDown(server.close);

      final prevHost = ApiConfig.host;
      await ApiConfig.setHost('127.0.0.1:${server.port}');
      addTearDown(() async => ApiConfig.setHost(prevHost));

      final now = DateTime.now().toUtc();
      final expiredJwt = _buildFakeJwt({
        'sub': '42',
        'exp': now.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch ~/ 1000,
      });
      final validJwt1 = _buildFakeJwt({
        'sub': '42',
        'exp': now.add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000,
      });
      final validJwt2 = _buildFakeJwt({
        'sub': '42',
        'exp': now.add(const Duration(hours: 4)).millisecondsSinceEpoch ~/ 1000,
      });

      var refreshCount = 0;
      final raw = _InMemorySecureStorage({
        'access_token': expiredJwt,
        'refresh_token': 'ws-refresh-tok',
        'user_id': '42',
        'username': 'ws_user',
      });
      final safe = SafeStorage(raw);

      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        authStateProvider.overrideWith((ref) => _MutableAuthNotifier(
              ref,
              safe,
              AuthResponse(
                accessToken: expiredJwt,
                refreshToken: 'ws-refresh-tok',
                userId: 42,
                username: 'ws_user',
              ),
            )),
        refreshDioFactoryProvider.overrideWithValue(() {
          final d = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'));
          d.httpClientAdapter = _MockHttpAdapter((opts) async {
            refreshCount++;
            final issued = refreshCount == 1 ? validJwt1 : validJwt2;
            return _jsonBody({'accessToken': issued, 'refreshToken': 'ws-refresh-tok'}, 200);
          });
          return d;
        }),
        webSocketServiceProvider.overrideWith((ref) {
          final service = WebSocketService(
            ref,
            isTestEnv: false,
            random: Random(1),
            minBackoffOverride: const Duration(milliseconds: 80),
            maxBackoffOverride: const Duration(milliseconds: 200),
          );
          ref.onDispose(service.dispose);
          return service;
        }),
      ]);
      addTearDown(container.dispose);

      final ws = container.read(webSocketServiceProvider);
      var reconnectEvents = 0;
      final reconnectSub = ws.onReconnect.listen((_) => reconnectEvents++);
      addTearDown(reconnectSub.cancel);

      final receivedA = <String>[];
      final receivedB = <String>[];
      final msgA = Completer<void>();
      final msgB = Completer<void>();
      final msgAfterReconnect = Completer<void>();

      final unsubA = ws.subscribe('/topic/boss', (frame) {
        final body = frame.body ?? '';
        receivedA.add(body);
        if (!msgA.isCompleted) msgA.complete();
        if (body == 'after-drop' && !msgAfterReconnect.isCompleted) {
          msgAfterReconnect.complete();
        }
      });
      final unsubB = ws.subscribe('/topic/boss', (frame) {
        receivedB.add(frame.body ?? '');
        if (!msgB.isCompleted) msgB.complete();
      });

      // 1. Expired JWT must be proactively refreshed in beforeConnect before CONNECT succeeds.
      await server.waitForSubscriptions(1);
      expect(refreshCount, 1);
      expect(server.seenConnectAuthHeaders.last, 'Bearer $validJwt1');
      expect(ws.isConnected, isTrue);

      // 2. Dispatch message -> both subscribers receive it.
      server.broadcast('/topic/boss', 'raid-hit-1');
      await Future.wait([msgA.future, msgB.future]).timeout(const Duration(seconds: 3));
      expect(receivedA, ['raid-hit-1']);
      expect(receivedB, ['raid-hit-1']);

      // Unsubscribing 1 of 2 listeners keeps STOMP subscription alive.
      unsubB();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(server.unsubscribeCount, 0);

      // 3. Force server drop -> WebSocketService reconnects, re-subscribes, and emits onReconnect!
      await server.dropAllClients();
      await server.waitForSubscriptions(2);
      expect(reconnectEvents, greaterThanOrEqualTo(1));
      server.broadcast('/topic/boss', 'after-drop');
      await msgAfterReconnect.future.timeout(const Duration(seconds: 3));
      expect(receivedA, contains('after-drop'));
      expect(receivedB, ['raid-hit-1']); // unsubB did NOT receive new message.

      // 4. Pause & resume lifecycle disconnects and reconnects cleanly.
      ws.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(ws.isConnected, isFalse);
      final reconnectBeforeResume = reconnectEvents;
      // Reject validJwt1 with STOMP ERROR on resume to verify forced JWT refresh!
      server.rejectAuthHeaderOnce = 'Bearer $validJwt1';
      ws.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await server.waitForSubscriptions(3);
      expect(refreshCount, 2);
      expect(server.seenConnectAuthHeaders.last, 'Bearer $validJwt2');
      expect(reconnectEvents, greaterThan(reconnectBeforeResume));

      // 5. Removing last listener sends UNSUBSCRIBE.
      unsubA();
      await server.waitForUnsubscribes(1);
      expect(server.unsubscribeCount, 1);
    });
  });

  group('ApiConfig.isReachable health probe & fallback', () {
    test('accepts /api/health directly without hitting /api/exercises', () async {
      final paths = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((req) {
        paths.add(req.uri.path);
        req.response
          ..statusCode = req.uri.path == '/api/health' ? 200 : 500
          ..write('{"status":"UP"}')
          ..close();
      });

      final ok = await ApiConfig.isReachable('127.0.0.1:${server.port}');
      expect(ok, isTrue);
      expect(paths, ['/api/health']);
    });

    test('falls back to /api/exercises when /api/health returns 404', () async {
      final paths = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((req) {
        paths.add(req.uri.path);
        req.response
          ..statusCode = req.uri.path == '/api/exercises' ? 200 : 404
          ..write('[]')
          ..close();
      });

      final ok = await ApiConfig.isReachable('127.0.0.1:${server.port}');
      expect(ok, isTrue);
      expect(paths, ['/api/health', '/api/exercises']);
    });
  });

  group('ReportExporter', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('carvigym_exporter_test_');
      report_exporter_io.outputDirectoryProvider = () => tempDir;
    });

    tearDown(() async {
      report_exporter_io.outputDirectoryProvider = null;
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('saves UTF-8 report safely with sanitized filename on desktop', () async {
      final result = await ReportExporter.saveAndOpenReport(
        filename: '../carvigym_test_report:2026.html',
        content: '<h1>CarviGym Informe Ejecutivo</h1><p>Retención: 94%</p>',
        openInBrowser: false,
      );

      expect(result.savedPath, isNotNull);
      expect(result.copiedToClipboard, isFalse);
      expect(result.opened, isFalse);

      final file = File(result.savedPath!);
      addTearDown(() async {
        if (await file.exists()) await file.delete();
      });

      expect(await file.exists(), isTrue);
      expect(file.path, isNot(contains('..')));
      expect(await file.readAsString(encoding: utf8), contains('Retención: 94%'));
    });

    test('sanitizes Windows reserved device names and trailing dots cleanly', () async {
      final resReserved = await ReportExporter.saveAndOpenReport(
        filename: 'CON.html',
        content: '<p>safe</p>',
        openInBrowser: false,
      );
      final resDots = await ReportExporter.saveAndOpenReport(
        filename: '...',
        content: 'dots fallback',
        openInBrowser: false,
      );
      expect(resReserved.savedPath, isNotNull);
      expect(resDots.savedPath, isNotNull);

      final f1 = File(resReserved.savedPath!);
      final f2 = File(resDots.savedPath!);
      addTearDown(() async {
        if (await f1.exists()) await f1.delete();
        if (await f2.exists()) await f2.delete();
      });

      expect(f1.uri.pathSegments.last, '_CON.html');
      expect(f2.uri.pathSegments.last, 'carvigym_report.txt');
      expect(await f1.readAsString(), '<p>safe</p>');
      expect(await f2.readAsString(), 'dots fallback');
    });
  });
}

class _FlakyWriteStorage extends _InMemorySecureStorage {
  final _InMemorySecureStorage backing;
  final bool Function() shouldThrow;
  _FlakyWriteStorage(this.backing, {required this.shouldThrow});

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) =>
      backing.read(key: key);

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (shouldThrow()) {
      throw PlatformException(code: 'KeystoreCorrupt');
    }
    await backing.write(key: key, value: value);
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) =>
      backing.delete(key: key);

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) =>
      backing.deleteAll();
}

class _TrackingLogoutAuthRepository extends AuthRepository {
  final Future<void> Function(String? refreshToken, {String? baseUrl}) onRevoke;
  _TrackingLogoutAuthRepository(super.dio, super.storage, {required this.onRevoke});

  @override
  Future<void> revokeRefreshToken(String? refreshToken, {String? baseUrl}) =>
      onRevoke(refreshToken, baseUrl: baseUrl);
}

class _StaticAuthNotifier extends AuthNotifier {
  _StaticAuthNotifier(Ref ref, AuthResponse? initial)
      : super(ref, AuthRepository(Dio(), SafeStorage(_InMemorySecureStorage()))) {
    state = AsyncValue.data(initial);
  }
}

class _MutableAuthNotifier extends AuthNotifier {
  _MutableAuthNotifier(Ref ref, SafeStorage storage, AuthResponse? initial)
      : super(ref, AuthRepository(Dio(), storage)) {
    state = AsyncValue.data(initial);
  }

  void setAuth(AuthResponse? next) {
    state = AsyncValue.data(next);
  }
}

class _DelayedWriteStorage extends _InMemorySecureStorage {
  final Completer<void> writeGate;
  _DelayedWriteStorage(this.writeGate);

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await writeGate.future;
    await super.write(key: key, value: value);
  }
}

class _WebHttpBrokenStorage extends _InMemorySecureStorage {
  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw StateError('crypto.subtle unavailable');
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw StateError('crypto.subtle unavailable');
  }

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw StateError('crypto.subtle unavailable');
  }
}

/// Minimal in-process STOMP 1.2 WebSocket test server for live transport verification.
class _FakeStompServer {
  final HttpServer _server;
  final List<WebSocket> _sockets = [];
  final Map<WebSocket, Map<String, String>> _subIdsBySocket = {};
  final List<String?> seenConnectAuthHeaders = [];
  String? rejectAuthHeaderOnce;
  int subscribeCount = 0;
  int unsubscribeCount = 0;
  int _msgCounter = 0;
  final List<({int target, Completer<void> c})> _subWaiters = [];
  final List<({int target, Completer<void> c})> _unsubWaiters = [];

  _FakeStompServer._(this._server) {
    _server.listen((req) async {
      if (req.uri.path != '/ws') {
        req.response
          ..statusCode = 404
          ..close();
        return;
      }
      final ws = await WebSocketTransformer.upgrade(req);
      _sockets.add(ws);
      _subIdsBySocket[ws] = {};
      var buffer = '';
      ws.listen(
        (raw) {
          final chunk = raw is String ? raw : utf8.decode(raw as List<int>);
          buffer += chunk;
          while (buffer.contains('\x00')) {
            final idx = buffer.indexOf('\x00');
            final frame = buffer.substring(0, idx);
            buffer = buffer.substring(idx + 1);
            _handleFrame(ws, frame);
          }
        },
        onDone: () {
          _sockets.remove(ws);
          _subIdsBySocket.remove(ws);
        },
      );
    });
  }

  int get port => _server.port;

  static Future<_FakeStompServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _FakeStompServer._(server);
  }

  void _safeSend(WebSocket ws, String frame) {
    if (ws.readyState != WebSocket.open) return;
    try {
      ws.add(frame);
    } catch (_) {}
  }

  void _handleFrame(WebSocket ws, String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').trimLeft();
    if (normalized.isEmpty) return;
    final split = normalized.indexOf('\n\n');
    final head = split >= 0 ? normalized.substring(0, split) : normalized;
    final lines = head.split('\n');
    final cmd = lines.first.trim();
    final headers = <String, String>{};
    for (var i = 1; i < lines.length; i++) {
      final colon = lines[i].indexOf(':');
      if (colon > 0) {
        headers[lines[i].substring(0, colon)] = lines[i].substring(colon + 1);
      }
    }

    if (cmd == 'CONNECT' || cmd == 'STOMP') {
      final auth = headers['Authorization'];
      seenConnectAuthHeaders.add(auth);
      if (rejectAuthHeaderOnce != null && auth == rejectAuthHeaderOnce) {
        rejectAuthHeaderOnce = null;
        _safeSend(ws, 'ERROR\nmessage:Token inválido\n\n\x00');
        ws.close();
        return;
      }
      _safeSend(ws, 'CONNECTED\nversion:1.2\nheart-beat:0,0\n\n\x00');
    } else if (cmd == 'SUBSCRIBE') {
      final dest = headers['destination'];
      final id = headers['id'];
      if (dest != null && id != null) {
        _subIdsBySocket[ws]?[dest] = id;
        subscribeCount++;
        _notifyWaiters(_subWaiters, subscribeCount);
      }
    } else if (cmd == 'UNSUBSCRIBE') {
      final id = headers['id'];
      _subIdsBySocket[ws]?.removeWhere((_, v) => v == id);
      unsubscribeCount++;
      _notifyWaiters(_unsubWaiters, unsubscribeCount);
    } else if (cmd == 'DISCONNECT') {
      final receipt = headers['receipt'];
      if (receipt != null) {
        _safeSend(ws, 'RECEIPT\nreceipt-id:$receipt\n\n\x00');
      }
      ws.close();
    }
  }

  void _notifyWaiters(List<({int target, Completer<void> c})> waiters, int count) {
    waiters.removeWhere((w) {
      if (count >= w.target && !w.c.isCompleted) {
        w.c.complete();
        return true;
      }
      return false;
    });
  }

  Future<void> waitForSubscriptions(int count) {
    if (subscribeCount >= count) return Future.value();
    final c = Completer<void>();
    _subWaiters.add((target: count, c: c));
    return c.future.timeout(const Duration(seconds: 5));
  }

  Future<void> waitForUnsubscribes(int count) {
    if (unsubscribeCount >= count) return Future.value();
    final c = Completer<void>();
    _unsubWaiters.add((target: count, c: c));
    return c.future.timeout(const Duration(seconds: 5));
  }

  void broadcast(String destination, String body) {
    for (final ws in List<WebSocket>.from(_sockets)) {
      final subId = _subIdsBySocket[ws]?[destination];
      if (subId != null) {
        final msgId = 'msg-${_msgCounter++}';
        _safeSend(
          ws,
          'MESSAGE\ndestination:$destination\ncontent-type:text/plain\nmessage-id:$msgId\nsubscription:$subId\n\n$body\x00',
        );
      }
    }
  }

  Future<void> dropAllClients() async {
    for (final ws in List<WebSocket>.from(_sockets)) {
      await ws.close();
    }
    _sockets.clear();
  }

  Future<void> close() async {
    await dropAllClients();
    await _server.close(force: true);
  }
}
