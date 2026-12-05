import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../config/tokens.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../models/boss.dart';
import '../../models/ranking.dart';
import '../../providers/auth_provider.dart';
import '../../providers/boss_provider.dart';
import '../../providers/ranking_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/body_map.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/muscle_rank_sheet.dart';
import '../../widgets/ui/ui.dart';

class RankingScreen extends ConsumerStatefulWidget {
  const RankingScreen({super.key});
  @override
  ConsumerState<RankingScreen> createState() => _RankingScreenState();
}

class _RankingScreenState extends ConsumerState<RankingScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  String _muscle = 'CHEST';

  @override
  void dispose() { _tabs.dispose(); super.dispose(); }

  void _openLeaderboard(String muscle) {
    setState(() => _muscle = muscle);
    _tabs.animateTo(1);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Ranking', maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: [
        IconButton(
          tooltip: 'Boss Fight Semanal',
          icon: const Icon(Icons.whatshot_rounded, color: AppTheme.fire),
          onPressed: () => context.push('/boss'),
        ),
      ],
      bottom: TabBar(controller: _tabs, tabs: const [Tab(text: 'Mis rangos'), Tab(text: 'Clasificación')]),
    ),
    body: HeroAtmosphere(
      child: TabBarView(
        controller: _tabs,
        children: [
          _MyRanks(onViewLeaderboard: _openLeaderboard),
          _leaderboard(),
        ],
      ),
    ),
  );

  Widget _leaderboard() {
    final lb = ref.watch(leaderboardProvider(_muscle));
    final myId = ref.watch(authStateProvider).valueOrNull?.userId;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Column(
      children: [
        ResponsiveContainer(
          maxWidth: 1080,
          child: Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              key: const Key('ranking_muscle_chips_strip'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  for (final m in muscleNames.keys)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(muscleName(m), maxLines: 1, overflow: TextOverflow.ellipsis),
                        selected: _muscle == m,
                        onSelected: (_) {
                          AppTheme.tap();
                          setState(() => _muscle = m);
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: lb.when(
            loading: () => const ResponsiveContainer(
              maxWidth: 1080,
              child: ListCardsSkeleton(count: 5, height: 74),
            ),
            error: (e, _) => ResponsiveContainer(
              maxWidth: 1080,
              child: ErrorState(
                apiErrorMessage(e),
                onRetry: () => ref.invalidate(leaderboardProvider(_muscle)),
              ),
            ),
            data: (list) {
              if (list.isEmpty) {
                return ResponsiveContainer(
                  maxWidth: 1080,
                  child: EmptyState(
                    icon: Icons.leaderboard_rounded,
                    title: 'Nadie en ${muscleName(_muscle)} aún',
                    message: 'Entrena este músculo y sé el primero de la clasificación.',
                  ),
                );
              }
              final podium = list.take(3).toList();
              final rest = list.skip(3).toList();
              return RefreshIndicator(
                color: BrandTheme.of(context).primary,
                backgroundColor: AppTheme.card,
                onRefresh: () => ref
                    .refresh(leaderboardProvider(_muscle).future)
                    .then<void>((_) {}, onError: (_) {}),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
                  children: [
                    ResponsiveContainer(
                      maxWidth: 1080,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Podium(entries: podium, myId: myId),
                          const SizedBox(height: 12),
                          for (final (i, e) in rest.indexed)
                            if (disableAnimations)
                              _LeaderRow(entry: e, isMe: e.userId == myId)
                            else
                              _LeaderRow(entry: e, isMe: e.userId == myId)
                                  .animate()
                                  .fadeIn(delay: (40 * i.clamp(0, 8)).ms)
                                  .slideX(begin: 0.08),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MyRanks extends ConsumerStatefulWidget {
  final ValueChanged<String> onViewLeaderboard;
  const _MyRanks({required this.onViewLeaderboard});

  @override
  ConsumerState<_MyRanks> createState() => _MyRanksState();
}

class _MyRanksState extends ConsumerState<_MyRanks> {
  bool _use3d = true;

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final ranks = ref.watch(myRanksProvider);
    final boss = ref.watch(currentBossProvider).valueOrNull;
    return ranks.when(
      loading: () => const ResponsiveContainer(
        maxWidth: 1080,
        child: ListCardsSkeleton(count: 5, height: 84),
      ),
      error: (e, _) => ResponsiveContainer(
        maxWidth: 1080,
        child: ErrorState(
          apiErrorMessage(e),
          onRetry: () => ref.invalidate(myRanksProvider),
        ),
      ),
      data: (list) {
        final byMuscle = {for (final r in list) r.muscleGroup: r};
        final ordered = [...muscleNames.keys]..sort((a, b) =>
            (byMuscle[b]?.rankPoints ?? -1).compareTo(byMuscle[a]?.rankPoints ?? -1));
        final tierByMuscle = {for (final r in list) r.muscleGroup: r.currentRank};
        final isDesktop =
            MediaQuery.sizeOf(context).width >= AppBreakpoints.desktop;

        Future<void> handleRefresh() async {
          await Future.wait([
            ref.refresh(myRanksProvider.future).then<void>((_) {}, onError: (_) {}),
            ref.refresh(currentBossProvider.future).then<void>((_) {}, onError: (_) {}),
          ]);
        }

        final mapCard = AppCard(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(
                    _use3d ? Icons.view_in_ar_rounded : Icons.accessibility_new_rounded,
                    size: 17,
                    color: brand.primary,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Mapa de rangos',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _MapModePill(
                          label: '3D',
                          active: _use3d,
                          brand: brand,
                          onTap: () => setState(() => _use3d = true),
                        ),
                        const SizedBox(width: 2),
                        _MapModePill(
                          label: '2D',
                          active: !_use3d,
                          brand: brand,
                          onTap: () => setState(() => _use3d = false),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_use3d)
                AnatomyViewer3D.ranks(
                  tierByMuscle,
                  height: isDesktop ? 360 : 310,
                  accentColor: brand.primary,
                  onMuscleTap: (m) {
                    final backendCode = AnatomyMuscleGroups.toBackendCode(m);
                    showMuscleRankSheet(
                      context,
                      backendCode,
                      byMuscle[backendCode],
                      onViewLeaderboard: () => widget.onViewLeaderboard(backendCode),
                    );
                  },
                )
              else
                BodyMap(
                  height: isDesktop ? 350 : 300,
                  ranks: tierByMuscle,
                  onMuscleTap: (m) => showMuscleRankSheet(
                    context,
                    m,
                    byMuscle[m],
                    onViewLeaderboard: () => widget.onViewLeaderboard(m),
                  ),
                ),
              const SizedBox(height: 12),
              const _TierLegend(),
            ],
          ),
        );

        final muscleTiles = <Widget>[
          if (list.isEmpty)
            AppCard(
              onTap: () => context.go('/workout'),
              child: const Row(children: [
                IconBadge(Icons.bolt_rounded),
                SizedBox(width: 14),
                Expanded(
                  child: Text('Completa tu primer entrenamiento para desbloquear tus rangos.'),
                ),
              ]),
            ),
          for (final (i, m) in ordered.indexed)
            if (disableAnimations)
              _MuscleRankTile(
                muscle: m,
                rank: byMuscle[m],
                onTap: () => showMuscleRankSheet(
                  context,
                  m,
                  byMuscle[m],
                  onViewLeaderboard: () => widget.onViewLeaderboard(m),
                ),
              )
            else
              _MuscleRankTile(
                muscle: m,
                rank: byMuscle[m],
                onTap: () => showMuscleRankSheet(
                  context,
                  m,
                  byMuscle[m],
                  onViewLeaderboard: () => widget.onViewLeaderboard(m),
                ),
              ).animate().fadeIn(delay: (30 * i.clamp(0, 8)).ms).slideY(begin: 0.1),
        ];

        if (isDesktop) {
          return ResponsiveContainer(
            key: const Key('ranking_desktop_two_col'),
            maxWidth: 1200,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 8, 120),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _BossRaidBanner(boss: boss),
                        mapCard,
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 7,
                  child: RefreshIndicator(
                    color: brand.primary,
                    backgroundColor: AppTheme.card,
                    onRefresh: handleRefresh,
                    child: ListView(
                      key: const Key('ranking_desktop_muscle_list'),
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(8, 16, 16, 120),
                      children: muscleTiles,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return RefreshIndicator(
          color: brand.primary,
          backgroundColor: AppTheme.card,
          onRefresh: handleRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            children: [
              ResponsiveContainer(
                maxWidth: 1080,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _BossRaidBanner(boss: boss),
                    mapCard,
                    ...muscleTiles,
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MapModePill extends StatelessWidget {
  final String label;
  final bool active;
  final BrandTheme brand;
  final VoidCallback onTap;

  const _MapModePill({
    required this.label,
    required this.active,
    required this.brand,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Pressable(
      onTap: onTap,
      pressedScale: 0.95,
      borderRadius: BorderRadius.circular(9),
      child: AnimatedContainer(
        duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? brand.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: active ? brand.onPrimary : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _BossRaidBanner extends StatelessWidget {
  final BossFight? boss;
  const _BossRaidBanner({required this.boss});

  @override
  Widget build(BuildContext context) {
    final b = boss;
    final defeated = b?.defeated ?? false;
    final accent = defeated ? AppTheme.success : AppTheme.fire;
    final badgeGradient = defeated ? AppTheme.successGradient : AppTheme.fireGradient;
    final onBadge = pickOnGradient(badgeGradient.colors);

    return AppCard(
      onTap: () => context.push('/boss'),
      glow: accent,
      padding: const EdgeInsets.all(16),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          accent.withValues(alpha: 0.24),
          AppTheme.card,
          AppTheme.hot.withValues(alpha: 0.16),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: badgeGradient,
                boxShadow: [
                  BoxShadow(color: accent.withValues(alpha: 0.45), blurRadius: 16),
                ],
              ),
              child: Icon(
                defeated ? Icons.emoji_events_rounded : Icons.whatshot_rounded,
                color: onBadge,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        defeated ? 'BOSS DERROTADO ✓' : 'BOSS RAID SEMANAL',
                        style: AppTheme.label.copyWith(color: accent, fontSize: 10),
                      ),
                      if (b != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.warning.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppTheme.warning.withValues(alpha: 0.5)),
                          ),
                          child: Text(
                            '+${b.rewardXp} XP',
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.warning,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    b != null ? b.name : 'Boss Fight Semanal',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  Text(
                    b != null
                        ? (defeated
                            ? '¡Comunidad victoriosa! ${b.totalContributors} atacantes'
                            : '${(b.hpPercent.isFinite ? b.hpPercent.clamp(0.0, 100.0) : 0.0).toStringAsFixed(0)}% HP restante · ${b.totalContributors} atacantes')
                        : 'Raid cooperativo · Golpea al Boss con tus entrenos',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, color: accent),
          ]),
          if (b != null) ...[
            const SizedBox(height: 10),
            AnimatedProgressBar(
              value: b.hpFraction,
              height: 7,
              gradient: badgeGradient,
              showGlowDot: false,
              semanticLabel: 'Vida restante del Boss ${b.name}',
            ),
          ],
        ],
      ),
    );
  }
}

class _TierLegend extends StatelessWidget {
  const _TierLegend();

  @override
  Widget build(BuildContext context) => Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 6,
    children: [
      for (final t in RankTier.values) Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(
          gradient: tierStyles[t]!.gradient, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(tierStyles[t]!.name, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
      ]),
    ]);
}

class _MuscleRankTile extends StatelessWidget {
  final String muscle;
  final UserRank? rank;
  final VoidCallback onTap;
  const _MuscleRankTile({required this.muscle, required this.rank, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = rank;
    return AppCard(
      onTap: onTap, padding: const EdgeInsets.all(14), margin: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        r == null ? const RankEmblem('BRONZE_1', size: 46, locked: true) : RankEmblem(r.currentRank, size: 46),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(muscleName(muscle), maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700))),
            if (r != null) ...[
              const SizedBox(width: 8),
              Text(RankInfo.of(r.currentRank).label, style: TextStyle(
                color: RankInfo.of(r.currentRank).style.main, fontSize: 12, fontWeight: FontWeight.w700)),
            ],
          ]),
          const SizedBox(height: 8),
          if (r == null)
            const Text('Sin entrenar', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12))
          else RankProgressBar(rankCode: r.currentRank, points: r.rankPoints),
        ])),
      ]),
    );
  }
}

class _Podium extends StatelessWidget {
  final List<LeaderboardEntry> entries;
  final int? myId;
  const _Podium({required this.entries, required this.myId});

  @override
  Widget build(BuildContext context) {
    LeaderboardEntry? at(int i) => i < entries.length ? entries[i] : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: _PodiumSpot(entry: at(1), place: 2, height: 84, isMe: at(1)?.userId == myId)),
        Expanded(child: _PodiumSpot(entry: at(0), place: 1, height: 112, isMe: at(0)?.userId == myId)),
        Expanded(child: _PodiumSpot(entry: at(2), place: 3, height: 64, isMe: at(2)?.userId == myId)),
      ]),
    );
  }
}

class _PodiumSpot extends StatelessWidget {
  final LeaderboardEntry? entry;
  final int place;
  final double height;
  final bool isMe;
  const _PodiumSpot({required this.entry, required this.place, required this.height, required this.isMe});

  static const _colors = {
    1: [Color(0xFFFFE27A), Color(0xFFE09A00)],
    2: [Color(0xFFF1F4F9), Color(0xFF8E9AAF)],
    3: [Color(0xFFE8A165), Color(0xFF9A5424)],
  };

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final colors = _colors[place]!;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final pillar = Container(
      height: height,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [colors.first.withValues(alpha: 0.36), colors.last.withValues(alpha: 0.12)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      alignment: Alignment.topCenter,
      padding: const EdgeInsets.only(top: 8),
      child: Text('$place', style: AppTheme.display(34)),
    );
    return Pressable(
      onTap: e == null || isMe ? null : () => context.push('/user/${e.userId}'),
      borderRadius: BorderRadius.circular(16),
      semanticLabel: e == null ? null : 'Ver perfil de ${isMe ? 'ti' : e.name}',
      child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.end, children: [
      if (e != null) ...[
        if (place == 1)
          disableAnimations
              ? const Icon(Icons.emoji_events_rounded, color: AppTheme.warning, size: 26)
              : const Icon(Icons.emoji_events_rounded, color: AppTheme.warning, size: 26)
                  .animate(onPlay: (c) => c.repeat(reverse: true)).moveY(end: -4, duration: 800.ms),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: colors)),
          child: AvatarWidget(imageUrl: e.profileImageUrl, name: e.name,
            radius: place == 1 ? 30 : 24)),
        const SizedBox(height: 6),
        Text(isMe ? 'Tú' : e.name, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        Text('${e.rankPoints} pts', maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
        const SizedBox(height: 6),
      ],
      disableAnimations
          ? pillar
          : pillar.animate().scaleY(begin: 0, alignment: Alignment.bottomCenter, duration: 600.ms,
              delay: (100 * place).ms, curve: Curves.easeOutBack),
    ]));
  }
}

class _LeaderRow extends StatelessWidget {
  final LeaderboardEntry entry;
  final bool isMe;
  const _LeaderRow({required this.entry, required this.isMe});

  @override
  Widget build(BuildContext context) => AppCard(
    glow: isMe ? BrandTheme.of(context).primary : null,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    margin: const EdgeInsets.only(bottom: 8),
    onTap: isMe ? null : () => context.push('/user/${entry.userId}'),
    child: Row(children: [
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 30),
        child: Text('${entry.position}', style: AppTheme.display(20, color: AppTheme.textSecondary)),
      ),
      const SizedBox(width: 4),
      AvatarWidget(imageUrl: entry.profileImageUrl, name: entry.name, radius: 18),
      const SizedBox(width: 12),
      Expanded(child: Text(isMe ? 'Tú' : entry.name, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600))),
      const SizedBox(width: 8),
      RankEmblem(entry.currentRank, size: 30, glow: false),
      const SizedBox(width: 10),
      Text(
        '${entry.rankPoints}',
        style: AppTheme.display(20).copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ]),
  );
}
