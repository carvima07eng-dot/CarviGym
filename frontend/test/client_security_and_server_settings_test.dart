import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:carvigym/app.dart';
import 'package:carvigym/config/api_config.dart';
import 'package:carvigym/config/router.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/services/local_server_io.dart';
import 'package:carvigym/services/report_exporter.dart';
import 'package:carvigym/services/report_exporter_io.dart' as exporter_io;
import 'package:carvigym/services/safe_storage.dart';
import 'package:carvigym/services/screen_security_service.dart';
import 'package:carvigym/services/server_discovery_io.dart';
import 'package:carvigym/services/websocket_service.dart';
import 'package:carvigym/widgets/common/server_settings.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _RealHttpOverrides extends HttpOverrides {}

class _RecordingStorage extends FlutterSecureStorage {
  final Map<String, String> data;
  final List<String> writeOrder = [];
  int readCalls = 0;
  int writeCalls = 0;
  int deleteCalls = 0;
  int deleteAllCalls = 0;
  Object? Function(String key)? readErrorForKey;
  Object? Function(String key, int attempt)? writeErrorForKey;
  final Map<String, int> _writeAttemptsByKey = {};

  _RecordingStorage([Map<String, String>? initial])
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
    final err = readErrorForKey?.call(key);
    if (err != null) throw err;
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
    final attempt = (_writeAttemptsByKey[key] ?? 0) + 1;
    _writeAttemptsByKey[key] = attempt;
    final err = writeErrorForKey?.call(key, attempt);
    if (err != null) throw err;
    writeOrder.add(key);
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

class _MockAdapter implements HttpClientAdapter {
  final _AdapterHandler handler;
  _MockAdapter(this.handler);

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

ResponseBody _jsonResponse(Object body, int statusCode) =>
    ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

String _jwt(Map<String, dynamic> payload) {
  final header = base64Url
      .encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})))
      .replaceAll('=', '');
  final body = base64Url
      .encode(utf8.encode(jsonEncode(payload)))
      .replaceAll('=', '');
  return '$header.$body.sig';
}

class _TestAuthNotifier extends AuthNotifier {
  final Future<void> Function()? onLogout;

  _TestAuthNotifier(
    Ref ref,
    SafeStorage storage,
    AuthResponse? initial, {
    this.onLogout,
  }) : super(ref, AuthRepository(Dio(), storage)) {
    state = AsyncValue.data(initial);
  }

  @override
  Future<void> logout({String? revokeBaseUrl}) async {
    if (onLogout != null) {
      await onLogout!();
    }
    if (mounted) state = const AsyncValue.data(null);
  }
}

class _FakeStomp403Server {
  final HttpServer _server;
  final List<WebSocket> _sockets = [];
  int connectCount = 0;
  int subscribeCount = 0;
  int remainingUpgradeFailures;
  final List<String> subscribedDestinations = [];
  final Set<String> forbiddenDestinations;
  final String? customErrorMessage;
  final bool includeDestinationHeader;
  final List<({int target, Completer<void> c})> _subWaiters = [];

  _FakeStomp403Server._(
    this._server,
    this.forbiddenDestinations,
    this.remainingUpgradeFailures,
    this.customErrorMessage,
    this.includeDestinationHeader,
  ) {
    _server.listen((req) async {
      if (req.uri.path != '/ws') {
        req.response
          ..statusCode = 404
          ..close();
        return;
      }
      if (remainingUpgradeFailures > 0) {
        remainingUpgradeFailures--;
        req.response
          ..statusCode = 503
          ..close();
        return;
      }
      final ws = await WebSocketTransformer.upgrade(req);
      _sockets.add(ws);
      var buffer = '';
      ws.listen(
        (raw) {
          buffer += raw is String ? raw : utf8.decode(raw as List<int>);
          while (buffer.contains('\x00')) {
            final idx = buffer.indexOf('\x00');
            final frame = buffer.substring(0, idx);
            buffer = buffer.substring(idx + 1);
            _handleFrame(ws, frame);
          }
        },
        onDone: () => _sockets.remove(ws),
      );
    });
  }

  int get port => _server.port;

  static Future<_FakeStomp403Server> start({
    Set<String> forbiddenDestinations = const {},
    int port = 0,
    int initialUpgradeFailures = 0,
    String? customErrorMessage,
    bool includeDestinationHeader = true,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    return _FakeStomp403Server._(
      server,
      forbiddenDestinations,
      initialUpgradeFailures,
      customErrorMessage,
      includeDestinationHeader,
    );
  }

  void _send(WebSocket ws, String frame) {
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
      connectCount++;
      _send(ws, 'CONNECTED\nversion:1.2\nheart-beat:0,0\n\n\x00');
    } else if (cmd == 'SUBSCRIBE') {
      final dest = headers['destination'] ?? '';
      subscribedDestinations.add(dest);
      subscribeCount++;
      _subWaiters.removeWhere((w) {
        if (subscribeCount >= w.target && !w.c.isCompleted) {
          w.c.complete();
          return true;
        }
        return false;
      });
      if (forbiddenDestinations.contains(dest)) {
        final msg = customErrorMessage ?? '403 Forbidden access denied for $dest';
        final destHeader = includeDestinationHeader ? '\ndestination:$dest' : '';
        _send(
          ws,
          'ERROR\nmessage:$msg$destHeader\n\n\x00',
        );
        ws.close();
      }
    } else if (cmd == 'DISCONNECT') {
      ws.close();
    }
  }

  Future<void> waitForSubscribes(int count) {
    if (subscribeCount >= count) return Future.value();
    final c = Completer<void>();
    _subWaiters.add((target: count, c: c));
    return c.future.timeout(const Duration(seconds: 5));
  }

  Future<void> close() async {
    for (final ws in List<WebSocket>.from(_sockets)) {
      await ws.close();
    }
    _sockets.clear();
    await _server.close(force: true);
  }
}

void main() {
  group('ApiConfig transport hardening', () {
    test('normalizeHost rejects userinfo, spaces, paths, queries, fragments, control chars, unsafe schemes, invalid ports and 169.254.*', () {
      const invalidInputs = [
        '',
        '   ',
        'user@gym.example.com',
        'https://user:pass@gym.example.com',
        '192.168.1.20 8080',
        '192.168.1.20:8080/api',
        'https://gym.example.com/admin',
        'https://gym.example.com?redirect=evil',
        'https://gym.example.com#frag',
        '192.168.1.20\r\nX-Injected: 1',
        'javascript:alert(1)',
        'ftp://files.example.com',
        'file:///etc/passwd',
        '192.168.1.20:0',
        '192.168.1.20:65536',
        '192.168.1.20:abc',
        '192.168.1.20:',
        '169.254.169.254',
        '169.254.1.5:8080',
        'http://[::ffff:169.254.169.254]:8080',
        'https://[fe90::1]',
        'http://[::]:8080',
        '0.0.0.0:8080',
        '192.168.1.999',
        'http://',
        'https://',
      ];
      for (final bad in invalidInputs) {
        expect(ApiConfig.normalizeHost(bad), '', reason: 'Should reject "$bad"');
      }
    });

    test('normalizeHost defaults bare public hosts to https:// while preserving private LAN HTTP defaults', () {
      expect(ApiConfig.normalizeHost('gym.example.com'), 'https://gym.example.com');
      expect(ApiConfig.normalizeHost('gym.example.com:8443'), 'https://gym.example.com:8443');
      expect(ApiConfig.normalizeHost('8.8.8.8'), 'https://8.8.8.8');
      expect(ApiConfig.normalizeHost('192.168.1.20'), '192.168.1.20:8080');
      expect(ApiConfig.normalizeHost('10.0.2.2'), '10.0.2.2:8080');
      expect(ApiConfig.normalizeHost('172.16.0.5'), '172.16.0.5:8080');
      expect(ApiConfig.normalizeHost('172.32.0.5'), 'https://172.32.0.5');
      expect(ApiConfig.normalizeHost('localhost'), 'localhost:8080');
      expect(ApiConfig.normalizeHost('127.0.0.1:9090'), '127.0.0.1:9090');
      expect(ApiConfig.normalizeHost('carvi-pc.local'), 'carvi-pc.local:8080');
      expect(ApiConfig.normalizeHost('http://gym.example.com:8080'), 'http://gym.example.com:8080');
      // Idempotency: normalizing an already-normalized cleartext remote host must keep it cleartext.
      expect(
        ApiConfig.normalizeHost(ApiConfig.normalizeHost('http://gym.example.com:8080')),
        'http://gym.example.com:8080',
      );
      expect(
        ApiConfig.isCleartextRemoteHost(ApiConfig.normalizeHost('http://gym.example.com:8080')),
        isTrue,
      );
      expect(ApiConfig.originFor('http://gym.example.com:8080'), 'http://gym.example.com:8080');
    });

    test('isPrivateLanHost and isCleartextRemoteHost enforce strict RFC1918/loopback boundaries', () {
      expect(ApiConfig.isPrivateLanHost('localhost:8080'), isTrue);
      expect(ApiConfig.isPrivateLanHost('127.0.0.1:8080'), isTrue);
      expect(ApiConfig.isPrivateLanHost('10.0.2.2:8080'), isTrue);
      expect(ApiConfig.isPrivateLanHost('172.16.0.1:8080'), isTrue);
      expect(ApiConfig.isPrivateLanHost('172.31.255.254:8080'), isTrue);
      expect(ApiConfig.isPrivateLanHost('192.168.1.50:8080'), isTrue);
      expect(ApiConfig.isPrivateLanHost('box.local:8080'), isTrue);

      expect(ApiConfig.isPrivateLanHost('172.15.255.255:8080'), isFalse);
      expect(ApiConfig.isPrivateLanHost('172.32.0.1:8080'), isFalse);
      expect(ApiConfig.isPrivateLanHost('169.254.169.254:8080'), isFalse);
      expect(ApiConfig.isPrivateLanHost('localhost.evil.com:8080'), isFalse);
      expect(ApiConfig.isPrivateLanHost('gym.example.com'), isFalse);

      expect(ApiConfig.isCleartextRemoteHost('http://gym.example.com:8080'), isTrue);
      expect(ApiConfig.isCleartextRemoteHost('https://gym.example.com'), isFalse);
      expect(ApiConfig.isCleartextRemoteHost('gym.example.com'), isFalse);
      expect(ApiConfig.isCleartextRemoteHost('192.168.1.20:8080'), isFalse);
    });

    test('resolveImageUrl rejects unsafe schemes and cleartext external HTTP when API uses HTTPS', () async {
      final prev = ApiConfig.host;
      addTearDown(() async => ApiConfig.setHost(prev));

      await ApiConfig.setHost('https://gym.example.com');
      expect(ApiConfig.usesHttps, isTrue);
      expect(
        ApiConfig.resolveImageUrl('/uploads/avatars/a.jpg'),
        'https://gym.example.com/uploads/avatars/a.jpg',
      );
      expect(
        ApiConfig.resolveImageUrl('https://cdn.example.com/pic.png'),
        'https://cdn.example.com/pic.png',
      );
      // Cleartext external HTTP image (including LAN/loopback SSRF) & userinfo must be blocked under HTTPS API origin.
      expect(ApiConfig.resolveImageUrl('http://cdn.example.com/pic.png'), '');
      expect(ApiConfig.resolveImageUrl('http://127.0.0.1:8080/internal.png'), '');
      expect(ApiConfig.resolveImageUrl('http://192.168.1.1/admin.png'), '');
      expect(ApiConfig.resolveImageUrl('https://user:pass@cdn.example.com/pic.png'), '');
      expect(ApiConfig.resolveImageUrl('javascript:alert(1)'), '');
      expect(ApiConfig.resolveImageUrl('file:///etc/passwd'), '');
      expect(ApiConfig.resolveImageUrl('//evil.com/x.png'), '');
    });
  });

  group('Captive-portal JSON guards & interceptors', () {
    test('expectJsonMap and expectJsonList throw Spanish captive-portal DioException on 200 HTML', () {
      const captiveHtml = '<!DOCTYPE html><html><body>Login to Gym WiFi</body></html>';

      expect(
        () => expectJsonMap(captiveHtml),
        throwsA(
          isA<DioException>()
              .having((e) => e.type, 'type', DioExceptionType.badResponse)
              .having((e) => e.message, 'message', captivePortalErrorMessage)
              .having(apiErrorMessage, 'apiErrorMessage', captivePortalErrorMessage),
        ),
      );
      expect(
        () => expectJsonList(captiveHtml),
        throwsA(
          isA<DioException>()
              .having((e) => e.type, 'type', DioExceptionType.badResponse)
              .having((e) => e.message, 'message', captivePortalErrorMessage),
        ),
      );

      expect(expectJsonMap({'ok': true}), {'ok': true});
      expect(expectJsonMap('{"ok":true}'), {'ok': true});
      expect(expectJsonList([1, 2]), [1, 2]);
      expect(expectJsonList('[1,2]'), [1, 2]);
    });

    test('AuthInterceptor skips Bearer on /auth/login|/register|/refresh|/health but attaches Bearer and refreshes 401 on /auth/logout-all & /auth/change-password', () async {
      final raw = _RecordingStorage({
        'access_token': 'old-tok',
        'refresh_token': 'ref-1',
        'user_id': '11',
        'username': 'sofia',
      });
      final safe = SafeStorage(raw);
      final seenHeadersByPath = <String, List<String?>>{};
      var refreshCalls = 0;

      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        refreshDioFactoryProvider.overrideWithValue(() {
          final d = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'));
          d.httpClientAdapter = _MockAdapter((opts) async {
            refreshCalls++;
            return _jsonResponse({
              'accessToken': 'new-tok',
              'refreshToken': 'ref-2',
            }, 200);
          });
          return d;
        }),
      ]);
      addTearDown(container.dispose);

      container.read(authStateProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final dio = container.read(dioProvider);
      dio.httpClientAdapter = _MockAdapter((opts) async {
        final auth = opts.headers['Authorization'] as String?;
        seenHeadersByPath.putIfAbsent(opts.path, () => []).add(auth);
        if (opts.path == '/auth/change-password' && auth == 'Bearer old-tok') {
          return _jsonResponse({'error': 'Expired'}, 401);
        }
        return _jsonResponse({'ok': true}, 200);
      });

      await dio.post('/auth/login', data: {'username': 'sofia', 'password': 'x'});
      await dio.post('/auth/register', data: {'username': 'sofia'});
      await dio.post('/auth/refresh', data: {'refreshToken': 'ref-1'});
      await dio.get('/health');

      expect(seenHeadersByPath['/auth/login'], [null]);
      expect(seenHeadersByPath['/auth/register'], [null]);
      expect(seenHeadersByPath['/auth/refresh'], [null]);
      expect(seenHeadersByPath['/health'], [null]);

      // /auth/change-password must attach Bearer AND auto-refresh on 401!
      final pwRes = await dio.post('/auth/change-password', data: {'old': 'a', 'new': 'b'});
      expect(pwRes.statusCode, 200);
      expect(refreshCalls, 1);
      expect(
        seenHeadersByPath['/auth/change-password'],
        ['Bearer old-tok', 'Bearer new-tok'],
      );

      // Verify refresh_token was persisted BEFORE access_token during rotation.
      expect(raw.writeOrder, ['refresh_token', 'access_token']);

      // /auth/logout-all must attach Bearer with the rotated token.
      final logoutAllRes = await dio.post('/auth/logout-all');
      expect(logoutAllRes.statusCode, 200);
      expect(seenHeadersByPath['/auth/logout-all'], ['Bearer new-tok']);

      // Full URL, /api prefix, and trailing slash forms of /auth/login must also strip Bearer.
      await dio.post('http://localhost:8080/api/auth/login', data: {'username': 'sofia', 'password': 'x'});
      await dio.post('/api/auth/login/', data: {'username': 'sofia', 'password': 'x'});
      expect(seenHeadersByPath['http://localhost:8080/api/auth/login'], [null]);
      expect(seenHeadersByPath['/api/auth/login/'], [null]);
    });

    test('AuthInterceptor does NOT refresh or wipe session on wrong-password 401 from /auth/change-password or DELETE /users/me', () async {
      final raw = _RecordingStorage({
        'access_token': 'valid-tok',
        'refresh_token': 'ref-1',
        'user_id': '15',
        'username': 'elena',
      });
      final safe = SafeStorage(raw);
      var refreshCalls = 0;

      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        refreshDioFactoryProvider.overrideWithValue(() {
          final d = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'));
          d.httpClientAdapter = _MockAdapter((_) async {
            refreshCalls++;
            return _jsonResponse({
              'accessToken': 'refreshed-tok',
              'refreshToken': 'ref-2',
            }, 200);
          });
          return d;
        }),
      ]);
      addTearDown(container.dispose);

      container.read(authStateProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(currentUserIdProvider), 15);

      final dio = container.read(dioProvider);
      dio.httpClientAdapter = _MockAdapter((opts) async {
        if (opts.path == '/auth/change-password') {
          if (opts.headers['Authorization'] == 'Bearer expired-tok') {
            return _jsonResponse({'error': 'Token expirado'}, 401);
          }
          return _jsonResponse({'error': 'La contraseña actual no es correcta'}, 401);
        }
        if (opts.path == '/users/me' && opts.method == 'DELETE') {
          return _jsonResponse({'error': 'La contraseña no es correcta'}, 401);
        }
        return _jsonResponse({'ok': true}, 200);
      });

      // 1. Valid JWT + wrong current password must NOT refresh or log out!
      await expectLater(
        dio.post('/auth/change-password', data: {'currentPassword': 'wrong', 'newPassword': 'NewPassword1!'}),
        throwsA(isA<DioException>()),
      );
      expect(refreshCalls, 0);
      expect(container.read(currentUserIdProvider), 15);
      expect(await safe.read(key: 'access_token'), 'valid-tok');

      // 2. DELETE /users/me wrong password must NOT refresh or log out!
      await expectLater(
        dio.delete('/users/me', data: {'password': 'wrong'}),
        throwsA(isA<DioException>()),
      );
      expect(refreshCalls, 0);
      expect(container.read(currentUserIdProvider), 15);

      // 3. Compound case: expired JWT + wrong current password refreshes token once,
      // then preserves the refreshed session when retry returns wrong-password 401!
      await safe.write(key: 'access_token', value: 'expired-tok');
      await expectLater(
        dio.post('/auth/change-password', data: {'currentPassword': 'wrong', 'newPassword': 'NewPassword1!'}),
        throwsA(isA<DioException>()),
      );
      expect(refreshCalls, 1);
      expect(container.read(currentUserIdProvider), 15);
      expect(await safe.read(key: 'access_token'), 'refreshed-tok');
    });

    test('AuthInterceptor clears session if retried request after refresh still returns 401', () async {
      final raw = _RecordingStorage({
        'access_token': 'tok-1',
        'refresh_token': 'ref-1',
        'user_id': '12',
        'username': 'diego',
      });
      final safe = SafeStorage(raw);

      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        refreshDioFactoryProvider.overrideWithValue(() {
          final d = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'));
          d.httpClientAdapter = _MockAdapter((_) async => _jsonResponse({
                'accessToken': 'tok-revoked',
                'refreshToken': 'ref-2',
              }, 200));
          return d;
        }),
      ]);
      addTearDown(container.dispose);

      container.read(authStateProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(currentUserIdProvider), 12);

      final dio = container.read(dioProvider);
      dio.httpClientAdapter = _MockAdapter((_) async => _jsonResponse({'error': 'Account disabled'}, 401));

      await expectLater(dio.get('/workouts'), throwsA(isA<DioException>()));
      expect(container.read(currentUserIdProvider), isNull);
      expect(await safe.read(key: 'access_token'), isNull);
      expect(await safe.read(key: 'refresh_token'), isNull);
    });

    test('TransientRetryInterceptor retries idempotent GET up to 2 times, never retries POST, and honors CancelToken', () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'));
      dio.interceptors.add(TransientRetryInterceptor(
        dio: dio,
        maxRetries: 2,
        baseDelay: const Duration(milliseconds: 10),
        random: Random(7),
      ));

      var getAttempts = 0;
      var postAttempts = 0;
      dio.httpClientAdapter = _MockAdapter((opts) async {
        if (opts.method == 'GET' && opts.path == '/stats') {
          getAttempts++;
          if (getAttempts <= 2) {
            return _jsonResponse({'error': 'Gateway'}, 503);
          }
          return _jsonResponse({'ok': true}, 200);
        }
        if (opts.method == 'POST') {
          postAttempts++;
          return _jsonResponse({'error': 'Gateway'}, 503);
        }
        return _jsonResponse({'error': 'Gateway'}, 502);
      });

      final res = await dio.get('/stats');
      expect(res.statusCode, 200);
      expect(getAttempts, 3);

      await expectLater(dio.post('/workouts'), throwsA(isA<DioException>()));
      expect(postAttempts, 1);

      // Cancelled request must not retry.
      var cancelledAttempts = 0;
      final cancelToken = CancelToken();
      dio.httpClientAdapter = _MockAdapter((opts) async {
        cancelledAttempts++;
        cancelToken.cancel('user navigated away');
        throw DioException(
          requestOptions: opts,
          type: DioExceptionType.connectionTimeout,
        );
      });
      await expectLater(
        dio.get('/workouts', cancelToken: cancelToken),
        throwsA(isA<DioException>()),
      );
      expect(cancelledAttempts, 1);
    });
  });

  group('ReportExporter security & PNG export', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('carvigym_sec_exporter_');
      exporter_io.outputDirectoryProvider = () => tempDir;
    });

    tearDown(() async {
      exporter_io.outputDirectoryProvider = null;
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('blocks dangerous executable/script extensions by rewriting to .txt', () async {
      for (final bad in const [
        'payload.exe',
        'dropper.bat',
        'script.ps1',
        'shell.hta',
        'worm.vbs',
        'shortcut.lnk',
      ]) {
        final result = await ReportExporter.saveAndOpenReport(
          filename: bad,
          content: 'safe text',
          openInBrowser: false,
        );
        expect(result.savedPath, isNotNull);
        final savedName = File(result.savedPath!).uri.pathSegments.last;
        expect(savedName.endsWith('.txt'), isTrue, reason: 'Blocked $bad -> $savedName');
        expect(savedName.contains('.exe'), isFalse);
        expect(savedName.contains('.bat'), isFalse);
      }
    });

    test('exportPngBytes writes binary PNG safely and enforces .png extension', () async {
      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3]);
      final path = await exporter_io.exportPngBytes(pngBytes, '../share_card.exe');
      expect(path, isNotNull);
      final file = File(path!);
      expect(await file.exists(), isTrue);
      expect(file.uri.pathSegments.last.endsWith('.png'), isTrue);
      expect(await file.readAsBytes(), pngBytes);

      expect(await exporter_io.exportPngBytes(Uint8List(0), 'empty.png'), isNull);
    });
  });

  group('ServerDiscovery anti-spoof & retry resilience', () {
    test('isAllowedDiscoveryIp accepts RFC1918 + loopback and rejects public & 169.254.* IPs', () {
      expect(ServerDiscovery.isAllowedDiscoveryIp('127.0.0.1'), isTrue);
      expect(ServerDiscovery.isAllowedDiscoveryIp('10.0.0.5'), isTrue);
      expect(ServerDiscovery.isAllowedDiscoveryIp('172.16.0.1'), isTrue);
      expect(ServerDiscovery.isAllowedDiscoveryIp('172.31.255.1'), isTrue);
      expect(ServerDiscovery.isAllowedDiscoveryIp('192.168.1.42'), isTrue);

      expect(ServerDiscovery.isAllowedDiscoveryIp('169.254.169.254'), isFalse);
      expect(ServerDiscovery.isAllowedDiscoveryIp('8.8.8.8'), isFalse);
      expect(ServerDiscovery.isAllowedDiscoveryIp('172.32.0.1'), isFalse);
      expect(ServerDiscovery.isAllowedDiscoveryIp('1.1.1.1'), isFalse);
    });

    test('rejects non-carvigym 200 JSON payloads, retries after initial transient timeout, and extracts instanceId', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        // Non-carvigym HTTP server returning 200 {"status":"UP"} without service:"carvigym"
        final spoofHttp = await HttpServer.bind(InternetAddress.anyIPv4, 0);
        addTearDown(spoofHttp.close);
        spoofHttp.listen((req) {
          req.response
            ..statusCode = 200
            ..write('{"status":"UP","service":"other-app"}')
            ..close();
        });

        // Real CarviGym server that times out on first health check and succeeds on retry
        var healthHits = 0;
        final realHttp = await HttpServer.bind(InternetAddress.anyIPv4, 0);
        addTearDown(realHttp.close);
        realHttp.listen((req) async {
          healthHits++;
          final hit = healthHits;
          if (hit == 1) {
            // Exceed verifyTimeout so first attempt fails transiently before the 900ms retry.
            await Future<void>.delayed(const Duration(milliseconds: 700));
          }
          try {
            req.response
              ..statusCode = 200
              ..write('{"status":"UP","service":"carvigym","instanceId":"inst-xyz-77"}');
            await req.response.close();
          } catch (_) {}
        });

        final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        addTearDown(udp.close);
        final timers = <Timer>[];
        addTearDown(() {
          for (final t in timers) {
            t.cancel();
          }
        });
        udp.listen((event) {
          if (event != RawSocketEvent.read) return;
          final dg = udp.receive();
          if (dg == null) return;
          if (utf8.decode(dg.data).trim() == 'CARVIGYM?') {
            udp.send(utf8.encode('CARVIGYM:${spoofHttp.port}'), dg.address, dg.port);
            // Yield briefly before second datagram so Windows RawDatagramSocket
            // does not return 0 on back-to-back non-blocking sends.
            timers.add(Timer(const Duration(milliseconds: 15), () {
              try {
                udp.send(utf8.encode('CARVIGYM:${realHttp.port}'), dg.address, dg.port);
              } catch (_) {}
            }));
          }
        });

        final found = await ServerDiscovery.findDetailed(
          timeout: const Duration(seconds: 4),
          verifyTimeout: const Duration(milliseconds: 450),
          port: udp.port,
          targetAddresses: const ['127.0.0.1'],
        );
        expect(found, isNotNull);
        expect(found!.host, '127.0.0.1:${realHttp.port}');
        expect(found.instanceId, 'inst-xyz-77');
        expect(healthHits, greaterThanOrEqualTo(2));
      }, _RealHttpOverrides());
    });

    test('accepts v4.0.0 CARVIGYM:<port>:<instanceId> UDP reply and rejects mismatched advertised instanceId', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final realHttp = await HttpServer.bind(InternetAddress.anyIPv4, 0);
        addTearDown(realHttp.close);
        realHttp.listen((req) {
          req.response
            ..statusCode = 200
            ..write('{"status":"UP","service":"carvigym","instanceId":"uuid-real-400"}')
            ..close();
        });

        final spoofHttp = await HttpServer.bind(InternetAddress.anyIPv4, 0);
        addTearDown(spoofHttp.close);
        spoofHttp.listen((req) {
          req.response
            ..statusCode = 200
            ..write('{"status":"UP","service":"carvigym","instanceId":"uuid-different"}')
            ..close();
        });

        final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        addTearDown(udp.close);
        final timers = <Timer>[];
        addTearDown(() {
          for (final t in timers) {
            t.cancel();
          }
        });
        udp.listen((event) {
          if (event != RawSocketEvent.read) return;
          final dg = udp.receive();
          if (dg == null) return;
          if (utf8.decode(dg.data).trim() == 'CARVIGYM?') {
            // Mismatched UDP vs /api/health instanceId must be rejected!
            udp.send(
              utf8.encode('CARVIGYM:${spoofHttp.port}:uuid-advertised'),
              dg.address,
              dg.port,
            );
            timers.add(Timer(const Duration(milliseconds: 15), () {
              try {
                // Exact v4.0.0 LanDiscoveryResponder format: CARVIGYM:<port>:<instanceId>
                udp.send(
                  utf8.encode('CARVIGYM:${realHttp.port}:uuid-real-400'),
                  dg.address,
                  dg.port,
                );
              } catch (_) {}
            }));
          }
        });

        final found = await ServerDiscovery.findDetailed(
          timeout: const Duration(seconds: 3),
          port: udp.port,
          targetAddresses: const ['127.0.0.1'],
        );
        expect(found, isNotNull);
        expect(found!.host, '127.0.0.1:${realHttp.port}');
        expect(found.instanceId, 'uuid-real-400');
      }, _RealHttpOverrides());
    });
  });

  group('LocalServer graceful shutdown & health validation', () {
    test('generates 256-bit random tokens, validates parentPid/version, and sends X-Shutdown-Token', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final t1 = LocalServer.generateShutdownToken();
        final t2 = LocalServer.generateShutdownToken();
        expect(t1.length, greaterThanOrEqualTo(43));
        expect(t1, isNot(t2));

        expect(
          LocalServer.isAcceptableHealthPayload(
            {'status': 'UP', 'service': 'carvigym', 'parentPid': 1234, 'version': '4.0.0'},
            currentPid: 1234,
          ),
          isTrue,
        );
        // Dying previous CarviGym.exe parentPid must be rejected!
        expect(
          LocalServer.isAcceptableHealthPayload(
            {'status': 'UP', 'service': 'carvigym', 'parentPid': 9999, 'version': '4.0.0'},
            currentPid: 1234,
          ),
          isFalse,
        );
        expect(
          LocalServer.isAcceptableHealthPayload(
            {'status': 'UP', 'service': 'other', 'parentPid': 1234},
            currentPid: 1234,
          ),
          isFalse,
        );
        // When requireOwnProcess is true, missing service or missing parentPid must be rejected.
        expect(
          LocalServer.isAcceptableHealthPayload(
            {'status': 'UP'},
            currentPid: 1234,
            requireOwnProcess: true,
          ),
          isFalse,
        );
        expect(
          LocalServer.isAcceptableHealthPayload(
            {'status': 'UP', 'service': 'carvigym'},
            currentPid: 1234,
            requireOwnProcess: true,
          ),
          isFalse,
        );

        String? receivedMethod;
        String? receivedPath;
        String? receivedToken;
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        server.listen((req) {
          receivedMethod = req.method;
          receivedPath = req.uri.path;
          receivedToken = req.headers.value('X-Shutdown-Token');
          req.response
            ..statusCode = 200
            ..close();
        });

        final ok = await LocalServer.requestGracefulShutdownForTest(
          port: server.port,
          token: t1,
        );
        expect(ok, isTrue);
        expect(receivedMethod, 'POST');
        expect(receivedPath, '/internal/shutdown');
        expect(receivedToken, t1);
      }, _RealHttpOverrides());
    });
  });

  group('SafeStorage AES-GCM config & surgical recovery', () {
    test('uses RSA-OAEP-SHA256 + AES-GCM AndroidOptions and caches non-volatile keys', () async {
      final opts = SafeStorage.defaultAndroidOptions.toMap();
      expect(opts['encryptedSharedPreferences'], 'false');
      expect(opts['resetOnError'], 'true');
      expect(opts['keyCipherAlgorithm'], 'RSA_ECB_OAEPwithSHA_256andMGF1Padding');
      expect(opts['storageCipherAlgorithm'], 'AES_GCM_NoPadding');

      final raw = _RecordingStorage({
        'user_id': '42',
        'server_host': '192.168.1.50:8080',
        'server_instance_id': 'inst-1',
      });
      final safe = SafeStorage(raw);

      for (var i = 0; i < 5; i++) {
        expect(await safe.read(key: 'user_id'), '42');
        expect(await safe.read(key: 'server_host'), '192.168.1.50:8080');
        expect(await safe.read(key: 'server_instance_id'), 'inst-1');
      }
      expect(raw.readCalls, 3);

      await safe.write(key: 'server_host', value: 'https://gym.example.com');
      expect(await safe.read(key: 'server_host'), 'https://gym.example.com');
      expect(raw.readCalls, 3);
    });

    test('deletes ONLY single failing key on transient errors (preserving session) and preserves RAM refresh_token fallback', () async {
      final raw = _RecordingStorage({
        'access_token': 'acc-1',
        'refresh_token': 'ref-1',
        'user_id': '7',
        'server_host': '192.168.1.20:8080',
      });
      raw.readErrorForKey = (k) =>
          k == 'server_host' ? PlatformException(code: 'IO_ERROR', message: 'Device temporarily locked') : null;

      final safe = SafeStorage(raw);
      expect(await safe.read(key: 'server_host'), isNull);
      expect(raw.deleteAllCalls, 0);
      expect(raw.deleteCalls, 1);
      // Sibling session keys MUST remain intact!
      expect(await safe.read(key: 'access_token'), 'acc-1');
      expect(await safe.read(key: 'refresh_token'), 'ref-1');
      expect(await safe.read(key: 'user_id'), '7');

      // Transient write failure during token rotation keeps rotated refresh_token in RAM without wiping store!
      raw.writeErrorForKey = (k, _) =>
          k == 'refresh_token' ? PlatformException(code: 'IO_BUSY', message: 'Transient write error') : null;
      await safe.write(key: 'refresh_token', value: 'ref-rotated-2');
      expect(raw.deleteAllCalls, 0);
      expect(await safe.read(key: 'refresh_token'), 'ref-rotated-2');
      expect(await safe.read(key: 'access_token'), 'acc-1');
    });

    test('wipes store ONLY on genuine Keystore crypto corruption exceptions', () async {
      for (final msg in const [
        'AEADBadTagException',
        'KeyPermanentlyInvalidatedException',
        'InvalidKeyException',
        'KeyStoreException',
      ]) {
        final raw = _RecordingStorage({'access_token': 'corrupt'})
          ..readErrorForKey = (_) => PlatformException(code: 'Crypto', message: msg);
        final safe = SafeStorage(raw);
        expect(await safe.read(key: 'access_token'), isNull);
        expect(raw.deleteAllCalls, 1, reason: 'Expected wipe for $msg');
      }
    });

    test('Web non-HTTPS crypto.subtle write errors preserve all sibling RAM-cached session tokens', () async {
      final raw = _RecordingStorage()
        ..writeErrorForKey = (_, __) => StateError('crypto.subtle is undefined');
      final safe = SafeStorage(raw);

      await safe.write(key: 'refresh_token', value: 'web-ref-1');
      await safe.write(key: 'access_token', value: 'web-acc-1');
      await safe.write(key: 'user_id', value: '77');

      // Sequential writes on Web HTTP must NOT call deleteAll and wipe sibling RAM keys!
      expect(raw.deleteAllCalls, 0);
      expect(await safe.read(key: 'refresh_token'), 'web-ref-1');
      expect(await safe.read(key: 'access_token'), 'web-acc-1');
      expect(await safe.read(key: 'user_id'), '77');
    });
  });

  group('WebSocketService 403 quarantine, offline onReconnect & idle teardown', () {
    test('quarantines STOMP 403 forbidden destination to break reconnect storm', () async {
      final server = await _FakeStomp403Server.start(
        forbiddenDestinations: const {'/topic/org/99'},
      );
      addTearDown(server.close);

      final prevHost = ApiConfig.host;
      await ApiConfig.setHost('127.0.0.1:${server.port}');
      addTearDown(() async => ApiConfig.setHost(prevHost));

      final validJwt = _jwt({
        'sub': '5',
        'exp': DateTime.now().toUtc().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000,
      });
      final safe = SafeStorage(_RecordingStorage({
        'access_token': validJwt,
        'refresh_token': 'ref',
        'user_id': '5',
        'username': 'luis',
      }));

      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        authStateProvider.overrideWith((ref) => _TestAuthNotifier(
              ref,
              safe,
              AuthResponse(
                accessToken: validJwt,
                refreshToken: 'ref',
                userId: 5,
                username: 'luis',
              ),
            )),
        webSocketServiceProvider.overrideWith((ref) {
          final service = WebSocketService(
            ref,
            isTestEnv: false,
            random: Random(1),
            minBackoffOverride: const Duration(milliseconds: 50),
            maxBackoffOverride: const Duration(milliseconds: 100),
            stableResetDelayOverride: const Duration(seconds: 5),
          );
          ref.onDispose(service.dispose);
          return service;
        }),
      ]);
      addTearDown(container.dispose);

      final ws = container.read(webSocketServiceProvider);
      ws.subscribe('/topic/org/99', (_) {});

      await server.waitForSubscribes(1);
      // Wait past several backoff intervals: must NOT storm-reconnect!
      await Future<void>.delayed(const Duration(milliseconds: 350));

      expect(ws.quarantinedDestinations, contains('/topic/org/99'));
      expect(server.connectCount, 1);
      expect(server.subscribeCount, 1);
    });

    test('quarantines real CarviGym Spanish STOMP subscription errors even without destination header', () async {
      final server = await _FakeStomp403Server.start(
        forbiddenDestinations: const {'/topic/org/55'},
        customErrorMessage:
            'Failed to send message; nested exception is MessagingException: Solo el personal activo de la organización puede suscribirse a eventos de staff',
        includeDestinationHeader: false,
      );
      addTearDown(server.close);

      final prevHost = ApiConfig.host;
      await ApiConfig.setHost('127.0.0.1:${server.port}');
      addTearDown(() async => ApiConfig.setHost(prevHost));

      final validJwt = _jwt({
        'sub': '5',
        'exp': DateTime.now().toUtc().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000,
      });
      final safe = SafeStorage(_RecordingStorage({
        'access_token': validJwt,
        'refresh_token': 'ref',
        'user_id': '5',
        'username': 'luis',
      }));

      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        authStateProvider.overrideWith((ref) => _TestAuthNotifier(
              ref,
              safe,
              AuthResponse(
                accessToken: validJwt,
                refreshToken: 'ref',
                userId: 5,
                username: 'luis',
              ),
            )),
        webSocketServiceProvider.overrideWith((ref) {
          final service = WebSocketService(
            ref,
            isTestEnv: false,
            random: Random(1),
            minBackoffOverride: const Duration(milliseconds: 50),
            maxBackoffOverride: const Duration(milliseconds: 100),
          );
          ref.onDispose(service.dispose);
          return service;
        }),
      ]);
      addTearDown(container.dispose);

      final ws = container.read(webSocketServiceProvider);
      ws.subscribe('/topic/org/55', (_) {});

      await server.waitForSubscribes(1);
      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(ws.quarantinedDestinations, contains('/topic/org/55'));
      expect(server.connectCount, 1);
      expect(server.subscribeCount, 1);
    });

    test('emits onReconnect after initial offline failure and tears down idle socket', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        // First WebSocket upgrade fails with 503 (simulating offline/unreachable initial boot),
        // then subsequent reconnect succeeds -> must emit onReconnect!
        final server = await _FakeStomp403Server.start(initialUpgradeFailures: 1);
        addTearDown(server.close);

        final prevHost = ApiConfig.host;
        await ApiConfig.setHost('127.0.0.1:${server.port}');
        addTearDown(() async => ApiConfig.setHost(prevHost));

        final validJwt = _jwt({
          'sub': '6',
          'exp': DateTime.now().toUtc().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000,
        });
        final safe = SafeStorage(_RecordingStorage({
          'access_token': validJwt,
          'refresh_token': 'ref',
          'user_id': '6',
          'username': 'elena',
        }));

        final container = ProviderContainer(overrides: [
          secureStorageProvider.overrideWithValue(safe),
          authStateProvider.overrideWith((ref) => _TestAuthNotifier(
                ref,
                safe,
                AuthResponse(
                  accessToken: validJwt,
                  refreshToken: 'ref',
                  userId: 6,
                  username: 'elena',
                ),
              )),
          webSocketServiceProvider.overrideWith((ref) {
            final service = WebSocketService(
              ref,
              isTestEnv: false,
              random: Random(2),
              minBackoffOverride: const Duration(milliseconds: 80),
              maxBackoffOverride: const Duration(milliseconds: 150),
              idleTeardownDelayOverride: const Duration(milliseconds: 120),
            );
            ref.onDispose(service.dispose);
            return service;
          }),
        ]);
        addTearDown(container.dispose);

        final ws = container.read(webSocketServiceProvider);
        final reconnectCompleter = Completer<void>();
        final sub = ws.onReconnect.listen((_) {
          if (!reconnectCompleter.isCompleted) reconnectCompleter.complete();
        });
        addTearDown(sub.cancel);

        final unsub = ws.subscribe('/topic/boss', (_) {});
        await server.waitForSubscribes(1);
        await reconnectCompleter.future.timeout(const Duration(seconds: 3));
        expect(ws.isConnected, isTrue);

        // Unsubscribing the last listener must trigger idle teardown cleanly.
        unsub();
        await Future<void>.delayed(const Duration(milliseconds: 260));
        expect(ws.isConnected, isFalse);
      }, _RealHttpOverrides());
    });
  });

  group('ScreenSecurityService', () {
    test('ref-counts FLAG_SECURE acquire/release calls and handles MissingPluginException', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('carvigym/security_test');
      final calls = <bool>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        expect(call.method, ScreenSecurityService.methodSetScreenSecure);
        calls.add((call.arguments as Map)['enabled'] as bool);
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final service = ScreenSecurityService(
        channel: channel,
        isSupportedOverride: true,
      );
      final release1 = await service.acquire();
      final release2 = await service.acquire();
      expect(calls, [true]);
      expect(service.isSecured, isTrue);

      await release1();
      expect(calls, [true]);
      expect(service.isSecured, isTrue);

      await release2();
      expect(calls, [true, false]);
      expect(service.isSecured, isFalse);

      // MissingPluginException on unsupported channel must never throw.
      final missing = ScreenSecurityService(
        channel: const MethodChannel('carvigym/nonexistent_channel'),
        isSupportedOverride: true,
      );
      expect(await missing.setScreenSecure(true), isFalse);
    });
  });

  group('Anti-hijack policy & ServerSettingsDialog hardening', () {
    test('isLoopbackHost, canAutoDiscoverLanHost, and isAllowedAuthenticatedLanSwitch enforce strict anti-hijack rules', () {
      // Exact loopback check must reject lookalike domains.
      expect(ApiConfig.isLoopbackHost('localhost'), isTrue);
      expect(ApiConfig.isLoopbackHost('localhost:8080'), isTrue);
      expect(ApiConfig.isLoopbackHost('127.0.0.1'), isTrue);
      expect(ApiConfig.isLoopbackHost('127.0.0.1:8080'), isTrue);
      expect(ApiConfig.isLoopbackHost('localhost.evil.com:8080'), isFalse);
      expect(ApiConfig.isLoopbackHost('127.0.0.1.evil.com:8080'), isFalse);

      // LAN auto-discovery must immediately abort for HTTPS or any public host.
      expect(ApiConfig.canAutoDiscoverLanHost('https://gym.example.com'), isFalse);
      expect(ApiConfig.canAutoDiscoverLanHost('https://192.168.1.20'), isFalse);
      expect(ApiConfig.canAutoDiscoverLanHost('gym.example.com:8080'), isFalse);
      expect(ApiConfig.canAutoDiscoverLanHost('8.8.8.8:8080'), isFalse);
      expect(ApiConfig.canAutoDiscoverLanHost('169.254.1.1:8080'), isFalse);
      expect(ApiConfig.canAutoDiscoverLanHost('192.168.1.20:8080'), isTrue);
      expect(ApiConfig.canAutoDiscoverLanHost('10.0.2.2:8080'), isTrue);

      // Authenticated silent LAN switch requires exact non-empty matching instanceId.
      expect(
        ApiConfig.isAllowedAuthenticatedLanSwitch(
          pinnedInstanceId: 'inst-legit',
          discoveredInstanceId: 'inst-legit',
        ),
        isTrue,
      );
      expect(
        ApiConfig.isAllowedAuthenticatedLanSwitch(
          pinnedInstanceId: 'inst-legit',
          discoveredInstanceId: 'inst-rogue',
        ),
        isFalse,
      );
      expect(
        ApiConfig.isAllowedAuthenticatedLanSwitch(
          pinnedInstanceId: 'inst-legit',
          discoveredInstanceId: null,
        ),
        isFalse,
      );
      expect(
        ApiConfig.isAllowedAuthenticatedLanSwitch(
          pinnedInstanceId: null,
          discoveredInstanceId: 'inst-legit',
        ),
        isFalse,
      );
      expect(
        ApiConfig.isAllowedAuthenticatedLanSwitch(
          pinnedInstanceId: '   ',
          discoveredInstanceId: '   ',
        ),
        isFalse,
      );
    });

    testWidgets('ServerSettingsDialog warns before saving cleartext remote host and handles safe disposal mid-save', (tester) async {
      const secureChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      final mockStore = <String, String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(secureChannel, (call) async {
        final args = (call.arguments as Map?) ?? const {};
        final key = args['key'] as String?;
        switch (call.method) {
          case 'read':
            return key != null ? mockStore[key] : null;
          case 'write':
            if (key != null && args['value'] != null) {
              mockStore[key] = args['value'] as String;
            }
            return null;
          case 'delete':
            if (key != null) mockStore.remove(key);
            return null;
          case 'deleteAll':
            mockStore.clear();
            return null;
          default:
            return null;
        }
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(secureChannel, null);
        SafeStorage.instance.clearCache();
      });

      final prevHost = ApiConfig.host;
      await ApiConfig.setHost('192.168.1.20:8080');
      addTearDown(() async => ApiConfig.setHost(prevHost));

      final logoutCompleter = Completer<void>();
      final storage = SafeStorage(_RecordingStorage({
        'access_token': 't',
        'refresh_token': 'r',
        'user_id': '1',
      }));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(storage),
            authStateProvider.overrideWith((ref) => _TestAuthNotifier(
                  ref,
                  storage,
                  AuthResponse(accessToken: 't', refreshToken: 'r', userId: 1, username: 'ana'),
                  onLogout: () => logoutCompleter.future,
                )),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showServerSettingsDialog(ctx),
                  child: const Text('AbrirServidor'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('AbrirServidor'));
      await tester.pumpAndSettle();

      // 1. Invalid host shows validation error and does not save.
      await tester.enterText(find.byType(TextField), 'javascript:alert(1)');
      await tester.tap(find.text('Guardar'));
      await tester.pump();
      expect(find.textContaining('Dirección no válida'), findsOneWidget);
      expect(ApiConfig.host, '192.168.1.20:8080');

      // 2. Cleartext remote host shows inline warning AND confirmation dialog.
      await tester.enterText(find.byType(TextField), 'http://gym.example.com:8080');
      await tester.pump();
      expect(find.textContaining('Servidor público sin cifrar'), findsOneWidget);

      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Conexión sin cifrar (HTTP)'), findsOneWidget);

      // Cancelling must abort saving.
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(ApiConfig.host, '192.168.1.20:8080');

      // Confirming starts save + logout; unmounting widget tree mid-await must NOT crash!
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar sin cifrar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Dispose entire widget tree while logout() is still pending.
      await tester.pumpWidget(const SizedBox());
      logoutCompleter.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('CarviGymApp blocks rogue LAN hijack even during cold-start AsyncLoading before auth resolves', (tester) async {
      const secureChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      final mockStore = <String, String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(secureChannel, (call) async {
        final args = (call.arguments as Map?) ?? const {};
        final key = args['key'] as String?;
        switch (call.method) {
          case 'read':
            return key != null ? mockStore[key] : null;
          case 'write':
            if (key != null && args['value'] != null) {
              mockStore[key] = args['value'] as String;
            }
            return null;
          case 'delete':
            if (key != null) mockStore.remove(key);
            return null;
          case 'deleteAll':
            mockStore.clear();
            return null;
          default:
            return null;
        }
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(secureChannel, null);
        SafeStorage.instance.clearCache();
      });

      final prevHost = ApiConfig.host;
      await ApiConfig.setHost('192.168.1.20:8080');
      addTearDown(() async => ApiConfig.setHost(prevHost));

      final storage = SafeStorage(_RecordingStorage({
        'access_token': 'persisted-jwt',
        'refresh_token': 'persisted-refresh',
        'user_id': '42',
      }));
      final savedHosts = <String>[];

      // AuthNotifier stays in AsyncLoading (simulating slow Keystore bootstrap on cold start)
      final loadingAuth = _AlwaysLoadingAuthNotifier();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(storage),
            authStateProvider.overrideWith((_) => loadingAuth),
            routerProvider.overrideWithValue(
              GoRouter(
                initialLocation: '/',
                routes: [
                  GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Root'))),
                ],
              ),
            ),
          ],
          child: CarviGymApp(
            usesLocalServerOverride: false,
            checkHostReachable: (_) async => false,
            discoverServer: () async => '192.168.1.99:8080',
            pinnedInstanceIdOverride: 'legit-server-uuid',
            resolveDiscoveredInstanceId: (_) async => 'rogue-attacker-uuid',
            saveHost: (h) async => savedHosts.add(h),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Rogue server MUST NOT hijack the persisted session during cold-start AsyncLoading!
      expect(savedHosts, isEmpty);

      // Now verify matching instanceId IS allowed during cold-start AsyncLoading.
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('matching-pin'),
          overrides: [
            secureStorageProvider.overrideWithValue(storage),
            authStateProvider.overrideWith((_) => _AlwaysLoadingAuthNotifier()),
            routerProvider.overrideWithValue(
              GoRouter(
                initialLocation: '/',
                routes: [
                  GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('Root'))),
                ],
              ),
            ),
          ],
          child: CarviGymApp(
            usesLocalServerOverride: false,
            checkHostReachable: (_) async => false,
            discoverServer: () async => '192.168.1.88:8080',
            pinnedInstanceIdOverride: 'legit-server-uuid',
            resolveDiscoveredInstanceId: (_) async => 'legit-server-uuid',
            saveHost: (h) async => savedHosts.add(h),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(savedHosts, ['192.168.1.88:8080']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}

class _AlwaysLoadingAuthNotifier extends StateNotifier<AsyncValue<AuthResponse?>>
    implements AuthNotifier {
  _AlwaysLoadingAuthNotifier() : super(const AsyncValue.loading());

  @override
  Future<void> login(String usernameOrEmail, String password) async {}

  @override
  Future<void> logout({String? revokeBaseUrl}) async {}

  @override
  Future<void> register(
    String username,
    String email,
    String password,
    String displayName,
  ) async {}

  @override
  void sessionExpired() {}

  @override
  bool consumeSessionExpiredNotice() => false;
}
