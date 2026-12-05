import 'dart:async';
import 'dart:convert';
import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../config/spanish_labels.dart';
import '../../config/theme.dart';
import '../../models/organization.dart';
import '../../providers/organization_provider.dart';
import '../../repositories/api_client.dart';
import '../../services/websocket_service.dart';
import '../../widgets/club/member_pass_sheet.dart';
import '../../widgets/ui/ui.dart';

/// Immersive full-screen public TV Wallboard & mobile-responsive display.
///
/// Security:
/// - Zero financial MRR, zero churn PII — safe for gym floor TVs.
/// - Subscribes strictly to `/topic/org/{orgId}/public` (NEVER `/topic/boss` or `/staff`).
/// - Runs 12-second smooth announcement rotation and 60-second background REST resync,
///   both cancelled cleanly on [dispose].
class GymWallboardScreen extends ConsumerStatefulWidget {
  final int orgId;
  const GymWallboardScreen({super.key, required this.orgId});

  @override
  ConsumerState<GymWallboardScreen> createState() => _GymWallboardScreenState();
}

class _GymWallboardScreenState extends ConsumerState<GymWallboardScreen> {
  final _confetti = ConfettiController(duration: const Duration(seconds: 2));

  VoidCallback? _unsubOrgPublic;
  StreamSubscription<void>? _reconnectSub;
  StreamSubscription<WebSocketConnectionState>? _wsStateSub;
  Timer? _autoRotateTimer;
  Timer? _resyncTimer;
  Timer? _stompRefreshDebounce;

  WebSocketConnectionState _wsState = WebSocketConnectionState.disconnected;
  int? _celebratedBossId;
  String? _liveTickerHighlight;
  int? _liveOccupancyOverride;
  int? _liveOccupancyPctOverride;
  int _selectedAnnouncementIndex = 0;

  @override
  void initState() {
    super.initState();
    _initRealtime();
    _startTimers();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) &&
        _confetti.state == ConfettiControllerState.playing) {
      _confetti.stop();
    }
  }

  @override
  void didUpdateWidget(covariant GymWallboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId) {
      _teardownRealtime();
      _stopTimers();
      _celebratedBossId = null;
      _liveTickerHighlight = null;
      _liveOccupancyOverride = null;
      _liveOccupancyPctOverride = null;
      _selectedAnnouncementIndex = 0;
      _initRealtime();
      _startTimers();
    }
  }

  void _startTimers() {
    _stopTimers();
    _autoRotateTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (!mounted) return;
      final announcements =
          ref.read(wallboardProvider(widget.orgId)).valueOrNull?.announcements ?? const [];
      if (announcements.length > 1) {
        setState(() {
          _selectedAnnouncementIndex = (_selectedAnnouncementIndex + 1) % announcements.length;
        });
      }
    });
    _resyncTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!mounted) return;
      ref.invalidate(wallboardProvider(widget.orgId));
    });
  }

  void _stopTimers() {
    _autoRotateTimer?.cancel();
    _autoRotateTimer = null;
    _resyncTimer?.cancel();
    _resyncTimer = null;
    _stompRefreshDebounce?.cancel();
    _stompRefreshDebounce = null;
  }

  void _teardownRealtime() {
    _unsubOrgPublic?.call();
    _unsubOrgPublic = null;
    _reconnectSub?.cancel();
    _reconnectSub = null;
    _wsStateSub?.cancel();
    _wsStateSub = null;
  }

  void _initRealtime() {
    final ws = ref.read(webSocketServiceProvider);
    _wsState = ws.state;
    _wsStateSub = ws.stateStream.listen((next) {
      if (!mounted) return;
      setState(() => _wsState = next);
    });
    _reconnectSub = ws.onReconnect.listen((_) {
      if (!mounted) return;
      ref.invalidate(wallboardProvider(widget.orgId));
    });
    // Strict public-only channel: zero staff PII and zero cross-club /topic/boss leak.
    _unsubOrgPublic = ws.subscribe('/topic/org/${widget.orgId}/public', (frame) {
      if (!mounted || frame.body == null) return;
      try {
        final raw = jsonDecode(frame.body!);
        if (raw is Map) {
          final ev = OrgLiveEvent.fromJson(Map<String, dynamic>.from(raw));
          setState(() {
            if (ev.liveOccupancy != null) _liveOccupancyOverride = ev.liveOccupancy;
            if (ev.occupancyPercent != null) _liveOccupancyPctOverride = ev.occupancyPercent;
            if (ev.summary.isNotEmpty) _liveTickerHighlight = ev.summary;
          });
        }
      } catch (_) {}
      _stompRefreshDebounce?.cancel();
      _stompRefreshDebounce = Timer(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        ref.invalidate(wallboardProvider(widget.orgId));
      });
    });
  }

  void _maybeCelebrateBossDefeat(int bossId) {
    if (!mounted || _celebratedBossId == bossId) return;
    _celebratedBossId = bossId;
    if (!MediaQuery.disableAnimationsOf(context)) {
      _confetti.play();
    }
  }

  @override
  void dispose() {
    _teardownRealtime();
    _stopTimers();
    _confetti.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<WallboardData>>(wallboardProvider(widget.orgId), (prev, next) {
      if (next is AsyncData<WallboardData> &&
          mounted &&
          !identical(prev?.valueOrNull, next.value) &&
          (_liveOccupancyOverride != null || _liveOccupancyPctOverride != null)) {
        setState(() {
          _liveOccupancyOverride = null;
          _liveOccupancyPctOverride = null;
        });
      }
    });
    final wallboardAsync = ref.watch(wallboardProvider(widget.orgId));
    final wbData = wallboardAsync.valueOrNull;
    final scopedBrand = wbData != null ? brandThemeFromWallboard(wbData) : BrandTheme.of(context);
    final scopedTheme = AppTheme.buildDarkTheme(brand: scopedBrand);

    // Fire celebration confetti once if the boss is already defeated on load (when animations enabled).
    if (wbData?.bossFight != null &&
        wbData!.bossFight!.defeated &&
        _celebratedBossId != wbData.bossFight!.bossId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && wbData.bossFight != null) {
          _maybeCelebrateBossDefeat(wbData.bossFight!.bossId);
        }
      });
    }

    return Theme(
      data: scopedTheme,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Salir del modo TV',
            icon: const Icon(Icons.close_rounded),
            onPressed: () {
              if (Navigator.canPop(context)) {
                Navigator.pop(context);
              } else {
                GoRouter.maybeOf(context)?.go('/club');
              }
            },
          ),
          title: const FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              'TV Wallboard en Directo',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: (_wsState == WebSocketConnectionState.connected
                            ? AppTheme.success
                            : scopedBrand.secondary)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: (_wsState == WebSocketConnectionState.connected
                              ? AppTheme.success
                              : AppTheme.border)
                          .withValues(alpha: 0.6),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.sensors_rounded,
                        size: 13,
                        color: _wsState == WebSocketConnectionState.connected
                            ? AppTheme.success
                            : scopedBrand.secondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _wsState == WebSocketConnectionState.connected ? 'EN VIVO' : 'TV',
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Actualizar pantalla',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () {
                setState(() {
                  _liveOccupancyOverride = null;
                  _liveOccupancyPctOverride = null;
                });
                ref.invalidate(wallboardProvider(widget.orgId));
              },
            ),
          ],
        ),
        body: HeroAtmosphere(
          primaryColor: scopedBrand.primary,
          secondaryColor: scopedBrand.secondary,
          child: Stack(
            children: [
              wallboardAsync.when(
                loading: () => const SizedBox(
                  width: double.infinity,
                  child: ResponsiveContainer(
                    maxWidth: 1440,
                    child: ClubSkeleton(key: Key('wallboard_loading_skeleton')),
                  ),
                ),
                error: (e, _) {
                  final upgrade = parsePlanUpgradeError(e);
                  if (upgrade != null) {
                    return PlanUpgradeGateCard(
                      info: upgrade,
                      title: 'TV Wallboard en Directo',
                      onUpgradeTap: () {
                        if (Navigator.canPop(context)) {
                          Navigator.pop(context);
                        } else {
                          GoRouter.maybeOf(context)?.go('/club/${widget.orgId}/b2b');
                        }
                      },
                    );
                  }
                  return ErrorState(
                    apiErrorMessage(e),
                    onRetry: () => ref.invalidate(wallboardProvider(widget.orgId)),
                  );
                },
                data: (wb) => _buildWallboardContent(wb, scopedBrand),
              ),
              Align(
                alignment: Alignment.topCenter,
                child: ConfettiWidget(
                  confettiController: _confetti,
                  blastDirectionality: BlastDirectionality.explosive,
                  shouldLoop: false,
                  colors: [
                    scopedBrand.primary,
                    scopedBrand.secondary,
                    AppTheme.warning,
                    AppTheme.success,
                    AppTheme.fire,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWallboardContent(WallboardData wb, BrandTheme brand) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isTvWide = screenWidth >= 1000;
    final effectiveOcc = _liveOccupancyOverride ?? wb.liveOccupancy;
    final effectiveOccPct = _liveOccupancyPctOverride ?? wb.occupancyPercent;
    final effectiveBoss = wb.bossFight;

    final header = _buildHeaderCard(
      wb,
      brand,
      isTvWide: isTvWide,
      liveOcc: effectiveOcc,
      occPct: effectiveOccPct,
    );
    final bossCard =
        effectiveBoss != null ? _buildBossCard(effectiveBoss, brand) : const SizedBox.shrink();
    final leaderboardCard = _buildLeaderboardCard(wb, brand);
    final classesCard = _buildUpcomingClassesCard(wb, brand);
    final joinQrCard = (wb.joinQrPayload != null && wb.joinQrPayload!.trim().isNotEmpty)
        ? _buildJoinQrCard(wb, brand)
        : const SizedBox.shrink();
    final tickerBar = _buildAnnouncementsTicker(wb, brand);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(isTvWide ? 28 : 16, 12, isTvWide ? 28 : 16, 28),
      child: SizedBox(
        width: double.infinity,
        child: ResponsiveContainer(
          maxWidth: 1440,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              if (_liveTickerHighlight != null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: brand.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: brand.primary.withValues(alpha: 0.55)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.bolt_rounded, size: 18, color: brand.secondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _liveTickerHighlight!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (isTvWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          bossCard,
                          leaderboardCard,
                        ],
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          classesCard,
                          joinQrCard,
                        ],
                      ),
                    ),
                  ],
                )
              else ...[
                bossCard,
                leaderboardCard,
                classesCard,
                joinQrCard,
              ],
              tickerBar,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderCard(
    WallboardData wb,
    BrandTheme brand, {
    required bool isTvWide,
    required int liveOcc,
    required int occPct,
  }) {
    final occColor = occPct >= 85
        ? AppTheme.error
        : occPct >= 60
            ? AppTheme.warning
            : AppTheme.success;
    final orgTypeColor = SpanishLabels.orgTypeColor(wb.orgType);
    final orgTypeLabel = SpanishLabels.orgTypeLabel(wb.orgType).toUpperCase();

    return AppCard(
      variant: AppCardVariant.hero,
      glow: brand.primary,
      padding: EdgeInsets.all(isTvWide ? 24 : 18),
      child: Row(
        children: [
          ClubLogoAvatar(
            logoUrl: wb.logoUrl,
            orgType: wb.orgType,
            size: isTvWide ? 64 : 48,
            radius: 16,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(
                    color: orgTypeColor.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: orgTypeColor.withValues(alpha: 0.65)),
                  ),
                  child: Text(
                    orgTypeLabel,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: orgTypeColor,
                    ),
                  ),
                ),
                Text(
                  wb.name.toUpperCase(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.display(isTvWide ? 42 : 30),
                ),
                if (wb.tagline != null && wb.tagline!.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    wb.tagline!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: brand.secondary,
                      fontSize: isTvWide ? 15 : 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text(
                      'Aforo $liveOcc/${wb.maxCapacity}',
                      style: TextStyle(
                        color: occColor,
                        fontWeight: FontWeight.w700,
                        fontSize: isTvWide ? 14 : 12,
                      ),
                    ),
                    Text(
                      '${wb.checkInsToday} entradas hoy',
                      style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: isTvWide ? 14 : 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ProgressRing(
            value: (occPct / 100.0).clamp(0.0, 1.0),
            size: isTvWide ? 96 : 72,
            stroke: isTvWide ? 10 : 7,
            gradient: LinearGradient(colors: [occColor, brand.secondary]),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$occPct%',
                    style: AppTheme.display(isTvWide ? 28 : 20, color: occColor),
                  ),
                ),
                Text(
                  'AFORO',
                  style: TextStyle(
                    fontSize: isTvWide ? 9.5 : 8,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBossCard(BossWallboardData boss, BrandTheme brand) {
    final bossAccent = boss.defeated ? AppTheme.success : AppTheme.fire;
    return AppCard(
      glow: bossAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    boss.defeated
                        ? Icons.emoji_events_rounded
                        : Icons.local_fire_department_rounded,
                    color: bossAccent,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  const Text('BOSS SEMANAL DEL CLUB', style: AppTheme.label),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: bossAccent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: bossAccent),
                ),
                child: Text(
                  boss.defeated ? '¡DERROTADO!' : '${boss.hpPercent.toStringAsFixed(1)}% HP',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: bossAccent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            boss.name.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.display(28),
          ),
          if (boss.title.isNotEmpty)
            Text(
              boss.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
            ),
          const SizedBox(height: 10),
          AnimatedProgressBar(
            value: boss.hpFraction,
            height: 12,
            borderRadius: 10,
            color: bossAccent,
            gradient: LinearGradient(
              colors: (boss.defeated ? AppTheme.successGradient : AppTheme.fireGradient).colors,
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            trackColor: AppTheme.surface,
            semanticLabel: 'Vida restante del Boss semanal',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                'HP: ${boss.currentHp.toStringAsFixed(0)} / ${boss.maxHp.toStringAsFixed(0)}',
                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              Text(
                'Daño del club: ${boss.clubTotalDamage.toStringAsFixed(0)}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: brand.secondary,
                ),
              ),
            ],
          ),
          if (boss.recentClubHits.isNotEmpty) ...[
            const Divider(height: 18),
            const Text('ÚLTIMOS GOLPES DEL CLUB', style: AppTheme.label),
            const SizedBox(height: 6),
            for (final hit in boss.recentClubHits.take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    Icon(
                      hit.critical ? Icons.flash_on_rounded : Icons.sports_martial_arts_rounded,
                      size: 15,
                      color: hit.critical ? AppTheme.warning : brand.secondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        hit.headline.isNotEmpty
                            ? '${hit.displayName ?? hit.username}: ${hit.headline}'
                            : '${hit.displayName ?? hit.username} (-${hit.damage.toStringAsFixed(0)} HP)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '-${hit.damage.toStringAsFixed(0)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: hit.critical ? AppTheme.warning : AppTheme.fire,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildLeaderboardCard(WallboardData wb, BrandTheme brand) {
    final windowLabel = (wb.leaderboardWindow ?? '').toUpperCase().contains('WEEK')
        ? 'Ranking Semanal del Club'
        : 'Ranking del Club (30 días)';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.leaderboard_rounded, size: 20, color: brand.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  windowLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (wb.leaderboard.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Aún no hay entrenamientos registrados en este periodo.',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
              ),
            )
          else
            for (final entry in wb.leaderboard.take(8))
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: entry.position <= 3
                      ? brand.primary.withValues(alpha: 0.1)
                      : AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: entry.position == 1
                        ? AppTheme.warning.withValues(alpha: 0.7)
                        : AppTheme.border,
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 30,
                      child: Text(
                        '#${entry.position}',
                        style: AppTheme.display(
                          20,
                          color: entry.position == 1
                              ? AppTheme.warning
                              : entry.position <= 3
                                  ? brand.secondary
                                  : AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                          Text(
                            '${entry.workouts30d} entrenos · ${entry.checkIns30d} visitas'
                            '${entry.department != null && entry.department!.isNotEmpty ? ' · ${entry.department}' : ''}'
                            '${entry.avgFormScore != null ? ' · Spotter ${entry.avgFormScore}%' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      entry.volume30d >= 1000
                          ? '${(entry.volume30d / 1000).toStringAsFixed(1)} t'
                          : '${entry.volume30d.toStringAsFixed(0)} kg',
                      style: AppTheme.display(18, color: brand.primary),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildUpcomingClassesCard(WallboardData wb, BrandTheme brand) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.event_available_rounded, size: 20, color: brand.secondary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Próximas Clases Dirigidas',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (wb.upcomingClasses.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Consulta recepción para el calendario de mañana.',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                ),
              )
            else
              for (final cls in wb.upcomingClasses.take(5))
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: brand.primary.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          DateFormat('HH:mm').format(cls.startTime),
                          style: AppTheme.display(18, color: brand.secondary),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              cls.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                            ),
                            Text(
                              '${SpanishLabels.classCategoryLabel(cls.category)} · ${cls.coachName}'
                              '${cls.room != null && cls.room!.isNotEmpty ? ' · ${cls.room}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${cls.confirmedCount}/${cls.capacity}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: cls.full ? AppTheme.warning : AppTheme.success,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      );

  Widget _buildJoinQrCard(WallboardData wb, BrandTheme brand) => AppCard(
        glow: brand.secondary,
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: QrImageView(
                data: wb.joinQrPayload!.trim(),
                version: QrVersions.auto,
                size: 104,
                padding: EdgeInsets.zero,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ÚNETE AL CLUB', style: AppTheme.label.copyWith(color: brand.secondary)),
                  const SizedBox(height: 4),
                  const Text(
                    'Escanea el QR con CarviGym',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Activa tu Pase QR, reserva clases y suma daño al Boss Semanal del club.',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.35),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _buildAnnouncementsTicker(WallboardData wb, BrandTheme brand) {
    if (wb.announcements.isEmpty) return const SizedBox.shrink();
    final idx = _selectedAnnouncementIndex % wb.announcements.length;
    final active = wb.announcements[idx];
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final badgeColor = active.isUrgent
        ? AppTheme.error
        : active.isImportant
            ? AppTheme.warning
            : null;

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      glow: active.isUrgent ? AppTheme.error : brand.primary,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: badgeColor,
              gradient: badgeColor == null ? brand.brandGradient : null,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              active.isUrgent ? 'URGENTE' : 'AVISO',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: badgeColor != null ? pickOnColor(badgeColor) : brand.onBrandGradient,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedSwitcher(
              duration: disableAnim ? Duration.zero : const Duration(milliseconds: 360),
              child: Column(
                key: ValueKey('wb_ann_${active.id}_$idx'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    active.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  Text(
                    active.content,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          if (wb.announcements.length > 1) ...[
            const SizedBox(width: 8),
            Text(
              '${idx + 1}/${wb.announcements.length}',
              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
            IconButton(
              tooltip: 'Siguiente aviso',
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => setState(
                () => _selectedAnnouncementIndex = (idx + 1) % wb.announcements.length,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
