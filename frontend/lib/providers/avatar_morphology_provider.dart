import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/anatomy3d/anatomy3d.dart';
import '../repositories/api_client.dart';
import '../services/safe_storage.dart';

/// Persisted 3D avatar body morphology preference (`Atleta`, `Hipertrofia`, `Fitness`).
///
/// Backed by [SafeStorage] via [secureStorageProvider] so selections survive restarts
/// while degrading gracefully in unit tests or unsupported hosts.
final avatarMorphologyProvider =
    StateNotifierProvider<AvatarMorphologyNotifier, AvatarMorphology>((ref) {
  return AvatarMorphologyNotifier(ref.read(secureStorageProvider));
});

class AvatarMorphologyNotifier extends StateNotifier<AvatarMorphology> {
  static const String storageKey = 'avatar_morphology';

  final SafeStorage _storage;
  bool _hasUserSelection = false;

  AvatarMorphologyNotifier(this._storage) : super(AvatarMorphology.athletic) {
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await _storage.read(key: storageKey);
      if (raw == null || raw.isEmpty || !mounted || _hasUserSelection) return;
      for (final m in AvatarMorphology.values) {
        if (m.name == raw) {
          state = m;
          return;
        }
      }
    } catch (_) {
      // Keep default athletic morphology on storage errors.
    }
  }

  Future<void> setMorphology(AvatarMorphology morphology) async {
    _hasUserSelection = true;
    if (state == morphology) {
      try {
        await _storage.write(key: storageKey, value: morphology.name);
      } catch (_) {}
      return;
    }
    state = morphology;
    try {
      await _storage.write(key: storageKey, value: morphology.name);
    } catch (_) {
      // In-memory state stays updated even if persistence fails.
    }
  }
}
