import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../models/ranking.dart';
import '../../models/user.dart';
import '../../providers/auth_provider.dart';
import '../../providers/ranking_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/ranking_repository.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/symmetry_radar.dart';
import '../../widgets/ui/ui.dart';

final _opponentRanksProvider =
    FutureProvider.autoDispose.family<List<UserRank>, int>((ref, userId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(rankingRepositoryProvider).compareRanks(userId);
});

/// Head-to-head, muscle by muscle, with a 3D Duel Anatomy Map and symmetry radar.
class CompareScreen extends ConsumerWidget {
  final int userId;
  const CompareScreen({super.key, required this.userId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = BrandTheme.of(context);
    final me = ref.watch(myProfileProvider);
    final other = ref.watch(userProfileProvider(userId));
    final myRanks = ref.watch(myRanksProvider);
    final theirRanks = ref.watch(_opponentRanksProvider(userId));

    Future<void> refreshAll() async {
      await Future.wait([
        ref.refresh(myProfileProvider.future).then<void>((_) {}, onError: (_) {}),
        ref.refresh(userProfileProvider(userId).future).then<void>((_) {}, onError: (_) {}),
        ref.refresh(myRanksProvider.future).then<void>((_) {}, onError: (_) {}),
        ref.refresh(_opponentRanksProvider(userId).future).then<void>((_) {}, onError: (_) {}),
      ]);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Duelo 3D', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: HeroAtmosphere(
        child: switch ((me, other, myRanks, theirRanks)) {
          (
            AsyncData(value: final a),
            AsyncData(value: final b),
            AsyncData(value: final ra),
            AsyncData(value: final rb),
          ) =>
            RefreshIndicator(
              color: brand.primary,
              backgroundColor: AppTheme.card,
              onRefresh: refreshAll,
              child: _DuelView(me: a, other: b, mine: ra, theirs: rb),
            ),
          (final m, final o, final r1, final r2)
              when m.hasError || o.hasError || r1.hasError || r2.hasError =>
            ResponsiveContainer(
              maxWidth: 960,
              child: ErrorState(
                apiErrorMessage(m.error ?? o.error ?? r1.error ?? r2.error!),
                onRetry: () {
                  ref.invalidate(myProfileProvider);
                  ref.invalidate(userProfileProvider(userId));
                  ref.invalidate(myRanksProvider);
                  ref.invalidate(_opponentRanksProvider(userId));
                },
              ),
            ),
          _ => const ResponsiveContainer(
              maxWidth: 960,
              child: ListCardsSkeleton(count: 6, height: 92),
            ),
        },
      ),
    );
  }
}

class _DuelView extends StatelessWidget {
  static const Color _tieSlate = Color(0xFF525673);

  final UserProfile me;
  final UserProfile other;
  final List<UserRank> mine;
  final List<UserRank> theirs;
  const _DuelView({
    required this.me,
    required this.other,
    required this.mine,
    required this.theirs,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isWide = MediaQuery.sizeOf(context).width >= 840;

    final a = {for (final r in mine) r.muscleGroup: r};
    final b = {for (final r in theirs) r.muscleGroup: r};
    final muscles = [
      ...muscleNames.keys.where((m) => a.containsKey(m) || b.containsKey(m)),
      ...{...a.keys, ...b.keys}.where((m) => !muscleNames.containsKey(m)),
    ];

    var myWins = 0;
    var theirWins = 0;
    final duelColors = <String, Color>{};
    final duelIntensity = <String, double>{};

    for (final m in muscles) {
      final pa = a[m]?.rankPoints ?? 0;
      final pb = b[m]?.rankPoints ?? 0;
      final norm = AnatomyMuscleGroups.fromBackendCode(m);
      final maxPts = math.max(pa, pb);
      final leadRatio = maxPts > 0 ? ((pa - pb).abs() / maxPts).clamp(0.0, 1.0) : 0.0;
      if (pa > pb) {
        myWins++;
        duelColors[norm] = brand.primary;
        duelIntensity[norm] = 0.48 + 0.48 * leadRatio;
      } else if (pb > pa) {
        theirWins++;
        duelColors[norm] = AppTheme.hot;
        duelIntensity[norm] = 0.48 + 0.48 * leadRatio;
      } else {
        duelColors[norm] = _tieSlate;
        duelIntensity[norm] = pa > 0 ? 0.36 : 0.28;
      }
    }
    if (duelColors.containsKey('BACK') && !duelColors.containsKey('LOWER_BACK')) {
      duelColors['LOWER_BACK'] = duelColors['BACK']!;
      if (duelIntensity.containsKey('BACK')) {
        duelIntensity['LOWER_BACK'] = duelIntensity['BACK']!;
      }
    }

    final scoreColumn = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$myWins - $theirWins', style: AppTheme.display(44)),
        Text(
          'MÚSCULOS',
          style: AppTheme.label.copyWith(color: AppTheme.textPrimary.withValues(alpha: 0.88)),
        ),
      ],
    );

    final duelMapCard = AppCard(
      variant: AppCardVariant.glass,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.view_in_ar_rounded, size: 18, color: brand.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Mapa 3D del Duelo',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _LegendDot(color: brand.primary, label: 'Tú ($myWins)'),
              _LegendDot(color: AppTheme.hot, label: '${other.name} ($theirWins)'),
              const _LegendDot(color: _tieSlate, label: 'Empate'),
            ],
          ),
          const SizedBox(height: 12),
          AnatomyViewer3D(
            muscleColors: duelColors,
            muscleIntensity: duelIntensity,
            height: 300,
            accentColor: brand.primary,
          ),
        ],
      ),
    );

    final symScore = symmetryScore(mine);
    final symmetryCard = AppCard(
      variant: AppCardVariant.standard,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.radar_rounded, size: 18, color: brand.secondary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Simetría comparada',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: brand.secondary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: brand.secondary.withValues(alpha: 0.45)),
                ),
                child: Text(
                  '$symScore/100',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: brand.secondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SymmetryRadar(
            ranks: mine,
            compareRanks: theirs,
            primaryLabel: 'Tú',
            compareLabel: other.name,
            size: 220,
          ),
          const SizedBox(height: 8),
          Text(
            mine.isNotEmpty
                ? 'Zona a reforzar: ${weakestZone(mine)}'
                : 'Entrena varios grupos para calcular tu radar de simetría.',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
        ],
      ),
    );

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      children: [
        ResponsiveContainer(
          maxWidth: 960,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.lerp(AppTheme.card, brand.primary, 0.24)!,
                    Color.lerp(AppTheme.card, AppTheme.hot, 0.22)!,
                  ],
                ),
                glow: brand.primary,
                child: Row(
                  children: [
                    Expanded(
                      child: _Fighter(
                        user: me,
                        label: 'Tú',
                        crown: myWins > theirWins,
                        disableAnimations: disableAnimations,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: disableAnimations
                            ? scoreColumn
                            : scoreColumn.animate().scale(duration: 500.ms, curve: Curves.elasticOut),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Fighter(
                        user: other,
                        label: other.name,
                        crown: theirWins > myWins,
                        disableAnimations: disableAnimations,
                      ),
                    ),
                  ],
                ),
              ),
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: duelMapCard),
                    const SizedBox(width: 14),
                    Expanded(flex: 5, child: symmetryCard),
                  ],
                )
              else ...[
                duelMapCard,
                symmetryCard,
              ],
              if (muscles.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: EmptyState(
                    icon: Icons.sports_mma_rounded,
                    title: 'Aún no hay nada que comparar',
                    message:
                        'Cuando alguno de los dos entrene, aparecerá aquí el duelo músculo a músculo.',
                  ),
                ),
              for (final (i, m) in muscles.indexed)
                if (disableAnimations)
                  _MuscleRow(muscle: m, mine: a[m], theirs: b[m])
                else
                  _MuscleRow(muscle: m, mine: a[m], theirs: b[m])
                      .animate()
                      .fadeIn(delay: (40 * i.clamp(0, 10)).ms)
                      .slideY(begin: 0.1),
            ],
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class _Fighter extends StatelessWidget {
  final UserProfile user;
  final String label;
  final bool crown;
  final bool disableAnimations;
  const _Fighter({
    required this.user,
    required this.label,
    required this.crown,
    required this.disableAnimations,
  });

  @override
  Widget build(BuildContext context) {
    Widget? crownIcon;
    if (crown) {
      const icon = Icon(Icons.emoji_events_rounded, color: AppTheme.warning, size: 26);
      crownIcon = disableAnimations
          ? icon
          : icon.animate(onPlay: (c) => c.repeat(reverse: true)).moveY(end: -3, duration: 700.ms);
    }
    return Column(
      children: [
        SizedBox(height: 28, child: crownIcon),
        AvatarWidget(imageUrl: user.profileImageUrl, name: user.name, radius: 30),
        const SizedBox(height: 8),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _MuscleRow extends StatelessWidget {
  final String muscle;
  final UserRank? mine;
  final UserRank? theirs;
  const _MuscleRow({required this.muscle, required this.mine, required this.theirs});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final pa = mine?.rankPoints ?? 0;
    final pb = theirs?.rankPoints ?? 0;
    final total = (pa + pb) == 0 ? 1 : pa + pb;

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Text(
            muscleName(muscle),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _side(mine, pa, pa > pb, alignEnd: false)),
              const SizedBox(width: 10),
              Expanded(child: _side(theirs, pb, pb > pa, alignEnd: true)),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 6,
              child: Row(
                children: [
                  Expanded(
                    flex: (pa / total * 1000).round().clamp(1, 1000),
                    child: Container(decoration: BoxDecoration(gradient: brand.brandGradient)),
                  ),
                  Expanded(
                    flex: (pb / total * 1000).round().clamp(1, 1000),
                    child: Container(decoration: const BoxDecoration(gradient: AppTheme.fireGradient)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _side(UserRank? r, int points, bool winner, {required bool alignEnd}) {
    final children = [
      r == null
          ? const RankEmblem('BRONZE_1', size: 32, locked: true)
          : RankEmblem(r.currentRank, size: 32, glow: winner),
      const SizedBox(width: 6),
      Expanded(
        child: Column(
          crossAxisAlignment: alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (winner && alignEnd) ...[
                    const Icon(Icons.emoji_events_rounded, size: 14, color: AppTheme.warning),
                    const SizedBox(width: 3),
                  ],
                  Text('$points', style: AppTheme.display(18)),
                  if (winner && !alignEnd) ...[
                    const SizedBox(width: 3),
                    const Icon(Icons.emoji_events_rounded, size: 14, color: AppTheme.warning),
                  ],
                ],
              ),
            ),
            Text(
              r == null ? '—' : RankInfo.of(r.currentRank).label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary),
            ),
          ],
        ),
      ),
    ];
    return Row(
      mainAxisAlignment: alignEnd ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: alignEnd ? children.reversed.toList() : children,
    );
  }
}
