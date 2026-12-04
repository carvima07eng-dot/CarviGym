import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../config/theme.dart';
import '../../models/workout.dart';
import '../../models/workout_set.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/workout_repository.dart';
import '../../widgets/ui/ui.dart';

class WorkoutHistoryScreen extends ConsumerWidget {
  const WorkoutHistoryScreen({super.key});

  void _openDetail(BuildContext context, WidgetRef ref, int workoutId, DateTime? date) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (_) => _WorkoutDetailSheet(workoutId: workoutId, date: date),
    );
  }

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
            onRefresh: () => ref.refresh(workoutHistoryProvider(0).future),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
              itemCount: workouts.length,
              itemBuilder: (_, i) {
                final w = workouts[i];
                final date = w.startedAt != null ? DateTime.tryParse(w.startedAt!) : null;
                return AppCard(
                  padding: const EdgeInsets.all(14),
                  onTap: () => _openDetail(context, ref, w.id, date),
                  child: Row(children: [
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
                  ]),
                );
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

class _WorkoutDetailSheet extends ConsumerStatefulWidget {
  final int workoutId;
  final DateTime? date;
  const _WorkoutDetailSheet({required this.workoutId, required this.date});

  @override
  ConsumerState<_WorkoutDetailSheet> createState() => _WorkoutDetailSheetState();
}

class _WorkoutDetailSheetState extends ConsumerState<_WorkoutDetailSheet> {
  late Future<Workout> _future;

  @override
  void initState() {
    super.initState();
    _future = ref.read(workoutRepositoryProvider).getWorkout(widget.workoutId);
  }

  void _retry() => setState(() {
    _future = ref.read(workoutRepositoryProvider).getWorkout(widget.workoutId);
  });

  @override
  Widget build(BuildContext context) {
    final title = widget.date == null
        ? 'Entrenamiento'
        : toBeginningOfSentenceCase(DateFormat('EEEE d MMM · HH:mm').format(widget.date!));
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
        child: FutureBuilder<Workout>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(36),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snap.hasError || !snap.hasData) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: ErrorState(apiErrorMessage(snap.error ?? 'Error al cargar'), onRetry: _retry),
              );
            }
            final w = snap.data!;
            final grouped = <String, List<WorkoutSet>>{};
            for (final s in w.sets) {
              grouped.putIfAbsent(s.exerciseName, () => []).add(s);
            }
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                Text(title, style: AppTheme.display(28)),
                const SizedBox(height: 8),
                Wrap(spacing: 12, runSpacing: 6, children: [
                  _pill(Icons.timer_outlined, '${w.durationMinutes ?? 0} min'),
                  _pill(Icons.repeat_rounded, '${w.sets.length} series'),
                  _pill(Icons.stacked_bar_chart_rounded, '${w.totalVolume.toStringAsFixed(0)} kg'),
                ]),
                if (w.notes != null && w.notes!.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  AppCard(
                    padding: const EdgeInsets.all(12),
                    child: Text(w.notes!.trim(), style: const TextStyle(color: AppTheme.textSecondary)),
                  ),
                ],
                const SizedBox(height: 14),
                if (grouped.isEmpty)
                  const Text('Sin series registradas.', style: TextStyle(color: AppTheme.textSecondary))
                else
                  for (final entry in grouped.entries)
                    AppCard(
                      padding: const EdgeInsets.all(14),
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(entry.key, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        const SizedBox(height: 8),
                        for (final (idx, s) in entry.value.indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(children: [
                              SizedBox(
                                width: 26,
                                child: Text('${idx + 1}.',
                                  style: const TextStyle(color: AppTheme.textMuted, fontWeight: FontWeight.w700)),
                              ),
                              Expanded(child: Text('${s.weight} kg × ${s.reps}')),
                              if (s.estimated1RM != null)
                                Text('1RM ${s.estimated1RM!.toStringAsFixed(1)} kg',
                                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                            ]),
                          ),
                      ]),
                    ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: AppTheme.cardHigh,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: AppTheme.accent),
      const SizedBox(width: 5),
      Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    ]),
  );
}
