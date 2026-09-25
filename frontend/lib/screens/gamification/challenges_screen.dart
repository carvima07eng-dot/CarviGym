import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../config/theme.dart';
import '../../models/gamification.dart';
import '../../providers/gamification_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/gamification_repository.dart';
import '../../widgets/common/loading_widget.dart';

class ChallengesScreen extends ConsumerWidget {
  const ChallengesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final challenges = ref.watch(challengesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Desafíos')),
      body: challenges.when(
        loading: () => const LoadingWidget(),
        error: (e, _) => Center(child: Text(apiErrorMessage(e))),
        data: (list) {
          if (list.isEmpty) {
            return const Center(child: Text('No hay desafíos activos',
              style: TextStyle(color: AppTheme.textSecondary)));
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(challengesProvider),
            child: ListView.builder(
              padding: const EdgeInsets.all(16), itemCount: list.length,
              itemBuilder: (_, i) => _ChallengeCard(challenge: list[i]),
            ),
          );
        },
      ),
    );
  }
}

class _ChallengeCard extends ConsumerWidget {
  final Challenge challenge;
  const _ChallengeCard({required this.challenge});

  String get _target =>
      challenge.targetExerciseName ?? challenge.targetMuscleGroup ?? 'Cualquier ejercicio';

  String _formatProgress(double value) => switch (challenge.targetMetric) {
    'max_weight' => '${value.toStringAsFixed(1)} kg',
    'total_volume' => '${value.toStringAsFixed(0)} kg',
    'total_workouts' => '${value.toStringAsFixed(0)} entrenos',
    _ => value.toStringAsFixed(0),
  };

  String get _metricLabel => switch (challenge.targetMetric) {
    'max_weight' => 'Peso máximo',
    'total_volume' => 'Volumen total',
    'total_workouts' => 'Entrenamientos',
    _ => challenge.targetMetric ?? '',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = challenge;
    final end = c.endDate != null ? DateTime.tryParse(c.endDate!) : null;

    return Card(
      child: Padding(padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(c.type == 'WEEKLY' ? Icons.date_range : Icons.calendar_month,
              color: AppTheme.accent),
            const SizedBox(width: 8),
            Expanded(child: Text(c.title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
            Chip(label: Text(c.type == 'WEEKLY' ? 'Semanal' : 'Mensual',
                style: const TextStyle(fontSize: 10)),
              backgroundColor: AppTheme.primary.withValues(alpha: 0.2)),
          ]),
          const SizedBox(height: 8),
          Text(c.description, style: const TextStyle(color: AppTheme.textSecondary)),
          const SizedBox(height: 12),
          Wrap(spacing: 16, runSpacing: 4, children: [
            _info(Icons.track_changes, '$_metricLabel · $_target'),
            _info(Icons.people, '${c.participantCount} participantes'),
            if (end != null) _info(Icons.event, 'Termina ${DateFormat('dd/MM').format(end)}'),
          ]),
          const SizedBox(height: 12),
          if (c.joined)
            Row(children: [
              const Icon(Icons.check_circle, color: AppTheme.success, size: 18),
              const SizedBox(width: 6),
              Text('Tu progreso: ${_formatProgress(c.myProgress ?? 0)}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            ])
          else
            SizedBox(width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    await ref.read(gamificationRepositoryProvider).joinChallenge(c.id);
                    ref.invalidate(challengesProvider);
                  } catch (e) {
                    messenger.showSnackBar(SnackBar(
                      content: Text(apiErrorMessage(e)), backgroundColor: AppTheme.error));
                  }
                },
                child: const Text('Unirse'),
              )),
        ])),
    );
  }

  Widget _info(IconData icon, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
    Icon(icon, size: 14, color: AppTheme.textSecondary),
    const SizedBox(width: 4),
    Text(text, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
  ]);
}
