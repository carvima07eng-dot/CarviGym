import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Finds a CarviGym desktop server on the local network via UDP broadcast
/// (see backend LanDiscoveryResponder) and verifies HTTP `/api/health` JSON
/// (`status == "UP"` & `service == "carvigym"`) before accepting.
/// Accepts ONLY RFC1918 LAN or loopback `127.0.0.0/8` responders.
class ServerDiscovery {
  static const _port = 8089;
  static const _probe = 'CARVIGYM?';
  static const int _maxHealthBytes = 8192;

  static bool get isSupported => true;

  /// Accepts ONLY RFC1918 private IPv4 (`10/8`, `172.16/12`, `192.168/16`)
  /// or loopback (`127/8`), explicitly rejecting public IPs and link-local `169.254/16`.
  static bool isAllowedDiscoveryIp(String rawIp) {
    final parts = rawIp.trim().split('.');
    if (parts.length != 4) return false;
    final octets = <int>[];
    for (final p in parts) {
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255) return false;
      octets.add(n);
    }
    final a = octets[0];
    final b = octets[1];
    if (a == 127) return true;
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    return false;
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

  static Future<({bool ok, String? instanceId})> _verifyCandidate(
    String candidate, {
    Duration timeout = const Duration(milliseconds: 700),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    final deadline = DateTime.now().add(timeout);
    Duration remaining() {
      final left = deadline.difference(DateTime.now());
      return left > Duration.zero ? left : const Duration(milliseconds: 1);
    }

    try {
      final request = await client
          .getUrl(Uri.parse('http://$candidate/api/health'))
          .timeout(remaining());
      final response = await request.close().timeout(remaining());
      final body = await _readBoundedUtf8(response).timeout(remaining());
      if (response.statusCode != 200) {
        return (ok: false, instanceId: null);
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        return (ok: false, instanceId: null);
      }
      final status = decoded['status']?.toString().toUpperCase();
      final service = decoded['service']?.toString().toLowerCase();
      if (status != 'UP' || service != 'carvigym') {
        return (ok: false, instanceId: null);
      }
      final rawId = decoded['instanceId']?.toString().trim();
      final instanceId = (rawId == null || rawId.isEmpty) ? null : rawId;
      return (ok: true, instanceId: instanceId);
    } catch (_) {
      return (ok: false, instanceId: null);
    } finally {
      client.close(force: true);
    }
  }

  static Future<String?> find({
    Duration timeout = const Duration(seconds: 3),
    int port = _port,
    List<String>? targetAddresses,
  }) async {
    final detailed = await findDetailed(
      timeout: timeout,
      port: port,
      targetAddresses: targetAddresses,
    );
    return detailed?.host;
  }

  static ({int port, String? advertisedInstanceId})? _parseDiscoveryReply(
    String rawText,
  ) {
    final text = rawText.trim();
    if (!text.startsWith('CARVIGYM:')) return null;
    final tail = text.substring('CARVIGYM:'.length).trim();
    if (tail.isEmpty) return null;
    final parts = tail.split(':');
    if (parts.length > 2) return null;
    final candidatePort = int.tryParse(parts[0].trim());
    if (candidatePort == null || candidatePort < 1 || candidatePort > 65535) {
      return null;
    }
    String? advertisedId;
    if (parts.length == 2) {
      final rawId = parts[1].trim();
      if (rawId.isEmpty) return null;
      advertisedId = rawId;
    }
    return (port: candidatePort, advertisedInstanceId: advertisedId);
  }

  /// Same as [find], returning both the verified `ip:port` and optional `instanceId`.
  static Future<({String host, String? instanceId})?> findDetailed({
    Duration timeout = const Duration(seconds: 3),
    int port = _port,
    List<String>? targetAddresses,
    Duration verifyTimeout = const Duration(milliseconds: 700),
  }) async {
    RawDatagramSocket? socket;
    var finished = false;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final result = Completer<({String host, String? instanceId})?>();
      // Track only currently in-flight verifications so transient timeouts are
      // removed and eligible for the 900ms retry probe.
      final inFlightCandidates = <String>{};

      socket.listen(
        (event) {
          if (event != RawSocketEvent.read || result.isCompleted || finished) {
            return;
          }
          // Drain all queued datagrams so back-to-back responders are never missed.
          while (!result.isCompleted && !finished) {
            final dg = socket!.receive();
            if (dg == null) break;
            if (!isAllowedDiscoveryIp(dg.address.address)) continue;

            final text = utf8.decode(dg.data, allowMalformed: true);
            final parsed = _parseDiscoveryReply(text);
            if (parsed == null) continue;

            final candidate = '${dg.address.address}:${parsed.port}';
            if (!inFlightCandidates.add(candidate)) continue;

            // Verify the responder is actually a reachable CarviGym API before accepting.
            _verifyCandidate(candidate, timeout: verifyTimeout).then((probe) {
              if (!probe.ok || finished || result.isCompleted) return;
              // If both UDP reply and /api/health report an instanceId, they must match.
              if (parsed.advertisedInstanceId != null &&
                  probe.instanceId != null &&
                  parsed.advertisedInstanceId != probe.instanceId) {
                return;
              }
              result.complete((
                host: candidate,
                instanceId: probe.instanceId ?? parsed.advertisedInstanceId,
              ));
            }).whenComplete(() {
              inFlightCandidates.remove(candidate);
            });
          }
        },
        onError: (_) {},
        cancelOnError: true,
      );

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
          if (!isAllowedDiscoveryIp(a.address)) continue;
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
