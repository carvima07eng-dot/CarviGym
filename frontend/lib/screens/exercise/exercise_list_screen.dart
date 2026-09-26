import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/theme.dart';
import '../../models/exercise.dart';
import '../../providers/exercise_provider.dart';
import '../../providers/stats_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/charts/progression_chart.dart';
import '../../widgets/ui/ui.dart';
import '../../config/ranks.dart';

class _ExerciseProgressSheet extends ConsumerWidget {
  final Exercise exercise;
  const _ExerciseProgressSheet({required this.exercise});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progression = ref.watch(progressionProvider(exercise.id));
    return SafeArea(child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(exercise.name, style: AppTheme.display(30)),
        const SizedBox(height: 4),
        Text('${muscleName(exercise.muscleGroup)} · ${categoryName(exercise.category)}',
          style: const TextStyle(color: AppTheme.textSecondary)),
        if (exercise.description != null && exercise.description!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(exercise.description!),
        ],
        const SizedBox(height: 20),
        const Text('Progresión de 1RM estimado', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        SizedBox(height: 180, child: progression.when(
          loading: () => const Skeleton(height: 180),
          error: (e, _) => Center(child: Text(apiErrorMessage(e))),
          data: (data) => data.isEmpty
            ? const Center(child: Text('Aún no has registrado series de este ejercicio',
                style: TextStyle(color: AppTheme.textSecondary)))
            : ProgressionChart(data: data),
        )),
      ]),
    ));
  }
}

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
    final exercises = ref.watch(exercisesProvider(
      (search: _search.isEmpty ? null : _search, muscleGroup: _selectedMuscleGroup)));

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
            error: (e, _) => ErrorState(apiErrorMessage(e)),
            data: (list) => list.isEmpty
              ? const EmptyState(icon: Icons.search_off_rounded, title: 'Sin resultados')
              : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final ex = list[i];
                return AppCard(
                  padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 10),
                  onTap: () => showModalBottomSheet(
                    context: context, isScrollControlled: true, useRootNavigator: true,
                    builder: (_) => _ExerciseProgressSheet(exercise: ex),
                  ),
                  child: Row(children: [
                    const IconBadge(Icons.fitness_center_rounded, size: 40),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(ex.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('${muscleName(ex.muscleGroup)} · ${categoryName(ex.category)}',
                        style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                    ])),
                    const Icon(Icons.show_chart_rounded, color: AppTheme.textSecondary),
                  ]),
                );
              },
            ),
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
