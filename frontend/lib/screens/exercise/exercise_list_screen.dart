import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/exercise.dart';
import '../../providers/exercise_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';

class ExerciseListScreen extends ConsumerStatefulWidget {
  const ExerciseListScreen({super.key});
  @override
  ConsumerState<ExerciseListScreen> createState() => _ExerciseListScreenState();
}

class _ExerciseListScreenState extends ConsumerState<ExerciseListScreen> {
  String? _selectedMuscleGroup;
  String _search = '';
  final _searchCtrl = TextEditingController();

  @override
  void dispose() { _searchCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final exercises = ref.watch(allExercisesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Ejercicios')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Buscar ejercicio...', prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _search.isNotEmpty ? IconButton(
                tooltip: 'Limpiar búsqueda',
                icon: const Icon(Icons.close_rounded),
                onPressed: () { _searchCtrl.clear(); setState(() => _search = ''); },
              ) : null,
            ),
            onChanged: (v) => setState(() => _search = v.trim()),
          ),
        ),
        SizedBox(height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _filterChip('Todos', null),
              for (final m in muscleNames.keys) _filterChip(muscleName(m), m),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: exercises.when(
            loading: () => const SkeletonList(),
            error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(allExercisesProvider)),
            data: (all) {
              final q = _search.toLowerCase();
              final list = all.where((e) {
                if (_selectedMuscleGroup != null && e.muscleGroup != _selectedMuscleGroup) return false;
                if (q.isEmpty) return true;
                return e.name.toLowerCase().contains(q) ||
                    muscleName(e.muscleGroup).toLowerCase().contains(q) ||
                    e.category.toLowerCase().contains(q);
              }).toList();
              if (list.isEmpty) {
                return const EmptyState(icon: Icons.search_off_rounded, title: 'Sin resultados');
              }
              return RefreshIndicator(
                onRefresh: () => ref.refresh(allExercisesProvider.future),
                child: GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.82),
                  itemCount: list.length,
                  itemBuilder: (_, i) => _ExerciseTile(exercise: list[i]),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _filterChip(String label, String? value) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: _selectedMuscleGroup == value,
      onSelected: (_) { AppTheme.tap(); setState(() => _selectedMuscleGroup = value); },
    ),
  );
}

class _ExerciseTile extends StatelessWidget {
  final Exercise exercise;
  const _ExerciseTile({required this.exercise});

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => showTechniqueSheet(context, exerciseId: exercise.id, name: exercise.name,
      muscleGroup: exercise.muscleGroup, category: exercise.category, description: exercise.description),
    child: Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border)),
      child: Stack(fit: StackFit.expand, children: [
        ExercisePhoto(exercise.name, radius: 18),
        Positioned(left: 12, right: 12, bottom: 12, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(exercise.name, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, height: 1.2)),
            const SizedBox(height: 4),
            Text(muscleName(exercise.muscleGroup).toUpperCase(),
              style: AppTheme.label.copyWith(color: AppTheme.accent, fontSize: 10)),
          ])),
      ]),
    ),
  );
}
