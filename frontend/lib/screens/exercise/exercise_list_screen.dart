import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/theme.dart';
import '../../models/exercise.dart';
import '../../providers/exercise_provider.dart';
import '../../providers/stats_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/charts/progression_chart.dart';
import '../../widgets/common/loading_widget.dart';

class _ExerciseProgressSheet extends ConsumerWidget {
  final Exercise exercise;
  const _ExerciseProgressSheet({required this.exercise});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progression = ref.watch(progressionProvider(exercise.id));
    return SafeArea(child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(exercise.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text('${exercise.muscleGroup} · ${exercise.category}',
          style: const TextStyle(color: AppTheme.textSecondary)),
        if (exercise.description != null && exercise.description!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(exercise.description!),
        ],
        const SizedBox(height: 20),
        const Text('Progresión de 1RM estimado', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        SizedBox(height: 180, child: progression.when(
          loading: () => const LoadingWidget(),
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

  static const muscleGroups = [
    'CHEST', 'BACK', 'SHOULDERS', 'BICEPS', 'TRICEPS', 'FOREARMS',
    'QUADRICEPS', 'HAMSTRINGS', 'GLUTES', 'CALVES', 'ABS', 'OBLIQUES',
    'TRAPS', 'NECK',
  ];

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
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Buscar ejercicio...', prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.isNotEmpty ? IconButton(
                icon: const Icon(Icons.clear),
                onPressed: () { _searchCtrl.clear(); setState(() => _search = ''); },
              ) : null,
            ),
            onChanged: (v) => setState(() => _search = v),
          ),
        ),
        SizedBox(height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _filterChip('Todos', null),
              ...muscleGroups.map((g) => _filterChip(g, g)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: exercises.when(
            loading: () => const LoadingWidget(),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (list) => ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final ex = list[i];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppTheme.primary.withValues(alpha: 0.2),
                      child: const Icon(Icons.fitness_center, size: 20, color: AppTheme.primary),
                    ),
                    title: Text(ex.name),
                    subtitle: Text('${ex.muscleGroup} | ${ex.category}',
                      style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                    trailing: const Icon(Icons.show_chart, color: AppTheme.textSecondary),
                    onTap: () => showModalBottomSheet(
                      context: context, backgroundColor: AppTheme.card, isScrollControlled: true,
                      builder: (_) => _ExerciseProgressSheet(exercise: ex),
                    ),
                  ),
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
    child: FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: _selectedMuscleGroup == value,
      selectedColor: AppTheme.primary,
      backgroundColor: AppTheme.surface,
      onSelected: (_) => setState(() => _selectedMuscleGroup = value),
    ),
  );
}
