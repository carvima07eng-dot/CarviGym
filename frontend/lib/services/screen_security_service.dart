import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final screenSecurityServiceProvider = Provider<ScreenSecurityService>((ref) {
  return ScreenSecurityService();
});

/// Wrapper around Android's `WindowManager.LayoutParams.FLAG_SECURE` via the
/// `carvigym/security` [MethodChannel].
///
/// Prevents screenshots, screen recording, and sensitive Recents thumbnails on
/// screens showing credentials, B2B payroll/HR data, or member QR passes.
/// Safe no-op on non-Android platforms and in tests where the plugin is absent.
class ScreenSecurityService {
  static const String channelName = 'carvigym/security';
  static const String methodSetScreenSecure = 'setScreenSecure';

  final MethodChannel _channel;
  final bool? _isSupportedOverride;
  int _activeGuards = 0;

  ScreenSecurityService({
    MethodChannel? channel,
    bool? isSupportedOverride,
  })  : _channel = channel ?? const MethodChannel(channelName),
        _isSupportedOverride = isSupportedOverride;

  bool get isSupported =>
      _isSupportedOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  bool get isSecured => _activeGuards > 0;

  /// Explicitly enables or disables `FLAG_SECURE` on Android.
  Future<bool> setScreenSecure(bool enabled) async {
    if (!isSupported) return false;
    try {
      await _channel.invokeMethod<void>(
        methodSetScreenSecure,
        <String, Object>{'enabled': enabled},
      );
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Ref-counted guard for nested sensitive screens.
  ///
  /// Enables `FLAG_SECURE` on the first active guard and clears it only once
  /// the last returned disposer is invoked.
  Future<Future<void> Function()> acquire() async {
    _activeGuards++;
    if (_activeGuards == 1) {
      await setScreenSecure(true);
    }
    var released = false;
    return () async {
      if (released) return;
      released = true;
      if (_activeGuards > 0) {
        _activeGuards--;
        if (_activeGuards == 0) {
          await setScreenSecure(false);
        }
      }
    };
  }
}
