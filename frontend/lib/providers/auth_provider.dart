import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/auth.dart';
import '../repositories/auth_repository.dart';

final authStateProvider = StateNotifierProvider<AuthNotifier, AsyncValue<AuthResponse?>>((ref) {
  return AuthNotifier(ref.read(authRepositoryProvider));
});

/// Watched by every user-scoped provider so switching accounts never shows stale data.
final currentUserIdProvider = Provider<int?>(
    (ref) => ref.watch(authStateProvider.select((s) => s.valueOrNull?.userId)));

class AuthNotifier extends StateNotifier<AsyncValue<AuthResponse?>> {
  final AuthRepository _repo;
  AuthNotifier(this._repo) : super(const AsyncValue.data(null)) {
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    final token = await _repo.getToken();
    if (token != null) {
      final userId = await _repo.getUserId();
      if (userId != null) {
        state = AsyncValue.data(AuthResponse(
          accessToken: token, refreshToken: '', userId: userId, username: '',
        ));
      }
    }
  }

  Future<void> login(String usernameOrEmail, String password) async {
    state = const AsyncValue.loading();
    try {
      final auth = await _repo.login(LoginRequest(
        usernameOrEmail: usernameOrEmail, password: password,
      ));
      state = AsyncValue.data(auth);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> register(String username, String email, String password, String displayName) async {
    state = const AsyncValue.loading();
    try {
      final auth = await _repo.register(RegisterRequest(
        username: username, email: email, password: password, displayName: displayName,
      ));
      state = AsyncValue.data(auth);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// The API rejected our tokens (expired, or the account no longer exists).
  void sessionExpired() {
    if (state.valueOrNull != null) state = const AsyncValue.data(null);
  }

  Future<void> logout() async {
    await _repo.logout();
    state = const AsyncValue.data(null);
  }
}
