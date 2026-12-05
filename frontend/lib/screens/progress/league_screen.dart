import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/leagues.dart';
import '../../config/theme.dart';
import '../../models/progress.dart';
import '../../providers/auth_provider.dart';
import '../../providers/progress_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/progress_widgets.dart';
import '../../widgets/ui/ui.dart';

String timeLeftLabel(DateTime? end) {
  if (end == null) return '';
  final left = end.difference(DateTime.now());
  if (left.isNegative) return 'Cerrando la semana...';
  if (left.inDays > 0) return 'Termina en ${left.inDays}d ${left.inHours % 24}h';
  if (left.inHours > 0) return 'Termina en ${left.inHours}h ${left.inMinutes % 60}min';
  return 'Termina en ${left.inMinutes} min';
}

class LeagueScreen extends ConsumerWidget {
  const LeagueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final myId = ref.watch(currentUserIdProvider);
    final table = ref.watch(leagueProvider);
    final progress = ref.watch(progressProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Liga semanal', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: HeroAtmosphere(
        child: table.when(
          loading: () => const ResponsiveContainer(
            maxWidth: 960,
            child: ListCardsSkeleton(count: 5, height: 80),
          ),
          error: (e, _) => ResponsiveContainer(
            maxWidth: 960,
            child: ErrorState(
              apiErrorMessage(e),
              onRetry: () => ref.invalidate(leagueProvider),
            ),
          ),
          data: (t) {
            final style = leagueStyle(t.league);
            return RefreshIndicator(
              color: brand.primary,
              backgroundColor: AppTheme.card,
              onRefresh: () async {
                await Future.wait([
                  ref.refresh(leagueProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(progressProvider.future).then<void>((_) {}, onError: (_) {}),
                ]);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
                children: [
                  ResponsiveContainer(
                    maxWidth: 960,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _LeagueHeader(table: t, style: style),
                        const SizedBox(height: 18),
                        _Ladder(current: t.league),
                        if (progress != null) ...[
                          const SizedBox(height: 18),
                          _LevelCard(progress: progress),
                        ],
                        SectionHeader('Clasificación', action: '${t.standings.length} atletas'),
                        if (t.standings.isEmpty)
                          const EmptyState(
                            icon: Icons.groups_rounded,
                            title: 'Liga vacía',
                            message: 'Entrena para sumar XP y aparecer en la clasificación.',
                          )
                        else
                          ..._rows(
                            context,
                            t,
                            myId: myId,
                            disableAnimations: disableAnimations,
                          ),
                        const SectionHeader('Cómo ganar XP'),
                        const _XpGuide(),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _rows(
    BuildContext context,
    LeagueTable t, {
    required int? myId,
    required bool disableAnimations,
  }) {
    final out = <Widget>[];
    final firstDemoteIdx =
        t.standings.indexWhere((s) => s.zone.toUpperCase() == 'DEMOTE');
    String? lastZone;

    for (final (i, s) in t.standings.indexed) {
      final zone = s.zone.toUpperCase();
      final shieldedInRelegation =
          firstDemoteIdx >= 0 && i > firstDemoteIdx && zone == 'SAFE';
      final shieldedAtBottom = firstDemoteIdx < 0 &&
          t.demoteCount > 0 &&
          t.league != 'BRONZE' &&
          t.standings.length >= t.promoteCount + t.demoteCount &&
          i >= t.standings.length - t.demoteCount &&
          zone == 'SAFE';

      if (zone != lastZone) {
        final (label, color) = switch (zone) {
          'PROMOTE' => ('ZONA DE ASCENSO', AppTheme.success),
          'DEMOTE' => ('ZONA DE DESCENSO', AppTheme.error),
          _ => ('ZONA SEGURA', AppTheme.textMuted),
        };
        out.add(_ZoneLabel(label, color));
        lastZone = zone;
      }

      final isMe = s.me || (myId != null && s.userId == myId);
      final row = _StandingRow(
        standing: s,
        shieldProtected: shieldedInRelegation || shieldedAtBottom,
        onTap: isMe ? null : () => context.push('/user/${s.userId}'),
      );
      out.add(
        disableAnimations
            ? row
            : row
                .animate()
                .fadeIn(delay: (60 * i.clamp(0, 8)).ms, duration: 300.ms)
                .slideX(begin: 0.08),
      );
    }
    return out;
  }
}

class _LeagueHeader extends StatelessWidget {
  final LeagueTable table;
  final LeagueStyle style;
  const _LeagueHeader({required this.table, required this.style});

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final emblem = LeagueEmblem(table.league, size: 92);
    return Container(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: RadialGradient(center: const Alignment(0, -0.6), radius: 1.1, colors: [
            style.colors.last.withValues(alpha: 0.55), AppTheme.card]),
          border: Border.all(color: style.glow.withValues(alpha: 0.45)),
          boxShadow: [BoxShadow(color: style.glow.withValues(alpha: 0.18), blurRadius: 30)]),
        child: Column(children: [
          if (disableAnimations)
            emblem
          else
            emblem
                .animate()
                .scale(duration: 700.ms, curve: Curves.elasticOut)
                .then()
                .shimmer(duration: 1400.ms, color: Colors.white.withValues(alpha: 0.5)),
          const SizedBox(height: 14),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('LIGA ${style.label.toUpperCase()}', textAlign: TextAlign.center, style: AppTheme.display(38)),
          ),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.timer_outlined, size: 16, color: AppTheme.textSecondary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                timeLeftLabel(table.weekEndsAt),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppTheme.textSecondary),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            if (table.promoteCount > 0)
              _pill(Icons.arrow_upward_rounded, 'Top ${table.promoteCount} suben', AppTheme.success),
            if (table.demoteCount > 0)
              _pill(Icons.arrow_downward_rounded, 'Últimos ${table.demoteCount} bajan', AppTheme.error),
            if (table.league != 'BRONZE')
              _pill(Icons.bedtime_rounded, 'Sin XP = bajas', AppTheme.warning),
          ]),
        ]),
    );
  }

  Widget _pill(IconData icon, String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withValues(alpha: 0.5))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 4),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
        ),
      ),
    ]),
  );
}

/// Every league in a row, the current one large, the ones above still locked.
class _Ladder extends StatelessWidget {
  final String current;
  const _Ladder({required this.current});

  @override
  Widget build(BuildContext context) {
    final at = leagueIndex(current);
    final textScale =
        (MediaQuery.textScalerOf(context).scale(11) / 11.0).clamp(1.0, 2.0);
    final ladderHeight = 82.0 + 26.0 * textScale;
    final tileWidth = (76.0 * (0.85 + 0.15 * textScale)).clamp(76.0, 96.0);
    return SizedBox(
      height: ladderHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: leagues.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final l = leagues[i];
          final isCurrent = i == at;
          return SizedBox(
            width: tileWidth,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                LeagueEmblem(
                  l.code,
                  size: isCurrent ? 48 : 36,
                  glow: isCurrent,
                  locked: i > at,
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    l.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w500,
                      color: isCurrent ? AppTheme.textPrimary : AppTheme.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LevelCard extends StatelessWidget {
  final Progress progress;
  const _LevelCard({required this.progress});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final l = progress.level;
    return AppCard(child: Row(children: [
      LevelBadge(l.level, size: 56),
      const SizedBox(width: 14),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Flexible(
            child: Text(
              'NIVEL ${l.level}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.label.copyWith(color: brand.secondary),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                '${l.levelXp} / ${l.levelXpNeeded} XP',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        AnimatedProgressBar(
          value: l.fraction,
          height: 10,
          gradient: brand.brandGradient,
          semanticLabel: 'Progreso de nivel ${l.level}',
        ),
        const SizedBox(height: 8),
        Text(
          'Esta semana: ${progress.weekXp} XP · ${l.totalXp} XP en total',
          style: const TextStyle(
            fontSize: 12,
            color: AppTheme.textSecondary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ])),
    ]));
  }
}

class _ZoneLabel extends StatelessWidget {
  final String text;
  final Color color;
  const _ZoneLabel(this.text, this.color);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(children: [
      Expanded(child: Divider(color: color.withValues(alpha: 0.5))),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Text(text, style: AppTheme.label.copyWith(color: color, fontSize: 10))),
      Expanded(child: Divider(color: color.withValues(alpha: 0.5))),
    ]),
  );
}

class _StandingRow extends StatelessWidget {
  final LeagueStanding standing;
  final bool shieldProtected;
  final VoidCallback? onTap;
  const _StandingRow({
    required this.standing,
    this.shieldProtected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final s = standing;
    final zone = s.zone.toUpperCase();
    final zoneColor = switch (zone) {
      'PROMOTE' => AppTheme.success,
      'DEMOTE' => AppTheme.error,
      _ => shieldProtected ? AppTheme.success : AppTheme.textSecondary,
    };
    final medal = switch (s.position) {
      1 => const [Color(0xFFFFE27A), Color(0xFFE09A00)],
      2 => const [Color(0xFFEFF3F8), Color(0xFF8592A3)],
      3 => const [Color(0xFFE6A774), Color(0xFFB67545)],
      _ => null,
    };
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      glow: s.me ? brand.primary : null,
      onTap: onTap,
      child: Row(children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 30),
          child: medal != null
              ? Container(width: 28, height: 28, alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: medal)),
                  child: Text('${s.position}', style: TextStyle(fontWeight: FontWeight.w800,
                    color: pickOnGradient(medal), fontFeatures: const [FontFeature.tabularFigures()])))
              : Text('${s.position}', textAlign: TextAlign.center,
                  style: AppTheme.display(20, color: zoneColor).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )),
        ),
        const SizedBox(width: 10),
        AvatarWidget(imageUrl: s.profileImageUrl, name: s.name, radius: 20),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.me ? '${s.name} (tú)' : s.name, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w700, color: s.me ? brand.secondary : AppTheme.textPrimary)),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Nivel ${s.level}', style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              if (shieldProtected)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.success.withValues(alpha: 0.45)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.shield_rounded, size: 11, color: AppTheme.success),
                      SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          'Escudo Deload',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.success,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ])),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${s.weekXp}', style: AppTheme.display(22).copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          )),
          Text('XP', style: AppTheme.label.copyWith(fontSize: 11)),
        ]),
        const SizedBox(width: 6),
        Icon(
          shieldProtected
              ? Icons.shield_rounded
              : switch (zone) {
                  'PROMOTE' => Icons.keyboard_double_arrow_up_rounded,
                  'DEMOTE' => Icons.keyboard_double_arrow_down_rounded,
                  _ => Icons.remove_rounded,
                },
          size: 18,
          color: zoneColor,
        ),
      ]),
    );
  }
}

class _XpGuide extends StatelessWidget {
  const _XpGuide();

  static const _rules = [
    (Icons.check_circle_rounded, 'Terminar un entreno', '+50 XP'),
    (Icons.repeat_rounded, 'Cada serie registrada', '+5 XP'),
    (Icons.verified_rounded, 'Serie verificada Spotter IA', '+15 XP'),
    (Icons.stacked_bar_chart_rounded, 'Cada 100 kg de volumen', '+1 XP'),
    (Icons.emoji_events_rounded, 'Récord personal', '+40 XP'),
    (Icons.whatshot_rounded, 'Boss Fight semanal', '+250 XP'),
    (Icons.spa_rounded, 'Hábitos de bienestar', 'hasta +60 XP/día'),
    (Icons.flag_rounded, 'Cumplir tu objetivo semanal', '+100 XP'),
    (Icons.workspace_premium_rounded, 'Desbloquear una insignia', '+100 XP'),
    (Icons.local_fire_department_rounded, 'Racha: multiplica XP de entrenos y PRs', 'x2 máx.'),
  ];

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return AppCard(child: Column(children: [
      for (final (icon, text, xp) in _rules) Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          GradientIcon(icon, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 116),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(xp, style: AppTheme.display(17, color: brand.secondary)),
              ),
            ),
          ),
        ]),
      ),
    ]));
  }
}
