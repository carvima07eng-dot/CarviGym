import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../models/exercise.dart';
import '../../providers/exercise_provider.dart';
import '../../providers/routine_provider.dart';
import '../../repositories/routine_repository.dart';


class CreateRoutineScreen extends ConsumerStatefulWidget {
  const CreateRoutineScreen({super.key});
  @override
  ConsumerState<CreateRoutineScreen> createState() => _CreateRoutineScreenState();
}

class _CreateRoutineScreenState extends ConsumerState<CreateRoutineScreen> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  bool _isPublic = false;
  final List<_RoutineExEntry> _exercises = [];
  bool _loading = false;

  @override
  void dispose() { _nameCtrl.dispose(); _descCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final allExercises = ref.watch(allExercisesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Crear Rutina'),
        actions: [
          TextButton(onPressed: _loading ? null : _save,
            child: const Text('Guardar', style: TextStyle(fontWeight: FontWeight.bold))),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextFormField(controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'Nombre de la rutina')),
          const SizedBox(height: 12),
          TextFormField(controller: _descCtrl, maxLines: 2,
            decoration: const InputDecoration(labelText: 'Descripción')),
          const SizedBox(height: 12),
          SwitchListTile(
            title: const Text('Rutina pública'),
            value: _isPublic,
            onChanged: (v) => setState(() => _isPublic = v),
            activeTrackColor: AppTheme.primary,
          ),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('Ejercicios', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            allExercises.when(
              data: (list) => IconButton(
                icon: const Icon(Icons.add_circle, color: AppTheme.primary, size: 32),
                onPressed: () => _addExercise(list),
              ),
              loading: () => const SizedBox.shrink(),
              error: (_, __) => const SizedBox.shrink(),
            ),
          ]),
          const SizedBox(height: 8),
          ..._exercises.asMap().entries.map((entry) {
            final i = entry.key;
            final ex = entry.value;
            return Card(child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(ex.exerciseName,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
                  IconButton(icon: const Icon(Icons.delete, color: AppTheme.error, size: 20),
                    onPressed: () => setState(() => _exercises.removeAt(i))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextFormField(
                    initialValue: '${ex.targetSets}',
                    decoration: const InputDecoration(labelText: 'Series', isDense: true),
                    keyboardType: TextInputType.number,
                    onChanged: (v) => ex.targetSets = int.tryParse(v) ?? 3,
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(
                    initialValue: ex.targetReps,
                    decoration: const InputDecoration(labelText: 'Reps', isDense: true),
                    onChanged: (v) => ex.targetReps = v,
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(
                    initialValue: ex.restSeconds.toString(),
                    decoration: const InputDecoration(labelText: 'Desc.(s)', isDense: true),
                    keyboardType: TextInputType.number,
                    onChanged: (v) => ex.restSeconds = int.tryParse(v) ?? 90,
                  )),
                ]),
              ]),
            ));
          }),
        ]),
      ),
    );
  }

  void _addExercise(List<Exercise> list) {
    showModalBottomSheet(context: context, backgroundColor: AppTheme.card,
      builder: (_) => ListView.builder(
        itemCount: list.length,
        itemBuilder: (_, i) => ListTile(
          title: Text(list[i].name),
          subtitle: Text(list[i].muscleGroup, style: const TextStyle(fontSize: 12)),
          onTap: () {
            setState(() => _exercises.add(_RoutineExEntry(
              exerciseId: list[i].id, exerciseName: list[i].name,
              targetSets: 3, targetReps: '10', restSeconds: 90)));
            Navigator.pop(context);
          },
        ),
      ));
  }

  Future<void> _save() async {
    if (_nameCtrl.text.isEmpty || _exercises.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nombre y al menos un ejercicio requeridos')));
      return;
    }
    setState(() => _loading = true);
    try {
      await ref.read(routineRepositoryProvider).createRoutine({
        'name': _nameCtrl.text, 'description': _descCtrl.text,
        'isPublic': _isPublic,
        'exercises': _exercises.map((e) => {
          'exerciseId': e.exerciseId, 'targetSets': e.targetSets,
          'targetReps': e.targetReps, 'restSeconds': e.restSeconds,
        }).toList(),
      });
      ref.invalidate(myRoutinesProvider);
      if (mounted) {
        context.go('/routines');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: AppTheme.error));
      }
    }
    if (mounted) setState(() => _loading = false);
  }
}

class _RoutineExEntry {
  final int exerciseId;
  final String exerciseName;
  int targetSets;
  String targetReps;
  int restSeconds;

  _RoutineExEntry({required this.exerciseId, required this.exerciseName,
    this.targetSets = 3, this.targetReps = '10', this.restSeconds = 90});
}
