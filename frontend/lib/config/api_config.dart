import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../services/safe_storage.dart';

class ApiConfig {
  // Build-time default, e.g. flutter build apk --dart-define=API_HOST=192.168.1.50:8080
  static const String _buildHost = String.fromEnvironment('API_HOST');
  static const String _storageKey = SafeStorage.serverHostKey;
  static const String _instanceIdStorageKey = SafeStorage.serverInstanceIdKey;
  static final SafeStorage _storage = SafeStorage.instance;

  static final RegExp _controlOrWhitespace = RegExp(r'[\s\x00-\x1F\x7F]');
  static final RegExp _schemePrefix = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*):(.*)$');
  static final RegExp _digitsOnly = RegExp(r'^\d+$');
  static final RegExp _hostnameLabel = RegExp(r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$');

  static String? _savedHost;

  static String get defaultHost {
    if (_buildHost.isNotEmpty) return normalizeHost(_buildHost);
    if (kIsWeb) {
      if (kReleaseMode) return normalizeHost(_webSameOriginHost());
      return 'localhost:8080';
    }
    if (defaultTargetPlatform == TargetPlatform.android) return '10.0.2.2:8080';
    return 'localhost:8080';
  }

  /// Web release: same-origin host so the deployed frontend talks to the backend
  /// that served it. Debug keeps localhost:8080 for local Flutter web runs.
  static String _webSameOriginHost() {
    final uri = Uri.base;
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host;
    if (host.isEmpty || (scheme != 'http' && scheme != 'https')) {
      return 'localhost:8080';
    }
    final formattedHost = host.contains(':') ? '[$host]' : host;
    final isHttps = scheme == 'https';
    final effectivePort = uri.hasPort ? uri.port : (isHttps ? 443 : 80);
    if (isHttps) {
      return effectivePort == 443
          ? 'https://$formattedHost'
          : 'https://$formattedHost:$effectivePort';
    }
    // Always include the concrete port: normalizeHost defaults bare http to :8080.
    return 'http://$formattedHost:$effectivePort';
  }

  static String get host => _savedHost ?? defaultHost;

  static bool get usesHttps => host.startsWith('https://');
  static String get _scheme => usesHttps ? 'https' : 'http';
  static String get _wsScheme => usesHttps ? 'wss' : 'ws';
  static String get _authority => host.replaceFirst(RegExp(r'^https?://'), '');

  /// True for exact loopback hosts (`localhost`, `localhost:<port>`, `127.0.0.1`,
  /// `127.0.0.1:<port>`), rejecting lookalikes like `localhost.evil.com:8080`.
  static bool isLoopbackHost(String host) {
    final trimmed = host.trim().toLowerCase();
    return trimmed == 'localhost' ||
        trimmed.startsWith('localhost:') ||
        trimmed == '127.0.0.1' ||
        trimmed.startsWith('127.0.0.1:');
  }

  /// Returns true ONLY when [currentHost] is a non-HTTPS private LAN/loopback host,
  /// ensuring UDP LAN discovery immediately aborts for HTTPS or public servers.
  static bool canAutoDiscoverLanHost(String currentHost) {
    final trimmed = currentHost.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase().startsWith('https://')) {
      return false;
    }
    return isPrivateLanHost(trimmed);
  }

  /// Anti-hijack gate: when authenticated on LAN, permits silent host switch
  /// ONLY when the discovered server proves the exact pinned `instanceId`.
  static bool isAllowedAuthenticatedLanSwitch({
    required String? pinnedInstanceId,
    required String? discoveredInstanceId,
  }) {
    final pinned = pinnedInstanceId?.trim() ?? '';
    final discovered = discoveredInstanceId?.trim() ?? '';
    return pinned.isNotEmpty && discovered.isNotEmpty && pinned == discovered;
  }

  /// True when the active host is a remote non-LAN server configured over cleartext HTTP.
  static bool get isCleartextRemote => isCleartextRemoteHost(host);

  /// True when [rawHost] resolves to a non-LAN public host using cleartext HTTP.
  static bool isCleartextRemoteHost(String rawHost) {
    final cleaned = normalizeHost(rawHost);
    if (cleaned.isEmpty || cleaned.startsWith('https://')) return false;
    return !isPrivateLanHost(cleaned);
  }

  static int get port {
    final uri = Uri.tryParse('$_scheme://$_authority');
    if (uri != null && uri.hasPort) return uri.port;
    return usesHttps ? 443 : 8080;
  }

  static Future<void> load() async {
    try {
      final raw = await _storage.read(key: _storageKey);
      final cleaned = raw != null ? normalizeHost(raw) : '';
      _savedHost = cleaned.isEmpty ? null : cleaned;
    } catch (_) {
      _savedHost = null;
    }
  }

  static Future<void> setHost(String value) async {
    final cleaned = normalizeHost(value);
    if (cleaned.isEmpty || cleaned == defaultHost) {
      _savedHost = null;
      await _storage.delete(key: _storageKey);
    } else {
      _savedHost = cleaned;
      await _storage.write(key: _storageKey, value: _savedHost);
    }
  }

  static Future<String?> getPinnedInstanceId() async {
    try {
      final id = await _storage.read(key: _instanceIdStorageKey);
      final trimmed = id?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  static Future<void> setPinnedInstanceId(String? instanceId) async {
    final trimmed = instanceId?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _storage.delete(key: _instanceIdStorageKey);
    } else {
      await _storage.write(key: _instanceIdStorageKey, value: trimmed);
    }
  }

  static Future<void> clearPinnedInstanceId() => setPinnedInstanceId(null);

  /// Fetches the server's `instanceId` from `/api/health` when available.
  static Future<String?> fetchServerInstanceId(
    String rawHost, {
    Duration timeout = const Duration(milliseconds: 1200),
  }) async {
    final cleaned = normalizeHost(rawHost);
    if (cleaned.isEmpty) return null;
    final origin = originFor(cleaned);
    final dio = Dio(BaseOptions(
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
    ));
    try {
      final response = await dio.get('$origin/api/health');
      if (response.statusCode != 200) return null;
      dynamic payload = response.data;
      if (payload is String) {
        payload = jsonDecode(payload);
      }
      if (payload is! Map) return null;
      final status = payload['status']?.toString().toUpperCase();
      final service = payload['service']?.toString().toLowerCase();
      if (status != 'UP' || service != 'carvigym') {
        return null;
      }
      final instanceId = payload['instanceId']?.toString().trim();
      return (instanceId == null || instanceId.isEmpty) ? null : instanceId;
    } catch (_) {
      return null;
    } finally {
      dio.close(force: true);
    }
  }

  /// Best-effort fetch and storage of the active server's `instanceId` for anti-hijack pinning.
  static Future<void> pinServerInstanceFromHealth(
    String rawHost, {
    Duration timeout = const Duration(milliseconds: 1200),
  }) async {
    final id = await fetchServerInstanceId(rawHost, timeout: timeout);
    if (id != null && id.isNotEmpty) {
      await setPinnedInstanceId(id);
    }
  }

  static List<int>? _parseIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return null;
    final octets = <int>[];
    for (final p in parts) {
      if (p.isEmpty || p.length > 3 || !_digitsOnly.hasMatch(p)) return null;
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255) return null;
      octets.add(n);
    }
    return octets;
  }

  static bool _isLinkLocalHost(String hostname) {
    final lower = hostname.toLowerCase();
    final ipv4 = _parseIpv4(lower);
    if (ipv4 != null) {
      return ipv4[0] == 169 && ipv4[1] == 254;
    }
    // IPv6 link-local fe80::/10 (fe80..febf)
    if (RegExp(r'^fe[89ab][0-9a-f]:').hasMatch(lower)) {
      return true;
    }
    // IPv4-mapped IPv6 link-local ::ffff:169.254.x.x (normalized by Uri to ::ffff:a9fe:xxxx)
    if (lower.startsWith('::ffff:a9fe:') ||
        lower.startsWith('::ffff:169.254.') ||
        lower.startsWith('0:0:0:0:0:ffff:a9fe:') ||
        lower.startsWith('0:0:0:0:0:ffff:169.254.')) {
      return true;
    }
    return false;
  }

  static bool _isValidHostname(String hostname) {
    if (hostname.isEmpty || hostname.length > 253) return false;
    // IPv6 literal stripped of brackets by Uri.host.
    if (hostname.contains(':')) {
      if (!RegExp(r'^[0-9a-fA-F:]+$').hasMatch(hostname)) return false;
      // Reject unspecified IPv6 address (:: / 0:0:0:0:0:0:0:0).
      if (hostname.replaceAll(':', '').replaceAll('0', '').isEmpty) {
        return false;
      }
      return true;
    }
    final labels = hostname.split('.');
    // If every label is purely numeric, enforce strict 4-octet IPv4 bounds.
    if (labels.every((l) => l.isNotEmpty && _digitsOnly.hasMatch(l))) {
      final ipv4 = _parseIpv4(hostname);
      if (ipv4 == null) return false;
      // Reject unspecified 0.0.0.0.
      if (ipv4[0] == 0 && ipv4[1] == 0 && ipv4[2] == 0 && ipv4[3] == 0) {
        return false;
      }
      return true;
    }
    for (final label in labels) {
      if (!_hostnameLabel.hasMatch(label)) return false;
    }
    return true;
  }

  /// Returns true for RFC1918 private LAN IPs, loopback (`127.0.0.0/8`, `localhost`, `::1`),
  /// Android emulator loopback (`10.0.2.2`), and mDNS `*.local` hosts.
  static bool isPrivateLanHost(String host) {
    final trimmed = host.trim();
    if (trimmed.isEmpty || _controlOrWhitespace.hasMatch(trimmed)) return false;
    final withScheme = trimmed.contains('://') ? trimmed : 'http://$trimmed';
    final uri = Uri.tryParse(withScheme);
    if (uri == null || uri.host.isEmpty) return false;

    final hostname = uri.host.toLowerCase();
    if (hostname == 'localhost' || hostname == '::1') return true;
    if (hostname.endsWith('.local') && hostname.length > '.local'.length) {
      return true;
    }

    final ipv4 = _parseIpv4(hostname);
    if (ipv4 == null) return false;
    final a = ipv4[0];
    final b = ipv4[1];
    // 127.0.0.0/8 loopback
    if (a == 127) return true;
    // 10.0.0.0/8 (RFC1918, includes Android emulator host 10.0.2.2)
    if (a == 10) return true;
    // 172.16.0.0/12 (RFC1918)
    if (a == 172 && b >= 16 && b <= 31) return true;
    // 192.168.0.0/16 (RFC1918)
    if (a == 192 && b == 168) return true;

    return false;
  }

  /// Validates and normalizes server host inputs.
  ///
  /// Accepts LAN hosts (`192.168.1.5`, `192.168.1.5:8080`, `http://192.168.1.5:9090/`),
  /// HTTPS domains (`https://gym.example.com/`), and bare public domains (`gym.example.com`,
  /// which default to `https://`). Rejects spaces, userinfo (`@`), paths, queries,
  /// fragments, control chars, non-HTTP(S) schemes, invalid ports, and `169.254.*`.
  static String normalizeHost(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return '';
    if (_controlOrWhitespace.hasMatch(trimmed)) return '';
    if (trimmed.contains('@') ||
        trimmed.contains('?') ||
        trimmed.contains('#') ||
        trimmed.contains(r'\')) {
      return '';
    }

    var explicitHttps = false;
    var explicitHttp = false;
    String authority;

    final schemeSeparator = trimmed.indexOf('://');
    if (schemeSeparator >= 0) {
      final scheme = trimmed.substring(0, schemeSeparator).toLowerCase();
      if (scheme == 'https') {
        explicitHttps = true;
      } else if (scheme == 'http') {
        explicitHttp = true;
      } else {
        return '';
      }
      authority = trimmed.substring(schemeSeparator + 3);
    } else {
      final match = _schemePrefix.firstMatch(trimmed);
      if (match != null) {
        final afterColon = match.group(2)!;
        // Allow "localhost:8080/" or "example.com:8443", reject "javascript:alert(1)" or "ftp:foo".
        final strippedTail = afterColon.replaceFirst(RegExp(r'/+$'), '');
        if (!_digitsOnly.hasMatch(strippedTail)) {
          return '';
        }
      }
      authority = trimmed;
    }

    // Only trailing slashes are allowed; any non-empty path segment is rejected.
    authority = authority.replaceFirst(RegExp(r'/+$'), '');
    if (authority.isEmpty || authority.contains('/')) return '';

    // Reject empty explicit port like "192.168.1.20:" or non-numeric ports.
    int? explicitPort;
    if (authority.startsWith('[')) {
      final closeBracket = authority.indexOf(']');
      if (closeBracket < 0) return '';
      final tail = authority.substring(closeBracket + 1);
      if (tail.isNotEmpty) {
        if (!tail.startsWith(':')) return '';
        final portStr = tail.substring(1);
        if (!_digitsOnly.hasMatch(portStr)) return '';
        final parsed = int.tryParse(portStr);
        if (parsed == null || parsed < 1 || parsed > 65535) return '';
        explicitPort = parsed;
      }
    } else {
      final firstColon = authority.indexOf(':');
      final lastColon = authority.lastIndexOf(':');
      if (firstColon != lastColon) {
        // Unbracketed IPv6 or malformed multi-colon input.
        return '';
      }
      if (firstColon >= 0) {
        final portStr = authority.substring(firstColon + 1);
        if (!_digitsOnly.hasMatch(portStr)) return '';
        final parsed = int.tryParse(portStr);
        if (parsed == null || parsed < 1 || parsed > 65535) return '';
        explicitPort = parsed;
      }
    }

    final parseScheme = explicitHttps ? 'https' : 'http';
    final uri = Uri.tryParse('$parseScheme://$authority');
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.path.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return '';
    }

    final hostname = uri.host.toLowerCase();
    if (!_isValidHostname(hostname) || _isLinkLocalHost(hostname)) {
      return '';
    }

    final formattedHost = hostname.contains(':') ? '[$hostname]' : hostname;

    if (explicitHttps) {
      if (explicitPort != null && explicitPort != 443) {
        return 'https://$formattedHost:$explicitPort';
      }
      return 'https://$formattedHost';
    }

    if (explicitHttp) {
      final resolvedPort = explicitPort ?? 8080;
      if (isPrivateLanHost(hostname)) {
        return '$formattedHost:$resolvedPort';
      }
      // Preserve explicit http:// scheme on remote public hosts so normalizeHost
      // is strictly idempotent and isCleartextRemoteHost stays true after saving.
      return 'http://$formattedHost:$resolvedPort';
    }

    // Bare input without scheme: private LAN defaults to HTTP :8080;
    // public domains/IPs default to HTTPS.
    if (isPrivateLanHost(hostname)) {
      final resolvedPort = explicitPort ?? 8080;
      return '$formattedHost:$resolvedPort';
    }

    if (explicitPort != null && explicitPort != 443) {
      return 'https://$formattedHost:$explicitPort';
    }
    return 'https://$formattedHost';
  }

  static String originFor(String normalizedHost) =>
      (normalizedHost.startsWith('https://') || normalizedHost.startsWith('http://'))
          ? normalizedHost
          : 'http://$normalizedHost';

  static Future<bool> isReachable(
    String host, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    final cleaned = normalizeHost(host);
    if (cleaned.isEmpty) return false;
    final origin = originFor(cleaned);
    final dio = Dio(BaseOptions(
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
    ));
    try {
      for (final path in const ['/api/health', '/api/exercises']) {
        try {
          final r = await dio.get('$origin$path');
          if (r.statusCode == 200) return true;
        } on DioException catch (e) {
          // Unreachable host or timeout: fail fast instead of burning another timeout on fallback.
          if (e.response == null) return false;
        }
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      dio.close(force: true);
    }
  }

  static String get baseUrl => '$_scheme://$_authority/api';
  static String get wsUrl => '$_wsScheme://$_authority/ws';

  /// Safely resolves an absolute or server-relative image URL.
  ///
  /// Rejects non-HTTP(S) schemes (`javascript:`, `file:`, `data:`), protocol-relative
  /// URLs (`//evil.com`), malformed URIs, and cleartext external `http://` images when
  /// the API origin uses HTTPS.
  static String resolveImageUrl(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty || _controlOrWhitespace.hasMatch(trimmed)) return '';

    final hasScheme = trimmed.contains('://') ||
        RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(trimmed);
    if (hasScheme) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        return '';
      }
      // Reject ALL cleartext external http:// images (including LAN/loopback SSRF)
      // whenever the API origin uses HTTPS.
      if (usesHttps && uri.scheme == 'http') {
        return '';
      }
      return uri.toString();
    }

    if (trimmed.startsWith('//')) return '';
    final normalizedPath = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    final resolved = Uri.tryParse('$_scheme://$_authority$normalizedPath');
    if (resolved == null ||
        (resolved.scheme != 'http' && resolved.scheme != 'https') ||
        resolved.host.isEmpty) {
      return '';
    }
    return resolved.toString();
  }

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 15);
  static const Duration sendTimeout = Duration(seconds: 15);
}
