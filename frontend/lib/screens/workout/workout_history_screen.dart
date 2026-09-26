import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../config/theme.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/ui/ui.dart';

class WorkoutHistoryScreen extends ConsumerWidget {
  const WorkoutHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(workoutHistoryProvider(0));

    return Scaffold(
      appBar: AppBar(title: const Text('Historial')),
      body: history.when(
        loading: () => const SkeletonList(),
        error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(workoutHistoryProvider(0))),
        data: (workouts) {
          if (workouts.isEmpty) {
            return EmptyState(icon: Icons.history_rounded, title: 'Aún no hay entrenos',
              message: 'Tu historial aparecerá aquí en cuanto termines el primero.',
              actionLabel: 'Entrenar ahora', onAction: () => context.go('/workout'));
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(workoutHistoryProvider(0)),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
              itemCount: workouts.length,
              itemBuilder: (_, i) {
                final w = workouts[i];
                final date = w.startedAt != null ? DateTime.parse(w.startedAt!) : null;
                return AppCard(padding: const EdgeInsets.all(14), child: Row(children: [
                  Container(
                    width: 58, height: 64,
                    decoration: BoxDecoration(gradient: AppTheme.brandGradient,
                      borderRadius: BorderRadius.circular(16)),
                    child: date == null ? const Icon(Icons.fitness_center_rounded)
                      : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text('${date.day}', style: AppTheme.display(26)),
                          Text(DateFormat('MMM').format(date).toUpperCase(),
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                        ]),
                  ),
                  const SizedBox(width: 14),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(date == null ? 'Entrenamiento'
                        : toBeginningOfSentenceCase(DateFormat("EEEE · HH:mm").format(date)),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 12, runSpacing: 4, children: [
                      _info(Icons.timer_outlined, '${w.durationMinutes ?? 0} min'),
                      _info(Icons.repeat_rounded, '${w.totalSets} series'),
                      _info(Icons.fitness_center_rounded, '${w.exerciseCount} ejercicios'),
                    ]),
                  ])),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text((w.totalVolume / 1000).toStringAsFixed(1), style: AppTheme.display(24)),
                    Text('TONELADAS', style: AppTheme.label.copyWith(fontSize: 8)),
                  ]),
                ])).animate().fadeIn(delay: (40 * i).ms).slideY(begin: 0.08);
              },
            ),
          );
        },
      ),
    );
  }

  Widget _info(IconData icon, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
    Icon(icon, size: 14, color: AppTheme.textSecondary),
    const SizedBox(width: 4),
    Text(text, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
  ]);
}
