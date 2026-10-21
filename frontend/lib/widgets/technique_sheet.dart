import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/exercise_cues.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../providers/stats_provider.dart';
import '../repositories/api_client.dart';
import 'charts/progression_chart.dart';
import 'exercise_photo.dart';
import 'ui/ui.dart';

Future<void> showTechniqueSheet(BuildContext context, {required int exerciseId,
    required String name, required String muscleGroup, String? category, String? description}) =>
  showModalBottomSheet<void>(
    context: context, isScrollControlled: true, useRootNavigator: true,
    builder: (_) => _TechniqueSheet(exerciseId: exerciseId, name: name, muscleGroup: muscleGroup,
      category: category, description: description),
  );

class _TechniqueSheet extends ConsumerWidget {
  final int exerciseId;
  final String name;
  final String muscleGroup;
  final String? category;
  final String? description;
  const _TechniqueSheet({required this.exerciseId, required this.name, required this.muscleGroup,
    this.category, this.description});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progression = ref.watch(progressionProvider(exerciseId));
    final cues = exerciseCues[name] ?? const <String>[];
    return DraggableScrollableSheet(
      expand: false, initialChildSize: 0.88, maxChildSize: 0.95, minChildSize: 0.5,
      builder: (context, scroll) => ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        Stack(children: [
          ExercisePhoto(name, height: 230, width: double.infinity, radius: 22, animate: true),
          Positioned(left: 16, right: 16, bottom: 14, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: AppTheme.display(34)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, children: [
                _tag(muscleName(muscleGroup)),
                if (category != null) _tag(categoryName(category!)),
              ]),
            ])),
          Positioned(top: 12, right: 12, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.play_circle_fill_rounded, size: 14, color: Colors.white),
              SizedBox(width: 4),
              Text('TÉCNICA', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
            ]))),
        ]).animate().fadeIn().scale(begin: const Offset(0.97, 0.97)),
        if (description != null && description!.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(description!, style: const TextStyle(color: AppTheme.textSecondary)),
        ],
        if (cues.isNotEmpty) ...[
          const SectionHeader('Claves de técnica'),
          for (final (i, cue) in cues.indexed)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(width: 26, height: 26, alignment: Alignment.center,
                  decoration: const BoxDecoration(gradient: AppTheme.brandGradient, shape: BoxShape.circle),
                  child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12))),
                const SizedBox(width: 12),
                Expanded(child: Padding(padding: const EdgeInsets.only(top: 3),
                  child: Text(cue, style: const TextStyle(height: 1.35)))),
              ])).animate().fadeIn(delay: (120 + 80 * i).ms).slideX(begin: 0.08),
        ],
        const SectionHeader('Tu progresión (1RM estimado)'),
        AppCard(child: SizedBox(height: 180, child: progression.when(
          loading: () => const Skeleton(height: 180),
          error: (e, _) => Center(child: Text(apiErrorMessage(e))),
          data: (data) => data.isEmpty
            ? const Center(child: Text('Aún no has registrado series de este ejercicio',
                textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary)))
            : ProgressionChart(data: data),
        ))),
      ]),
    );
  }

  Widget _tag(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: AppTheme.primary.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(8)),
    child: Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)));
}
