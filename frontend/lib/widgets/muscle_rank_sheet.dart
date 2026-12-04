import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../models/ranking.dart';
import 'ui/ui.dart';

Future<void> showMuscleRankSheet(
  BuildContext context,
  String muscle,
  UserRank? rank, {
  VoidCallback? onViewLeaderboard,
}) =>
    showModalBottomSheet<void>(context: context, useRootNavigator: true,
      builder: (_) => _MuscleRankSheet(
        muscle: muscle,
        rank: rank,
        onViewLeaderboard: onViewLeaderboard,
      ));

class _MuscleRankSheet extends StatelessWidget {
  final String muscle;
  final UserRank? rank;
  final VoidCallback? onViewLeaderboard;
  const _MuscleRankSheet({required this.muscle, required this.rank, this.onViewLeaderboard});

  @override
  Widget build(BuildContext context) {
    final r = rank;
    return SafeArea(child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (r == null) ...[
          const RankEmblem('BRONZE_1', size: 88, locked: true),
          const SizedBox(height: 16),
          Text(muscleName(muscle), style: AppTheme.display(32)),
          const SizedBox(height: 8),
          const Text('Aún no has entrenado este músculo. Registra una serie para desbloquear su rango.',
            textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary)),
        ] else ...[
          RankEmblem(r.currentRank, size: 96)
            .animate().scale(duration: 600.ms, curve: Curves.elasticOut),
          const SizedBox(height: 16),
          Text(muscleName(muscle), style: AppTheme.display(32)),
          Text(RankInfo.of(r.currentRank).label,
            style: TextStyle(color: RankInfo.of(r.currentRank).style.main, fontWeight: FontWeight.w700)),
          const SizedBox(height: 20),
          Row(children: [
            _stat('Puntos', '${r.rankPoints}'),
            _stat('Mejor 1RM', '${r.best1RM.toStringAsFixed(1)} kg'),
            _stat('Volumen mes', '${(r.totalVolume / 1000).toStringAsFixed(1)} t'),
          ]),
          const SizedBox(height: 20),
          RankProgressBar(rankCode: r.currentRank, points: r.rankPoints),
        ],
        const SizedBox(height: 24),
        SizedBox(width: double.infinity, child: OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            if (onViewLeaderboard != null) {
              onViewLeaderboard!();
            } else {
              context.go('/ranking');
            }
          },
          icon: const Icon(Icons.leaderboard_rounded), label: const Text('Ver clasificación'))),
      ]),
    ));
  }

  Widget _stat(String label, String value) => Expanded(child: Column(children: [
    FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: AppTheme.display(24))),
    const SizedBox(height: 4),
    FittedBox(fit: BoxFit.scaleDown, child: Text(label.toUpperCase(), maxLines: 1, style: AppTheme.label)),
  ]));
}
