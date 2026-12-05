import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart' show visibleForTesting;
import '../config/api_config.dart';

enum _HealthProbeOutcome { ready, foreignParent, down }

/// Starts the Spring Boot server bundled next to CarviGym.exe (server/carvigym-server.jar)
/// when no server is answering on localhost, and stops it gracefully when the app exits.
class LocalServer {
  static const int _logRingCapacity = 40;
  static const int _maxHealthBytes = 8192;
  static final RegExp _tunTapRegex =
      RegExp(r'(^|[^a-z])(tun|tap|wg)\d*([^a-z]|$)');

  static Process? _process;
  static Future<bool>? _starting;
  static String? _lastError;
  static String? _shutdownToken;
  static int? _startedPort;

  static bool get isSupported => Platform.isWindows;
  static String? get lastError => _lastError;

  static Directory get _serverDir => Directory(
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}server');

  /// Generates a per-launch cryptographically random 256-bit shutdown token.
  static String generateShutdownToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  /// Validates `/api/health` JSON payload (`status`, `service`, `parentPid`, `version`)
  /// so fast desktop restarts never accidentally attach to a dying previous `javaw.exe`.
  static bool isAcceptableHealthPayload(
    Map<String, dynamic> payload, {
    required int currentPid,
    bool requireOwnProcess = false,
    String? expectedVersion,
  }) {
    final status = payload['status']?.toString().toUpperCase();
    if (status != 'UP') return false;

    final service = payload['service']?.toString().toLowerCase();
    if (service != null && service.isNotEmpty) {
      if (service != 'carvigym') return false;
    } else if (requireOwnProcess) {
      return false;
    }

    if (payload.containsKey('version')) {
      final version = payload['version']?.toString().trim();
      if (version == null || version.isEmpty) return false;
      if (expectedVersion != null && version != expectedVersion) return false;
    }

    final rawParentPid = payload['parentPid'];
    int? parsedParentPid;
    if (rawParentPid is num) {
      parsedParentPid = rawParentPid.toInt();
    } else if (rawParentPid is String && rawParentPid.trim().isNotEmpty) {
      parsedParentPid = int.tryParse(rawParentPid.trim());
    }

    if (parsedParentPid != null && parsedParentPid > 0) {
      if (parsedParentPid != currentPid) return false;
    } else if (requireOwnProcess) {
      return false;
    }

    return true;
  }

  /// Instant (<1ms) loopback bind test so cold startup does not waste ~2s on
  /// Windows TCP SYN retries against a closed port.
  static Future<bool> _isPortFree(int port) async {
    try {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
      await server.close();
      return true;
    } on SocketException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<String> _readBoundedUtf8(HttpClientResponse response) async {
    final bytes = <int>[];
    await for (final chunk in response) {
      final remaining = _maxHealthBytes - bytes.length;
      if (remaining <= 0) break;
      if (chunk.length <= remaining) {
        bytes.addAll(chunk);
      } else {
        bytes.addAll(chunk.sublist(0, remaining));
        break;
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static Future<_HealthProbeOutcome> _probeHealth({
    required int port,
    Duration timeout = const Duration(milliseconds: 300),
    bool requireOwnProcess = false,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      try {
        final request = await client
            .getUrl(Uri.parse('http://127.0.0.1:$port/api/health'))
            .timeout(timeout);
        final response = await request.close().timeout(timeout);
        final body = await _readBoundedUtf8(response).timeout(timeout);
        if (response.statusCode == 200) {
          try {
            final decoded = jsonDecode(body);
            if (decoded is Map) {
              final map = Map<String, dynamic>.from(decoded);
              if (isAcceptableHealthPayload(
                map,
                currentPid: pid,
                requireOwnProcess: requireOwnProcess,
              )) {
                return _HealthProbeOutcome.ready;
              }
              final rawParent = map['parentPid'];
              final parentPid = rawParent is num
                  ? rawParent.toInt()
                  : int.tryParse(rawParent?.toString() ?? '');
              if (parentPid != null && parentPid > 0 && parentPid != pid) {
                return _HealthProbeOutcome.foreignParent;
              }
              return _HealthProbeOutcome.down;
            }
          } catch (_) {
            return _HealthProbeOutcome.down;
          }
        }
      } on SocketException {
        return _HealthProbeOutcome.down;
      } on TimeoutException {
        return _HealthProbeOutcome.down;
      } catch (_) {
        // Fall through to legacy endpoint check below.
      }

      if (!requireOwnProcess) {
        try {
          final request = await client
              .getUrl(Uri.parse('http://127.0.0.1:$port/api/exercises'))
              .timeout(timeout);
          final response = await request.close().timeout(timeout);
          await response.drain<void>();
          if (response.statusCode == 200) return _HealthProbeOutcome.ready;
        } catch (_) {}
      }
      return _HealthProbeOutcome.down;
    } finally {
      client.close(force: true);
    }
  }

  static Future<bool> _requestGracefulShutdown({
    required int port,
    required String token,
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client
          .postUrl(Uri.parse('http://127.0.0.1:$port/internal/shutdown'))
          .timeout(timeout);
      request.headers.set('X-Shutdown-Token', token);
      final response = await request.close().timeout(timeout);
      await response.drain<void>();
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  @visibleForTesting
  static Future<bool> requestGracefulShutdownForTest({
    required int port,
    required String token,
    Duration timeout = const Duration(milliseconds: 1500),
  }) =>
      _requestGracefulShutdown(port: port, token: token, timeout: timeout);

  static String _javaExecutable() {
    final sep = Platform.pathSeparator;
    final bundled = File('${_serverDir.path}${sep}jre${sep}bin${sep}javaw.exe');
    if (bundled.existsSync()) return bundled.path;
    final javaHome = Platform.environment['JAVA_HOME'];
    if (javaHome != null) {
      final fromHome = File('$javaHome${sep}bin${sep}javaw.exe');
      if (fromHome.existsSync()) return fromHome.path;
    }
    return 'javaw';
  }

  /// Returns true once a server answers on localhost:<port>.
  static Future<bool> ensureRunning({
    Duration timeout = const Duration(seconds: 90),
  }) {
    return _starting ??= _startInternal(timeout).whenComplete(() {
      _starting = null;
    });
  }

  static String extractFailureReason(List<String> lines, int exitCode) {
    // Preserve Spring Boot FailureAnalysisReporter descriptions printed to stdout.
    for (var i = 0; i < lines.length; i++) {
      if (lines[i] == 'Description:' && i + 1 < lines.length) {
        return lines[i + 1];
      }
    }
    for (var i = lines.length - 1; i >= 0; i--) {
      final line = lines[i];
      if (line.contains('already in use') ||
          line.contains('APPLICATION FAILED TO START') ||
          line.contains('Caused by:') ||
          line.contains('Exception:')) {
        return line;
      }
    }
    return lines.isNotEmpty
        ? lines.last
        : 'El proceso Java terminó con código $exitCode';
  }

  static Future<bool> _startInternal(Duration timeout) async {
    _lastError = null;
    if (!isSupported) return true;

    final port = ApiConfig.port;
    final portFree = await _isPortFree(port);
    if (!portFree) {
      final outcome = await _probeHealth(
        port: port,
        timeout: const Duration(milliseconds: 350),
      );
      if (outcome == _HealthProbeOutcome.ready) {
        return true;
      }
      if (outcome == _HealthProbeOutcome.foreignParent) {
        // A previous CarviGym.exe's javaw.exe is still shutting down (up to 4s
        // graceful timeout); wait up to 5s for it to release the port cleanly.
        final waitDeadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(waitDeadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 150));
          if (await _isPortFree(port)) break;
        }
      }
    }

    await stop();

    final jar = File(
        '${_serverDir.path}${Platform.pathSeparator}carvigym-server.jar');
    if (!jar.existsSync()) {
      _lastError = 'No se encontró ${jar.path}';
      return false;
    }

    var exited = false;
    final logTail = <String>[];
    final startedSignal = Completer<void>();
    final exitSignal = Completer<void>();

    void recordLine(String raw, {required bool isStdout}) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return;
      logTail.add(trimmed);
      if (logTail.length > _logRingCapacity) {
        logTail.removeAt(0);
      }
      if (isStdout &&
          !startedSignal.isCompleted &&
          trimmed.contains('Started CarviGymApplication')) {
        startedSignal.complete();
      }
    }

    final shutdownToken = generateShutdownToken();
    try {
      final p = await Process.start(
        _javaExecutable(),
        // Fast desktop JVM flags + parent-pid so the server shuts itself down if this app crashes.
        // Shutdown token is passed exclusively via environment variable (never CLI args).
        [
          '-XX:TieredStopAtLevel=1',
          '-Xms96m',
          '-Xmx512m',
          '-Dspring.jmx.enabled=false',
          '-jar',
          jar.path,
          '--spring.profiles.active=local',
          '--server.port=$port',
          '--carvigym.parent-pid=$pid',
        ],
        workingDirectory: _serverDir.path,
        environment: {'CARVIGYM_SHUTDOWN_TOKEN': shutdownToken},
        mode: ProcessStartMode.normal,
      );
      _process = p;
      _shutdownToken = shutdownToken;
      _startedPort = port;

      // Drain and buffer BOTH stdout and stderr (40-line ring) so Spring Boot
      // FailureAnalysisReporter output on stdout is never lost and pipes never block.
      final stdoutSub = p.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) => recordLine(line, isStdout: true), onError: (_) {});
      final stderrSub = p.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) => recordLine(line, isStdout: false), onError: (_) {});

      final stdoutDone = stdoutSub.asFuture<void>().catchError((_) {});
      final stderrDone = stderrSub.asFuture<void>().catchError((_) {});

      p.exitCode.then((code) async {
        // Wait briefly for buffered stdout/stderr chunks to flush before reading logTail.
        await Future.wait([stdoutDone, stderrDone]).timeout(
          const Duration(milliseconds: 500),
          onTimeout: () => const <void>[],
        );
        exited = true;
        if (_lastError == null && code != 0) {
          _lastError = extractFailureReason(logTail, code);
        }
        if (!exitSignal.isCompleted) {
          exitSignal.complete();
        }
      });
    } on ProcessException catch (e) {
      _lastError = e.message;
      return false;
    }

    final startedAt = DateTime.now();
    final deadline = startedAt.add(timeout);
    var probedAfterBanner = false;

    while (DateTime.now().isBefore(deadline)) {
      if (exited) {
        _process = null;
        _shutdownToken = null;
        _startedPort = null;
        return false;
      }

      if (startedSignal.isCompleted) {
        final outcome = await _probeHealth(
          port: port,
          timeout: probedAfterBanner
              ? const Duration(milliseconds: 250)
              : const Duration(milliseconds: 500),
          requireOwnProcess: true,
        );
        if (outcome == _HealthProbeOutcome.ready) return true;
        probedAfterBanner = true;
      } else if (DateTime.now().difference(startedAt) >=
          const Duration(milliseconds: 1200)) {
        // Fallback probe in case Spring Boot banner/startup logging is customized.
        final outcome = await _probeHealth(
          port: port,
          timeout: const Duration(milliseconds: 250),
          requireOwnProcess: true,
        );
        if (outcome == _HealthProbeOutcome.ready) return true;
      }

      if (exited) {
        _process = null;
        _shutdownToken = null;
        _startedPort = null;
        return false;
      }

      await Future.any<void>([
        if (!startedSignal.isCompleted) startedSignal.future,
        if (!exitSignal.isCompleted) exitSignal.future,
        Future<void>.delayed(const Duration(milliseconds: 200)),
      ]);
    }

    _lastError = 'Tiempo de espera agotado al arrancar el servidor';
    await stop();
    return false;
  }

  static Future<void> stop() async {
    final p = _process;
    final token = _shutdownToken;
    final port = _startedPort ?? ApiConfig.port;
    if (p == null) return;
    _process = null;
    _shutdownToken = null;
    _startedPort = null;

    if (token != null && token.isNotEmpty) {
      await _requestGracefulShutdown(port: port, token: token);
    }

    try {
      await p.exitCode.timeout(const Duration(seconds: 4));
      return;
    } catch (_) {
      // Graceful shutdown timed out; force-kill as last resort.
    }

    Process.killPid(p.pid);
    try {
      await p.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  /// Returns true when the adapter name or IPv4 address belongs to a virtual,
  /// container, hypervisor, or VPN tunnel interface that phones on the same Wi-Fi
  /// typically cannot reach.
  static bool isVirtualInterface(String name, String ip) {
    final n = name.toLowerCase();
    const virtualKeywords = [
      'virtual',
      'vethernet',
      'vmware',
      'vbox',
      'wsl',
      'hyper-v',
      'default switch',
      'docker',
      'veth',
      'bridge',
      'nordlynx',
      'tailscale',
      'wireguard',
      'zerotier',
      'openvpn',
      'wintun',
      'utun',
      'hamachi',
      'radmin',
      'proton',
      'mullvad',
      'cloudflare',
      'warp',
      'loopback',
    ];
    for (final keyword in virtualKeywords) {
      if (n.contains(keyword)) return true;
    }
    if (_tunTapRegex.hasMatch(n)) return true;

    return _isVirtualIp(ip);
  }

  static bool _isVirtualIp(String rawIp) {
    final ip = rawIp.trim();
    if (ip.startsWith('127.') ||
        ip.startsWith('169.254.') ||
        ip.startsWith('192.168.56.')) {
      return true;
    }
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    if (a == null || b == null) return false;

    // 100.64.0.0/10 (CGNAT: Tailscale, WireGuard mesh, carrier NAT).
    if (a == 100 && b >= 64 && b <= 127) return true;
    // 172.17.0.0 - 172.31.255.255 (Docker, WSL2, Hyper-V Default Switch).
    if (a == 172 && b >= 17 && b <= 31) return true;

    return false;
  }

  /// IPv4 addresses a phone on the same network can use to reach this PC.
  static Future<List<String>> lanAddresses() async {
    try {
      final interfaces =
          await NetworkInterface.list(type: InternetAddressType.IPv4);
      final real = <String>[];
      final virtual = <String>[];
      for (final i in interfaces) {
        for (final a in i.addresses) {
          if (a.isLoopback || a.address.startsWith('169.254.')) continue;
          if (isVirtualInterface(i.name, a.address)) {
            if (!virtual.contains(a.address)) virtual.add(a.address);
          } else {
            if (!real.contains(a.address)) real.add(a.address);
          }
        }
      }
      // Prefer real Wi-Fi/Ethernet LAN IPs; fall back to VPN/virtual only if no LAN IP exists.
      return real.isNotEmpty ? real : virtual;
    } catch (_) {
      return const [];
    }
  }
}
