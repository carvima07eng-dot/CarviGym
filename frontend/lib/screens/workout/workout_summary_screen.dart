import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/progress.dart';
import '../../providers/social_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/social_repository.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/progress_widgets.dart';
import '../../widgets/ui/aurora_background.dart';
import '../../widgets/ui/ui.dart';

class WorkoutSummaryScreen extends ConsumerStatefulWidget {
  final WorkoutResult result;
  const WorkoutSummaryScreen({super.key, required this.result});

  @override
  ConsumerState<WorkoutSummaryScreen> createState() => _WorkoutSummaryScreenState();
}

class _WorkoutSummaryScreenState extends ConsumerState<WorkoutSummaryScreen> {
  final _confetti = ConfettiController(duration: const Duration(seconds: 2));
  bool _shared = false;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppTheme.celebrate();
      _confetti.play();
    });
  }

  @override
  void dispose() { _confetti.dispose(); super.dispose(); }

  String get _headline {
    final r = widget.result;
    if (r.rankChanges.any((c) => c.from != null && c.from != c.to)) return '¡Has subido de rango!';
    if (r.xp?.leveledUp ?? false) return '¡Nivel ${r.xp!.levelAfter}!';
    if (r.records.isNotEmpty) return '¡Nuevo récord personal!';
    if (r.streak >= 3) return '¡Racha de ${r.streak} días!';
    return '¡Entreno completado!';
  }

  Future<void> _share() async {
    final r = widget.result;
    final w = r.workout;
    final exercises = w.sets.map((s) => s.exerciseName).toSet();
    final lines = [
      'Entreno completado: ${w.sets.length} series · ${w.totalVolume.toStringAsFixed(0)} kg de volumen'
          '${w.durationMinutes != null ? ' en ${w.durationMinutes} min' : ''}.',
      'Ejercicios: ${exercises.join(', ')}.',
      for (final pr in r.records) 'Nuevo PR en ${pr.exerciseName}: ${pr.oneRM.toStringAsFixed(1)} kg (1RM).',
      for (final c in r.rankChanges.where((c) => c.from != null && c.from != c.to))
        '${muscleName(c.muscle)} sube a ${RankInfo.of(c.to).label}.',
    ];
    setState(() => _sharing = true);
    try {
      await ref.read(socialRepositoryProvider).createPost(
        content: lines.join('\n'), referenceId: w.id, postType: 'WORKOUT_SUMMARY');
      ref.invalidate(feedProvider(0));
      AppTheme.impact();
      setState(() => _shared = true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
    }
    if (mounted) setState(() => _sharing = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final w = r.workout;
    final upgrades = r.rankChanges.where((c) => c.from == null || c.from != c.to).toList();
    final gains = r.rankChanges.where((c) => c.from != null && c.from == c.to).toList();

    return Scaffold(
      body: AuroraBackground(
        colors: const [AppTheme.primary, AppTheme.success, AppTheme.fire],
        child: Stack(children: [
          SafeArea(child: ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 32), children: [
            Center(child: Container(
              width: 110, height: 110,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: AppTheme.successGradient,
                boxShadow: [BoxShadow(color: AppTheme.success.withValues(alpha: 0.5), blurRadius: 40)]),
              child: const Icon(Icons.emoji_events_rounded, size: 58, color: Colors.white),
            ).animate().scale(duration: 700.ms, curve: Curves.elasticOut)),
            const SizedBox(height: 20),
            Text(_headline, textAlign: TextAlign.center, style: AppTheme.display(42))
              .animate().fadeIn(delay: 200.ms).slideY(begin: 0.3),
            const SizedBox(height: 6),
            Text(r.streak > 0 ? 'Racha actual: ${r.streak} ${r.streak == 1 ? 'día' : 'días'}' : '',
              textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
            const SizedBox(height: 24),
            Row(children: [
              _stat(Icons.timer_rounded, 'MINUTOS', (w.durationMinutes ?? 0).toDouble(), ''),
              const SizedBox(width: 10),
              _stat(Icons.stacked_bar_chart_rounded, 'VOLUMEN', w.totalVolume, ' kg'),
              const SizedBox(width: 10),
              _stat(Icons.repeat_rounded, 'SERIES', w.sets.length.toDouble(), ''),
            ]).animate().fadeIn(delay: 350.ms),
            if (r.xp != null) ...[
              const SizedBox(height: 16),
              _XpCard(award: r.xp!).animate().fadeIn(delay: 420.ms).slideY(begin: 0.1),
            ],
            if (upgrades.isNotEmpty) ...[
              const SectionHeader('Rangos'),
              for (final (i, c) in upgrades.indexed)
                _RankUpCard(change: c).animate().fadeIn(delay: (450 + i * 120).ms).slideX(begin: 0.15),
            ],
            if (gains.isNotEmpty) ...[
              const SectionHeader('Puntos ganados'),
              AppCard(child: Column(children: [
                for (final c in gains) Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    RankEmblem(c.to, size: 32, glow: false),
                    const SizedBox(width: 12),
                    Expanded(child: Text(muscleName(c.muscle), style: const TextStyle(fontWeight: FontWeight.w600))),
                    Text(c.pointsGained >= 0 ? '+${c.pointsGained} pts' : '${c.pointsGained} pts',
                      style: TextStyle(color: c.pointsGained >= 0 ? AppTheme.success : AppTheme.textSecondary,
                        fontWeight: FontWeight.w700)),
                  ]),
                ),
              ])).animate().fadeIn(delay: 500.ms),
            ],
            if (r.records.isNotEmpty) ...[
              const SectionHeader('Récords personales'),
              for (final (i, pr) in r.records.indexed)
                AppCard(glow: AppTheme.warning, child: Row(children: [
                  Stack(clipBehavior: Clip.none, children: [
                    ExercisePhoto(pr.exerciseName, width: 56, height: 56, radius: 14, shade: false),
                    Positioned(right: -6, bottom: -6, child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(gradient: AppTheme.fireGradient, shape: BoxShape.circle),
                      child: const Icon(Icons.emoji_events_rounded, size: 14, color: Colors.white))),
                  ]),
                  const SizedBox(width: 16),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(pr.exerciseName, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('${pr.weight.toStringAsFixed(1)} kg × ${pr.reps} · antes ${pr.previous.toStringAsFixed(1)} kg',
                      style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                  ])),
                  Text(pr.oneRM.toStringAsFixed(1), style: AppTheme.display(26, color: AppTheme.warning)),
                ])).animate().fadeIn(delay: (550 + i * 120).ms).slideX(begin: 0.15),
            ],
            if (r.newBadges.isNotEmpty) ...[
              const SectionHeader('Insignias desbloqueadas'),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final b in r.newBadges) Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: AppTheme.card, borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.warning.withValues(alpha: 0.6))),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const GradientIcon(Icons.workspace_premium_rounded,
                      gradient: LinearGradient(colors: [Color(0xFFFFE27A), Color(0xFFE09A00)])),
                    const SizedBox(width: 8),
                    Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                ).animate().scale(delay: 650.ms, duration: 500.ms, curve: Curves.elasticOut),
              ]),
            ],
            const SizedBox(height: 28),
            GradientButton(
              label: _shared ? 'Compartido en tu feed' : 'Compartir en el feed',
              icon: _shared ? Icons.check_rounded : Icons.ios_share_rounded,
              loading: _sharing,
              gradient: _shared ? AppTheme.successGradient : AppTheme.brandGradient,
              onPressed: _shared ? null : _share),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: () => context.go('/'), child: const Text('Volver al inicio')),
          ])),
          Align(alignment: Alignment.topCenter, child: ConfettiWidget(
            confettiController: _confetti, blastDirectionality: BlastDirectionality.explosive,
            numberOfParticles: 50, gravity: 0.2, maxBlastForce: 30, minBlastForce: 10,
            colors: const [AppTheme.primary, AppTheme.accent, AppTheme.warning, AppTheme.hot, AppTheme.success],
          )),
        ]),
      ),
    );
  }

  Widget _stat(IconData icon, String label, double value, String suffix) => Expanded(child: AppCard(
    margin: EdgeInsets.zero, padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(children: [
      GradientIcon(icon, size: 22),
      const SizedBox(height: 8),
      AnimatedCount(value, suffix: suffix, style: AppTheme.display(24)),
      const SizedBox(height: 2),
      Text(label, style: AppTheme.label.copyWith(fontSize: 10)),
    ]),
  ));
}

class _XpCard extends StatelessWidget {
  final XpAward award;
  const _XpCard({required this.award});

  @override
  Widget build(BuildContext context) {
    final level = award.level;
    // Where the bar starts: empty after a level-up, otherwise where it was before this workout.
    final from = award.leveledUp || level.levelXpNeeded == 0
        ? 0.0 : ((level.levelXp - award.total) / level.levelXpNeeded).clamp(0.0, 1.0);
    return AppCard(
      glow: AppTheme.primary,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const GradientIcon(Icons.bolt_rounded, size: 34),
          const SizedBox(width: 6),
          AnimatedCount(award.total.toDouble(), style: AppTheme.display(46)),
          const SizedBox(width: 6),
          Padding(padding: const EdgeInsets.only(bottom: 8),
            child: Text('XP', style: AppTheme.display(22, color: AppTheme.accent))),
          const Spacer(),
          if (award.multiplier > 1) Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(gradient: AppTheme.fireGradient, borderRadius: BorderRadius.circular(12)),
            child: Text('x${award.multiplier.toStringAsFixed(1)}',
              style: const TextStyle(fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 10),
        for (final (i, item) in award.items.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(child: Text(item.label, style: const TextStyle(color: AppTheme.textSecondary))),
              Text('+${item.amount}', style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.success)),
            ]),
          ).animate().fadeIn(delay: (600 + 110 * i).ms).slideX(begin: 0.1),
        const Divider(height: 24, color: AppTheme.border),
        Row(children: [
          LevelBadge(award.levelAfter, size: 48),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('NIVEL ${award.levelAfter}', style: AppTheme.label.copyWith(color: AppTheme.accent)),
              const Spacer(),
              Text('${level.levelXp}/${level.levelXpNeeded} XP',
                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ]),
            const SizedBox(height: 8),
            XpBar(level.fraction, from: from),
          ])),
        ]),
        if (award.leveledUp) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(gradient: AppTheme.brandGradient, borderRadius: BorderRadius.circular(16)),
            child: Text('¡NIVEL ${award.levelAfter} DESBLOQUEADO!', textAlign: TextAlign.center,
              style: AppTheme.display(24)),
          ).animate().scale(delay: 1300.ms, duration: 700.ms, curve: Curves.elasticOut)
            .then().shimmer(duration: 1500.ms, color: Colors.white.withValues(alpha: 0.5)),
        ],
      ]),
    );
  }
}

class _RankUpCard extends StatelessWidget {
  final RankChange change;
  const _RankUpCard({required this.change});

  @override
  Widget build(BuildContext context) {
    final to = RankInfo.of(change.to);
    return AppCard(
      glow: to.style.glow,
      child: Row(children: [
        if (change.from != null) ...[
          RankEmblem(change.from!, size: 44, glow: false),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8),
            child: Icon(Icons.arrow_forward_rounded, color: AppTheme.textSecondary)),
        ],
        RankEmblem(change.to, size: 56)
          .animate(onPlay: (c) => c.repeat(reverse: true)).scaleXY(end: 1.08, duration: 900.ms),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(muscleName(change.muscle), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          Text(change.from == null ? 'Rango desbloqueado: ${to.label}' : '¡Ahora eres ${to.label}!',
            style: TextStyle(color: to.style.main, fontWeight: FontWeight.w600, fontSize: 13)),
        ])),
      ]),
    );
  }
}
