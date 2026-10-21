import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/routine_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/routine_repository.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';

class RoutineDetailScreen extends ConsumerWidget {
  final int routineId;
  const RoutineDetailScreen({super.key, required this.routineId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routine = ref.watch(routineDetailProvider(routineId));
    final myId = ref.watch(authStateProvider).valueOrNull?.userId;
    final active = ref.watch(activeWorkoutProvider).valueOrNull != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Rutina')),
      body: routine.when(
        loading: () => const SkeletonList(),
        error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(routineDetailProvider(routineId))),
        data: (r) {
          final muscles = r.exercises.map((e) => e.muscleGroup).toSet();
          final totalSets = r.exercises.fold<int>(0, (s, e) => s + e.targetSets);
          return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
            Text(r.name, style: AppTheme.display(40)),
            if (r.description != null && r.description!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(r.description!, style: const TextStyle(color: AppTheme.textSecondary)),
            ],
            const SizedBox(height: 6),
            Text('Creada por @${r.creatorUsername}${r.timesImported > 0 ? ' · importada ${r.timesImported} veces' : ''}',
              style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final m in muscles) Chip(label: Text(muscleName(m))),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              _stat('${r.exercises.length}', 'EJERCICIOS'),
              _stat('$totalSets', 'SERIES'),
              _stat('~${(totalSets * 2.5).round()}', 'MINUTOS'),
            ]),
            const SectionHeader('Ejercicios'),
            for (final (i, ex) in r.exercises.indexed)
              AppCard(padding: const EdgeInsets.all(12), onTap: () => showTechniqueSheet(context,
                  exerciseId: ex.exerciseId, name: ex.exerciseName, muscleGroup: ex.muscleGroup),
                child: Row(children: [
                Stack(children: [
                  ExercisePhoto(ex.exerciseName, width: 60, height: 60, radius: 14, shade: false),
                  Positioned(left: 4, top: 4, child: Container(width: 22, height: 22, alignment: Alignment.center,
                    decoration: const BoxDecoration(gradient: AppTheme.brandGradient, shape: BoxShape.circle),
                    child: Text('${i + 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)))),
                ]),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(ex.exerciseName, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('${ex.targetSets} × ${ex.targetReps}'
                    '${ex.targetWeight != null ? ' · ${ex.targetWeight} kg' : ''} · descanso ${ex.restSeconds}s',
                    style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                ])),
              ])).animate().fadeIn(delay: (40 * i).ms).slideX(begin: 0.06),
            const SizedBox(height: 16),
            if (r.creatorId == myId) GradientButton(
              label: active ? 'Ya tienes un entreno en curso' : 'Empezar esta rutina',
              icon: Icons.play_arrow_rounded,
              onPressed: active ? null : () {
                AppTheme.impact();
                ref.read(activeWorkoutProvider.notifier).start(routine: r);
                context.go('/workout');
              })
            else GradientButton(label: 'Importar a mis rutinas', icon: Icons.download_rounded,
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  await ref.read(routineRepositoryProvider).importRoutine(routineId);
                  ref.invalidate(myRoutinesProvider);
                  messenger.showSnackBar(const SnackBar(content: Text('Rutina importada a tus rutinas')));
                } catch (e) {
                  messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
                }
              }),
          ]);
        },
      ),
    );
  }

  Widget _stat(String value, String label) => Expanded(child: AppCard(
    margin: const EdgeInsets.symmetric(horizontal: 4), padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(children: [
      Text(value, style: AppTheme.display(26)),
      Text(label, style: AppTheme.label.copyWith(fontSize: 9)),
    ]),
  ));
}
