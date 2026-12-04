/// Platforms without dart:io (web) never host the bundled server.
class LocalServer {
  static bool get isSupported => false;
  static String? get lastError => null;

  static Future<bool> ensureRunning({
    Duration timeout = const Duration(seconds: 90),
  }) async =>
      true;

  static Future<void> stop() async {}
  static Future<List<String>> lanAddresses() async => const [];
  static bool isVirtualInterface(String name, String ip) => false;
  static String extractFailureReason(List<String> lines, int exitCode) => '';
}
