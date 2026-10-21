import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/app_prefs.dart';
import '../../config/leagues.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/gamification.dart';
import '../../models/progress.dart';
import '../../models/recovery.dart';
import '../../models/ranking.dart';
import '../../models/user.dart';
import '../../providers/auth_provider.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/progress_provider.dart';
import '../../providers/ranking_provider.dart';
import '../../providers/stats_provider.dart';
import '../../providers/user_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../screens/coach/coach_screen.dart' show CoachAvatar;
import '../../screens/wrapped/wrapped_screen.dart' show monthNamesEs;
import '../../widgets/body_map.dart';
import '../../widgets/common/server_settings.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/muscle_rank_sheet.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/progress_widgets.dart';
import '../../widgets/recovery_widgets.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/symmetry_radar.dart';
import '../../widgets/ui/ui.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(myProfileProvider);
    ref.invalidate(weeklySummaryProvider);
    ref.invalidate(streakProvider);
    ref.invalidate(myRanksProvider);
    ref.invalidate(challengesProvider);
    ref.invalidate(progressProvider);
    ref.invalidate(recoveryProvider);
  }

  /// Once per closed week, celebrate a promotion or break the news of a demotion.
  Future<void> _maybeShowLeagueResult(BuildContext context, WidgetRef ref, Progress p) async {
    final userId = ref.read(currentUserIdProvider);
    final week = p.lastResultWeek;
    if (userId == null || week == null || (p.lastResult != 'PROMOTED' && p.lastResult != 'DEMOTED')) return;
    if (await AppPrefs.leagueResultSeen(userId) == week) return;
    await AppPrefs.markLeagueResultSeen(userId, week);
    if (!context.mounted) return;
    if (p.lastResult == 'PROMOTED') AppTheme.celebrate();
    await showDialog<void>(context: context, builder: (_) => LeagueResultDialog(progress: p));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(myProfileProvider, (_, next) {
      final p = next.valueOrNull;
      if (p != null && !p.onboardingCompleted) context.go('/setup');
    });
    ref.listen(progressProvider, (_, next) {
      final p = next.valueOrNull;
      if (p != null) _maybeShowLeagueResult(context, ref, p);
    });

    final profile = ref.watch(myProfileProvider);
    return Scaffold(
      body: SafeArea(bottom: false, child: RefreshIndicator(
        color: AppTheme.primary, backgroundColor: AppTheme.card,
        onRefresh: () => _refresh(ref),
        child: profile.when(
          loading: () => const _DashboardSkeleton(),
          error: (e, _) => ListView(children: [
            SizedBox(height: 460, child: ErrorState(apiErrorMessage(e), onRetry: () => _refresh(ref))),
            Center(child: TextButton.icon(
              onPressed: () async {
                await showServerSettingsDialog(context);
                _refresh(ref);
              },
              icon: const Icon(Icons.dns_rounded), label: const Text('Cambiar servidor'))),
          ]),
          data: (user) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
            children: [
              _Header(user: user),
              const SizedBox(height: 16),
              const _ProgressStrip(),
              const SizedBox(height: 16),
              _WeeklyHero(user: user),
              const SizedBox(height: 16),
              const _QuickStats(),
              const SizedBox(height: 12),
              const _SuggestionCard(),
              const _CoachCard(),
              const _BodySection(),
              const _WrappedBanner(),
              const _SymmetrySection(),
              const _ChallengeSection(),
            ].animate(interval: 70.ms).fadeIn(duration: 350.ms).slideY(begin: 0.08, curve: Curves.easeOut),
          ),
        ),
      )),
    );
  }
}

class _Header extends ConsumerWidget {
  final UserProfile user;
  const _Header({required this.user});

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 6) return 'Buenas noches';
    if (h < 13) return 'Buenos días';
    if (h < 21) return 'Buenas tardes';
    return 'Buenas noches';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final streak = ref.watch(streakProvider).valueOrNull?.currentStreak ?? 0;
    return Row(children: [
      Pressable(onTap: () => context.go('/profile'),
        child: AvatarWidget(imageUrl: user.profileImageUrl, name: user.name, radius: 24)),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_greeting, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
        Text(user.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          overflow: TextOverflow.ellipsis),
      ])),
      Pressable(
        onTap: () => context.push('/coach'),
        child: const CoachAvatar(size: 40),
      ),
      const SizedBox(width: 10),
      Pressable(
        onTap: () => context.go('/badges'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.card, borderRadius: BorderRadius.circular(20),
            border: Border.all(color: streak > 0 ? AppTheme.fire.withValues(alpha: 0.6) : AppTheme.border)),
          child: Row(children: [
            GradientIcon(Icons.local_fire_department_rounded, size: 22,
              gradient: streak > 0 ? AppTheme.fireGradient
                : const LinearGradient(colors: [AppTheme.textMuted, AppTheme.textMuted])),
            const SizedBox(width: 4),
            Text('$streak', style: AppTheme.display(22)),
          ]),
        ),
      ),
    ]);
  }
}

/// Level, XP bar and league position at a glance; opens the league table.
class _ProgressStrip extends ConsumerWidget {
  const _ProgressStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(progressProvider).valueOrNull;
    if (p == null) return const Skeleton(height: 84, radius: 22);
    final style = leagueStyle(p.league);
    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      onTap: () => context.go('/league'),
      child: Row(children: [
        LevelBadge(p.level.level, size: 54),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('NIVEL ${p.level.level}', style: AppTheme.label.copyWith(color: AppTheme.accent)),
            const Spacer(),
            Text('${p.level.levelXp}/${p.level.levelXpNeeded} XP',
              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
          ]),
          const SizedBox(height: 7),
          XpBar(p.level.fraction, height: 9),
          const SizedBox(height: 7),
          Text(p.leaguePosition > 0
              ? 'Liga ${style.label} · #${p.leaguePosition} de ${p.leagueSize} · ${p.weekXp} XP esta semana'
              : 'Liga ${style.label} · entrena para entrar en la clasificación',
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
        ])),
        const SizedBox(width: 12),
        LeagueEmblem(p.league, size: 40),
      ]),
    );
  }
}

class LeagueResultDialog extends StatelessWidget {
  final Progress progress;
  const LeagueResultDialog({super.key, required this.progress});

  @override
  Widget build(BuildContext context) {
    final promoted = progress.lastResult == 'PROMOTED';
    final style = leagueStyle(progress.league);
    return Dialog(
      backgroundColor: AppTheme.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: style.glow.withValues(alpha: 0.5))),
      child: Padding(padding: const EdgeInsets.fromLTRB(24, 28, 24, 20), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          Text(promoted ? '¡ASCENSO!' : 'SEMANA CERRADA',
            style: AppTheme.label.copyWith(color: promoted ? AppTheme.success : AppTheme.warning)),
          const SizedBox(height: 18),
          LeagueEmblem(progress.league, size: 104)
            .animate().scale(duration: 900.ms, curve: Curves.elasticOut)
            .then().shimmer(duration: 1200.ms, color: Colors.white.withValues(alpha: 0.6)),
          const SizedBox(height: 18),
          Text(promoted ? 'Subes a Liga ${style.label}' : 'Bajas a Liga ${style.label}',
            textAlign: TextAlign.center, style: AppTheme.display(32)),
          const SizedBox(height: 8),
          Text(
            progress.lastResultPosition != null
              ? 'Terminaste en el puesto #${progress.lastResultPosition} la semana pasada.'
                '${promoted ? ' ¡A por la siguiente!' : ' Esta semana se recupera.'}'
              : '',
            textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
          const SizedBox(height: 22),
          GradientButton(label: promoted ? '¡Vamos!' : 'A recuperarla',
            icon: Icons.bolt_rounded, onPressed: () => Navigator.pop(context)),
        ])),
    );
  }
}

class _WeeklyHero extends ConsumerWidget {
  final UserProfile user;
  const _WeeklyHero({required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(weeklySummaryProvider).valueOrNull;
    final active = ref.watch(activeWorkoutProvider).valueOrNull;
    final done = summary?.totalWorkouts ?? 0;
    final goal = user.weeklyGoal;
    final completed = done >= goal;
    final message = completed
        ? '¡Objetivo semanal cumplido! Todo lo que venga ahora es extra.'
        : done == 0 ? 'Tu semana empieza con el primer entreno. ¿Hoy?'
        : 'Te ${goal - done == 1 ? 'falta 1 entreno' : 'faltan ${goal - done} entrenos'} para tu objetivo.';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          colors: [Color(0xFF2A1F6B), Color(0xFF16163A), Color(0xFF0E2A45)],
          begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.35)),
        boxShadow: [BoxShadow(color: AppTheme.primary.withValues(alpha: 0.18), blurRadius: 30)],
      ),
      child: Column(children: [
        Row(children: [
          ProgressRing(value: goal == 0 ? 0 : done / goal, size: 108, stroke: 11,
            gradient: completed ? AppTheme.successGradient : AppTheme.brandGradient,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('$done/$goal', style: AppTheme.display(30)),
              Text('SEMANA', style: AppTheme.label.copyWith(fontSize: 9)),
            ])),
          const SizedBox(width: 18),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(completed ? 'SEMANA COMPLETADA' : 'OBJETIVO SEMANAL', style: AppTheme.label.copyWith(
              color: completed ? AppTheme.success : AppTheme.accent)),
            const SizedBox(height: 6),
            Text(message, style: const TextStyle(fontSize: 15, height: 1.35, fontWeight: FontWeight.w500)),
          ])),
        ]),
        const SizedBox(height: 18),
        GradientButton(
          label: active != null ? 'Continuar entrenamiento' : 'Empezar entrenamiento',
          icon: active != null ? Icons.timer_rounded : Icons.play_arrow_rounded,
          onPressed: () => context.go('/workout')),
      ]),
    );
  }
}

class _QuickStats extends ConsumerWidget {
  const _QuickStats();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(weeklySummaryProvider).valueOrNull;
    final streak = ref.watch(streakProvider).valueOrNull;
    return Row(children: [
      _tile(Icons.stacked_bar_chart_rounded, 'VOLUMEN', (summary?.totalVolume ?? 0) / 1000, 't', 1,
        AppTheme.brandGradient),
      const SizedBox(width: 10),
      _tile(Icons.emoji_events_rounded, 'RÉCORDS', (summary?.newPRs.length ?? 0).toDouble(), '', 0,
        const LinearGradient(colors: [Color(0xFFFFE27A), Color(0xFFE09A00)])),
      const SizedBox(width: 10),
      _tile(Icons.bolt_rounded, 'MULTIPLIC.', streak?.multiplier ?? 1, 'x', 1, AppTheme.fireGradient),
    ]);
  }

  Widget _tile(IconData icon, String label, double value, String suffix, int decimals, Gradient g) =>
    Expanded(child: AppCard(
      margin: EdgeInsets.zero, padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GradientIcon(icon, size: 22, gradient: g),
        const SizedBox(height: 10),
        FittedBox(fit: BoxFit.scaleDown,
          child: AnimatedCount(value, decimals: decimals, suffix: suffix, style: AppTheme.display(26))),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown,
          child: Text(label, maxLines: 1, style: AppTheme.label.copyWith(fontSize: 10))),
      ]),
    ));
}

/// Entry to the AI coach chat.
class _CoachCard extends StatelessWidget {
  const _CoachCard();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: AppCard(
      margin: EdgeInsets.zero,
      onTap: () => context.push('/coach'),
      child: Row(children: [
        const CoachAvatar(size: 46),
        const SizedBox(width: 14),
        const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('COACH IA', style: AppTheme.label),
          SizedBox(height: 2),
          Text('Pregúntale lo que quieras', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          Text('Conoce tus récords, tus rangos y tu recuperación',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
        ])),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: AppTheme.primary.withValues(alpha: 0.18), shape: BoxShape.circle),
          child: const Icon(Icons.chat_bubble_rounded, color: AppTheme.primary, size: 18)),
      ]),
    ),
  );
}

/// Entry to the monthly Wrapped stories.
class _WrappedBanner extends StatelessWidget {
  const _WrappedBanner();

  @override
  Widget build(BuildContext context) {
    final p = wrappedPeriod();
    final name = monthNamesEs[p.month - 1];
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Pressable(
        onTap: () { AppTheme.tap(); context.push('/wrapped?y=${p.year}&m=${p.month}'); },
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(colors: [Color(0xFF3B1E9E), Color(0xFFFF4D8D), Color(0xFFFF8A00)],
              begin: Alignment.topLeft, end: Alignment.bottomRight),
            boxShadow: [BoxShadow(color: AppTheme.hot.withValues(alpha: 0.3), blurRadius: 24)]),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('CARVIGYM WRAPPED', style: AppTheme.label.copyWith(color: Colors.white70)),
              const SizedBox(height: 2),
              Text('Tu $name en historias', style: AppTheme.display(28)),
              const Text('Tus números, tu ejercicio estrella y tu perfil del mes',
                style: TextStyle(fontSize: 12, color: Colors.white70)),
            ])),
            Container(
              width: 46, height: 46,
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded, color: Color(0xFF3B1E9E), size: 30)),
          ]),
        ).animate(onPlay: (c) => c.repeat()).shimmer(delay: 2500.ms, duration: 1800.ms,
          color: Colors.white.withValues(alpha: 0.25)),
      ),
    );
  }
}

/// What to train today, from the recovery of each muscle; one tap starts it.
class _SuggestionCard extends ConsumerWidget {
  const _SuggestionCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(recoveryProvider).valueOrNull?.suggestion;
    if (s == null) return const SizedBox.shrink();
    final active = ref.watch(activeWorkoutProvider).valueOrNull != null;
    final color = recoveryColor(s.readiness);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionHeader('Hoy te recomendamos'),
      AppCard(
        glow: s.isRest ? null : color,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.isRest ? 'RECUPERACIÓN' : 'ENTRENO SUGERIDO',
                style: AppTheme.label.copyWith(color: color)),
              const SizedBox(height: 2),
              Text(s.title, style: AppTheme.display(34)),
              const SizedBox(height: 2),
              Text(s.reason, style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary, height: 1.35)),
            ])),
            const SizedBox(width: 12),
            ProgressRing(value: s.readiness / 100, size: 64, stroke: 7,
              gradient: LinearGradient(colors: [color, Color.lerp(color, Colors.white, 0.3)!]),
              child: s.isRest
                ? Icon(Icons.bedtime_rounded, color: color)
                : Text('${s.readiness}', style: AppTheme.display(22))),
          ]),
          if (!s.isRest) ...[
            const SizedBox(height: 14),
            SizedBox(height: 96, child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: s.exercises.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final e = s.exercises[i];
                return Pressable(
                  onTap: () => showTechniqueSheet(context, exerciseId: e.exerciseId, name: e.name,
                    muscleGroup: e.muscleGroup, category: e.category),
                  child: SizedBox(width: 76, child: Column(children: [
                    ExercisePhoto(e.name, width: 64, height: 64, radius: 16, shade: false),
                    const SizedBox(height: 6),
                    Text('${e.sets}×${e.reps}', style: AppTheme.display(15, color: AppTheme.textSecondary)),
                  ])),
                ).animate().fadeIn(delay: (80 * i).ms).scale(begin: const Offset(0.9, 0.9));
              },
            )),
            const SizedBox(height: 12),
            GradientButton(
              label: active ? 'Ya tienes un entreno en curso' : 'Empezar ${s.title.toLowerCase()}',
              icon: Icons.play_arrow_rounded,
              onPressed: active ? null : () {
                AppTheme.impact();
                ref.read(activeWorkoutProvider.notifier).start(plan: [
                  for (final e in s.exercises)
                    PlannedExercise(exerciseId: e.exerciseId, name: e.name, muscleGroup: e.muscleGroup,
                      targetSets: e.sets, targetReps: '${e.reps}', restSeconds: e.restSeconds),
                ]);
                context.go('/workout');
              }),
          ],
        ]),
      ),
    ]);
  }
}

class _BodySection extends ConsumerStatefulWidget {
  const _BodySection();

  @override
  ConsumerState<_BodySection> createState() => _BodySectionState();
}

class _BodySectionState extends ConsumerState<_BodySection> {
  bool _recoveryMode = false;

  @override
  Widget build(BuildContext context) {
    final ranks = ref.watch(myRanksProvider).valueOrNull ?? const <UserRank>[];
    final byMuscle = {for (final r in ranks) r.muscleGroup: r};
    final best = ranks.isEmpty ? null
        : ranks.reduce((a, b) => a.rankPoints >= b.rankPoints ? a : b);
    final recovery = ref.watch(recoveryProvider).valueOrNull;
    final byRecovery = recovery?.byMuscle ?? const <String, MuscleRecovery>{};

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionHeader('Tu cuerpo', action: 'Ranking', onAction: () => context.go('/ranking')),
      AppCard(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
        child: Column(children: [
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Rangos'), icon: Icon(Icons.military_tech_rounded, size: 18)),
              ButtonSegment(value: true, label: Text('Recuperación'), icon: Icon(Icons.healing_rounded, size: 18)),
            ],
            selected: {_recoveryMode},
            onSelectionChanged: (v) { AppTheme.tap(); setState(() => _recoveryMode = v.first); },
          ),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: BodyMap(
              key: ValueKey(_recoveryMode),
              height: 280,
              ranks: {for (final r in ranks) r.muscleGroup: r.currentRank},
              colors: _recoveryMode
                ? {for (final m in muscleNames.keys) m: recoveryColor(byRecovery[m]?.recovery ?? 100)}
                : null,
              onMuscleTap: (m) => _recoveryMode
                ? showMuscleRecoverySheet(context, m, byRecovery[m])
                : showMuscleRankSheet(context, m, byMuscle[m])),
          ),
          const SizedBox(height: 14),
          if (_recoveryMode) ...[
            const RecoveryLegend(),
            if (recovery != null) ...[
              const SizedBox(height: 10),
              Text('Recuperación global: ${recovery.overall}%',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ]
          else if (best == null)
            const Text('Toca un músculo para ver su rango. Entrena para iluminarlos.',
              textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary, fontSize: 13))
          else Row(children: [
            RankEmblem(best.currentRank, size: 40),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('MÚSCULO MÁS FUERTE', style: AppTheme.label),
              Text('${muscleName(best.muscleGroup)} · ${RankInfo.of(best.currentRank).label}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            ])),
            Text('${ranks.length}/14', style: AppTheme.display(22, color: AppTheme.textSecondary)),
          ]),
        ]),
      ),
    ]);
  }
}

class _SymmetrySection extends ConsumerWidget {
  const _SymmetrySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ranks = ref.watch(myRanksProvider).valueOrNull ?? const <UserRank>[];
    if (ranks.isEmpty) return const SizedBox.shrink();
    final score = symmetryScore(ranks);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionHeader('Simetría'),
      AppCard(child: Column(children: [
        Row(children: [
          ProgressRing(value: score / 100, size: 64, stroke: 7,
            gradient: score >= 70 ? AppTheme.successGradient : AppTheme.brandGradient,
            child: Text('$score', style: AppTheme.display(22))),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('EQUILIBRIO MUSCULAR', style: AppTheme.label),
            const SizedBox(height: 4),
            Text(score >= 80 ? 'Desarrollo muy equilibrado. ¡Sigue así!'
                : 'Tu punto débil: ${weakestZone(ranks)}. Dale prioridad esta semana.',
              style: const TextStyle(fontSize: 13, height: 1.35)),
          ])),
        ]),
        const SizedBox(height: 8),
        SymmetryRadar(ranks: ranks),
      ])),
    ]);
  }
}

class _ChallengeSection extends ConsumerWidget {
  const _ChallengeSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(challengesProvider).valueOrNull ?? const <Challenge>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final c = list.firstWhere((c) => c.joined, orElse: () => list.first);
    final end = c.endDate != null ? DateTime.tryParse(c.endDate!) : null;
    final daysLeft = end == null ? null : end.difference(DateTime.now()).inDays + 1;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionHeader('Reto activo', action: 'Ver todos', onAction: () => context.go('/challenges')),
      AppCard(
        glow: c.joined ? AppTheme.accent : null,
        onTap: () => context.go('/challenges'),
        child: Row(children: [
          IconBadge(c.type == 'WEEKLY' ? Icons.date_range_rounded : Icons.calendar_month_rounded,
            gradient: AppTheme.successGradient),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(c.joined
                ? 'Tu progreso: ${(c.myProgress ?? 0).toStringAsFixed(0)} · ${c.participantCount} participantes'
                : '${c.participantCount} participantes · ¡únete!',
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
          ])),
          if (daysLeft != null) Column(children: [
            Text('$daysLeft', style: AppTheme.display(24)),
            Text(daysLeft == 1 ? 'DÍA' : 'DÍAS', style: AppTheme.label.copyWith(fontSize: 9)),
          ]),
        ]),
      ),
    ]);
  }
}

class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: const [
      Skeleton(height: 48, radius: 24),
      SizedBox(height: 20),
      Skeleton(height: 210, radius: 28),
      SizedBox(height: 16),
      Skeleton(height: 96, radius: 20),
      SizedBox(height: 16),
      Skeleton(height: 340, radius: 22),
    ],
  );
}

