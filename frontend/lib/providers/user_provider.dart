import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/user.dart';
import '../repositories/api_client.dart';
import '../repositories/user_repository.dart';
import '../services/safe_storage.dart';
import '../services/screen_security_service.dart';
import 'auth_provider.dart';

final myProfileProvider = FutureProvider<UserProfile>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(userRepositoryProvider).getMyProfile();
});

final userProfileProvider =
    FutureProvider.autoDispose.family<UserProfile, int>((ref, userId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(userRepositoryProvider).getUserProfile(userId);
});

final userSearchProvider =
    FutureProvider.autoDispose.family<List<UserSummary>, String>((ref, query) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null || query.trim().length < 2) return const [];
  return ref.read(userRepositoryProvider).searchUsers(query.trim());
});

/// Persisted Android `FLAG_SECURE` screen-privacy toggle managed via
/// [ScreenSecurityService.acquire] so nested sensitive screens stay ref-counted.
final screenPrivacyModeProvider =
    StateNotifierProvider<ScreenPrivacyModeNotifier, bool>((ref) {
  return ScreenPrivacyModeNotifier(
    ref.read(secureStorageProvider),
    ref.read(screenSecurityServiceProvider),
  );
});

class ScreenPrivacyModeNotifier extends StateNotifier<bool> {
  static const String storageKey = 'screen_privacy_flag_secure';

  final SafeStorage _storage;
  final ScreenSecurityService _security;
  Future<void> Function()? _releaseGuard;
  bool _acquiring = false;
  bool _hasUserToggle = false;
  bool _disposed = false;

  ScreenPrivacyModeNotifier(this._storage, this._security) : super(false) {
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await _storage.read(key: storageKey);
      if (_disposed || _hasUserToggle) return;
      final enabled = raw == 'true';
      if (enabled) {
        state = true;
        await _syncGuard(true);
      }
    } catch (_) {
      // Safe fallback to disabled when storage plugin is absent.
    }
  }

  Future<void> setEnabled(bool enabled) async {
    _hasUserToggle = true;
    state = enabled;
    try {
      await _storage.write(key: storageKey, value: enabled ? 'true' : 'false');
    } catch (_) {}
    await _syncGuard(enabled);
  }

  Future<void> _syncGuard(bool enabled) async {
    if (enabled) {
      if (_releaseGuard != null || _acquiring) return;
      _acquiring = true;
      try {
        final disposer = await _security.acquire();
        if (_disposed || !state || _releaseGuard != null) {
          await disposer();
        } else {
          _releaseGuard = disposer;
        }
      } finally {
        _acquiring = false;
      }
    } else {
      final disposer = _releaseGuard;
      _releaseGuard = null;
      if (disposer != null) {
        await disposer();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final disposer = _releaseGuard;
    _releaseGuard = null;
    if (disposer != null) {
      disposer();
    }
    super.dispose();
  }
}
