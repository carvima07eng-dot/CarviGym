import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/theme.dart';
import '../../providers/gamification_provider.dart';
import '../../widgets/common/loading_widget.dart';

class BadgesScreen extends ConsumerWidget {
  const BadgesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final badges = ref.watch(badgesProvider);
    final streak = ref.watch(streakProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Logros')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          streak.when(
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
            data: (s) => Card(
              child: Padding(padding: const EdgeInsets.all(16),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                  Column(children: [
                    const Icon(Icons.local_fire_department, color: Colors.orange, size: 40),
                    const SizedBox(height: 8),
                    Text('${s.currentStreak}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                    const Text('Racha actual', style: TextStyle(color: AppTheme.textSecondary)),
                  ]),
                  Column(children: [
                    const Icon(Icons.star, color: Colors.amber, size: 40),
                    const SizedBox(height: 8),
                    Text('${s.longestStreak}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                    const Text('Mejor racha', style: TextStyle(color: AppTheme.textSecondary)),
                  ]),
                  Column(children: [
                    const Icon(Icons.speed, color: AppTheme.accent, size: 40),
                    const SizedBox(height: 8),
                    Text('${s.multiplier.toStringAsFixed(1)}x', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                    const Text('Multiplicador', style: TextStyle(color: AppTheme.textSecondary)),
                  ]),
                ])),
            ),
          ),
          const SizedBox(height: 24),
          const Text('Insignias', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          badges.when(
            loading: () => const LoadingWidget(),
            error: (e, _) => Center(child: Text('$e')),
            data: (list) => GridView.builder(
              shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.8),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final b = list[i];
                return Card(
                  color: b.unlocked ? AppTheme.card : AppTheme.surface.withValues(alpha: 0.5),
                  child: Padding(padding: const EdgeInsets.all(8),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(b.unlocked ? Icons.emoji_events : Icons.lock,
                        color: b.unlocked ? Colors.amber : AppTheme.textSecondary, size: 36),
                      const SizedBox(height: 8),
                      Text(b.name, textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
                          color: b.unlocked ? AppTheme.textPrimary : AppTheme.textSecondary)),
                      const SizedBox(height: 4),
                      Text(b.description, textAlign: TextAlign.center, maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 9, color: AppTheme.textSecondary)),
                    ])),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}
