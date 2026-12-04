import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Resilient wrapper around [FlutterSecureStorage] that:
/// - Handles Android Keystore / EncryptedSharedPreferences corruption gracefully
///   by wiping the corrupted store and returning `null` instead of crashing.
/// - Handles `MissingPluginException` (unit tests / unsupported hosts) and Web
///   non-HTTPS `crypto.subtle` errors without throwing.
/// - Filters `flutter_secure_storage` 9.2.4's literal `"Data has been reset"`
///   sentinel string as `null`.
/// - Caches `access_token` in memory (cleared on write/delete/deleteAll/clearCache)
///   to avoid repeated Keystore IPC round-trips on parallel API requests.
class SafeStorage extends FlutterSecureStorage {
  static const String accessTokenKey = 'access_token';
  static const String resetSentinel = 'Data has been reset';

  /// Shared singleton used by app-wide config, preferences, and providers.
  static final SafeStorage instance = SafeStorage();

  final FlutterSecureStorage _delegate;
  String? _cachedAccessToken;
  int _accessTokenGen = 0;

  SafeStorage([FlutterSecureStorage? delegate])
      : _delegate = delegate ?? const FlutterSecureStorage();

  /// Clears any in-memory cached token (e.g. on logout or test teardown).
  void clearCache() {
    _accessTokenGen++;
    _cachedAccessToken = null;
  }

  static bool _isSentinel(String? value) =>
      value != null && value.trim() == resetSentinel;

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
    final isAccessKey = key == accessTokenKey;
    if (isAccessKey && _cachedAccessToken != null) {
      return _cachedAccessToken;
    }

    final genBeforeRead = _accessTokenGen;
    try {
      final value = await _delegate.read(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      if (isAccessKey && _accessTokenGen != genBeforeRead) {
        // A concurrent write/delete/clearCache superseded this in-flight read.
        return _cachedAccessToken;
      }
      if (_isSentinel(value)) {
        if (isAccessKey) {
          _accessTokenGen++;
          _cachedAccessToken = null;
        }
        await _tryDeleteKey(
          key: key,
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
        return null;
      }
      if (isAccessKey && value != null && value.isNotEmpty) {
        _cachedAccessToken = value;
      }
      return value;
    } on MissingPluginException {
      if (isAccessKey && _accessTokenGen == genBeforeRead) {
        _cachedAccessToken = null;
      }
      return null;
    } on UnsupportedError {
      if (isAccessKey && _accessTokenGen == genBeforeRead) {
        _cachedAccessToken = null;
      }
      return null;
    } catch (_) {
      // Corrupted Android Keystore / EncryptedSharedPreferences or Web non-HTTPS
      // crypto.subtle failure: wipe corrupted store best-effort and return null.
      final wiped = await _tryDeleteAll(
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      if ((isAccessKey || wiped) && _accessTokenGen == genBeforeRead) {
        clearCache();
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
    if (value == null || _isSentinel(value)) {
      await delete(
        key: key,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
      return;
    }

    final isAccessKey = key == accessTokenKey;
    final writeGen = isAccessKey ? ++_accessTokenGen : _accessTokenGen;
    if (isAccessKey) {
      _cachedAccessToken = null;
    }

    try {
      await _delegate.write(
        key: key,
        value: value,
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    } on MissingPluginException {
      // No native plugin available (e.g. widget tests); keep in-memory cache only.
    } on UnsupportedError {
      // Unsupported host; keep in-memory cache only.
    } on PlatformException {
      // Keystore may be corrupted (e.g. after Android backup restore); wipe and retry once.
      await _tryDeleteAll(
        iOptions: iOptions,
        aOptions: aOptions,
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
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
      } catch (_) {
        // Swallow: app stays usable with in-memory token cache.
      }
    } catch (_) {
      // E.g. Web non-HTTPS crypto.subtle error; swallow gracefully.
    }

    if (isAccessKey && _accessTokenGen == writeGen && value.isNotEmpty) {
      _cachedAccessToken = value;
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
    if (key == accessTokenKey) {
      _accessTokenGen++;
      _cachedAccessToken = null;
    }
    await _tryDeleteKey(
      key: key,
      iOptions: iOptions,
      aOptions: aOptions,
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
      aOptions: aOptions,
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
        aOptions: aOptions,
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
        aOptions: aOptions,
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
