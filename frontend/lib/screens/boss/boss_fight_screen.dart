import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';
import '../../config/theme.dart';
import '../../models/boss.dart';
import '../../providers/auth_provider.dart';
import '../../providers/boss_provider.dart';
import '../../providers/progress_provider.dart';
import '../../repositories/api_client.dart';
import '../../services/websocket_service.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/ui/aurora_background.dart';
import '../../widgets/ui/ui.dart';

class BossFightScreen extends ConsumerStatefulWidget {
  const BossFightScreen({super.key});

  @override
  ConsumerState<BossFightScreen> createState() => _BossFightScreenState();
}

class _BossFightScreenState extends ConsumerState<BossFightScreen> {
  VoidCallback? _unsubBoss;
  StreamSubscription<void>? _reconnectSub;
  BossHit? _liveHitBanner;
  Timer? _bannerTimer;
  Timer? _wsInvalidateTimer;

  @override
  void initState() {
    super.initState();
    _initSocket();
  }

  void _initSocket() {
    final ws = ref.read(webSocketServiceProvider);
    _unsubBoss = ws.subscribe('/topic/boss', _onBossFrame);
    _reconnectSub = ws.onReconnect.listen((_) {
      if (mounted) {
        _wsInvalidateTimer?.cancel();
        _wsInvalidateTimer = null;
        ref
          ..invalidate(currentBossProvider)
          ..invalidate(bossHistoryProvider);
      }
    });
  }

  void _onBossFrame(StompFrame frame) {
    if (!mounted || frame.body == null) return;
    try {
      final decoded = jsonDecode(frame.body!);
      if (decoded is! Map) return;
      final hit = BossHit.fromJson(Map<String, dynamic>.from(decoded));
      AppTheme.impact();
      setState(() => _liveHitBanner = hit);
      _bannerTimer?.cancel();
      _bannerTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _liveHitBanner = null);
      });
      if (hit.justDefeated) {
        _wsInvalidateTimer?.cancel();
        _wsInvalidateTimer = null;
        ref
          ..invalidate(currentBossProvider)
          ..invalidate(bossHistoryProvider)
          ..invalidate(progressProvider)
          ..invalidate(leagueProvider);
      } else {
        // 3s trailing debounce prevents REST refetch storms during busy raid bursts.
        _wsInvalidateTimer?.cancel();
        _wsInvalidateTimer = Timer(const Duration(seconds: 3), () {
          _wsInvalidateTimer = null;
          if (mounted) {
            ref.invalidate(currentBossProvider);
          }
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    _wsInvalidateTimer?.cancel();
    _reconnectSub?.cancel();
    _reconnectSub = null;
    _unsubBoss?.call();
    _unsubBoss = null;
    super.dispose();
  }

  static String? _formatWeekEndsCountdown(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final end = DateTime.tryParse(raw.trim());
    if (end == null) return null;
    final left = end.difference(DateTime.now());
    if (left.isNegative) return 'Cerrando raid...';
    if (left.inDays > 0) return 'Termina en ${left.inDays}d ${left.inHours % 24}h';
    if (left.inHours > 0) return 'Termina en ${left.inHours}h ${left.inMinutes % 60}min';
    if (left.inMinutes <= 0) return 'Termina en < 1 min';
    return 'Termina en ${left.inMinutes} min';
  }

  static String _formatWeekStart(String raw) {
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    try {
      return DateFormat('d MMM', 'es').format(parsed);
    } catch (_) {
      const months = [
        'ene', 'feb', 'mar', 'abr', 'may', 'jun',
        'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
      ];
      return '${parsed.day} ${months[parsed.month - 1]}';
    }
  }

  static List<Color> _themeColors(String theme) => switch (theme.toUpperCase()) {
        'ELECTRIC' => const [Color(0xFF00D9FF), Color(0xFF4F7BFF)],
        'TOXIC' => const [Color(0xFF22D39B), Color(0xFF00A878)],
        'SHADOW' => const [Color(0xFFA678FF), Color(0xFF8E67F6)],
        'PLASMA' => const [Color(0xFFFF4D8D), Color(0xFF7C5CFF)],
        'CYBER' => const [Color(0xFF00E5FF), Color(0xFFFF4D8D)],
        _ => const [Color(0xFFFF8A00), Color(0xFFFF3D54)],
      };

  static IconData _themeIcon(String theme) => switch (theme.toUpperCase()) {
        'ELECTRIC' => Icons.bolt_rounded,
        'TOXIC' => Icons.coronavirus_rounded,
        'SHADOW' => Icons.shield_moon_rounded,
        'PLASMA' => Icons.auto_awesome_rounded,
        'CYBER' => Icons.memory_rounded,
        _ => Icons.local_fire_department_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final myId = ref.watch(currentUserIdProvider);
    final bossAsync = ref.watch(currentBossProvider);
    final historyAsync = ref.watch(bossHistoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Boss Fight Semanal', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: HeroAtmosphere(
        child: RefreshIndicator(
          color: brand.primary,
          backgroundColor: AppTheme.card,
          onRefresh: () async {
            await Future.wait([
              ref.refresh(currentBossProvider.future).then<void>((_) {}, onError: (_) {}),
              ref.refresh(bossHistoryProvider.future).then<void>((_) {}, onError: (_) {}),
            ]);
          },
          child: bossAsync.when(
            loading: () => const ResponsiveContainer(
              maxWidth: 1000,
              child: ListCardsSkeleton(count: 4, height: 110),
            ),
            error: (e, _) => LayoutBuilder(
              builder: (context, constraints) => ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(
                    height: constraints.maxHeight > 0 ? constraints.maxHeight : 420,
                    child: ResponsiveContainer(
                      maxWidth: 1000,
                      child: ErrorState(
                        apiErrorMessage(e),
                        onRetry: () => ref.invalidate(currentBossProvider),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            data: (boss) {
              final colors = _themeColors(boss.theme);
              final icon = _themeIcon(boss.theme);
              final onFire = pickOnGradient(AppTheme.fireGradient.colors);
              final onEmblem = pickOnGradient(colors);
              final countdownLabel = _formatWeekEndsCountdown(boss.weekEndsAt);
              final safeCurrentHp = boss.currentHp.isFinite ? boss.currentHp.clamp(0.0, double.infinity) : 0.0;
              final safeMaxHp = boss.maxHp.isFinite ? boss.maxHp.clamp(0.0, double.infinity) : 0.0;
              final safeHpPercent = boss.hpPercent.isFinite ? boss.hpPercent.clamp(0.0, 100.0) : 0.0;
              final safeMyDamage = boss.myDamage.isFinite ? boss.myDamage.clamp(0.0, double.infinity) : 0.0;
              final safeHpFraction = boss.hpFraction.isFinite ? boss.hpFraction.clamp(0.0, 1.0) : 0.0;
              final liveBanner = _liveHitBanner == null
                  ? null
                  : Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        gradient: AppTheme.fireGradient,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(children: [
                        Icon(Icons.flash_on_rounded, color: onFire),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _liveHitBanner!.headline,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: onFire,
                            ),
                          ),
                        ),
                      ]),
                    );

              return AuroraBackground(
                colors: [colors.first, colors.last, brand.primary],
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                  children: [
                    ResponsiveContainer(
                      maxWidth: 1000,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (liveBanner != null)
                            if (disableAnimations)
                              liveBanner
                            else
                              liveBanner.animate().fadeIn().slideY(begin: -0.2),

                          // Main Boss Arena Card
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(26),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  colors.first.withValues(alpha: 0.24),
                                  AppTheme.card,
                                  colors.last.withValues(alpha: 0.2),
                                ],
                              ),
                              border: Border.all(
                                color: (boss.defeated ? AppTheme.success : colors.first).withValues(alpha: 0.65),
                                width: 1.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (boss.defeated ? AppTheme.success : colors.first).withValues(alpha: 0.25),
                                  blurRadius: 28,
                                ),
                              ],
                            ),
                            child: Column(
                              children: [
                                SizedBox(
                                  width: double.infinity,
                                  child: Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: (boss.defeated ? AppTheme.success : colors.first).withValues(alpha: 0.2),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(
                                            color: boss.defeated ? AppTheme.success : colors.first,
                                          ),
                                        ),
                                        child: Text(
                                          boss.defeated ? 'DERROTADO ✓' : 'RAID COOPERATIVO',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.0,
                                            color: boss.defeated ? AppTheme.success : colors.first,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: AppTheme.warning.withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: AppTheme.warning.withValues(alpha: 0.6)),
                                        ),
                                        child: Text(
                                          '+${boss.rewardXp} XP RECOMPENSA',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: AppTheme.warning,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (countdownLabel != null) ...[
                                  const SizedBox(height: 10),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        Icons.timer_outlined,
                                        size: 14,
                                        color: AppTheme.textSecondary,
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          countdownLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                                const SizedBox(height: 16),

                                // Boss Emblem
                                Container(
                                  width: 96,
                                  height: 96,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(colors: colors),
                                    boxShadow: [
                                      BoxShadow(color: colors.first.withValues(alpha: 0.55), blurRadius: 30),
                                    ],
                                  ),
                                  child: Icon(
                                    boss.defeated ? Icons.emoji_events_rounded : icon,
                                    size: 52,
                                    color: onEmblem,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  boss.name.toUpperCase(),
                                  textAlign: TextAlign.center,
                                  style: AppTheme.display(36),
                                ),
                                Text(
                                  boss.title,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                                ),
                                const SizedBox(height: 18),

                                // HP Bar
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'HP ${safeCurrentHp.toStringAsFixed(0)} / ${safeMaxHp.toStringAsFixed(0)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                          fontFeatures: [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${safeHpPercent.toStringAsFixed(1)}%',
                                      style: AppTheme.display(
                                        22,
                                        color: boss.defeated ? AppTheme.success : colors.first,
                                      ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                AnimatedProgressBar(
                                  value: safeHpFraction,
                                  height: 14,
                                  gradient: boss.defeated
                                      ? AppTheme.successGradient
                                      : LinearGradient(colors: colors),
                                  semanticLabel: 'Vida restante del Boss ${boss.name}',
                                ),
                                const SizedBox(height: 14),

                                // Rules & personal damage strip
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    _RulePill('Tu daño: ${safeMyDamage.toStringAsFixed(0)} HP', brand.secondary),
                                    _RulePill('${boss.totalContributors} atacantes', brand.primary),
                                    const _RulePill('Técnica ✓ = ×1.25', AppTheme.success),
                                    const _RulePill('+10% Readiness', AppTheme.accent),
                                    const _RulePill('PR = +1.500 CRÍTICO', AppTheme.fire),
                                  ],
                                ),
                                const SizedBox(height: 16),

                                GradientButton(
                                  label: boss.defeated ? 'Seguir entrenando' : 'Atacar al Boss (Entrenar)',
                                  icon: Icons.bolt_rounded,
                                  gradient: LinearGradient(colors: colors),
                                  onPressed: () => context.go('/workout'),
                                ),
                              ],
                            ),
                          ),

                          // Leaderboard
                          const SectionHeader('Top daño de la semana'),
                          if (boss.leaderboard.isEmpty)
                            const AppCard(
                              child: Text(
                                'Todavía nadie ha golpeado al Boss esta semana. Completa tu primer entreno para abrir el marcador.',
                                style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                              ),
                            )
                          else
                            for (final (i, c) in boss.leaderboard.indexed)
                              AppCard(
                                onTap: (c.me || (myId != null && c.userId == myId))
                                    ? null
                                    : () => context.push('/user/${c.userId}'),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                glow: (c.me || (myId != null && c.userId == myId))
                                    ? brand.secondary
                                    : null,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(minWidth: 30),
                                          child: Text(
                                            '#${i + 1}',
                                            style: AppTheme.display(
                                              22,
                                              color: i == 0
                                                  ? AppTheme.warning
                                                  : i == 1
                                                      ? brand.secondary
                                                      : AppTheme.textMuted,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        AvatarWidget(imageUrl: c.profileImageUrl, name: c.name, radius: 19),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                c.me ? '${c.name} (Tú)' : c.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                              ),
                                              Text(
                                                '${c.hits} ataques · ${(c.sharePercent.isFinite ? c.sharePercent.clamp(0.0, 100.0) : 0.0).toStringAsFixed(0)}% del daño'
                                                '${c.criticalHits > 0 ? ' · ${c.criticalHits} críticos' : ''}',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: AppTheme.textSecondary,
                                                  fontSize: 11,
                                                  fontFeatures: [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          '-${(c.totalDamage.isFinite ? c.totalDamage.clamp(0.0, double.infinity) : 0.0).toStringAsFixed(0)}',
                                          style: AppTheme.display(24, color: colors.first).copyWith(
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    AnimatedProgressBar(
                                      value: c.sharePercent.isFinite
                                          ? (c.sharePercent / 100.0).clamp(0.0, 1.0)
                                          : 0.0,
                                      height: 6,
                                      showGlowDot: false,
                                      gradient: c.me ? brand.brandGradient : LinearGradient(colors: colors),
                                      semanticLabel: 'Contribución de daño de ${c.name}',
                                    ),
                                  ],
                                ),
                              ),

                          // Recent Battle Log
                          if (boss.recentHits.isNotEmpty) ...[
                            const SectionHeader('Registro de combate'),
                            for (final hit in boss.recentHits.take(10))
                              AppCard(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                child: Row(
                                  children: [
                                    Icon(
                                      hit.critical ? Icons.whatshot_rounded : Icons.fitness_center_rounded,
                                      color: hit.critical ? AppTheme.fire : brand.secondary,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            hit.headline,
                                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                          ),
                                          if (hit.verifiedBonus || hit.critical || hit.readinessBuff) ...[
                                            const SizedBox(height: 4),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              children: [
                                                if (hit.critical)
                                                  const _RulePill('CRÍTICO PR', AppTheme.fire),
                                                if (hit.verifiedBonus)
                                                  const _RulePill('TÉCNICA ×1.25', AppTheme.success),
                                                if (hit.readinessBuff)
                                                  const _RulePill('+10% READINESS', AppTheme.accent),
                                              ],
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],

                          // Past bosses
                          historyAsync.when(
                            loading: () => const SizedBox.shrink(),
                            error: (_, __) => const SizedBox.shrink(),
                            data: (list) {
                              final past = list.where((b) => b.id != boss.id).toList();
                              if (past.isEmpty) return const SizedBox.shrink();
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SectionHeader('Historial de Bosses'),
                                  for (final b in past.take(4))
                                    AppCard(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                      child: Row(
                                        children: [
                                          Icon(
                                            b.defeated ? Icons.emoji_events_rounded : Icons.shield_outlined,
                                            color: b.defeated ? AppTheme.success : AppTheme.textMuted,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  b.name,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                                ),
                                                Text(
                                                  'Semana ${_formatWeekStart(b.weekStart)} · ${b.totalContributors} atacantes',
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            b.defeated ? 'DERROTADO' : '${b.hpPercent.toStringAsFixed(0)}% HP',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12,
                                              color: b.defeated ? AppTheme.success : AppTheme.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RulePill extends StatelessWidget {
  final String text;
  final Color color;
  const _RulePill(this.text, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }
}
