import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/ranking.dart';
import '../../providers/auth_provider.dart';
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Ranking'),
      bottom: TabBar(controller: _tabs, tabs: const [Tab(text: 'Mis rangos'), Tab(text: 'Clasificación')]),
    ),
    body: TabBarView(controller: _tabs, children: [_MyRanks(), _leaderboard()]),
  );

  Widget _leaderboard() {
    final lb = ref.watch(leaderboardProvider(_muscle));
    final myId = ref.watch(authStateProvider).valueOrNull?.userId;
    return Column(children: [
      SizedBox(height: 52, child: ListView(
        scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        children: [for (final m in muscleNames.keys) Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(label: Text(muscleName(m)), selected: _muscle == m,
            onSelected: (_) { AppTheme.tap(); setState(() => _muscle = m); }),
        )],
      )),
      Expanded(child: lb.when(
        loading: () => const SkeletonList(),
        error: (e, _) => ErrorState(apiErrorMessage(e),
          onRetry: () => ref.invalidate(leaderboardProvider(_muscle))),
        data: (list) {
          if (list.isEmpty) {
            return EmptyState(icon: Icons.leaderboard_rounded, title: 'Nadie en ${muscleName(_muscle)} aún',
              message: 'Entrena este músculo y sé el primero de la clasificación.');
          }
          final podium = list.take(3).toList();
          final rest = list.skip(3).toList();
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(leaderboardProvider(_muscle)),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 120), children: [
              _Podium(entries: podium, myId: myId),
              const SizedBox(height: 12),
              for (final (i, e) in rest.indexed)
                _LeaderRow(entry: e, isMe: e.userId == myId)
                  .animate().fadeIn(delay: (40 * i).ms).slideX(begin: 0.08),
            ]),
          );
        },
      )),
    ]);
  }
}

class _MyRanks extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ranks = ref.watch(myRanksProvider);
    return ranks.when(
      loading: () => const SkeletonList(),
      error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(myRanksProvider)),
      data: (list) {
        final byMuscle = {for (final r in list) r.muscleGroup: r};
        final ordered = [...muscleNames.keys]..sort((a, b) =>
            (byMuscle[b]?.rankPoints ?? -1).compareTo(byMuscle[a]?.rankPoints ?? -1));
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(myRanksProvider),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 120), children: [
            AppCard(padding: const EdgeInsets.fromLTRB(8, 16, 8, 12), child: Column(children: [
              BodyMap(height: 300, ranks: {for (final r in list) r.muscleGroup: r.currentRank},
                onMuscleTap: (m) => showMuscleRankSheet(context, m, byMuscle[m])),
              const SizedBox(height: 12),
              const _TierLegend(),
            ])),
            if (list.isEmpty)
              AppCard(onTap: () => context.go('/workout'), child: const Row(children: [
                IconBadge(Icons.bolt_rounded),
                SizedBox(width: 14),
                Expanded(child: Text('Completa tu primer entrenamiento para desbloquear tus rangos.')),
              ])),
            for (final (i, m) in ordered.indexed)
              _MuscleRankTile(muscle: m, rank: byMuscle[m],
                onTap: () => showMuscleRankSheet(context, m, byMuscle[m]))
                .animate().fadeIn(delay: (30 * i).ms).slideY(begin: 0.1),
          ]),
        );
      },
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
            Expanded(child: Text(muscleName(muscle), style: const TextStyle(fontWeight: FontWeight.w700))),
            if (r != null) Text(RankInfo.of(r.currentRank).label, style: TextStyle(
              color: RankInfo.of(r.currentRank).style.main, fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          if (r == null)
            const Text('Sin entrenar', style: TextStyle(color: AppTheme.textMuted, fontSize: 12))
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
    return SizedBox(height: 230, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Expanded(child: _PodiumSpot(entry: at(1), place: 2, height: 90, isMe: at(1)?.userId == myId)),
      Expanded(child: _PodiumSpot(entry: at(0), place: 1, height: 125, isMe: at(0)?.userId == myId)),
      Expanded(child: _PodiumSpot(entry: at(2), place: 3, height: 70, isMe: at(2)?.userId == myId)),
    ]));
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
    return GestureDetector(
      onTap: e == null || isMe ? null : () => context.go('/user/${e.userId}'),
      child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
      if (e != null) ...[
        if (place == 1) const Icon(Icons.emoji_events_rounded, color: AppTheme.warning, size: 26)
          .animate(onPlay: (c) => c.repeat(reverse: true)).moveY(end: -4, duration: 800.ms),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: colors)),
          child: AvatarWidget(imageUrl: e.profileImageUrl, name: e.displayName ?? e.username,
            radius: place == 1 ? 30 : 24)),
        const SizedBox(height: 6),
        Text(isMe ? 'Tú' : (e.displayName ?? e.username), maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        Text('${e.rankPoints} pts', style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
        const SizedBox(height: 6),
      ],
      Container(
        height: height, margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [colors.first.withValues(alpha: 0.55), colors.last.withValues(alpha: 0.15)],
            begin: Alignment.topCenter, end: Alignment.bottomCenter),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16))),
        alignment: Alignment.topCenter, padding: const EdgeInsets.only(top: 8),
        child: Text('$place', style: AppTheme.display(34)),
      ).animate().scaleY(begin: 0, alignment: Alignment.bottomCenter, duration: 600.ms,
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
    glow: isMe ? AppTheme.primary : null,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    margin: const EdgeInsets.only(bottom: 8),
    onTap: isMe ? null : () => context.go('/user/${entry.userId}'),
    child: Row(children: [
      SizedBox(width: 30, child: Text('${entry.position}', style: AppTheme.display(20, color: AppTheme.textMuted))),
      AvatarWidget(imageUrl: entry.profileImageUrl, name: entry.displayName ?? entry.username, radius: 18),
      const SizedBox(width: 12),
      Expanded(child: Text(isMe ? 'Tú' : (entry.displayName ?? entry.username),
        style: const TextStyle(fontWeight: FontWeight.w600))),
      RankEmblem(entry.currentRank, size: 30, glow: false),
      const SizedBox(width: 10),
      Text('${entry.rankPoints}', style: AppTheme.display(20)),
    ]),
  );
}
