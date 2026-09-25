import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/routine_provider.dart';
import '../../repositories/routine_repository.dart';
import '../../widgets/common/loading_widget.dart';

class RoutineDetailScreen extends ConsumerWidget {
  final int routineId;
  const RoutineDetailScreen({super.key, required this.routineId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routine = ref.watch(routineDetailProvider(routineId));
    final myId = ref.watch(authStateProvider).valueOrNull?.userId;

    return Scaffold(
      appBar: AppBar(title: const Text('Rutina')),
      body: routine.when(
        loading: () => const LoadingWidget(),
        error: (e, _) => Center(child: Text('$e')),
        data: (r) => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            if (r.description != null && r.description!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(r.description!, style: const TextStyle(color: AppTheme.textSecondary)),
            ],
            const SizedBox(height: 4),
            Text('Creada por ${r.creatorUsername}',
              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            const SizedBox(height: 24),
            const Text('Ejercicios', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            ...r.exercises.map((ex) => Card(
              child: ListTile(
                leading: CircleAvatar(backgroundColor: AppTheme.primary.withValues(alpha: 0.2),
                  child: Text('${ex.orderIndex + 1}', style: const TextStyle(color: AppTheme.primary))),
                title: Text(ex.exerciseName),
                subtitle: Text('${ex.targetSets} x ${ex.targetReps}'
                  '${ex.targetWeight != null ? ' @ ${ex.targetWeight} kg' : ''}'
                  ' | Descanso: ${ex.restSeconds}s'),
              ),
            )),
            const SizedBox(height: 24),
            if (r.creatorId != myId) SizedBox(width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () async {
                  await ref.read(routineRepositoryProvider).importRoutine(routineId);
                  ref.invalidate(myRoutinesProvider);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Rutina importada')));
                  }
                },
                icon: const Icon(Icons.download),
                label: const Text('Importar Rutina'),
              )),
          ]),
        ),
      ),
    );
  }
}
