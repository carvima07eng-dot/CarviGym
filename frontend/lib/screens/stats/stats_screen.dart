import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/stats_provider.dart';
import '../../providers/gamification_provider.dart';
import '../../widgets/common/loading_widget.dart';
import '../../widgets/charts/volume_chart.dart';
import '../../widgets/charts/muscle_distribution_chart.dart';

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(weeklyVolumeProvider);
    final distribution = ref.watch(muscleDistributionProvider);
    final records = ref.watch(personalRecordsProvider);
    final summary = ref.watch(weeklySummaryProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Estadísticas'),
        actions: [
          IconButton(icon: const Icon(Icons.emoji_events), onPressed: () => context.go('/badges')),
          IconButton(icon: const Icon(Icons.flag), onPressed: () => context.go('/challenges')),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          summary.when(
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
            data: (s) => Card(
              child: Padding(padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Resumen Semanal', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                    _stat('Entrenos', '${s.totalWorkouts}'),
                    _stat('Volumen', '${s.totalVolume.toStringAsFixed(0)} kg'),
                    _stat('Racha', '${s.currentStreak} ${s.currentStreak == 1 ? 'día' : 'días'}'),
                  ]),
                  if (s.volumeChangePercent != 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      '${s.volumeChangePercent > 0 ? '+' : ''}${s.volumeChangePercent.toStringAsFixed(1)}% vs semana anterior',
                      style: TextStyle(color: s.volumeChangePercent >= 0 ? AppTheme.success : AppTheme.error),
                    ),
                  ],
                  if (s.newPRs.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('Nuevos récords: ${s.newPRs.join(', ')}',
                      style: const TextStyle(color: Colors.amber, fontSize: 12)),
                  ],
                ])),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Volumen Semanal', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          SizedBox(height: 200,
            child: volume.when(
              loading: () => const LoadingWidget(),
              error: (e, _) => Center(child: Text('$e')),
              data: (data) => VolumeChart(data: data),
            ),
          ),
          const SizedBox(height: 24),
          const Text('Distribución Muscular', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          SizedBox(height: 200,
            child: distribution.when(
              loading: () => const LoadingWidget(),
              error: (e, _) => Center(child: Text('$e')),
              data: (data) => MuscleDistributionChart(data: data),
            ),
          ),
          const SizedBox(height: 24),
          const Text('Records Personales', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          records.when(
            loading: () => const LoadingWidget(),
            error: (e, _) => Center(child: Text('$e')),
            data: (list) => list.isEmpty
              ? const Padding(padding: EdgeInsets.all(16),
                  child: Center(child: Text('Completa un entrenamiento para ver tus récords',
                    style: TextStyle(color: AppTheme.textSecondary))))
              : Column(
              children: list.take(10).map((pr) => Card(
                child: ListTile(
                  leading: const Icon(Icons.emoji_events, color: Colors.amber),
                  title: Text(pr.exerciseName),
                  subtitle: Text(pr.muscleGroup),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('${pr.maxWeight.toStringAsFixed(1)} kg',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text('1RM: ${pr.best1RM.toStringAsFixed(1)}',
                      style: const TextStyle(fontSize: 12, color: AppTheme.accent)),
                  ]),
                ),
              )).toList(),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _stat(String label, String value) => Column(children: [
    Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
    Text(label, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
  ]);
}
