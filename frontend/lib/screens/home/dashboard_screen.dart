import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/app_prefs.dart';
import '../../config/leagues.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../models/boss.dart';
import '../../models/gamification.dart';
import '../../models/organization.dart';
import '../../models/program.dart';
import '../../models/progress.dart';
import '../../models/recovery.dart';
import '../../models/ranking.dart';
import '../../models/user.dart';
import '../../models/wellness.dart';
import '../../providers/auth_provider.dart';
import '../../providers/boss_provider.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/organization_provider.dart';
import '../../providers/program_provider.dart';
import '../../providers/progress_provider.dart';
import '../../providers/ranking_provider.dart';
import '../../providers/stats_provider.dart';
import '../../providers/user_provider.dart';
import '../../providers/wellness_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/stats_repository.dart';
import '../../screens/coach/coach_screen.dart' show CoachAvatar;
import '../../screens/profile/athlete_card_screen.dart' show AthleteRatings;
import '../../screens/wellness/wellness_screen.dart'
    show readinessTierColor, readinessTierGradient;
import '../../screens/wrapped/wrapped_screen.dart' show monthNamesEs;
import '../../widgets/body_map.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/server_settings.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/muscle_rank_sheet.dart';
import '../../widgets/progress_widgets.dart';
import '../../widgets/recovery_widgets.dart';
import '../../widgets/symmetry_radar.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';

/// Formats an ISO date string (`yyyy-MM-dd` or ISO-8601 timestamp) as `dd/MM/yyyy` in Spanish.
String formatDateEs(String? raw) {
  if (raw == null || raw.trim().isEmpty) return '';
  final dt = DateTime.tryParse(raw.trim());
  if (dt == null) return raw;
  final dd = dt.day.toString().padLeft(2, '0');
  final mm = dt.month.toString().padLeft(2, '0');
  return '$dd/$mm/${dt.year}';
}

/// Computes calendar days remaining until [endDateRaw] using UTC date-only math
/// so `endDate - 1` returns `1`, `endDate` (today) returns `0`, and past dates return `< 0`.
int? challengeCalendarDaysRemaining(String? endDateRaw, {DateTime? now}) {
  if (endDateRaw == null || endDateRaw.trim().isEmpty) return null;
  final parsed = DateTime.tryParse(endDateRaw.trim());
  if (parsed == null) return null;
  final current = now ?? DateTime.now();
  final todayUtc = DateTime.utc(current.year, current.month, current.day);
  final endUtc = DateTime.utc(parsed.year, parsed.month, parsed.day);
  return endUtc.difference(todayUtc).inDays;
}

String _orgTypeBadge(String orgType) => switch (orgType.toUpperCase()) {
      'CORPORATE' => 'CORPORATIVO',
      'STUDIO' => 'ESTUDIO',
      'CHAIN' => 'CADENA',
      _ => 'GIMNASIO',
    };

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    final futures = <Future<dynamic>>[
      ref.refresh(myProfileProvider.future),
      ref.refresh(weeklySummaryProvider.future),
      ref.refresh(streakProvider.future),
      ref.refresh(myRanksProvider.future),
      ref.refresh(challengesProvider.future),
      ref.refresh(progressProvider.future),
      ref.refresh(recoveryProvider.future),
      ref.refresh(currentBossProvider.future),
      ref.refresh(myOrganizationsProvider.future),
      ref.refresh(wellnessOverviewProvider.future),
      ref.refresh(activeProgramProvider.future),
    ];
    await Future.wait(futures.map((f) => f.then<void>((_) {}, onError: (_) {})));
  }

  static final Set<String> _leagueDialogPending = {};

  /// Once per closed week, celebrate a promotion or break the news of a demotion.
  Future<void> _maybeShowLeagueResult(BuildContext context, WidgetRef ref, Progress p) async {
    final userId = ref.read(currentUserIdProvider);
    final week = p.lastResultWeek;
    if (userId == null || week == null || (p.lastResult != 'PROMOTED' && p.lastResult != 'DEMOTED')) return;
    final key = '$userId:$week';
    if (!_leagueDialogPending.add(key)) return;
    try {
      if (await AppPrefs.leagueResultSeen(userId) == week) return;
      await AppPrefs.markLeagueResultSeen(userId, week);
      if (!context.mounted) return;
      if (p.lastResult == 'PROMOTED') AppTheme.celebrate();
      await showDialog<void>(context: context, builder: (_) => LeagueResultDialog(progress: p));
    } finally {
      _leagueDialogPending.remove(key);
    }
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

    final loadedProgress = ref.read(progressProvider).valueOrNull;
    if (loadedProgress != null &&
        loadedProgress.lastResultWeek != null &&
        (loadedProgress.lastResult == 'PROMOTED' || loadedProgress.lastResult == 'DEMOTED')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) _maybeShowLeagueResult(context, ref, loadedProgress);
      });
    }

    final profile = ref.watch(myProfileProvider);
    final loadedProfile = profile.valueOrNull;
    if (loadedProfile != null && !loadedProfile.onboardingCompleted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final router = GoRouter.maybeOf(context);
        if (router != null && router.routerDelegate.currentConfiguration.uri.path != '/setup') {
          context.go('/setup');
        }
      });
    }

    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: brand.primary,
          backgroundColor: AppTheme.card,
          onRefresh: () => _refresh(ref),
          child: profile.when(
            loading: () => const DashboardSkeleton(),
            error: (e, _) => ListView(children: [
              SizedBox(
                height: 460,
                child: ErrorState(apiErrorMessage(e), onRetry: () => _refresh(ref)),
              ),
              Center(
                child: TextButton.icon(
                  onPressed: () async {
                    await showServerSettingsDialog(context);
                    if (context.mounted) _refresh(ref);
                  },
                  icon: const Icon(Icons.dns_rounded),
                  label: const Text('Cambiar servidor'),
                ),
              ),
            ]),
            data: (user) => LayoutBuilder(
              builder: (context, constraints) {
                final isDesktop = constraints.maxWidth >= 960;
                final hPad = constraints.maxWidth < 400 ? 16.0 : 20.0;

                if (isDesktop) {
                  final desktopTopRaw = <Widget>[
                    _Header(user: user),
                    const Padding(
                      padding: EdgeInsets.only(top: 14),
                      child: _ProgressStrip(),
                    ),
                  ];
                  final desktopTop = disableAnimations
                      ? desktopTopRaw
                      : desktopTopRaw
                          .animate(interval: 35.ms)
                          .fadeIn(duration: 280.ms)
                          .slideY(begin: 0.04, curve: Curves.easeOut);
                  final desktopLeftRaw = <Widget>[
                    _WeeklyHero(user: user),
                    const Padding(
                      padding: EdgeInsets.only(top: 14),
                      child: _QuickStats(),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: _LiveBentoGrid(user: user),
                    ),
                  ];
                  final desktopLeft = disableAnimations
                      ? desktopLeftRaw
                      : desktopLeftRaw
                          .animate(interval: 35.ms)
                          .fadeIn(duration: 280.ms)
                          .slideY(begin: 0.04, curve: Curves.easeOut);

                  return ListView(
                    padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 80),
                    children: [
                      ResponsiveContainer(
                        maxWidth: 1200,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...desktopTop,
                            const SizedBox(height: 18),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 7,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      ...desktopLeft,
                                      const Padding(
                                        padding: EdgeInsets.only(top: 10),
                                        child: _ActiveMesocycleCard(),
                                      ),
                                      const SizedBox(height: 6),
                                      const _SuggestionCard(),
                                      const _BodySection(),
                                      const _SymmetrySection(),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 20),
                                const Expanded(
                                  flex: 5,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      _BiomechanicsCard(),
                                      _BossBanner(),
                                      _ChallengeSection(),
                                      _CoachCard(),
                                      _WrappedBanner(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }

                // Mobile & Tablet single-column flow: animate ONLY the top 5 above-the-fold sections at 35ms!
                final aboveFoldRaw = <Widget>[
                  _Header(user: user),
                  const Padding(
                    padding: EdgeInsets.only(top: 14),
                    child: _ProgressStrip(),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _WeeklyHero(user: user),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 14),
                    child: _QuickStats(),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _LiveBentoGrid(user: user),
                  ),
                ];
                final aboveFold = disableAnimations
                    ? aboveFoldRaw
                    : aboveFoldRaw
                        .animate(interval: 35.ms)
                        .fadeIn(duration: 280.ms)
                        .slideY(begin: 0.05, curve: Curves.easeOut);

                return ListView(
                  padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 120),
                  children: [
                    ResponsiveContainer(
                      maxWidth: 1200,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ...aboveFold,
                          const Padding(
                            padding: EdgeInsets.only(top: 10),
                            child: _ActiveMesocycleCard(),
                          ),
                          const _BossBanner(),
                          const _SuggestionCard(),
                          const _BiomechanicsCard(),
                          const _CoachCard(),
                          const _BodySection(),
                          const _WrappedBanner(),
                          const _SymmetrySection(),
                          const _ChallengeSection(),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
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
    final streakObj = ref.watch(streakProvider).valueOrNull;
    final streak = streakObj?.currentStreak ?? 0;
    final frozenByWellness = streakObj?.frozenByWellness ?? false;
    final activeClub = ref.watch(activeOrganizationProvider);
    final brand = BrandTheme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Pressable(
              tooltip: 'Mi perfil',
              semanticLabel: 'Mi perfil',
              onTap: () => context.go('/profile'),
              child: AvatarWidget(imageUrl: user.profileImageUrl, name: user.name, radius: 23),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _greeting,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                  ),
                  Text(
                    user.name,
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Pressable(
              key: const Key('dashboard_command_search_btn'),
              tooltip: 'Búsqueda rápida (Ctrl+K)',
              semanticLabel: 'Búsqueda rápida',
              borderRadius: BorderRadius.circular(999),
              onTap: () => showCommandPalette(context, ref),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppTheme.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: brand.primary.withValues(alpha: 0.35)),
                ),
                child: Icon(Icons.search_rounded, size: 19, color: brand.secondary),
              ),
            ),
            const SizedBox(width: 6),
            Pressable(
              tooltip: 'Coach IA',
              semanticLabel: 'Coach IA',
              onTap: () => context.push('/coach'),
              child: const CoachAvatar(size: 38),
            ),
            const SizedBox(width: 6),
            Pressable(
              tooltip: 'Racha y logros',
              semanticLabel: 'Racha y logros',
              onTap: () => context.push('/badges'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: BoxDecoration(
                  color: AppTheme.card,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: frozenByWellness
                        ? AppTheme.accent.withValues(alpha: 0.7)
                        : (streak > 0 ? AppTheme.fire.withValues(alpha: 0.6) : AppTheme.border),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GradientIcon(
                      frozenByWellness ? Icons.ac_unit_rounded : Icons.local_fire_department_rounded,
                      size: 20,
                      gradient: frozenByWellness
                          ? AppTheme.successGradient
                          : (streak > 0
                              ? AppTheme.fireGradient
                              : const LinearGradient(colors: [AppTheme.textMuted, AppTheme.textMuted])),
                    ),
                    const SizedBox(width: 4),
                    AnimatedCounter(
                      value: streak.toDouble(),
                      style: AppTheme.display(20),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (activeClub != null || frozenByWellness) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (activeClub != null)
                Pressable(
                  onTap: () => context.push('/club'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: brand.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: brand.primary.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          activeClub.isCorporate ? Icons.business_rounded : Icons.apartment_rounded,
                          size: 13,
                          color: brand.primary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            activeClub.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: brand.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(Icons.chevron_right_rounded, size: 14, color: brand.primary),
                      ],
                    ),
                  ),
                ),
              if (frozenByWellness)
                Pressable(
                  onTap: () => context.push('/wellness'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppTheme.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.accent.withValues(alpha: 0.5)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.shield_rounded, size: 13, color: AppTheme.accent),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Racha protegida por Bienestar',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Level, XP bar and league position at a glance; opens the league table.
class _ProgressStrip extends ConsumerWidget {
  const _ProgressStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(progressProvider);
    final brand = BrandTheme.of(context);
    return progress.when(
      loading: () => const ShimmerBox(height: 84, radius: 22),
      error: (_, __) => AppCard(
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        onTap: () => ref.invalidate(progressProvider),
        child: const Row(children: [
          Icon(Icons.refresh_rounded, color: AppTheme.textSecondary),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'No se pudo cargar tu nivel y liga · toca para reintentar',
              style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
            ),
          ),
        ]),
      ),
      data: (p) {
        final style = leagueStyle(p.league);
        return AppCard(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          onTap: () => context.push('/league'),
          child: Row(children: [
            LevelBadge(p.level.level, size: 52),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        'NIVEL ${p.level.level}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.label.copyWith(color: brand.secondary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      flex: 0,
                      child: Text(
                        '${p.level.levelXp}/${p.level.levelXpNeeded} XP',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 7),
                  XpBar(p.level.fraction, height: 9),
                  const SizedBox(height: 7),
                  Text(
                    p.leaguePosition > 0
                        ? 'Liga ${style.label} · #${p.leaguePosition} de ${p.leagueSize} · ${p.weekXp} XP esta semana'
                        : 'Liga ${style.label} · entrena para entrar en la clasificación',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            LeagueEmblem(p.league, size: 38),
          ]),
        );
      },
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
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    Widget emblem = LeagueEmblem(progress.league, size: 104);
    if (!disableAnimations) {
      emblem = emblem
          .animate()
          .scale(duration: 900.ms, curve: Curves.elasticOut)
          .then()
          .shimmer(duration: 1200.ms, color: Colors.white.withValues(alpha: 0.6));
    }
    return Dialog(
      backgroundColor: AppTheme.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: style.glow.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              promoted ? '¡ASCENSO!' : 'SEMANA CERRADA',
              style: AppTheme.label.copyWith(color: promoted ? AppTheme.success : AppTheme.warning),
            ),
            const SizedBox(height: 18),
            emblem,
            const SizedBox(height: 18),
            Text(
              promoted ? 'Subes a Liga ${style.label}' : 'Bajas a Liga ${style.label}',
              textAlign: TextAlign.center,
              style: AppTheme.display(32),
            ),
            const SizedBox(height: 8),
            Text(
              progress.lastResultPosition != null
                  ? 'Terminaste en el puesto #${progress.lastResultPosition} la semana pasada.'
                      '${promoted ? ' ¡A por la siguiente!' : ' Esta semana se recupera.'}'
                  : '',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 22),
            GradientButton(
              label: promoted ? '¡Vamos!' : 'A recuperarla',
              icon: Icons.bolt_rounded,
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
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
    final brand = BrandTheme.of(context);
    final done = summary?.totalWorkouts ?? 0;
    final goal = user.weeklyGoal;
    final completed = goal > 0 && done >= goal;
    final message = completed
        ? '¡Objetivo semanal cumplido! Todo lo que venga ahora es extra.'
        : done == 0
            ? 'Tu semana empieza con el primer entreno. ¿Hoy?'
            : 'Te ${goal - done == 1 ? 'falta 1 entreno' : 'faltan ${goal - done} entrenos'} para tu objetivo.';

    return AppCard(
      variant: AppCardVariant.hero,
      radius: 28,
      padding: EdgeInsets.zero,
      margin: EdgeInsets.zero,
      glow: completed ? AppTheme.success : brand.primary,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 24,
            right: 24,
            height: 1.2,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      Colors.white.withValues(alpha: 0.42),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              Row(children: [
                ProgressRing(
                  value: goal == 0 ? 0 : done / goal,
                  size: 102,
                  stroke: 10,
                  gradient: completed ? AppTheme.successGradient : brand.brandGradient,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: AnimatedCounter(
                          value: done.toDouble(),
                          suffix: '/$goal',
                          style: AppTheme.display(28),
                        ),
                      ),
                      Text('SEMANA', style: AppTheme.label.copyWith(fontSize: 9)),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        completed ? 'SEMANA COMPLETADA' : 'OBJETIVO SEMANAL',
                        style: AppTheme.label.copyWith(
                          color: completed ? AppTheme.success : brand.secondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        message,
                        style: const TextStyle(fontSize: 14.5, height: 1.35, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 18),
              GradientButton(
                label: active != null ? 'Continuar entrenamiento' : 'Empezar entrenamiento',
                icon: active != null ? Icons.timer_rounded : Icons.play_arrow_rounded,
                onPressed: () => context.go('/workout'),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

class _QuickStats extends ConsumerWidget {
  const _QuickStats();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(weeklySummaryProvider).valueOrNull;
    final streak = ref.watch(streakProvider).valueOrNull;
    final brand = BrandTheme.of(context);
    return Row(children: [
      _tile(
        Icons.stacked_bar_chart_rounded,
        'VOLUMEN',
        (summary?.totalVolume ?? 0) / 1000,
        't',
        1,
        brand.brandGradient,
      ),
      const SizedBox(width: 10),
      _tile(
        Icons.emoji_events_rounded,
        'RÉCORDS',
        (summary?.newPRs.length ?? 0).toDouble(),
        '',
        0,
        const LinearGradient(colors: [Color(0xFFFFE27A), Color(0xFFE09A00)]),
      ),
      const SizedBox(width: 10),
      _tile(
        Icons.bolt_rounded,
        'MULTIPLIC.',
        streak?.multiplier ?? 1,
        'x',
        1,
        AppTheme.fireGradient,
      ),
    ]);
  }

  Widget _tile(IconData icon, String label, double value, String suffix, int decimals, Gradient g) =>
      Expanded(
        child: AppCard(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GradientIcon(icon, size: 20, gradient: g),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedCounter(
                  value: value,
                  decimals: decimals,
                  suffix: suffix,
                  style: AppTheme.display(25),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, maxLines: 1, style: AppTheme.label.copyWith(fontSize: 9.5)),
              ),
            ],
          ),
        ),
      );
}

/// 2×2 Live Bento Grid unifying Wellness/Readiness, Active Club/Enterprise,
/// Spotter IA Camera+Voice, and 3D Athlete Card / Boss Raid with zero duplication.
class _LiveBentoGrid extends ConsumerWidget {
  final UserProfile user;
  const _LiveBentoGrid({required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wellness = ref.watch(wellnessOverviewProvider).valueOrNull?.today;
    final activeClub = ref.watch(activeOrganizationProvider);
    final boss = ref.watch(currentBossProvider).valueOrNull;
    final ranks = ref.watch(myRanksProvider).valueOrNull ?? const <UserRank>[];
    final prs = ref.watch(personalRecordsProvider).valueOrNull ?? const [];
    final progress = ref.watch(progressProvider).valueOrNull;
    final streak = ref.watch(streakProvider).valueOrNull;
    final recovery = ref.watch(recoveryProvider).valueOrNull;
    final brand = BrandTheme.of(context);

    final ratings = AthleteRatings.compute(
      user: user,
      ranks: ranks,
      prs: prs,
      progress: progress,
      streak: streak,
      recovery: recovery,
    );

    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Bienestar & Recuperación (live dynamic Readiness ring)
              Expanded(
                child: _buildWellnessTile(context, wellness),
              ),
              const SizedBox(width: 10),
              // 2. Mi Club / Empresa (activeOrganizationProvider + BrandTheme)
              Expanded(
                child: _buildClubTile(context, activeClub, brand),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 3. Spotter IA en Vivo (Cámara + Voz manos libres)
              Expanded(
                child: _buildSpotterTile(context, brand),
              ),
              const SizedBox(width: 10),
              // 4. Carta 3D & Boss Raid (live OVR + Boss HP highlight)
              Expanded(
                child: _buildCardBossTile(context, ratings, boss),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWellnessTile(BuildContext context, DailyWellness? w) {
    final brand = BrandTheme.of(context);
    final int? score = w?.readinessScore;
    final Color tierColor = score != null ? readinessTierColor(score) : AppTheme.accent;
    final Gradient tierGrad =
        score != null ? readinessTierGradient(score, brand: brand) : AppTheme.successGradient;

    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(13),
      glow: tierColor,
      onTap: () => context.push('/wellness'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              ProgressRing(
                value: score != null ? score / 100.0 : 0.0,
                size: 44,
                stroke: 5,
                gradient: tierGrad,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    score != null ? '$score' : '--',
                    style: AppTheme.display(17, color: tierColor),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'RECUPERACIÓN',
                          maxLines: 1,
                          style: AppTheme.label.copyWith(fontSize: 9.5, color: tierColor),
                        ),
                      ),
                    ),
                    const Text(
                      'Bienestar',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            w != null
                ? '${w.caloriesConsumed} kcal · ${(w.waterMl / 1000).toStringAsFixed(1)}L agua'
                : 'Nutrición, agua y sueño',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11.5, height: 1.25),
          ),
        ],
      ),
    );
  }

  Widget _buildClubTile(BuildContext context, OrganizationSummary? club, BrandTheme brand) {
    if (club == null) {
      return AppCard(
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(13),
        glow: brand.primary,
        onTap: () => context.push('/club'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                IconBadge(Icons.storefront_rounded, size: 38, gradient: brand.brandGradient),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'CLUBS & B2B',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.label.copyWith(fontSize: 9.5, color: brand.secondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Mi Club / Empresa',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
            ),
            const SizedBox(height: 2),
            const Text(
              'Tu gimnasio o portal corporativo',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 11, height: 1.25),
            ),
          ],
        ),
      );
    }

    final badge = _orgTypeBadge(club.orgType);
    final subtitle = (club.tagline != null && club.tagline!.trim().isNotEmpty)
        ? club.tagline!.trim()
        : (club.city != null && club.city!.trim().isNotEmpty
            ? club.city!.trim()
            : 'Pase QR · Clases');
    final hasCapacity = club.maxCapacity > 0;
    final occupancyRatio = hasCapacity ? club.currentOccupancy / club.maxCapacity : 0.0;
    final occupancyDotColor = occupancyRatio >= 1.0
        ? AppTheme.error
        : (occupancyRatio >= 0.85 ? AppTheme.warning : AppTheme.success);

    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(13),
      glow: brand.primary,
      onTap: () => context.push('/club'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: 5,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: brand.primary.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: brand.primary.withValues(alpha: 0.55)),
                ),
                child: Text(
                  badge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: brand.primary,
                  ),
                ),
              ),
              if (hasCapacity)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: occupancyDotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '${club.currentOccupancy}/${club.maxCapacity}',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            club.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11, height: 1.25),
          ),
        ],
      ),
    );
  }

  Widget _buildSpotterTile(BuildContext context, BrandTheme brand) {
    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(13),
      glow: AppTheme.accent,
      onTap: () => context.push('/form-scanner'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              SizedBox(
                width: 42,
                height: 42,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    IconBadge(Icons.videocam_rounded, size: 38, gradient: brand.brandGradient),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 19,
                        height: 19,
                        decoration: BoxDecoration(
                          color: AppTheme.accent,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppTheme.card, width: 2),
                        ),
                        child: const Icon(Icons.mic_rounded, size: 11, color: AppTheme.background),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'EN VIVO',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.label.copyWith(fontSize: 9.5, color: AppTheme.accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Spotter IA en Vivo',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.accent.withValues(alpha: 0.45)),
            ),
            child: const Text(
              'Cámara + Voz manos libres',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.accent),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardBossTile(BuildContext context, AthleteRatings ratings, BossFight? boss) {
    final bool hasLiveBoss = boss != null && !boss.defeated;
    final Color glowColor = hasLiveBoss ? AppTheme.fire : AppTheme.hot;

    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(13),
      glow: glowColor,
      onTap: () => context.push('/card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              const IconBadge(Icons.auto_awesome_rounded, size: 38, gradient: AppTheme.fireGradient),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'OVR ${ratings.ovr}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.display(18, color: AppTheme.warning),
                    ),
                    Text(
                      ratings.archetype,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Carta 3D & Boss',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
          ),
          const SizedBox(height: 4),
          if (hasLiveBoss)
            Pressable(
              onTap: () => context.push('/boss'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.fire.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.fire.withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.whatshot_rounded, size: 11, color: AppTheme.fire),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'Boss ${boss.currentHp.toStringAsFixed(0)} HP',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.fire,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            const Text(
              'Carta holográfica 3D',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 11),
            ),
        ],
      ),
    );
  }
}

class _ActiveMesocycleCard extends ConsumerWidget {
  const _ActiveMesocycleCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TrainingProgram? program = ref.watch(activeProgramProvider).valueOrNull;
    final brand = BrandTheme.of(context);

    if (program == null) {
      return Pressable(
        key: const Key('dashboard_programs_shortcut'),
        onTap: () => context.push('/programs'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppTheme.card.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: brand.primary.withValues(alpha: 0.30)),
          ),
          child: Row(
            children: [
              Icon(Icons.calendar_month_rounded, size: 17, color: brand.secondary),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'Mesociclos IA · Planifica tu bloque de entrenamiento',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.arrow_forward_rounded, size: 16, color: brand.primary),
            ],
          ),
        ),
      );
    }

    final adherence = program.adherencePct.isFinite
        ? program.adherencePct.clamp(0.0, 100.0).round()
        : 0;
    final nextDay = program.nextDay;
    final nextTitle = nextDay?.title.trim();
    final nextSuffix = (nextTitle != null && nextTitle.isNotEmpty)
        ? ' · Siguiente: $nextTitle'
        : (program.isCompleted ? ' · ¡Completado!' : '');

    return AppCard(
      key: const Key('dashboard_active_mesocycle_card'),
      variant: AppCardVariant.glass,
      glow: brand.primary,
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(14),
      onTap: () => context.push('/programs'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(Icons.calendar_month_rounded, size: 38, gradient: brand.brandGradient),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'MESOCICLO IA ACTIVO',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.label.copyWith(fontSize: 9.5, color: brand.secondary),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: brand.primary.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: brand.primary.withValues(alpha: 0.45)),
                          ),
                          child: Text(
                            program.goalLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: brand.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      program.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Semana ${program.currentWeek}/${program.durationWeeks} · $adherence% adherencia$nextSuffix',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppTheme.textSecondary,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 8),
          AnimatedProgressBar(
            value: program.progress,
            height: 7,
            gradient: brand.brandGradient,
          ),
        ],
      ),
    );
  }
}

class _BossBanner extends ConsumerWidget {
  const _BossBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boss = ref.watch(currentBossProvider).valueOrNull;
    if (boss == null) return const SizedBox.shrink();
    final accent = boss.defeated ? AppTheme.success : AppTheme.fire;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AppCard(
        margin: EdgeInsets.zero,
        glow: accent,
        onTap: () => context.push('/boss'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconBadge(
              boss.defeated ? Icons.emoji_events_rounded : Icons.whatshot_rounded,
              gradient: boss.defeated ? AppTheme.successGradient : AppTheme.fireGradient,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  boss.defeated ? 'BOSS SEMANAL DERROTADO' : 'BOSS FIGHT COOPERATIVO',
                  style: AppTheme.label.copyWith(color: accent),
                ),
                Text(
                  boss.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                Text(
                  boss.defeated
                      ? '+${boss.rewardXp} XP entregados · ${boss.totalContributors} participantes'
                      : '${boss.currentHp.toStringAsFixed(0)} HP restantes · +${boss.rewardXp} XP al caer',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                ),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary),
          ]),
          const SizedBox(height: 10),
          AnimatedProgressBar(
            value: boss.hpFraction,
            height: 7,
            gradient: boss.defeated ? AppTheme.successGradient : AppTheme.fireGradient,
            trackColor: AppTheme.surface,
          ),
        ]),
      ),
    );
  }
}

class _BiomechanicsCard extends ConsumerStatefulWidget {
  const _BiomechanicsCard();

  @override
  ConsumerState<_BiomechanicsCard> createState() => _BiomechanicsCardState();
}

class _BiomechanicsCardState extends ConsumerState<_BiomechanicsCard> {
  bool _activating = false;

  Future<void> _activateShield() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Activar Escudo de Descarga'),
        content: const Text(
          'Protege tu racha y evita descender de liga durante 7 días para recuperarte y supercompensar.\n\n'
          'Podrás volver a usarlo pasados 21 días.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Activar 7 días')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _activating = true);
    try {
      await ref.read(statsRepositoryProvider).activateDeloadShield();
      if (!mounted) return;
      ref.invalidate(recoveryProvider);
      ref.invalidate(myProfileProvider);
      ref.invalidate(streakProvider);
      ref.invalidate(leagueProvider);
      ref.invalidate(progressProvider);
      AppTheme.celebrate();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escudo de Descarga activado · Racha y liga protegidas 7 días')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _activating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bio = ref.watch(recoveryProvider).valueOrNull?.biomechanics;
    if (bio == null) return const SizedBox.shrink();
    final pushTotal = bio.pushSets + bio.pullSets;
    final upperTotal = bio.upperSets + bio.lowerSets;
    final pushShare = pushTotal == 0 ? 0.5 : bio.pushSets / pushTotal;
    final upperShare = upperTotal == 0 ? 0.5 : bio.upperSets / upperTotal;
    final formattedUntil = formatDateEs(bio.deloadShieldUntil);
    final untilSuffix = formattedUntil.isNotEmpty ? ' hasta $formattedUntil' : '';
    final brand = BrandTheme.of(context);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionHeader('Gemelo biomecánico (14 días)'),
      AppCard(
        glow: bio.deloadShieldActive
            ? AppTheme.accent
            : (bio.deloadRecommended ? AppTheme.warning : null),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            ProgressRing(
              value: bio.balanceScore / 100.0,
              size: 56,
              stroke: 6,
              gradient: bio.balanceScore >= 80 ? AppTheme.successGradient : AppTheme.fireGradient,
              child: Text('${bio.balanceScore}', style: AppTheme.display(20)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('EQUILIBRIO Y PREVENCIÓN', style: AppTheme.label),
                const SizedBox(height: 2),
                Text(
                  bio.deloadShieldActive
                      ? 'Escudo de Descarga activo$untilSuffix'
                      : bio.alerts.isEmpty
                          ? 'Balance óptimo (${bio.setsLast7Days} series últimos 7d)'
                          : '${bio.alerts.length} aviso${bio.alerts.length == 1 ? '' : 's'} biomecánico${bio.alerts.length == 1 ? '' : 's'}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: bio.deloadShieldActive ? AppTheme.accent : AppTheme.textPrimary,
                  ),
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          _ratioRow('Empuje (${bio.pushSets})', 'Tirón (${bio.pullSets})', pushShare, brand.primary, brand.secondary),
          const SizedBox(height: 8),
          _ratioRow('Superior (${bio.upperSets})', 'Pierna (${bio.lowerSets})', upperShare, AppTheme.fire, AppTheme.success),
          if (bio.alerts.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final alert in bio.alerts)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.warning.withValues(alpha: 0.45)),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.health_and_safety_rounded, size: 16, color: AppTheme.warning),
                  const SizedBox(width: 8),
                  Expanded(child: Text(alert, style: const TextStyle(fontSize: 12, height: 1.35))),
                ]),
              ),
          ],
          const SizedBox(height: 10),
          if (bio.deloadShieldActive)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.accent.withValues(alpha: 0.6)),
              ),
              child: Row(children: [
                const Icon(Icons.shield_rounded, color: AppTheme.accent, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Escudo de Descarga activo · Racha y liga protegidas$untilSuffix',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.accent),
                  ),
                ),
              ]),
            )
          else if (bio.deloadCooldownDays > 0)
            Text(
              'Escudo de Descarga disponible de nuevo en ${bio.deloadCooldownDays} días.',
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
            )
          else
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _activating ? null : _activateShield,
                icon: _activating
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.shield_outlined, size: 18, color: AppTheme.accent),
                label: const Text('Activar Escudo de Descarga (7 días)'),
              ),
            ),
        ]),
      ),
    ]);
  }

  Widget _ratioRow(String left, String right, double fraction, Color c1, Color c2) => Column(
        children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Flexible(
              child: Text(
                left,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w600),
              ),
            ),
          ]),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 7,
              child: Row(children: [
                Expanded(flex: (fraction * 100).round().clamp(5, 95), child: Container(color: c1)),
                Expanded(flex: ((1 - fraction) * 100).round().clamp(5, 95), child: Container(color: c2)),
              ]),
            ),
          ),
        ],
      );
}

/// Entry to the AI coach chat.
class _CoachCard extends StatelessWidget {
  const _CoachCard();

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AppCard(
        margin: EdgeInsets.zero,
        onTap: () => context.push('/coach'),
        child: Row(children: [
          const CoachAvatar(size: 46),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('COACH IA', style: AppTheme.label),
              SizedBox(height: 2),
              Text('Pregúntale lo que quieras', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text(
                'Conoce tus récords, tus rangos y tu recuperación',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            ]),
          ),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: brand.primary.withValues(alpha: 0.18), shape: BoxShape.circle),
            child: Icon(Icons.chat_bubble_rounded, color: brand.primary, size: 18),
          ),
        ]),
      ),
    );
  }
}

/// Entry to the monthly Wrapped stories.
class _WrappedBanner extends StatelessWidget {
  const _WrappedBanner();

  @override
  Widget build(BuildContext context) {
    final p = wrappedPeriod();
    final name = monthNamesEs[p.month - 1];
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    Widget card = Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [Color(0xFF3B1E9E), Color(0xFFFF4D8D), Color(0xFFFF8A00)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [BoxShadow(color: AppTheme.hot.withValues(alpha: 0.3), blurRadius: 24)],
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('CARVIGYM WRAPPED', style: AppTheme.label.copyWith(color: Colors.white70)),
            const SizedBox(height: 2),
            Text('Tu $name en historias', style: AppTheme.display(28)),
            const Text(
              'Tus números, tu ejercicio estrella y tu perfil del mes',
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        Container(
          width: 46,
          height: 46,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: const Icon(Icons.play_arrow_rounded, color: Color(0xFF3B1E9E), size: 30),
        ),
      ]),
    );
    if (!disableAnimations) {
      card = card
          .animate(onPlay: (c) => c.repeat())
          .shimmer(delay: 2500.ms, duration: 1800.ms, color: Colors.white.withValues(alpha: 0.25));
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Pressable(
        onTap: () => context.push('/wrapped?y=${p.year}&m=${p.month}'),
        child: card,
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
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  s.isRest ? 'RECUPERACIÓN' : 'ENTRENO SUGERIDO',
                  style: AppTheme.label.copyWith(color: color),
                ),
                const SizedBox(height: 2),
                Text(s.title, style: AppTheme.display(34)),
                const SizedBox(height: 2),
                Text(
                  s.reason,
                  style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary, height: 1.35),
                ),
              ]),
            ),
            const SizedBox(width: 12),
            ProgressRing(
              value: s.readiness / 100,
              size: 64,
              stroke: 7,
              gradient: LinearGradient(colors: [color, Color.lerp(color, Colors.white, 0.3)!]),
              child: s.isRest
                  ? Icon(Icons.bedtime_rounded, color: color)
                  : Text('${s.readiness}', style: AppTheme.display(22)),
            ),
          ]),
          if (!s.isRest) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 96,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: s.exercises.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final e = s.exercises[i];
                  return Pressable(
                    onTap: () => showTechniqueSheet(
                      context,
                      exerciseId: e.exerciseId,
                      name: e.name,
                      muscleGroup: e.muscleGroup,
                      category: e.category,
                    ),
                    child: SizedBox(
                      width: 76,
                      child: Column(children: [
                        ExercisePhoto(e.name, width: 64, height: 64, radius: 16, shade: false),
                        const SizedBox(height: 6),
                        Text('${e.sets}×${e.reps}', style: AppTheme.display(15, color: AppTheme.textSecondary)),
                      ]),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            GradientButton(
              label: active ? 'Ya tienes un entreno en curso' : 'Empezar ${s.title.toLowerCase()}',
              icon: Icons.play_arrow_rounded,
              onPressed: active
                  ? null
                  : () {
                      AppTheme.impact();
                      ref.read(activeWorkoutProvider.notifier).start(plan: [
                        for (final e in s.exercises)
                          PlannedExercise(
                            exerciseId: e.exerciseId,
                            name: e.name,
                            muscleGroup: e.muscleGroup,
                            targetSets: e.sets,
                            targetReps: '${e.reps}',
                            restSeconds: e.restSeconds,
                          ),
                      ]);
                      context.go('/workout');
                    },
            ),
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
  bool _use3d = true;

  @override
  Widget build(BuildContext context) {
    final ranks = ref.watch(myRanksProvider).valueOrNull ?? const <UserRank>[];
    final byMuscle = {for (final r in ranks) r.muscleGroup: r};
    final best = ranks.isEmpty ? null : ranks.reduce((a, b) => a.rankPoints >= b.rankPoints ? a : b);
    final recovery = ref.watch(recoveryProvider).valueOrNull;
    final byRecovery = recovery?.byMuscle ?? const <String, MuscleRecovery>{};
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final recoveryMap = <String, double>{
      for (final m in muscleNames.keys) m: (byRecovery[m]?.recovery ?? 100).toDouble(),
      for (final e in byRecovery.entries) e.key: e.value.recovery.toDouble(),
    };
    recoveryMap.putIfAbsent('LOWER_BACK', () => recoveryMap['BACK'] ?? 100.0);

    final rankTierMap = <String, String>{
      for (final r in ranks) r.muscleGroup: r.currentRank,
    };
    if (rankTierMap.containsKey('BACK')) {
      rankTierMap.putIfAbsent('LOWER_BACK', () => rankTierMap['BACK']!);
    }

    void handle3dTap(String muscle) {
      final code = AnatomyMuscleGroups.toBackendCode(muscle);
      if (_recoveryMode) {
        showMuscleRecoverySheet(context, code, byRecovery[code]);
      } else {
        showMuscleRankSheet(context, code, byMuscle[code]);
      }
    }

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
            onSelectionChanged: (v) {
              AppTheme.tap();
              setState(() => _recoveryMode = v.first);
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _ModeTogglePill(
                is3d: _use3d,
                brand: brand,
                onChanged: (next3d) {
                  AppTheme.tap();
                  setState(() => _use3d = next3d);
                },
              ),
              Pressable(
                key: const Key('dashboard_anatomy_studio_btn'),
                onTap: () => context.push('/anatomy'),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: brand.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: brand.primary.withValues(alpha: 0.42)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.view_in_ar_rounded, size: 14, color: brand.secondary),
                      const SizedBox(width: 5),
                      Text(
                        'Estudio 3D →',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: brand.secondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AnimatedSwitcher(
            duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 300),
            child: _use3d
                ? (_recoveryMode
                    ? AnatomyViewer3D.recovery(
                        recoveryMap,
                        key: const ValueKey('anatomy3d-recovery'),
                        height: 300,
                        accentColor: brand.primary,
                        onMuscleTap: handle3dTap,
                      )
                    : AnatomyViewer3D.ranks(
                        rankTierMap,
                        key: const ValueKey('anatomy3d-ranks'),
                        height: 300,
                        accentColor: brand.primary,
                        onMuscleTap: handle3dTap,
                      ))
                : BodyMap(
                    key: ValueKey('body2d-$_recoveryMode'),
                    height: 280,
                    ranks: rankTierMap,
                    colors: _recoveryMode
                        ? {for (final m in muscleNames.keys) m: recoveryColor(byRecovery[m]?.recovery ?? 100)}
                        : null,
                    onMuscleTap: (m) => _recoveryMode
                        ? showMuscleRecoverySheet(context, m, byRecovery[m])
                        : showMuscleRankSheet(context, m, byMuscle[m]),
                  ),
          ),
          const SizedBox(height: 14),
          if (_recoveryMode) ...[
            const RecoveryLegend(),
            if (recovery != null) ...[
              const SizedBox(height: 10),
              Text(
                'Recuperación global: ${recovery.overall}%',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ] else if (best == null)
            const Text(
              'Toca un músculo para ver su rango. Entrena para iluminarlos.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            )
          else
            Row(children: [
              RankEmblem(best.currentRank, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('MÚSCULO MÁS FUERTE', style: AppTheme.label),
                  Text(
                    '${muscleName(best.muscleGroup)} · ${RankInfo.of(best.currentRank).label}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ]),
              ),
              Text('${ranks.length}/14', style: AppTheme.display(22, color: AppTheme.textSecondary)),
            ]),
        ]),
      ),
    ]);
  }
}

class _ModeTogglePill extends StatelessWidget {
  final bool is3d;
  final BrandTheme brand;
  final ValueChanged<bool> onChanged;

  const _ModeTogglePill({
    required this.is3d,
    required this.brand,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _seg(
            label: '3D',
            active: is3d,
            key: const Key('body_toggle_3d'),
            disableAnimations: disableAnimations,
            onTap: () => onChanged(true),
          ),
          _seg(
            label: '2D',
            active: !is3d,
            key: const Key('body_toggle_2d'),
            disableAnimations: disableAnimations,
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }

  Widget _seg({
    required String label,
    required bool active,
    required Key key,
    required bool disableAnimations,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          gradient: active ? brand.brandGradient : null,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: active ? brand.onBrandGradient : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _SymmetrySection extends ConsumerWidget {
  const _SymmetrySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ranks = ref.watch(myRanksProvider).valueOrNull ?? const <UserRank>[];
    if (ranks.isEmpty) return const SizedBox.shrink();
    final score = symmetryScore(ranks);
    final brand = BrandTheme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionHeader('Simetría'),
      AppCard(
        child: Column(children: [
          Row(children: [
            ProgressRing(
              value: score / 100,
              size: 64,
              stroke: 7,
              gradient: score >= 70 ? AppTheme.successGradient : brand.brandGradient,
              child: Text('$score', style: AppTheme.display(22)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('EQUILIBRIO MUSCULAR', style: AppTheme.label),
                const SizedBox(height: 4),
                Text(
                  score >= 80
                      ? 'Desarrollo muy equilibrado. ¡Sigue así!'
                      : 'Tu punto débil: ${weakestZone(ranks)}. Dale prioridad esta semana.',
                  style: const TextStyle(fontSize: 13, height: 1.35),
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          SymmetryRadar(ranks: ranks),
        ]),
      ),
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
    final daysRemaining = challengeCalendarDaysRemaining(c.endDate);
    final isOrgChallenge = c.scope.toUpperCase() == 'ORGANIZATION';
    final brand = BrandTheme.of(context);

    final String? badgeNum;
    final String? badgeLabel;
    final Color badgeColor;
    if (daysRemaining == null) {
      badgeNum = null;
      badgeLabel = null;
      badgeColor = AppTheme.textPrimary;
    } else if (daysRemaining < 0) {
      badgeNum = 'FIN';
      badgeLabel = 'CERRADO';
      badgeColor = AppTheme.textMuted;
    } else if (daysRemaining == 0) {
      badgeNum = 'HOY';
      badgeLabel = 'ÚLTIMO';
      badgeColor = AppTheme.warning;
    } else {
      badgeNum = '$daysRemaining';
      badgeLabel = daysRemaining == 1 ? 'DÍA' : 'DÍAS';
      badgeColor = AppTheme.textPrimary;
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionHeader('Reto activo', action: 'Ver todos', onAction: () => context.push('/challenges')),
      AppCard(
        glow: c.joined ? (isOrgChallenge ? brand.primary : AppTheme.accent) : null,
        onTap: () => context.push('/challenges'),
        child: Row(children: [
          IconBadge(
            c.isDepartmentTeamMode
                ? Icons.groups_rounded
                : (c.type == 'WEEKLY' ? Icons.date_range_rounded : Icons.calendar_month_rounded),
            gradient: isOrgChallenge ? brand.brandGradient : AppTheme.successGradient,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (isOrgChallenge) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: brand.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: brand.primary.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        c.isDepartmentTeamMode ? Icons.groups_rounded : Icons.apartment_rounded,
                        size: 11,
                        color: brand.primary,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          c.isDepartmentTeamMode
                              ? 'Departamentos · ${c.organizationName ?? 'Empresa'}'
                              : (c.organizationName ?? 'Reto del Club'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: brand.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                c.joined
                    ? 'Tu progreso: ${(c.myProgress ?? 0).toStringAsFixed(0)} · ${c.participantCount} participantes'
                    : '${c.participantCount} participantes · ¡únete!',
                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
              ),
            ]),
          ),
          if (badgeNum != null && badgeLabel != null) ...[
            const SizedBox(width: 8),
            Column(children: [
              Text(badgeNum, style: AppTheme.display(22, color: badgeColor)),
              Text(badgeLabel, style: AppTheme.label.copyWith(fontSize: 9, color: badgeColor == AppTheme.textPrimary ? AppTheme.textSecondary : badgeColor)),
            ]),
          ],
        ]),
      ),
    ]);
  }
}
