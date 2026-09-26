import 'dart:async';
import 'dart:io';

/// Starts the Spring Boot server bundled next to CarviGym.exe (server/carvigym-server.jar)
/// when no server is answering on localhost, and stops it when the app exits.
class LocalServer {
  static Process? _process;

  static bool get isSupported => Platform.isWindows;

  static Directory get _serverDir =>
      Directory('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}server');

  static Future<bool> _isUp() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 1);
    try {
      final request = await client.getUrl(Uri.parse('http://localhost:8080/api/exercises'));
      final response = await request.close().timeout(const Duration(seconds: 2));
      await response.drain<void>();
      return response.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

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

  /// Returns true once a server answers on localhost:8080.
  static Future<bool> ensureRunning({Duration timeout = const Duration(seconds: 90)}) async {
    if (!isSupported || await _isUp()) return true;

    final jar = File('${_serverDir.path}${Platform.pathSeparator}carvigym-server.jar');
    if (!jar.existsSync()) return false;

    try {
      _process = await Process.start(
        _javaExecutable(),
        // parent-pid lets the server shut itself down if this app dies without a clean exit.
        ['-jar', jar.path, '--spring.profiles.active=local', '--carvigym.parent-pid=$pid'],
        workingDirectory: _serverDir.path,
        mode: ProcessStartMode.detachedWithStdio,
      );
      // Drain output so the server never blocks on a full pipe.
      _process!.stdout.drain<void>();
      _process!.stderr.drain<void>();
    } on ProcessException {
      return false;
    }

    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (await _isUp()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 750));
    }
    return false;
  }

  static Future<void> stop() async {
    final p = _process;
    if (p == null) return;
    _process = null;
    Process.killPid(p.pid);
  }

  static bool _looksVirtual(String name, String ip) {
    final n = name.toLowerCase();
    return n.contains('virtual') || n.contains('vethernet') || n.contains('vmware') ||
        n.contains('wsl') || ip.startsWith('192.168.56.');
  }

  /// IPv4 addresses a phone on the same network can use to reach this PC.
  static Future<List<String>> lanAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final ips = [
        for (final i in interfaces)
          for (final a in i.addresses)
            if (!a.isLoopback && !a.address.startsWith('169.254.'))
              (ip: a.address, virtual: _looksVirtual(i.name, a.address)),
      ];
      // Real Wi-Fi/Ethernet first; VirtualBox/Hyper-V adapters are unreachable from a phone.
      ips.sort((a, b) => (a.virtual ? 1 : 0).compareTo(b.virtual ? 1 : 0));
      return [for (final e in ips) e.ip];
    } catch (_) {
      return const [];
    }
  }
}
