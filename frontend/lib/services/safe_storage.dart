import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Resilient wrapper around [FlutterSecureStorage] that:
/// - Configures Android with RSA-OAEP-SHA256 + AES-GCM-NoPadding (avoiding
///   deprecated `encryptedSharedPreferences`).
/// - Distinguishes genuine Keystore cryptographic corruption (requiring store reset)
///   from transient per-key storage errors (deleting only the failing key so an
///   active session is never needlessly wiped).
/// - Handles `MissingPluginException` (unit tests / unsupported hosts) and Web
///   non-HTTPS `crypto.subtle` errors without throwing.
/// - Filters `flutter_secure_storage` 9.2.4's literal `"Data has been reset"`
///   sentinel string as `null`.
/// - Caches small hot/non-volatile keys (`access_token`, `refresh_token`, `user_id`,
///   `server_host`, `server_instance_id`) in memory with race-safe generation
///   counters to cut Keystore/Windows credential IPC and preserve rotated tokens
///   in RAM if a Keystore write transiently fails.
class SafeStorage extends FlutterSecureStorage {
  static const String accessTokenKey = 'access_token';
  static const String refreshTokenKey = 'refresh_token';
  static const String userIdKey = 'user_id';
  static const String serverHostKey = 'server_host';
  static const String serverInstanceIdKey = 'server_instance_id';
  static const String resetSentinel = 'Data has been reset';

  static const AndroidOptions defaultAndroidOptions = AndroidOptions(
    keyCipherAlgorithm:
        KeyCipherAlgorithm.RSA_ECB_OAEPwithSHA_256andMGF1Padding,
    storageCipherAlgorithm: StorageCipherAlgorithm.AES_GCM_NoPadding,
    resetOnError: true,
  );

  static const Set<String> _cachedKeys = {
    accessTokenKey,
    refreshTokenKey,
    userIdKey,
    serverHostKey,
    serverInstanceIdKey,
  };

  /// Shared singleton used by app-wide config, preferences, and providers.
  static final SafeStorage instance = SafeStorage();

  final FlutterSecureStorage _delegate;
  final Map<String, String> _cache = {};
  final Map<String, int> _keyGen = {};
  int _globalGen = 0;

  SafeStorage([FlutterSecureStorage? delegate])
      : _delegate = delegate ??
            const FlutterSecureStorage(aOptions: defaultAndroidOptions),
        super(aOptions: defaultAndroidOptions);

  /// Clears all in-memory cached keys (e.g. on logout or test teardown).
  void clearCache() {
    _globalGen++;
    _cache.clear();
  }

  static bool _isSentinel(String? value) =>
      value != null && value.trim() == resetSentinel;

  static bool _isCachedKey(String key) => _cachedKeys.contains(key);

  /// Identifies genuine Keystore cryptographic corruption (vs. transient I/O,
  /// device-lock, or Web non-HTTPS `crypto.subtle` unavailability) where resetting
  /// the encrypted store is required.
  static bool isKeystoreCorruptionError(Object error) {
    final text = error is PlatformException
        ? '${error.code} ${error.message ?? ''} ${error.details ?? ''}'
        : error.toString();
    final lower = text.toLowerCase();
    return lower.contains('badpaddingexception') ||
        lower.contains('aeadbadtagexception') ||
        lower.contains('keypermanentlyinvalidatedexception') ||
        lower.contains('invalidkeyexception') ||
        lower.contains('keystoreexception') ||
        lower.contains('keystorecorrupt') ||
        lower.contains('decryptionerror');
  }

  /// Identifies Web non-HTTPS `crypto.subtle` unavailability where encrypted
  /// browser storage cannot run and RAM cache must be preserved across writes.
  static bool _isWebCryptoUnavailableError(Object error) {
    final text = error is PlatformException
        ? '${error.code} ${error.message ?? ''} ${error.details ?? ''}'
        : error.toString();
    return text.toLowerCase().contains('crypto.subtle');
  }

  int _bumpKeyGen(String key) => _keyGen[key] = (_keyGen[key] ?? 0) + 1;

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    final isCached = _isCachedKey(key);
    if (isCached && _cache.containsKey(key)) {
      return _cache[key];
    }

    final globalBefore = _globalGen;
    final keyGenBefore = _keyGen[key] ?? 0;
    final effectiveAndroid = aOptions ?? defaultAndroidOptions;

    try {
      final value = await _delegate.read(
        key: key,
        iOptions: iOptions,
        aOptions: effectiveAndroid,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      final superseded =
          _globalGen != globalBefore || (_keyGen[key] ?? 0) != keyGenBefore;
      if (isCached && superseded) {
        // A concurrent write/delete/clearCache superseded this in-flight read.
        return _cache[key];
      }
      if (_isSentinel(value)) {
        if (isCached) {
          _bumpKeyGen(key);
          _cache.remove(key);
        }
        await _tryDeleteKey(
          key: key,
          iOptions: iOptions,
          aOptions: effectiveAndroid,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        return null;
      }
      if (isCached && value != null && value.isNotEmpty) {
        _cache[key] = value;
      }
      return value;
    } on MissingPluginException {
      if (isCached &&
          _globalGen == globalBefore &&
          (_keyGen[key] ?? 0) == keyGenBefore) {
        _cache.remove(key);
      }
      return null;
    } on UnsupportedError {
      if (isCached &&
          _globalGen == globalBefore &&
          (_keyGen[key] ?? 0) == keyGenBefore) {
        _cache.remove(key);
      }
      return null;
    } catch (e) {
      final unchanged =
          _globalGen == globalBefore && (_keyGen[key] ?? 0) == keyGenBefore;
      if (isKeystoreCorruptionError(e)) {
        // Genuine Keystore crypto corruption: wipe corrupted store best-effort
        // and clear cached keys only when the wipe succeeded.
        final wiped = await _tryDeleteAll(
          iOptions: iOptions,
          aOptions: effectiveAndroid,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        if (wiped && _globalGen == globalBefore) {
          clearCache();
        } else if (isCached && unchanged) {
          _cache.remove(key);
        }
      } else if (_isWebCryptoUnavailableError(e)) {
        // Web non-HTTPS crypto.subtle unavailable: best-effort store cleanup
        // WITHOUT wiping sibling RAM-cached session tokens.
        await _tryDeleteAll(
          iOptions: iOptions,
          aOptions: effectiveAndroid,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        if (isCached && unchanged) {
          _cache.remove(key);
        }
      } else {
        // Surgical recovery: delete ONLY the single failing key so transient
        // errors never nuke the entire user session.
        await _tryDeleteKey(
          key: key,
          iOptions: iOptions,
          aOptions: effectiveAndroid,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        if (isCached && unchanged) {
          _cache.remove(key);
        }
      }
      return null;
    }
  }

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
    final effectiveAndroid = aOptions ?? defaultAndroidOptions;
    if (value == null || _isSentinel(value)) {
      await delete(
        key: key,
        iOptions: iOptions,
        aOptions: effectiveAndroid,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      return;
    }

    final isCached = _isCachedKey(key);
    final globalAtStart = _globalGen;
    final writeGen = isCached ? _bumpKeyGen(key) : 0;
    if (isCached) {
      _cache.remove(key);
    }

    try {
      await _delegate.write(
        key: key,
        value: value,
        iOptions: iOptions,
        aOptions: effectiveAndroid,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    } on MissingPluginException {
      // No native plugin available (e.g. widget tests); keep in-memory cache only.
    } on UnsupportedError {
      // Unsupported host; keep in-memory cache only.
    } catch (e) {
      if (_isWebCryptoUnavailableError(e)) {
        // Web non-HTTPS crypto.subtle unavailable: keep all sibling RAM-cached
        // session keys intact and retain this key in RAM only.
      } else if (isKeystoreCorruptionError(e)) {
        // Keystore crypto corruption: wipe store, invalidate other cached keys,
        // and retry once.
        final wiped = await _tryDeleteAll(
          iOptions: iOptions,
          aOptions: effectiveAndroid,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        if (wiped) {
          for (final cachedKey in List<String>.from(_cache.keys)) {
            if (cachedKey != key) {
              _bumpKeyGen(cachedKey);
              _cache.remove(cachedKey);
            }
          }
        }
        try {
          await _delegate.write(
            key: key,
            value: value,
            iOptions: iOptions,
            aOptions: effectiveAndroid,
            lOptions: lOptions,
            webOptions: webOptions,
            mOptions: mOptions,
            wOptions: wOptions,
          );
        } catch (_) {
          // Swallow: app stays usable with in-memory token cache.
        }
      } else {
        // Transient error: delete ONLY the single failing key first and retry once,
        // preserving all sibling session keys.
        await _tryDeleteKey(
          key: key,
          iOptions: iOptions,
          aOptions: effectiveAndroid,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        try {
          await _delegate.write(
            key: key,
            value: value,
            iOptions: iOptions,
            aOptions: effectiveAndroid,
            lOptions: lOptions,
            webOptions: webOptions,
            mOptions: mOptions,
            wOptions: wOptions,
          );
        } catch (_) {
          // Swallow: RAM cache retains rotated access_token / refresh_token fallback.
        }
      }
    }

    if (isCached &&
        _globalGen == globalAtStart &&
        (_keyGen[key] ?? 0) == writeGen &&
        value.isNotEmpty) {
      _cache[key] = value;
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
    if (_isCachedKey(key)) {
      _bumpKeyGen(key);
      _cache.remove(key);
    }
    await _tryDeleteKey(
      key: key,
      iOptions: iOptions,
      aOptions: aOptions ?? defaultAndroidOptions,
      lOptions: lOptions,
      webOptions: webOptions,
      mOptions: mOptions,
      wOptions: wOptions,
    );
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
    clearCache();
    await _tryDeleteAll(
      iOptions: iOptions,
      aOptions: aOptions ?? defaultAndroidOptions,
      lOptions: lOptions,
      webOptions: webOptions,
      mOptions: mOptions,
      wOptions: wOptions,
    );
  }

  Future<void> _tryDeleteKey({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    try {
      await _delegate.delete(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions ?? defaultAndroidOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    } catch (_) {
      // Ignore storage errors during delete cleanup.
    }
  }

  Future<bool> _tryDeleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    try {
      await _delegate.deleteAll(
        iOptions: iOptions,
        aOptions: aOptions ?? defaultAndroidOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      return true;
    } catch (_) {
      // Ignore storage errors during reset cleanup.
      return false;
    }
  }
}
