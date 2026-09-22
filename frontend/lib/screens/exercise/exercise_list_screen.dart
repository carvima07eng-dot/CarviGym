import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/theme.dart';
import '../../providers/exercise_provider.dart';
import '../../widgets/common/loading_widget.dart';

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
    final params = <String, dynamic>{
      'page': 0,
      if (_search.isNotEmpty) 'search': _search,
      if (_selectedMuscleGroup != null) 'muscleGroup': _selectedMuscleGroup,
    };
    final exercises = ref.watch(exercisesProvider(params));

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
            data: (result) => ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: result.content.length,
              itemBuilder: (_, i) {
                final ex = result.content[i];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppTheme.primary.withValues(alpha: 0.2),
                      child: const Icon(Icons.fitness_center, size: 20, color: AppTheme.primary),
                    ),
                    title: Text(ex.name),
                    subtitle: Text('${ex.muscleGroup} | ${ex.category}',
                      style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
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
