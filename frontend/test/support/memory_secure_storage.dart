import 'package:carvigym/services/safe_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// In-memory backing store for [SafeStorage] in widget tests.
///
/// The platform channel of `flutter_secure_storage` never answers under the
/// widget-test binding, so durable reads/writes hang forever and `addSet()`
/// (which persists through `PendingSetQueue`) never resolves. Tests that
/// exercise persisted flows must inject this via `secureStorageProvider`.
class MemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> _data = {};

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _data[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _data.remove(key);
  }

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _data.clear();
  }
}

/// Returns a fresh [SafeStorage] backed by an in-memory delegate.
SafeStorage memorySafeStorage() => SafeStorage(MemorySecureStorage());
