import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Finds a CarviGym desktop server on the local network via UDP broadcast
/// (see backend LanDiscoveryResponder). Returns "ip:port" or null.
class ServerDiscovery {
  static const _port = 8089;
  static const _probe = 'CARVIGYM?';

  static bool get isSupported => true;

  static Future<String?> find({Duration timeout = const Duration(seconds: 3)}) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final result = Completer<String?>();
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket!.receive();
        if (dg == null) return;
        final text = utf8.decode(dg.data, allowMalformed: true).trim();
        if (text.startsWith('CARVIGYM:') && !result.isCompleted) {
          result.complete('${dg.address.address}:${text.substring(9)}');
        }
      });

      final payload = utf8.encode(_probe);
      for (final target in await _broadcastTargets()) {
        try {
          socket.send(payload, target, _port);
        } catch (_) {
          // Some interfaces refuse broadcasts; the others may still work.
        }
      }
      return await result.future.timeout(timeout, onTimeout: () => null);
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }

  /// The global broadcast plus each interface's /24 broadcast, so the probe also leaves through
  /// interfaces that aren't the default route (e.g. a phone that is itself the Wi-Fi hotspot).
  static Future<List<InternetAddress>> _broadcastTargets() async {
    final targets = <String>{'255.255.255.255'};
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          if (a.isLoopback) continue;
          final parts = a.address.split('.');
          if (parts.length == 4) targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
        }
      }
    } catch (_) {}
    return targets.map(InternetAddress.new).toList();
  }
}
