import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:percent_indicator/linear_percent_indicator.dart';
import '../../config/theme.dart';
import '../../providers/gamification_provider.dart';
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
        error: (e, _) => Center(child: Text('$e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(child: Text('No hay desafíos activos',
              style: TextStyle(color: AppTheme.textSecondary)));
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16), itemCount: list.length,
            itemBuilder: (_, i) {
              final c = list[i];
              final progress = c.currentProgress ?? 0;
              final pct = c.targetValue > 0 ? (progress / c.targetValue).clamp(0.0, 1.0) : 0.0;

              return Card(
                child: Padding(padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(c.scope == 'WEEKLY' ? Icons.date_range : Icons.calendar_month,
                        color: AppTheme.accent),
                      const SizedBox(width: 8),
                      Expanded(child: Text(c.title,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                      Chip(label: Text(c.scope, style: const TextStyle(fontSize: 10)),
                        backgroundColor: AppTheme.primary.withValues(alpha: 0.2)),
                    ]),
                    const SizedBox(height: 8),
                    Text(c.description, style: const TextStyle(color: AppTheme.textSecondary)),
                    const SizedBox(height: 12),
                    LinearPercentIndicator(
                      lineHeight: 10, percent: pct,
                      progressColor: AppTheme.primary,
                      backgroundColor: AppTheme.surface,
                      barRadius: const Radius.circular(5),
                    ),
                    const SizedBox(height: 4),
                    Text('${progress.toStringAsFixed(0)} / ${c.targetValue.toStringAsFixed(0)}',
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                    const SizedBox(height: 8),
                    Text('${c.participantCount} participantes',
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                    if (!c.joined) ...[
                      const SizedBox(height: 8),
                      SizedBox(width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () async {
                            await ref.read(gamificationRepositoryProvider).joinChallenge(c.id);
                            ref.invalidate(challengesProvider);
                          },
                          child: const Text('Unirse'),
                        )),
                    ],
                  ])),
              );
            },
          );
        },
      ),
    );
  }
}
