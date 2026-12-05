import 'package:flutter/material.dart' hide Badge;
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/theme.dart';
import '../../models/gamification.dart';
import '../../providers/gamification_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/ui/ui.dart';

const _categories = {
  'STRENGTH': ('Fuerza', Icons.fitness_center_rounded, [Color(0xFFFF8BE3), Color(0xFF7A3DFF)]),
  'CONSISTENCY': ('Constancia', Icons.local_fire_department_rounded, [Color(0xFFFFB800), Color(0xFFFF3D54)]),
  'SOCIAL': ('Social', Icons.people_alt_rounded, [Color(0xFF00D9FF), Color(0xFF3D62FF)]),
  'SPECIAL': ('Especiales', Icons.auto_awesome_rounded, [Color(0xFF22D39B), Color(0xFF00B4D8)]),
};

class BadgesScreen extends ConsumerWidget {
  const BadgesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final badges = ref.watch(badgesProvider);
    final streak = ref.watch(streakProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Logros', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: ResponsiveContainer(
        maxWidth: 1080,
        child: badges.when(
          loading: () => const ListCardsSkeleton(count: 4, height: 110),
          error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(badgesProvider)),
          data: (list) {
            final unlocked = list.where((b) => b.unlocked).length;
            final groups = <String, List<Badge>>{};
            for (final b in list) {
              groups.putIfAbsent(b.category.toUpperCase(), () => []).add(b);
            }
            return RefreshIndicator(
              color: brand.primary,
              backgroundColor: AppTheme.card,
              onRefresh: () async {
                await Future.wait([
                  ref.refresh(badgesProvider.future).then<void>((_) {}, onError: (_) {}),
                  ref.refresh(streakProvider.future).then<void>((_) {}, onError: (_) {}),
                ]);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                children: [
                if (streak != null) _StreakCard(streak: streak),
                AppCard(child: Row(children: [
                  ProgressRing(value: list.isEmpty ? 0 : unlocked / list.length, size: 72, stroke: 8,
                    child: Text('$unlocked', style: AppTheme.display(26))),
                  const SizedBox(width: 16),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('INSIGNIAS', style: AppTheme.label),
                    Text('$unlocked de ${list.length} desbloqueadas', style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    const Text('Toca una insignia para ver cómo conseguirla.',
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                  ])),
                ])),
                for (final entry in groups.entries) ...[
                  SectionHeader(_categories[entry.key]?.$1 ?? entry.key),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 156,
                      mainAxisExtent: 156,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                    ),
                    itemCount: entry.value.length,
                    itemBuilder: (_, i) {
                      final tile = _BadgeTile(badge: entry.value[i]);
                      return disableAnimations
                          ? tile
                          : tile
                              .animate()
                              .fadeIn(delay: (40 * i.clamp(0, 8)).ms)
                              .scale(begin: const Offset(0.9, 0.9));
                    },
                  ),
                ],
              ]),
            );
          },
        ),
      ),
    );
  }
}

class _StreakCard extends StatelessWidget {
  final Streak streak;
  const _StreakCard({required this.streak});

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    const flame = GradientIcon(
      Icons.local_fire_department_rounded,
      size: 64,
      gradient: AppTheme.fireGradient,
    );

    return AppCard(
      glow: streak.currentStreak > 0 ? AppTheme.fire : null,
      gradient: const LinearGradient(colors: [Color(0xFF3A1A0A), Color(0xFF1A1A2A)]),
      child: Row(children: [
        if (disableAnimations)
          flame
        else
          flame
              .animate(onPlay: (c) => c.repeat(reverse: true))
              .scaleXY(end: 1.1, duration: 700.ms, curve: Curves.easeInOut),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${streak.currentStreak}', style: AppTheme.display(52)),
            const SizedBox(width: 6),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  streak.currentStreak == 1 ? 'día de racha' : 'días de racha',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.textSecondary),
                ),
              ),
            ),
          ]),
          Text('Mejor racha: ${streak.longestStreak} · Multiplicador ${streak.multiplier.toStringAsFixed(1)}x',
            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
        ])),
      ]),
    );
  }
}

class _BadgeTile extends StatelessWidget {
  final Badge badge;
  const _BadgeTile({required this.badge});

  @override
  Widget build(BuildContext context) {
    final cat = _categories[badge.category.toUpperCase()] ?? _categories['SPECIAL']!;
    final colors = cat.$3;
    final on = badge.unlocked;
    return Pressable(
      borderRadius: BorderRadius.circular(18),
      onTap: () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: _medal(colors, cat.$2, on, 72),
          title: Text(badge.name, textAlign: TextAlign.center),
          content: Text(
            on ? '${badge.description}\n\n¡Desbloqueada!' : badge.description,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppTheme.card, borderRadius: BorderRadius.circular(18),
          border: Border.all(color: on ? colors.first.withValues(alpha: 0.6) : AppTheme.border),
          boxShadow: on ? [BoxShadow(color: colors.last.withValues(alpha: 0.25), blurRadius: 16)] : null),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          _medal(colors, cat.$2, on, 48),
          const SizedBox(height: 8),
          Text(badge.name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
              color: on ? AppTheme.textPrimary : AppTheme.textMuted)),
        ]),
      ),
    );
  }

  Widget _medal(List<Color> colors, IconData icon, bool on, double size) => Container(
    width: size, height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: on ? LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
      color: on ? null : AppTheme.cardHigh),
    child: Icon(
      on ? icon : Icons.lock_rounded,
      color: on ? pickOnGradient(colors) : AppTheme.textMuted,
      size: size * 0.48,
    ),
  );
}
