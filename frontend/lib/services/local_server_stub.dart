/// Platforms without dart:io (web) never host the bundled server.
class LocalServer {
  static bool get isSupported => false;
  static Future<bool> ensureRunning() async => true;
  static Future<void> stop() async {}
  static Future<List<String>> lanAddresses() async => const [];
}
