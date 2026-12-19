import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';
import '../config/api_config.dart';
import '../providers/auth_provider.dart';
import '../repositories/api_client.dart';
import 'safe_storage.dart';

typedef TopicMessageCallback = void Function(StompFrame frame);

enum WebSocketConnectionState { disconnected, connecting, connected }

final webSocketServiceProvider = Provider<WebSocketService>((ref) {
  final service = WebSocketService(ref);
  ref.onDispose(service.dispose);
  return service;
});

/// Unified Riverpod-managed STOMP WebSocket client shared across screens
/// (`/user/queue/messages`, `/topic/boss`, `/topic/org/{orgId}`, `/topic/live/{id}`).
///
/// Features:
/// - Dynamic `ApiConfig.wsUrl` resolved on every connect/reconnect.
/// - `connectionTimeout: 8s` and exponential backoff with jitter (`2s -> 30s`),
///   resetting backoff only after 10s of stable connectivity to prevent reconnect storms.
/// - STOMP 403/forbidden subscription quarantine so unauthorized topics never
///   cause infinite tight-loop reconnect storms.
/// - Proactive JWT `exp` inspection + automatic `/auth/refresh` in `beforeConnect`.
/// - `WidgetsBindingObserver` pause/resume lifecycle handling + 15s idle teardown.
/// - Ref-counted topic subscriptions with automatic re-subscription on reconnect
///   and an [onReconnect] event stream that also fires when recovering from an
///   offline initial connection failure.
/// - Safe no-op when unauthenticated (`currentUserIdProvider == null`) or in tests.
class WebSocketService with WidgetsBindingObserver {
  static const Duration connectionTimeout = Duration(seconds: 8);
  static const Duration minBackoff = Duration(seconds: 2);
  static const Duration maxBackoff = Duration(seconds: 30);
  static const Duration stableConnectionResetDelay = Duration(seconds: 10);
  static const Duration idleTeardownDelay = Duration(seconds: 15);

  final Ref _ref;
  final bool _isTestEnv;
  final Random _random;
  final Duration _minBackoff;
  final Duration _maxBackoff;
  final Duration _stableResetDelay;
  final Duration _idleTeardownDelay;

  final Map<String, List<TopicMessageCallback>> _listeners = {};
  final Map<String, Map<String, String>?> _topicHeaders = {};
  final Map<String, StompUnsubscribe> _activeStompSubs = {};
  final Set<String> _quarantinedDestinations = {};

  final StreamController<void> _reconnectController =
      StreamController<void>.broadcast();
  final StreamController<WebSocketConnectionState> _stateController =
      StreamController<WebSocketConnectionState>.broadcast();

  ProviderSubscription<int?>? _authSub;
  StompClient? _client;
  Timer? _reconnectTimer;
  Timer? _stableConnectionTimer;
  Timer? _idleTimer;
  WebSocketConnectionState _state = WebSocketConnectionState.disconnected;

  bool _observerAttached = false;
  bool _disposed = false;
  bool _paused = false;
  bool _hasConnectedOnce = false;
  bool _hadFailedAttempt = false;
  bool _forceRefreshOnNextConnect = false;
  int _reconnectAttempt = 0;
  int _connectionGeneration = 0;
  String? _lastSubscribedDestination;

  WebSocketService(
    this._ref, {
    bool? isTestEnv,
    Random? random,
    Duration? minBackoffOverride,
    Duration? maxBackoffOverride,
    Duration? stableResetDelayOverride,
    Duration? idleTeardownDelayOverride,
  })  : _isTestEnv = isTestEnv ?? _detectTestEnvironment(),
        _random = random ?? Random(),
        _minBackoff = minBackoffOverride ?? minBackoff,
        _maxBackoff = maxBackoffOverride ?? maxBackoff,
        _stableResetDelay =
            stableResetDelayOverride ?? stableConnectionResetDelay,
        _idleTeardownDelay = idleTeardownDelayOverride ?? idleTeardownDelay {
    if (!_isTestEnv) {
      try {
        WidgetsBinding.instance.addObserver(this);
        _observerAttached = true;
      } catch (_) {
        // Ignore if binding is unavailable.
      }
    }

    _authSub = _ref.listen<int?>(currentUserIdProvider, (previous, next) {
      if (_disposed) return;
      if (next == null) {
        _teardownConnection(resetConnectedOnce: true);
      } else if (previous != next) {
        _teardownConnection(resetConnectedOnce: true);
        if (_hasActiveListeners && !_paused) {
          _connectNow();
        }
      }
    });
  }

  /// Broadcast stream that emits after every reconnection (or recovery from an
  /// initial offline failure), allowing screens to resync missed REST state.
  Stream<void> get onReconnect => _reconnectController.stream;

  /// Connection state updates.
  Stream<WebSocketConnectionState> get stateStream => _stateController.stream;

  WebSocketConnectionState get state => _state;
  bool get isConnected => _state == WebSocketConnectionState.connected;

  @visibleForTesting
  Set<String> get quarantinedDestinations =>
      Set.unmodifiable(_quarantinedDestinations);

  @visibleForTesting
  int get reconnectAttempt => _reconnectAttempt;

  bool get _isAuthenticated => _ref.read(currentUserIdProvider) != null;

  bool get _hasActiveListeners =>
      _listeners.keys.any((d) => !_quarantinedDestinations.contains(d));

  static bool _detectTestEnvironment() {
    try {
      return WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return true;
    }
  }

  /// Decodes a JWT payload and returns `true` if malformed, missing `exp`,
  /// or expiring within [leeway].
  static bool isJwtExpiringSoon(
    String token, {
    Duration leeway = const Duration(seconds: 45),
    DateTime? now,
  }) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return true;
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final payload = jsonDecode(decoded);
      if (payload is! Map) return true;
      final exp = payload['exp'];
      if (exp is! num) return true;
      final expiry =
          DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000, isUtc: true);
      final current = (now ?? DateTime.now()).toUtc();
      return !expiry.isAfter(current.add(leeway));
    } catch (_) {
      return true;
    }
  }

  /// Computes exponential backoff with jitter clamped to [minDelay]..[maxDelay].
  static Duration computeBackoff(
    int attempt, {
    Random? random,
    Duration minDelay = minBackoff,
    Duration maxDelay = maxBackoff,
  }) {
    final clamped = attempt < 0 ? 0 : (attempt > 10 ? 10 : attempt);
    final baseMs =
        min(maxDelay.inMilliseconds, minDelay.inMilliseconds * (1 << clamped));
    final rng = random ?? Random();
    final jitterFactor = 0.8 + rng.nextDouble() * 0.4; // [0.8, 1.2)
    final ms = (baseMs * jitterFactor)
        .round()
        .clamp(minDelay.inMilliseconds, maxDelay.inMilliseconds);
    return Duration(milliseconds: ms);
  }

  /// Subscribes [callback] to [destination] (e.g. `/user/queue/messages`,
  /// `/topic/boss`, `/topic/org/1`) and returns a disposer to unsubscribe.
  ///
  /// Automatically establishes the STOMP connection when authenticated and
  /// re-subscribes after any reconnect. Safe no-op in tests / unauthenticated state.
  VoidCallback subscribe(
    String destination,
    TopicMessageCallback callback, {
    Map<String, String>? headers,
  }) {
    if (_disposed) return () {};

    _idleTimer?.cancel();
    _idleTimer = null;
    // Explicit fresh subscription lifts any prior quarantine on this destination.
    _quarantinedDestinations.remove(destination);

    final list = _listeners.putIfAbsent(destination, () => []);
    final isNewTopic = list.isEmpty;
    if (!list.contains(callback)) {
      list.add(callback);
    }
    if (headers != null) {
      _topicHeaders[destination] = headers;
    }

    if (!_isTestEnv && _isAuthenticated && !_paused) {
      if (isConnected) {
        if (isNewTopic) _attachStompSubscription(destination);
      } else if (_state == WebSocketConnectionState.disconnected &&
          !(_reconnectTimer?.isActive ?? false)) {
        _connectNow();
      }
    }

    var removed = false;
    return () {
      if (removed) return;
      removed = true;
      unsubscribe(destination, callback);
    };
  }

  /// Unsubscribes [callback] from [destination]; removes the STOMP subscription
  /// once the last callback for [destination] leaves and schedules idle teardown
  /// when no listeners remain.
  void unsubscribe(String destination, TopicMessageCallback callback) {
    final list = _listeners[destination];
    if (list == null) return;
    list.remove(callback);
    if (list.isEmpty) {
      _listeners.remove(destination);
      _topicHeaders.remove(destination);
      _quarantinedDestinations.remove(destination);
      final stompUnsub = _activeStompSubs.remove(destination);
      if (stompUnsub != null) {
        try {
          stompUnsub();
        } catch (_) {}
      }
    }
    if (!_hasActiveListeners) {
      _scheduleIdleTeardown();
    }
  }

  void _scheduleIdleTeardown() {
    if (_disposed || _isTestEnv) return;
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleTeardownDelay, () {
      _idleTimer = null;
      if (!_disposed && !_hasActiveListeners) {
        _teardownConnection(resetConnectedOnce: false);
      }
    });
  }

  /// Sends a STOMP message when connected; safely ignored otherwise.
  void send({
    required String destination,
    String? body,
    Map<String, String>? headers,
  }) {
    if (_disposed || _isTestEnv || !isConnected) return;
    try {
      _client?.send(destination: destination, body: body, headers: headers);
    } catch (_) {}
  }

  /// Explicitly initiates connection if authenticated and not already connected.
  void connect() {
    if (_disposed || _isTestEnv || _paused || !_isAuthenticated) return;
    if (_state != WebSocketConnectionState.disconnected) return;
    _connectNow();
  }

  /// Drops the current socket and immediately reconnects (e.g. after switching servers).
  void reconnectNow() {
    if (_disposed || _isTestEnv || _paused || !_isAuthenticated) return;
    _teardownConnection(resetConnectedOnce: false);
    _reconnectAttempt = 0;
    if (_hasActiveListeners) {
      _connectNow();
    }
  }

  /// Tears down the active socket and cancels pending retries.
  void disconnect() {
    _teardownConnection(resetConnectedOnce: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed || _isTestEnv) return;
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _paused = true;
        _teardownConnection(resetConnectedOnce: false);
        break;
      case AppLifecycleState.resumed:
        if (_paused) {
          _paused = false;
          _reconnectAttempt = 0;
          if (_isAuthenticated && _hasActiveListeners) {
            _connectNow();
          }
        }
        break;
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _connectNow() {
    if (_disposed || _isTestEnv || _paused || !_isAuthenticated) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _idleTimer?.cancel();
    _idleTimer = null;

    _detachClientOnly();
    final generation = ++_connectionGeneration;
    _setState(WebSocketConnectionState.connecting);

    final connectHeaders = <String, String>{};
    final client = StompClient(
      config: StompConfig(
        url: ApiConfig.wsUrl,
        connectionTimeout: connectionTimeout,
        reconnectDelay: Duration.zero,
        heartbeatIncoming: const Duration(seconds: 10),
        heartbeatOutgoing: const Duration(seconds: 10),
        stompConnectHeaders: connectHeaders,
        beforeConnect: () => _prepareConnectHeaders(generation, connectHeaders),
        onConnect: (_) => _handleConnect(generation),
        onDisconnect: (_) => _handleDrop(generation),
        onStompError: (frame) => _handleStompError(generation, frame),
        onWebSocketError: (_) => _handleDrop(generation),
        onWebSocketDone: () => _handleDrop(generation),
      ),
    );

    _client = client;
    try {
      client.activate();
    } catch (_) {
      _handleDrop(generation);
    }
  }

  Future<void> _prepareConnectHeaders(
    int generation,
    Map<String, String> headers,
  ) async {
    if (_disposed ||
        _paused ||
        generation != _connectionGeneration ||
        !_isAuthenticated) {
      _abortAttempt(generation, scheduleRetry: false);
      return;
    }

    final storage = _ref.read(secureStorageProvider);
    var token = await storage.read(key: SafeStorage.accessTokenKey);
    final mustRefresh = _forceRefreshOnNextConnect ||
        token == null ||
        token.isEmpty ||
        isJwtExpiringSoon(token);

    if (mustRefresh) {
      _forceRefreshOnNextConnect = false;
      final refresh = await _ref.read(authRefreshCoordinatorProvider).refresh();

      if (_disposed || _paused || generation != _connectionGeneration) {
        _abortAttempt(generation, scheduleRetry: false);
        return;
      }

      if (refresh.status == RefreshStatus.ok &&
          refresh.accessToken != null &&
          refresh.accessToken!.isNotEmpty) {
        token = refresh.accessToken;
      } else if (refresh.status == RefreshStatus.unauthorized) {
        final latestRefresh = await storage.read(key: 'refresh_token');
        if (_disposed || generation != _connectionGeneration) {
          _abortAttempt(generation, scheduleRetry: false);
          return;
        }
        final unchanged = refresh.attemptedRefreshToken == null
            ? (latestRefresh == null || latestRefresh.isEmpty)
            : latestRefresh == refresh.attemptedRefreshToken;
        if (unchanged) {
          await clearSession(storage);
          if (!_disposed) {
            _ref.read(authStateProvider.notifier).sessionExpired();
          }
        }
        _abortAttempt(generation, scheduleRetry: false);
        return;
      } else {
        // Transient Wi-Fi/server error: do not spin-loop with an expired token; back off.
        _abortAttempt(generation, scheduleRetry: true);
        return;
      }
    }

    if (token == null || token.isEmpty) {
      _abortAttempt(generation, scheduleRetry: false);
      return;
    }

    headers['Authorization'] = 'Bearer $token';
  }

  void _abortAttempt(int generation, {required bool scheduleRetry}) {
    if (generation != _connectionGeneration) return;
    _connectionGeneration++;
    _stableConnectionTimer?.cancel();
    _stableConnectionTimer = null;
    _detachClientOnly();
    _setState(WebSocketConnectionState.disconnected);
    if (scheduleRetry) {
      _hadFailedAttempt = true;
      _scheduleReconnect();
    }
  }

  void _handleConnect(int generation) {
    if (_disposed || generation != _connectionGeneration) return;
    _forceRefreshOnNextConnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _setState(WebSocketConnectionState.connected);

    // Delay resetting exponential backoff until the connection stays healthy
    // across subscriptions so immediate STOMP 403/ERROR drops cannot storm.
    _stableConnectionTimer?.cancel();
    _stableConnectionTimer = Timer(_stableResetDelay, () {
      _stableConnectionTimer = null;
      if (!_disposed && generation == _connectionGeneration && isConnected) {
        _reconnectAttempt = 0;
      }
    });

    // Re-attach every registered non-quarantined topic subscription.
    _activeStompSubs.clear();
    _lastSubscribedDestination = null;
    for (final destination in List<String>.from(_listeners.keys)) {
      if (_quarantinedDestinations.contains(destination)) continue;
      _attachStompSubscription(destination);
    }

    if ((_hasConnectedOnce || _hadFailedAttempt) &&
        !_reconnectController.isClosed) {
      _reconnectController.add(null);
    }
    _hasConnectedOnce = true;
    _hadFailedAttempt = false;
  }

  static bool _isForbiddenSubscriptionError(String msg) {
    return msg.contains('403') ||
        msg.contains('forbidden') ||
        msg.contains('access denied') ||
        msg.contains('accessdenied') ||
        msg.contains('denegado') ||
        msg.contains('prohibido') ||
        msg.contains('not authorized') ||
        msg.contains('no autorizado') ||
        msg.contains('unauthorized subscription') ||
        msg.contains('not allowed') ||
        // Actual CarviGym Spring WebSocketConfig.validateSubscription() messages:
        msg.contains('no permitido') ||
        msg.contains('no permitida') ||
        msg.contains('destino no válido') ||
        msg.contains('destino no valido') ||
        msg.contains('pueden suscribirse') ||
        msg.contains('pueden ver tu entreno') ||
        msg.contains('solo tus amigos') ||
        msg.contains('solo los miembros') ||
        msg.contains('solo el personal');
  }

  String? _resolveFailingDestination(StompFrame frame, String lowerMsg) {
    final headerDest = frame.headers['destination']?.trim();
    if (headerDest != null && _listeners.containsKey(headerDest)) {
      return headerDest;
    }
    for (final dest in _listeners.keys) {
      if (!_quarantinedDestinations.contains(dest) &&
          lowerMsg.contains(dest.toLowerCase())) {
        return dest;
      }
    }
    if (_lastSubscribedDestination != null &&
        _listeners.containsKey(_lastSubscribedDestination) &&
        !_quarantinedDestinations.contains(_lastSubscribedDestination)) {
      return _lastSubscribedDestination;
    }
    for (final dest in _listeners.keys.toList().reversed) {
      if (!_quarantinedDestinations.contains(dest)) return dest;
    }
    return null;
  }

  void _handleStompError(int generation, StompFrame frame) {
    if (_disposed || generation != _connectionGeneration) return;
    final msg = '${frame.headers['message'] ?? ''} ${frame.body ?? ''}'
        .toLowerCase();

    if (_state == WebSocketConnectionState.connected &&
        _isForbiddenSubscriptionError(msg)) {
      // Quarantine the offending destination so a 403 subscription error cannot
      // trigger an infinite reconnect storm.
      final offending = _resolveFailingDestination(frame, msg);
      if (offending != null) {
        _quarantinedDestinations.add(offending);
        final unsub = _activeStompSubs.remove(offending);
        if (unsub != null) {
          try {
            unsub();
          } catch (_) {}
        }
      }
      final isAuthFailure = msg.contains('token') || msg.contains('401');
      if (isAuthFailure) {
        _forceRefreshOnNextConnect = true;
        _handleDrop(generation);
      }
      // Forbidden subscription on an otherwise healthy connection: keep the
      // socket alive. If the broker closes the socket anyway, the existing
      // onDisconnect/onWebSocketDone -> _handleDrop path still reconnects,
      // but the quarantined destination will not be re-subscribed.
      return;
    }

    // If CONNECT was rejected before handshake completed (or with an auth error),
    // force a token refresh on the next attempt so a server-revoked JWT never
    // spin-loops forever even when its local `exp` claim is still in the future.
    if (_state != WebSocketConnectionState.connected ||
        msg.contains('token') ||
        msg.contains('unauth') ||
        msg.contains('revocado') ||
        msg.contains('revocada') ||
        msg.contains('401')) {
      _forceRefreshOnNextConnect = true;
    }
    _handleDrop(generation);
  }

  void _handleDrop(int generation) {
    if (_disposed || generation != _connectionGeneration) return;
    _connectionGeneration++;
    _stableConnectionTimer?.cancel();
    _stableConnectionTimer = null;
    _hadFailedAttempt = true;
    _detachClientOnly();
    _setState(WebSocketConnectionState.disconnected);
    if (!_paused && _isAuthenticated && _hasActiveListeners) {
      _scheduleReconnect();
    }
  }

  void _attachStompSubscription(String destination) {
    final client = _client;
    if (client == null || !isConnected) return;
    if (_quarantinedDestinations.contains(destination)) return;
    if (_activeStompSubs.containsKey(destination)) return;
    try {
      _lastSubscribedDestination = destination;
      final unsub = client.subscribe(
        destination: destination,
        headers: _topicHeaders[destination],
        callback: (frame) {
          final callbacks = _listeners[destination];
          if (callbacks == null || callbacks.isEmpty) return;
          for (final cb in List<TopicMessageCallback>.from(callbacks)) {
            try {
              cb(frame);
            } catch (_) {
              // Isolate subscriber errors so sibling listeners keep receiving frames.
            }
          }
        },
      );
      _activeStompSubs[destination] = unsub;
    } catch (_) {}
  }

  void _scheduleReconnect() {
    if (_disposed || _isTestEnv || _paused || !_isAuthenticated) return;
    if (!_hasActiveListeners) return;
    if (_reconnectTimer?.isActive ?? false) return;
    _hadFailedAttempt = true;
    final delay = computeBackoff(
      _reconnectAttempt,
      random: _random,
      minDelay: _minBackoff,
      maxDelay: _maxBackoff,
    );
    _reconnectAttempt++;
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (!_disposed && !_paused && _isAuthenticated && _hasActiveListeners) {
        _connectNow();
      }
    });
  }

  void _detachClientOnly() {
    _activeStompSubs.clear();
    final old = _client;
    _client = null;
    if (old != null) {
      try {
        old.deactivate();
      } catch (_) {}
    }
  }

  void _teardownConnection({required bool resetConnectedOnce}) {
    _connectionGeneration++;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _stableConnectionTimer?.cancel();
    _stableConnectionTimer = null;
    _idleTimer?.cancel();
    _idleTimer = null;
    _detachClientOnly();
    if (resetConnectedOnce) {
      _hasConnectedOnce = false;
      _hadFailedAttempt = false;
      _reconnectAttempt = 0;
      _forceRefreshOnNextConnect = false;
      _quarantinedDestinations.clear();
      _lastSubscribedDestination = null;
    }
    _setState(WebSocketConnectionState.disconnected);
  }

  void _setState(WebSocketConnectionState next) {
    if (_state == next) return;
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _teardownConnection(resetConnectedOnce: true);
    _authSub?.close();
    _authSub = null;
    if (_observerAttached) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _observerAttached = false;
    }
    _listeners.clear();
    _topicHeaders.clear();
    _quarantinedDestinations.clear();
    _reconnectController.close();
    _stateController.close();
  }
}
