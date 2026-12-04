import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'config/api_config.dart';
import 'config/router.dart';
import 'config/theme.dart';
import 'providers/auth_provider.dart';
import 'providers/boss_provider.dart';
import 'providers/gamification_provider.dart';
import 'providers/organization_provider.dart';
import 'providers/progress_provider.dart';
import 'providers/ranking_provider.dart';
import 'providers/stats_provider.dart';
import 'providers/user_provider.dart';
import 'providers/wellness_provider.dart';
import 'providers/workout_provider.dart';
import 'services/local_server.dart';
import 'services/server_discovery.dart';
import 'widgets/ui/aurora_background.dart';
import 'widgets/ui/ui.dart';

class CarviGymApp extends ConsumerStatefulWidget {
  @visibleForTesting
  final bool? usesLocalServerOverride;
  @visibleForTesting
  final Future<bool> Function()? ensureLocalServer;
  @visibleForTesting
  final Future<bool> Function(String host)? checkHostReachable;
  @visibleForTesting
  final Future<String?> Function()? discoverServer;
  @visibleForTesting
  final Future<void> Function(String host)? saveHost;

  const CarviGymApp({
    super.key,
    this.usesLocalServerOverride,
    this.ensureLocalServer,
    this.checkHostReachable,
    this.discoverServer,
    this.saveHost,
  });

  @override
  ConsumerState<CarviGymApp> createState() => _CarviGymAppState();
}

class _CarviGymAppState extends ConsumerState<CarviGymApp> {
  late Future<bool> _serverReady;
  late final AppLifecycleListener _lifecycle;

  bool get _usesLocalServer =>
      widget.usesLocalServerOverride ??
      (LocalServer.isSupported &&
          (ApiConfig.host.startsWith('localhost') || ApiConfig.host.startsWith('127.0.0.1')));

  Future<bool> _startLocalServer() =>
      (widget.ensureLocalServer ?? LocalServer.ensureRunning)();

  @override
  void initState() {
    super.initState();
    if (_usesLocalServer) {
      _serverReady = _startLocalServer();
    } else {
      // Never block Android/mobile cold splash for 6s waiting on UDP LAN discovery;
      // boot into the router immediately while refreshing the LAN host in the background.
      _serverReady = Future<bool>.value(true);
      unawaited(_reconnect());
    }
    _lifecycle = AppLifecycleListener(onExitRequested: () async {
      await LocalServer.stop();
      return AppExitResponse.exit;
    });
  }

  /// The desktop server's IP changes with the network (new Wi-Fi, hotspot, DHCP). If the saved
  /// address stops answering, look for the server on the LAN and switch to it.
  Future<bool> _reconnect() async {
    try {
      final previousHost = ApiConfig.host;
      final discoveryEnabled = widget.discoverServer != null || ServerDiscovery.isSupported;
      final isReachable = widget.checkHostReachable ?? ApiConfig.isReachable;
      if (!discoveryEnabled || await isReachable(previousHost)) {
        return true;
      }
      final found = await (widget.discoverServer ?? ServerDiscovery.find)();
      if (found != null && found.trim().isNotEmpty) {
        final normalized = ApiConfig.normalizeHost(found);
        try {
          await (widget.saveHost ?? ApiConfig.setHost)(found);
          if (mounted &&
              normalized.isNotEmpty &&
              normalized != previousHost &&
              ref.read(currentUserIdProvider) != null) {
            // Auto-recover already-mounted dashboard providers after switching to the new LAN IP.
            ref
              ..invalidate(myProfileProvider)
              ..invalidate(myOrganizationsProvider)
              ..invalidate(wellnessOverviewProvider)
              ..invalidate(recoveryProvider)
              ..invalidate(currentBossProvider)
              ..invalidate(progressProvider)
              ..invalidate(streakProvider)
              ..invalidate(myRanksProvider)
              ..invalidate(weeklySummaryProvider)
              ..invalidate(activeWorkoutProvider);
          }
        } catch (_) {}
      }
    } catch (_) {}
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
            return _BrandedBootSplash(
              message: _usesLocalServer
                  ? 'Iniciando el servidor de CarviGym...'
                  : 'Conectando con CarviGym...',
            );
          }
          if (snapshot.data != true) {
            final detail = LocalServer.lastError;
            return _BrandedBootSplash(
              message: 'No se pudo iniciar el servidor local.\n'
                  'Comprueba que Java 21+ está instalado o que la carpeta "server" '
                  'está junto a CarviGym.exe.'
                  '${detail != null ? '\n\nDetalle: $detail' : ''}',
              onRetry: () => setState(() {
                _serverReady = _usesLocalServer ? _startLocalServer() : _reconnect();
              }),
            );
          }
          return const _RouterApp();
        },
      );
}

class _RouterApp extends ConsumerStatefulWidget {
  const _RouterApp();

  @override
  ConsumerState<_RouterApp> createState() => _RouterAppState();
}

class _RouterAppState extends ConsumerState<_RouterApp> {
  bool _bootstrapped = false;

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authStateProvider);
    if (!_bootstrapped) {
      if (auth.isLoading && !auth.hasValue) {
        return const _BrandedBootSplash(message: 'Cargando tu espacio de entrenamiento...');
      }
      _bootstrapped = true;
    }

    final brand = ref.watch(activeBrandProvider);
    return MaterialApp.router(
      title: brand.isWhiteLabeled ? '${brand.clubName} · CarviGym' : 'CarviGym',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildDarkTheme(brand: brand),
      scrollBehavior: const AppScrollBehavior(),
      locale: const Locale('es'),
      supportedLocales: const [Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
    );
  }
}

class _BrandedBootSplash extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const _BrandedBootSplash({required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final defaultBrand = BrandTheme.defaultBrand;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildDarkTheme(brand: defaultBrand),
      scrollBehavior: const AppScrollBehavior(),
      home: Scaffold(
        body: AuroraBackground(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        gradient: defaultBrand.brandGradient,
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: [
                          BoxShadow(
                            color: defaultBrand.primary.withValues(alpha: 0.45),
                            blurRadius: 36,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.fitness_center_rounded,
                        size: 44,
                        color: defaultBrand.onBrandGradient,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'CARVIGYM',
                      style: AppTheme.display(40).copyWith(letterSpacing: 3.0),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'PERFORMANCE OS',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.4,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 28),
                    if (onRetry == null)
                      SizedBox(
                        width: 180,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: const LinearProgressIndicator(minHeight: 4),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        height: 1.45,
                      ),
                    ),
                    if (onRetry != null) ...[
                      const SizedBox(height: 22),
                      GradientButton(
                        label: 'Reintentar',
                        icon: Icons.refresh_rounded,
                        onPressed: onRetry,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
