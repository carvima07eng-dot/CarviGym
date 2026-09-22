import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../config/theme.dart';
import '../../providers/workout_provider.dart';
import '../../widgets/common/loading_widget.dart';

class WorkoutHistoryScreen extends ConsumerWidget {
  const WorkoutHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(workoutHistoryProvider(0));

    return Scaffold(
      appBar: AppBar(title: const Text('Historial')),
      body: history.when(
        loading: () => const LoadingWidget(),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (workouts) {
          if (workouts.isEmpty) {
            return const Center(child: Text('No hay entrenamientos registrados',
              style: TextStyle(color: AppTheme.textSecondary)));
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: workouts.length,
            itemBuilder: (_, i) {
              final w = workouts[i];
              final date = w.startedAt != null
                ? DateFormat('dd MMM yyyy, HH:mm').format(DateTime.parse(w.startedAt!))
                : 'Fecha desconocida';
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppTheme.primary.withValues(alpha: 0.2),
                    child: const Icon(Icons.fitness_center, color: AppTheme.primary),
                  ),
                  title: Text(date),
                  subtitle: Text(
                    '${w.durationMinutes ?? 0} min | ${w.totalSets} series | '
                    '${w.totalVolume.toStringAsFixed(0)} kg'),
                  trailing: const Icon(Icons.chevron_right, color: AppTheme.textSecondary),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
