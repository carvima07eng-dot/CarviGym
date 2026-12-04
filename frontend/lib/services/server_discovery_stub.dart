/// Web cannot send UDP broadcasts.
class ServerDiscovery {
  static bool get isSupported => false;
  static Future<String?> find({
    Duration timeout = const Duration(seconds: 3),
    int port = 8089,
    List<String>? targetAddresses,
  }) async =>
      null;
}
