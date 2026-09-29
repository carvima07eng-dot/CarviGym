import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'config/api_config.dart';
import 'config/theme.dart';
import 'config/router.dart';
import 'services/local_server.dart';
import 'services/server_discovery.dart';

class CarviGymApp extends StatefulWidget {
  const CarviGymApp({super.key});

  @override
  State<CarviGymApp> createState() => _CarviGymAppState();
}

class _CarviGymAppState extends State<CarviGymApp> {
  late Future<bool> _serverReady;
  late final AppLifecycleListener _lifecycle;

  bool get _usesLocalServer =>
      LocalServer.isSupported &&
      (ApiConfig.host.startsWith('localhost') || ApiConfig.host.startsWith('127.0.0.1'));

  @override
  void initState() {
    super.initState();
    _serverReady = _usesLocalServer ? LocalServer.ensureRunning() : _reconnect();
    _lifecycle = AppLifecycleListener(onExitRequested: () async {
      await LocalServer.stop();
      return AppExitResponse.exit;
    });
  }

  /// The desktop server's IP changes with the network (new Wi-Fi, hotspot, DHCP). If the saved
  /// address stops answering, look for the server on the LAN and switch to it.
  Future<bool> _reconnect() async {
    if (!ServerDiscovery.isSupported || await ApiConfig.isReachable(ApiConfig.host)) return true;
    final found = await ServerDiscovery.find();
    if (found != null) await ApiConfig.setHost(found);
    return true;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _serverReady,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return _Splash(message: _usesLocalServer
            ? 'Iniciando el servidor de CarviGym...' : 'Buscando tu servidor de CarviGym...');
      }
      if (snapshot.data != true) {
        return _Splash(
          message: 'No se pudo iniciar el servidor local.\n'
              'Comprueba que Java 17+ está instalado o que la carpeta "server" '
              'está junto a CarviGym.exe.',
          onRetry: () => setState(() => _serverReady = LocalServer.ensureRunning()),
        );
      }
      return const _RouterApp();
    },
  );
}

class _RouterApp extends ConsumerWidget {
  const _RouterApp();

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: 'CarviGym',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.darkTheme,
    routerConfig: ref.watch(routerProvider),
  );
}

class _Splash extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const _Splash({required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.darkTheme,
    home: Scaffold(
      body: Center(child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.fitness_center, size: 72, color: AppTheme.primary),
          const SizedBox(height: 24),
          if (onRetry == null) const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(message, textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.textSecondary)),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            ElevatedButton(onPressed: onRetry, child: const Text('Reintentar')),
          ],
        ]),
      )),
    ),
  );
}
