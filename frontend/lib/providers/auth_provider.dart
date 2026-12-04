import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/api_config.dart';
import '../models/auth.dart';
import '../repositories/auth_repository.dart';
import 'workout_provider.dart';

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
  AuthNotifier(this._ref, this._repo) : super(const AsyncValue.loading()) {
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    try {
      final token = await _repo.getToken();
      if (token != null && token.isNotEmpty) {
        final userId = await _repo.getUserId();
        if (userId != null) {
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
    if (mounted && state.valueOrNull != null) {
      state = const AsyncValue.data(null);
    }
  }

  /// Clears local tokens and updates auth state immediately, then notifies the
  /// previous server best-effort with a 2.5s timeout so switching servers never
  /// leaves a dangling logout call that wipes a fresh session.
  Future<void> logout({String? revokeBaseUrl}) async {
    _ref.read(restTimerProvider.notifier).stop();
    final origin = revokeBaseUrl ?? ApiConfig.baseUrl;
    final refreshToken = await _repo.clearLocalSession();
    if (mounted) state = const AsyncValue.data(null);
    await _repo.revokeRefreshToken(refreshToken, baseUrl: origin);
  }
}
