import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../models/exercise.dart';
import '../providers/exercise_provider.dart';
import 'exercise_photo.dart';
import 'technique_sheet.dart';
import 'ui/ui.dart';

Future<Exercise?> showExercisePicker(BuildContext context, {Set<int> exclude = const {}}) =>
    showModalBottomSheet<Exercise>(
      context: context, isScrollControlled: true, useRootNavigator: true,
      builder: (_) => _ExercisePicker(exclude: exclude),
    );

class _ExercisePicker extends ConsumerStatefulWidget {
  final Set<int> exclude;
  const _ExercisePicker({required this.exclude});

  @override
  ConsumerState<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends ConsumerState<_ExercisePicker> {
  String _query = '';
  String? _muscle;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(allExercisesProvider);
    return DraggableScrollableSheet(
      expand: false, initialChildSize: 0.85, maxChildSize: 0.95, minChildSize: 0.5,
      builder: (context, scroll) => Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 12), child: Column(children: [
          const Align(alignment: Alignment.centerLeft,
            child: Text('Añadir ejercicio', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
          const SizedBox(height: 12),
          TextField(
            autofocus: false,
            decoration: const InputDecoration(hintText: 'Buscar ejercicio...',
              prefixIcon: Icon(Icons.search_rounded)),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
        ])),
        SizedBox(height: 40, child: ListView(
          scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 20),
          children: [
            _chip('Todos', null),
            for (final m in muscleNames.keys) _chip(muscleName(m), m),
          ],
        )),
        const SizedBox(height: 8),
        Expanded(child: all.when(
          loading: () => const SkeletonList(),
          error: (_, __) => ErrorState('No se pudieron cargar los ejercicios',
            onRetry: () => ref.invalidate(allExercisesProvider)),
          data: (list) {
            final filtered = list.where((e) =>
              !widget.exclude.contains(e.id) &&
              (_muscle == null || e.muscleGroup == _muscle) &&
              (_query.isEmpty || e.name.toLowerCase().contains(_query))).toList();
            if (filtered.isEmpty) {
              return const EmptyState(icon: Icons.search_off_rounded, title: 'Sin resultados');
            }
            return ListView.builder(
              controller: scroll,
              padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
              itemCount: filtered.length,
              itemBuilder: (_, i) {
                final e = filtered[i];
                return AppCard(
                  margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12),
                  onTap: () => Navigator.pop(context, e),
                  child: Row(children: [
                    ExercisePhoto(e.name, width: 56, height: 56, radius: 12, shade: false),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(e.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('${muscleName(e.muscleGroup)} · ${categoryName(e.category)}',
                        style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                    ])),
                    IconButton(
                      tooltip: 'Ver técnica',
                      icon: const Icon(Icons.info_outline_rounded, color: AppTheme.textSecondary),
                      onPressed: () => showTechniqueSheet(context, exerciseId: e.id, name: e.name,
                        muscleGroup: e.muscleGroup, category: e.category, description: e.description)),
                    const Icon(Icons.add_circle_outline_rounded, color: AppTheme.primary),
                  ]),
                );
              },
            );
          },
        )),
      ]),
    );
  }

  Widget _chip(String label, String? value) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      label: Text(label), selected: _muscle == value,
      onSelected: (_) { AppTheme.tap(); setState(() => _muscle = value); },
    ),
  );
}
