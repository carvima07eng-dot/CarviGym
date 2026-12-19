import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/api_config.dart';
import '../models/auth.dart';
import '../repositories/auth_repository.dart';
import '../services/websocket_service.dart';
import 'workout_provider.dart';

/// Typed exception thrown by authenticated providers when queried without an
/// active session, preventing leaked `Completer<T>().future` hangs.
class UnauthenticatedException implements Exception {
  final String message;
  const UnauthenticatedException([this.message = 'Sin sesión activa']);

  @override
  String toString() => message;
}

final authStateProvider =
    StateNotifierProvider<AuthNotifier, AsyncValue<AuthResponse?>>((ref) {
  return AuthNotifier(ref, ref.read(authRepositoryProvider));
});

/// Watched by every user-scoped provider so switching accounts never shows stale data.
final currentUserIdProvider = Provider<int?>(
    (ref) => ref.watch(authStateProvider.select((s) => s.valueOrNull?.userId)));

class AuthNotifier extends StateNotifier<AsyncValue<AuthResponse?>> {
  final Ref _ref;
  final AuthRepository _repo;
  bool _pendingSessionExpiredNotice = false;
  AuthNotifier(this._ref, this._repo) : super(const AsyncValue.loading()) {
    _checkAuth();
  }

  /// One-shot flag consumed by LoginScreen. Set only by forced [sessionExpired].
  bool consumeSessionExpiredNotice() {
    final pending = _pendingSessionExpiredNotice;
    _pendingSessionExpiredNotice = false;
    return pending;
  }

  void _disconnectRealtimeIfActive() {
    if (_ref.exists(webSocketServiceProvider)) {
      _ref.read(webSocketServiceProvider).disconnect();
    }
  }

  Future<void> _checkAuth() async {
    try {
      final token = await _repo.getToken();
      final userId = await _repo.getUserId();
      if (token != null && token.trim().isNotEmpty && userId != null && userId > 0) {
        final username = await _repo.getUsername() ?? '';
        final refresh = await _repo.getRefreshToken() ?? '';
        if (!mounted) return;
        state = AsyncValue.data(AuthResponse(
          accessToken: token,
          refreshToken: refresh,
          userId: userId,
          username: username,
        ));
        return;
      }
      // Wipe any partial or orphaned keys (e.g. dangling refresh_token without
      // access_token or corrupt user_id) so no zombie credentials survive.
      if (await _repo.hasAnySessionKey()) {
        await _repo.clearLocalSession();
      }
      if (mounted) state = const AsyncValue.data(null);
    } catch (_) {
      if (mounted) state = const AsyncValue.data(null);
    }
  }

  Future<void> login(String usernameOrEmail, String password) async {
    state = const AsyncLoading<AuthResponse?>().copyWithPrevious(state);
    try {
      final auth = await _repo.login(LoginRequest(
        usernameOrEmail: usernameOrEmail,
        password: password,
      ));
      if (mounted) state = AsyncValue.data(auth);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  Future<void> register(
      String username, String email, String password, String displayName) async {
    state = const AsyncLoading<AuthResponse?>().copyWithPrevious(state);
    try {
      final auth = await _repo.register(RegisterRequest(
        username: username,
        email: email,
        password: password,
        displayName: displayName,
      ));
      if (mounted) state = AsyncValue.data(auth);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  /// The API rejected our tokens (expired, or the account no longer exists).
  void sessionExpired() {
    _ref.read(restTimerProvider.notifier).stop();
    _disconnectRealtimeIfActive();
    if (mounted && state.valueOrNull != null) {
      _pendingSessionExpiredNotice = true;
      state = const AsyncValue.data(null);
    }
  }

  /// Clears local tokens and updates auth state immediately, then notifies the
  /// previous server best-effort with a 2.5s timeout so switching servers never
  /// leaves a dangling logout call that wipes a fresh session.
  Future<void> logout({String? revokeBaseUrl}) async {
    _ref.read(restTimerProvider.notifier).stop();
    _disconnectRealtimeIfActive();
    final origin = revokeBaseUrl ?? ApiConfig.baseUrl;
    final refreshToken =
        await _repo.clearLocalSession(captureAccessForRevoke: true);
    if (mounted) state = const AsyncValue.data(null);
    try {
      await _repo.revokeRefreshToken(refreshToken, baseUrl: origin);
    } finally {
      _repo.clearPendingRevokeToken();
    }
  }

  Future<void> _logoutAll() async {
    await _repo.logoutAll();
    _ref.read(restTimerProvider.notifier).stop();
    _disconnectRealtimeIfActive();
    await _repo.clearLocalSession();
    if (mounted) state = const AsyncValue.data(null);
  }

  Future<void> _changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    await _repo.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    _ref.read(restTimerProvider.notifier).stop();
    _disconnectRealtimeIfActive();
    await _repo.clearLocalSession();
    if (mounted) state = const AsyncValue.data(null);
  }

  Future<void> _clearSessionAfterDeletion() async {
    _ref.read(restTimerProvider.notifier).stop();
    _disconnectRealtimeIfActive();
    await _repo.clearLocalSession();
    if (mounted) state = const AsyncValue.data(null);
  }
}

/// Account-security & GDPR session actions exposed on [AuthNotifier] via
/// extension so existing test doubles using `implements AuthNotifier` remain
/// 100% source-compatible.
extension AuthNotifierSecurityActions on AuthNotifier {
  /// Revokes all active sessions across all devices (`POST /auth/logout-all`),
  /// disconnects WebSocket, and wipes local session credentials.
  Future<void> logoutAll() => _logoutAll();

  /// Changes account password (`POST /auth/change-password`). Since the server
  /// bumps `tokenVersion` and revokes all active tokens on password change, the
  /// local session is cleanly cleared on success.
  Future<void> changePassword(String currentPassword, String newPassword) =>
      _changePassword(currentPassword, newPassword);

  /// Clears local session state immediately after permanent GDPR account deletion.
  Future<void> clearSessionAfterDeletion() => _clearSessionAfterDeletion();
}
