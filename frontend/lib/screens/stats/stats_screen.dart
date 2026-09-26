import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/stats_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/charts/muscle_distribution_chart.dart';
import '../../widgets/charts/volume_chart.dart';
import '../../widgets/ui/ui.dart';

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(weeklyVolumeProvider);
    final distribution = ref.watch(muscleDistributionProvider);
    final records = ref.watch(personalRecordsProvider);
    final summary = ref.watch(weeklySummaryProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('Estadísticas')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref..invalidate(weeklyVolumeProvider)..invalidate(muscleDistributionProvider)
            ..invalidate(personalRecordsProvider)..invalidate(weeklySummaryProvider);
        },
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
          if (summary != null) Row(children: [
            _tile('ENTRENOS', summary.totalWorkouts.toDouble(), '', Icons.event_available_rounded),
            const SizedBox(width: 10),
            _tile('VOLUMEN', summary.totalVolume / 1000, ' t', Icons.stacked_bar_chart_rounded, decimals: 1),
            const SizedBox(width: 10),
            _tile('VS SEM. ANT.', summary.volumeChangePercent, '%',
              summary.volumeChangePercent >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
              gradient: summary.volumeChangePercent >= 0 ? AppTheme.successGradient : AppTheme.fireGradient),
          ]).animate().fadeIn(),
          const SectionHeader('Volumen semanal'),
          AppCard(child: SizedBox(height: 200, child: volume.when(
            loading: () => const Skeleton(height: 200),
            error: (e, _) => Center(child: Text(apiErrorMessage(e))),
            data: (data) => VolumeChart(data: data),
          ))),
          const SectionHeader('Distribución muscular'),
          AppCard(child: SizedBox(height: 200, child: distribution.when(
            loading: () => const Skeleton(height: 200),
            error: (e, _) => Center(child: Text(apiErrorMessage(e))),
            data: (data) => MuscleDistributionChart(data: data),
          ))),
          SectionHeader('Récords personales', action: 'Progresión', onAction: () => context.go('/exercises')),
          ...records.when(
            loading: () => const [Skeleton(height: 72, radius: 20)],
            error: (e, _) => [Text(apiErrorMessage(e))],
            data: (list) => list.isEmpty
              ? [const AppCard(child: Text('Completa un entrenamiento para ver tus récords.',
                  style: TextStyle(color: AppTheme.textSecondary)))]
              : [
                  for (final (i, pr) in list.take(10).indexed)
                    AppCard(padding: const EdgeInsets.all(14), child: Row(children: [
                      SizedBox(width: 32, child: Text('${i + 1}', style: AppTheme.display(24,
                        color: i < 3 ? AppTheme.warning : AppTheme.textMuted))),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(pr.exerciseName, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('${muscleName(pr.muscleGroup)} · máx. ${pr.maxWeight.toStringAsFixed(1)} kg · ${pr.maxReps} reps',
                          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                      ])),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(pr.best1RM.toStringAsFixed(1), style: AppTheme.display(24, color: AppTheme.accent)),
                        Text('1RM KG', style: AppTheme.label.copyWith(fontSize: 9)),
                      ]),
                    ])).animate().fadeIn(delay: (40 * i).ms).slideX(begin: 0.08),
                ],
          ),
        ]),
      ),
    );
  }

  Widget _tile(String label, double value, String suffix, IconData icon,
      {int decimals = 0, Gradient gradient = AppTheme.brandGradient}) => Expanded(child: AppCard(
    margin: EdgeInsets.zero, padding: const EdgeInsets.all(14),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GradientIcon(icon, gradient: gradient),
      const SizedBox(height: 8),
      AnimatedCount(value, decimals: decimals, suffix: suffix, style: AppTheme.display(24)),
      Text(label, style: AppTheme.label.copyWith(fontSize: 9)),
    ]),
  ));
}
