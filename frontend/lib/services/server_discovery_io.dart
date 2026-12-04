import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Finds a CarviGym desktop server on the local network via UDP broadcast
/// (see backend LanDiscoveryResponder) and verifies HTTP health before accepting.
/// Returns "ip:port" or null.
class ServerDiscovery {
  static const _port = 8089;
  static const _probe = 'CARVIGYM?';

  static bool get isSupported => true;

  static Future<bool> _verifyCandidate(
    String candidate, {
    Duration timeout = const Duration(milliseconds: 900),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      for (final path in const ['/api/health', '/api/exercises']) {
        try {
          final request = await client
              .getUrl(Uri.parse('http://$candidate$path'))
              .timeout(timeout);
          final response = await request.close().timeout(timeout);
          await response.drain<void>();
          if (response.statusCode == 200) return true;
        } on SocketException {
          return false;
        } on TimeoutException {
          return false;
        } catch (_) {
          // Try fallback endpoint.
        }
      }
      return false;
    } finally {
      client.close(force: true);
    }
  }

  static Future<String?> find({
    Duration timeout = const Duration(seconds: 3),
    int port = _port,
    List<String>? targetAddresses,
  }) async {
    RawDatagramSocket? socket;
    var finished = false;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final result = Completer<String?>();
      final seenCandidates = <String>{};

      socket.listen((event) {
        if (event != RawSocketEvent.read || result.isCompleted || finished) {
          return;
        }
        // Drain all queued datagrams so back-to-back responders are never missed.
        while (!result.isCompleted && !finished) {
          final dg = socket!.receive();
          if (dg == null) break;
          final text = utf8.decode(dg.data, allowMalformed: true).trim();
          if (!text.startsWith('CARVIGYM:')) continue;
          final candidatePort = int.tryParse(text.substring(9).trim());
          if (candidatePort == null ||
              candidatePort < 1 ||
              candidatePort > 65535) {
            continue;
          }

          final candidate = '${dg.address.address}:$candidatePort';
          if (!seenCandidates.add(candidate)) continue;

          // Verify the responder is actually a reachable CarviGym API before accepting.
          _verifyCandidate(candidate).then((ok) {
            if (ok && !finished && !result.isCompleted) {
              result.complete(candidate);
            }
          });
        }
      });

      final payload = utf8.encode(_probe);
      final targets = targetAddresses != null
          ? targetAddresses.map(InternetAddress.new).toList()
          : await _broadcastTargets();
      void sendProbe() {
        for (final target in targets) {
          try {
            socket?.send(payload, target, port);
          } catch (_) {
            // Some interfaces refuse broadcasts; the others may still work.
          }
        }
      }

      sendProbe();
      final retry = Timer(const Duration(milliseconds: 900), () {
        if (!finished && !result.isCompleted) sendProbe();
      });
      try {
        return await result.future.timeout(timeout, onTimeout: () => null);
      } finally {
        finished = true;
        retry.cancel();
      }
    } catch (_) {
      return null;
    } finally {
      finished = true;
      socket?.close();
    }
  }

  /// The global broadcast plus each interface's /24 broadcast, so the probe also leaves through
  /// interfaces that aren't the default route (e.g. a phone that is itself the Wi-Fi hotspot).
  static Future<List<InternetAddress>> _broadcastTargets() async {
    final targets = <String>{'255.255.255.255'};
    try {
      for (final i
          in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          if (a.isLoopback) continue;
          final parts = a.address.split('.');
          if (parts.length == 4) {
            targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
          }
        }
      }
    } catch (_) {}
    return targets.map(InternetAddress.new).toList();
  }
}
