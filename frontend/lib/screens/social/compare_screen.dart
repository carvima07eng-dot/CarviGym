import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/ranking.dart';
import '../../models/user.dart';
import '../../providers/auth_provider.dart';
import '../../providers/ranking_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/ranking_repository.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/ui/ui.dart';

final _opponentRanksProvider =
    FutureProvider.autoDispose.family<List<UserRank>, int>((ref, userId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(rankingRepositoryProvider).compareRanks(userId);
});

/// Head-to-head, muscle by muscle, with a crown for whoever is ahead.
class CompareScreen extends ConsumerWidget {
  final int userId;
  const CompareScreen({super.key, required this.userId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(myProfileProvider);
    final other = ref.watch(userProfileProvider(userId));
    final myRanks = ref.watch(myRanksProvider);
    final theirRanks = ref.watch(_opponentRanksProvider(userId));

    return Scaffold(
      appBar: AppBar(title: const Text('Duelo')),
      body: switch ((me, other, myRanks, theirRanks)) {
        (AsyncData(value: final a), AsyncData(value: final b),
         AsyncData(value: final ra), AsyncData(value: final rb)) =>
          _DuelView(me: a, other: b, mine: ra, theirs: rb),
        (final m, final o, final r1, final r2)
            when m.hasError || o.hasError || r1.hasError || r2.hasError =>
          ErrorState(apiErrorMessage(m.error ?? o.error ?? r1.error ?? r2.error!),
            onRetry: () {
              ref.invalidate(myProfileProvider);
              ref.invalidate(userProfileProvider(userId));
              ref.invalidate(myRanksProvider);
              ref.invalidate(_opponentRanksProvider(userId));
            }),
        _ => const SkeletonList(count: 6),
      },
    );
  }
}

class _DuelView extends StatelessWidget {
  final UserProfile me;
  final UserProfile other;
  final List<UserRank> mine;
  final List<UserRank> theirs;
  const _DuelView({required this.me, required this.other, required this.mine, required this.theirs});

  @override
  Widget build(BuildContext context) {
    final a = {for (final r in mine) r.muscleGroup: r};
    final b = {for (final r in theirs) r.muscleGroup: r};
    final muscles = muscleNames.keys.where((m) => a.containsKey(m) || b.containsKey(m)).toList();
    var myWins = 0, theirWins = 0;
    for (final m in muscles) {
      final pa = a[m]?.rankPoints ?? 0, pb = b[m]?.rankPoints ?? 0;
      if (pa > pb) myWins++;
      if (pb > pa) theirWins++;
    }

    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      AppCard(
        gradient: const LinearGradient(colors: [Color(0xFF2A1F6B), Color(0xFF3A1230)]),
        child: Row(children: [
          Expanded(child: _Fighter(user: me, label: 'Tú', crown: myWins > theirWins)),
          Column(children: [
            Text('$myWins - $theirWins', style: AppTheme.display(44)),
            const Text('MÚSCULOS', style: AppTheme.label),
          ]).animate().scale(duration: 500.ms, curve: Curves.elasticOut),
          Expanded(child: _Fighter(user: other, label: other.name, crown: theirWins > myWins)),
        ]),
      ),
      if (muscles.isEmpty)
        const Padding(padding: EdgeInsets.only(top: 40), child: EmptyState(
          icon: Icons.sports_mma_rounded, title: 'Aún no hay nada que comparar',
          message: 'Cuando alguno de los dos entrene, aparecerá aquí el duelo músculo a músculo.')),
      for (final (i, m) in muscles.indexed)
        _MuscleRow(muscle: m, mine: a[m], theirs: b[m])
          .animate().fadeIn(delay: (40 * i).ms).slideY(begin: 0.1),
    ]);
  }
}

class _Fighter extends StatelessWidget {
  final UserProfile user;
  final String label;
  final bool crown;
  const _Fighter({required this.user, required this.label, required this.crown});

  @override
  Widget build(BuildContext context) => Column(children: [
    SizedBox(height: 28, child: crown
      ? const Icon(Icons.emoji_events_rounded, color: AppTheme.warning, size: 26)
          .animate(onPlay: (c) => c.repeat(reverse: true)).moveY(end: -3, duration: 700.ms)
      : null),
    AvatarWidget(imageUrl: user.profileImageUrl, name: user.name, radius: 30),
    const SizedBox(height: 8),
    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w700)),
  ]);
}

class _MuscleRow extends StatelessWidget {
  final String muscle;
  final UserRank? mine;
  final UserRank? theirs;
  const _MuscleRow({required this.muscle, required this.mine, required this.theirs});

  @override
  Widget build(BuildContext context) {
    final pa = mine?.rankPoints ?? 0, pb = theirs?.rankPoints ?? 0;
    final total = (pa + pb) == 0 ? 1 : pa + pb;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(children: [
        Row(children: [
          Expanded(flex: 5, child: _side(mine, pa, pa > pb, alignEnd: false)),
          Expanded(flex: 4, child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(muscleName(muscle), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          )),
          Expanded(flex: 5, child: _side(theirs, pb, pb > pa, alignEnd: true)),
        ]),
        const SizedBox(height: 10),
        ClipRRect(borderRadius: BorderRadius.circular(6), child: SizedBox(height: 6, child: Row(children: [
          Expanded(flex: (pa / total * 1000).round().clamp(1, 1000),
            child: Container(decoration: const BoxDecoration(gradient: AppTheme.brandGradient))),
          Expanded(flex: (pb / total * 1000).round().clamp(1, 1000),
            child: Container(decoration: const BoxDecoration(gradient: AppTheme.fireGradient))),
        ]))),
      ]),
    );
  }

  Widget _side(UserRank? r, int points, bool winner, {required bool alignEnd}) {
    final children = [
      r == null ? const RankEmblem('BRONZE_1', size: 32, locked: true) : RankEmblem(r.currentRank, size: 32, glow: winner),
      const SizedBox(width: 6),
      Flexible(child: Column(crossAxisAlignment: alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (winner && alignEnd) const Icon(Icons.emoji_events_rounded, size: 14, color: AppTheme.warning),
          Flexible(child: Text('$points', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.display(18))),
          if (winner && !alignEnd) const Icon(Icons.emoji_events_rounded, size: 14, color: AppTheme.warning),
        ]),
        Text(r == null ? '—' : RankInfo.of(r.currentRank).label,
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary)),
      ])),
    ];
    return Row(
      mainAxisAlignment: alignEnd ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: alignEnd ? children.reversed.toList() : children,
    );
  }
}
