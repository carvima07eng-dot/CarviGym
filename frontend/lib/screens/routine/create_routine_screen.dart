import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/routine_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/routine_repository.dart';
import '../../widgets/exercise_picker.dart';
import '../../widgets/ui/ui.dart';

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
  int _nextUid = 0;
  bool _loading = false;

  @override
  void dispose() { _nameCtrl.dispose(); _descCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Crear Rutina'),
        actions: [
          TextButton(onPressed: _loading ? null : _save,
            child: _loading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Guardar', style: TextStyle(fontWeight: FontWeight.bold))),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextFormField(
            controller: _nameCtrl,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'Nombre de la rutina', counterText: ''),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _descCtrl,
            maxLines: 2,
            maxLength: 255,
            decoration: const InputDecoration(labelText: 'Descripción', counterText: ''),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            title: const Text('Rutina pública'),
            subtitle: const Text('Otros atletas podrán verla e importarla'),
            value: _isPublic,
            onChanged: (v) => setState(() => _isPublic = v),
            activeTrackColor: AppTheme.primary,
          ),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('Ejercicios', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            IconButton(
              tooltip: 'Añadir ejercicio',
              icon: const Icon(Icons.add_circle, color: AppTheme.primary, size: 32),
              onPressed: _addExercise,
            ),
          ]),
          const SizedBox(height: 8),
          if (_exercises.isEmpty)
            AppCard(
              onTap: _addExercise,
              child: const Row(children: [
                IconBadge(Icons.add_rounded),
                SizedBox(width: 14),
                Expanded(child: Text('Toca para añadir el primer ejercicio a tu rutina.',
                  style: TextStyle(color: AppTheme.textSecondary))),
              ]),
            ),
          for (final ex in _exercises)
            AppCard(
              key: ValueKey(ex.uid),
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(ex.exerciseName,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
                  IconButton(
                    tooltip: 'Eliminar ejercicio',
                    icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.error, size: 20),
                    onPressed: () => setState(() => _exercises.removeWhere((e) => e.uid == ex.uid)),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextFormField(
                    initialValue: '${ex.targetSets}',
                    decoration: const InputDecoration(labelText: 'Series', isDense: true),
                    keyboardType: TextInputType.number,
                    onChanged: (v) => ex.targetSets = (int.tryParse(v) ?? 3).clamp(1, 30),
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(
                    initialValue: ex.targetReps,
                    maxLength: 20,
                    decoration: const InputDecoration(labelText: 'Reps', isDense: true, counterText: ''),
                    onChanged: (v) => ex.targetReps = v.trim().isEmpty ? '10' : v.trim(),
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: TextFormField(
                    initialValue: ex.restSeconds.toString(),
                    decoration: const InputDecoration(labelText: 'Desc.(s)', isDense: true),
                    keyboardType: TextInputType.number,
                    onChanged: (v) => ex.restSeconds = (int.tryParse(v) ?? 90).clamp(0, 600),
                  )),
                ]),
              ]),
            ),
        ]),
      ),
    );
  }

  Future<void> _addExercise() async {
    final picked = await showExercisePicker(context);
    if (picked == null || !mounted) return;
    setState(() => _exercises.add(_RoutineExEntry(
      uid: _nextUid++,
      exerciseId: picked.id,
      exerciseName: picked.name,
      targetSets: 3,
      targetReps: '10',
      restSeconds: 90,
    )));
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _exercises.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nombre y al menos un ejercicio requeridos')));
      return;
    }
    setState(() => _loading = true);
    try {
      await ref.read(routineRepositoryProvider).createRoutine({
        'name': name,
        'description': _descCtrl.text.trim(),
        'isPublic': _isPublic,
        'exercises': _exercises.map((e) => {
          'exerciseId': e.exerciseId,
          'targetSets': e.targetSets.clamp(1, 30),
          'targetReps': e.targetReps.trim().isEmpty ? '10' : e.targetReps.trim(),
          'restSeconds': e.restSeconds.clamp(0, 600),
        }).toList(),
      });
      if (!mounted) return;
      ref.invalidate(myRoutinesProvider);
      if (_isPublic) ref.invalidate(publicRoutinesProvider(null));
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/routines');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(apiErrorMessage(e)), backgroundColor: AppTheme.error));
      }
    }
    if (mounted) setState(() => _loading = false);
  }
}

class _RoutineExEntry {
  final int uid;
  final int exerciseId;
  final String exerciseName;
  int targetSets;
  String targetReps;
  int restSeconds;

  _RoutineExEntry({
    required this.uid,
    required this.exerciseId,
    required this.exerciseName,
    this.targetSets = 3,
    this.targetReps = '10',
    this.restSeconds = 90,
  });
}
