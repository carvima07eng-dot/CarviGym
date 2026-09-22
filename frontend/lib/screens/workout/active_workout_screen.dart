import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/theme.dart';
import '../../models/workout_set.dart';
import '../../providers/workout_provider.dart';
import '../../providers/exercise_provider.dart';
import '../../widgets/common/loading_widget.dart';

class ActiveWorkoutScreen extends ConsumerStatefulWidget {
  const ActiveWorkoutScreen({super.key});
  @override
  ConsumerState<ActiveWorkoutScreen> createState() => _ActiveWorkoutScreenState();
}

class _ActiveWorkoutScreenState extends ConsumerState<ActiveWorkoutScreen> {
  int? _selectedExerciseId;
  final _weightCtrl = TextEditingController();
  final _repsCtrl = TextEditingController();
  final _rpeCtrl = TextEditingController();

  @override
  void dispose() { _weightCtrl.dispose(); _repsCtrl.dispose(); _rpeCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final workoutState = ref.watch(activeWorkoutProvider);
    final exercises = ref.watch(allExercisesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Entrenamiento')),
      body: workoutState.when(
        loading: () => const LoadingWidget(),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (workout) {
          if (workout == null) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.fitness_center, size: 100, color: AppTheme.primary.withValues(alpha: 0.3)),
                const SizedBox(height: 24),
                const Text('No hay entrenamiento activo',
                  style: TextStyle(fontSize: 18, color: AppTheme.textSecondary)),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () => ref.read(activeWorkoutProvider.notifier).startWorkout(isLive: true),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Comenzar Entrenamiento'),
                ),
              ]),
            );
          }

          return Column(children: [
            Container(
              padding: const EdgeInsets.all(16), color: AppTheme.surface,
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                _statItem('Series', '${workout.sets.length}'),
                _statItem('Volumen', '${workout.totalVolume.toStringAsFixed(0)} kg'),
                _statItem('Ejercicios',
                  '${workout.sets.map((s) => s.exerciseId).toSet().length}'),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                exercises.when(
                  data: (list) => DropdownButtonFormField<int>(
                    initialValue: _selectedExerciseId,
                    decoration: const InputDecoration(hintText: 'Seleccionar ejercicio'),
                    items: list.map((e) => DropdownMenuItem(value: e.id,
                      child: Text(e.name, style: const TextStyle(fontSize: 14)))).toList(),
                    onChanged: (v) => setState(() => _selectedExerciseId = v),
                    dropdownColor: AppTheme.card,
                  ),
                  loading: () => const LinearProgressIndicator(),
                  error: (_, __) => const Text('Error cargando ejercicios'),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: TextFormField(controller: _weightCtrl,
                    decoration: const InputDecoration(hintText: 'Peso (kg)'),
                    keyboardType: TextInputType.number)),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(controller: _repsCtrl,
                    decoration: const InputDecoration(hintText: 'Reps'),
                    keyboardType: TextInputType.number)),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(controller: _rpeCtrl,
                    decoration: const InputDecoration(hintText: 'RPE'),
                    keyboardType: TextInputType.number)),
                ]),
                const SizedBox(height: 12),
                SizedBox(width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _addSet,
                    icon: const Icon(Icons.add),
                    label: const Text('Añadir Serie'),
                  )),
              ]),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: workout.sets.length,
                itemBuilder: (_, i) {
                  final s = workout.sets[workout.sets.length - 1 - i];
                  return Card(
                    child: ListTile(
                      title: Text(s.exerciseName, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${s.weight} kg x ${s.reps} reps'
                        '${s.estimated1RM != null ? ' | 1RM: ${s.estimated1RM!.toStringAsFixed(1)} kg' : ''}'),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline, color: AppTheme.error),
                        onPressed: () => ref.read(activeWorkoutProvider.notifier).deleteSet(s.id),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.success),
                  onPressed: () async {
                    await ref.read(activeWorkoutProvider.notifier).finishWorkout();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Entrenamiento completado')));
                    }
                  },
                  icon: const Icon(Icons.check),
                  label: const Text('Finalizar Entrenamiento'),
                )),
            ),
          ]);
        },
      ),
    );
  }

  void _addSet() {
    if (_selectedExerciseId == null || _weightCtrl.text.isEmpty || _repsCtrl.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Rellena ejercicio, peso y reps')));
      return;
    }
    ref.read(activeWorkoutProvider.notifier).addSet(WorkoutSetRequest(
      exerciseId: _selectedExerciseId!,
      weight: double.parse(_weightCtrl.text),
      reps: int.parse(_repsCtrl.text),
      rpe: _rpeCtrl.text.isNotEmpty ? double.parse(_rpeCtrl.text) : null,
    ));
    _weightCtrl.clear(); _repsCtrl.clear(); _rpeCtrl.clear();
  }

  Widget _statItem(String label, String value) => Column(children: [
    Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
    Text(label, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
  ]);
}
