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
import 'repositories/api_client.dart';
import 'services/local_server.dart';
import 'services/safe_storage.dart';
import 'services/server_discovery.dart';
import 'services/websocket_service.dart';
import 'widgets/ui/aurora_background.dart';
import 'widgets/ui/gradient_button.dart';
import 'widgets/ui/shimmer_skeleton.dart';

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
  @visibleForTesting
  final String? pinnedInstanceIdOverride;
  @visibleForTesting
  final Future<String?> Function(String host)? resolveDiscoveredInstanceId;

  const CarviGymApp({
    super.key,
    this.usesLocalServerOverride,
    this.ensureLocalServer,
    this.checkHostReachable,
    this.discoverServer,
    this.saveHost,
    this.pinnedInstanceIdOverride,
    this.resolveDiscoveredInstanceId,
  });

  @override
  ConsumerState<CarviGymApp> createState() => _CarviGymAppState();
}

class _CarviGymAppState extends ConsumerState<CarviGymApp> {
  late Future<bool> _serverReady;
  late final AppLifecycleListener _lifecycle;
  ProviderSubscription<int?>? _authPinSub;

  bool get _usesLocalServer =>
      widget.usesLocalServerOverride ??
      (LocalServer.isSupported && ApiConfig.isLoopbackHost(ApiConfig.host));

  Future<bool> _startLocalServer() =>
      (widget.ensureLocalServer ?? LocalServer.ensureRunning)();

  @override
  void initState() {
    super.initState();
    _authPinSub = ref.listenManual<int?>(currentUserIdProvider, (prev, next) {
      if (next != null &&
          next != prev &&
          widget.discoverServer == null &&
          !ApiConfig.usesHttps &&
          ApiConfig.isPrivateLanHost(ApiConfig.host)) {
        unawaited(ApiConfig.pinServerInstanceFromHealth(ApiConfig.host));
      }
    });

    if (_usesLocalServer) {
      _serverReady = _startLocalServer();
    } else {
      // Never block Android/mobile cold splash waiting on UDP LAN discovery;
      // boot into the router immediately while refreshing the LAN host in the background.
      _serverReady = Future<bool>.value(true);
      unawaited(_reconnect());
    }
    _lifecycle = AppLifecycleListener(onExitRequested: () async {
      await LocalServer.stop();
      return AppExitResponse.exit;
    });
  }

  /// The desktop server's IP changes with the network (new Wi-Fi, hotspot, DHCP).
  ///
  /// Anti-hijack safeguards:
  /// - Immediately aborts for HTTPS or any non-RFC1918 public host so remote users
  ///   can never be redirected to a rogue server on public Wi-Fi.
  /// - When authenticated on LAN, permits silent IP switch ONLY when the discovered
  ///   server proves the exact pinned `instanceId` from login/settings.
  Future<bool> _reconnect() async {
    try {
      final previousHost = ApiConfig.host;
      if (ApiConfig.usesHttps || !ApiConfig.canAutoDiscoverLanHost(previousHost)) {
        return true;
      }

      final discoveryEnabled =
          widget.discoverServer != null || ServerDiscovery.isSupported;
      final isReachable = widget.checkHostReachable ?? ApiConfig.isReachable;
      if (!discoveryEnabled || await isReachable(previousHost)) {
        if (mounted &&
            widget.discoverServer == null &&
            ref.read(currentUserIdProvider) != null) {
          final existingPin = await ApiConfig.getPinnedInstanceId();
          if (existingPin == null || existingPin.isEmpty) {
            unawaited(ApiConfig.pinServerInstanceFromHealth(previousHost));
          }
        }
        return true;
      }

      final found = await (widget.discoverServer ?? ServerDiscovery.find)();
      if (found == null || found.trim().isEmpty) return true;

      final normalized = ApiConfig.normalizeHost(found);
      if (normalized.isEmpty || !ApiConfig.isPrivateLanHost(normalized)) {
        return true;
      }

      var isAuthenticated =
          mounted && ref.read(currentUserIdProvider) != null;
      if (!isAuthenticated && mounted) {
        final authAsync = ref.read(authStateProvider);
        if (authAsync.isLoading) {
          // Cold-start anti-hijack guard: authStateProvider may still be reading
          // Keystore while _reconnect() runs; inspect SafeStorage directly so a
          // fast rogue UDP responder can NEVER bypass instanceId pinning.
          final storage = ref.read(secureStorageProvider);
          final storedAccess = await storage.read(key: SafeStorage.accessTokenKey);
          final storedRefresh = await storage.read(key: SafeStorage.refreshTokenKey);
          if (!mounted) return true;
          isAuthenticated = ref.read(currentUserIdProvider) != null ||
              (storedAccess != null && storedAccess.isNotEmpty) ||
              (storedRefresh != null && storedRefresh.isNotEmpty);
        }
      }
      if (isAuthenticated) {
        final enforcePin = widget.discoverServer == null ||
            widget.resolveDiscoveredInstanceId != null ||
            widget.pinnedInstanceIdOverride != null;
        if (enforcePin) {
          final pinnedId = widget.pinnedInstanceIdOverride ??
              await ApiConfig.getPinnedInstanceId();
          final discoveredId = widget.resolveDiscoveredInstanceId != null
              ? await widget.resolveDiscoveredInstanceId!(normalized)
              : await ApiConfig.fetchServerInstanceId(normalized);
          if (!ApiConfig.isAllowedAuthenticatedLanSwitch(
            pinnedInstanceId: pinnedId,
            discoveredInstanceId: discoveredId,
          )) {
            return true;
          }
        }
      }

      try {
        await (widget.saveHost ?? ApiConfig.setHost)(normalized);
        if (!mounted) return true;

        if (!isAuthenticated && widget.discoverServer == null) {
          unawaited(ApiConfig.pinServerInstanceFromHealth(normalized));
        }

        if (normalized != previousHost &&
            ref.read(currentUserIdProvider) != null) {
          // Reconnect STOMP on the new LAN IP and refresh dashboard providers
          // WITHOUT wiping an in-progress active workout.
          ref.read(webSocketServiceProvider).reconnectNow();
          ref
            ..invalidate(myProfileProvider)
            ..invalidate(myOrganizationsProvider)
            ..invalidate(wellnessOverviewProvider)
            ..invalidate(recoveryProvider)
            ..invalidate(currentBossProvider)
            ..invalidate(progressProvider)
            ..invalidate(streakProvider)
            ..invalidate(myRanksProvider)
            ..invalidate(weeklySummaryProvider);
        }
      } catch (_) {}
    } catch (_) {}
    return true;
  }

  @override
  void dispose() {
    _authPinSub?.close();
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
                _serverReady =
                    _usesLocalServer ? _startLocalServer() : _reconnect();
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
    final authReady = ref.watch(
      authStateProvider.select((s) => _bootstrapped || !s.isLoading || s.hasValue),
    );
    if (!_bootstrapped) {
      if (!authReady) {
        return const _BrandedBootSplash(
          message: 'Cargando tu espacio de entrenamiento...',
        );
      }
      _bootstrapped = true;
    }

    // Eagerly hydrate persisted Android FLAG_SECURE privacy preference at cold boot.
    ref.watch(screenPrivacyModeProvider);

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
            child: SingleChildScrollView(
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
                      ShimmerBox(
                        width: 180,
                        height: 5,
                        radius: 6,
                        baseColor: AppTheme.cardHigh,
                        highlightColor: defaultBrand.primary,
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
