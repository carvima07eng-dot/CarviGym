import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/progress.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/progress_provider.dart';
import '../../providers/social_provider.dart';
import '../../providers/stats_provider.dart';
import '../../providers/wellness_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/social_repository.dart';
import '../../repositories/wellness_repository.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/progress_widgets.dart';
import '../../widgets/ui/aurora_background.dart';
import '../../widgets/ui/ui.dart';

class WorkoutSummaryScreen extends ConsumerStatefulWidget {
  final WorkoutResult result;
  const WorkoutSummaryScreen({super.key, required this.result});

  @override
  ConsumerState<WorkoutSummaryScreen> createState() =>
      _WorkoutSummaryScreenState();
}

class _WorkoutSummaryScreenState extends ConsumerState<WorkoutSummaryScreen> {
  final _confetti = ConfettiController(duration: const Duration(seconds: 2));
  bool _shared = false;
  bool _sharing = false;
  bool _refueling = false;
  bool _waterRefueled = false;
  bool _mealRefueled = false;

  bool get _refueled => _waterRefueled && _mealRefueled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppTheme.celebrate();
      if (!MediaQuery.disableAnimationsOf(context)) {
        _confetti.play();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) &&
        _confetti.state == ConfettiControllerState.playing) {
      _confetti.stop();
    }
  }

  @override
  void dispose() {
    _confetti.dispose();
    super.dispose();
  }

  String get _headline {
    final r = widget.result;
    if (r.rankChanges.any((c) => c.from != null && c.from != c.to)) {
      return '¡Has subido de rango!';
    }
    if (r.xp?.leveledUp ?? false) return '¡Nivel ${r.xp!.levelAfter}!';
    if (r.records.isNotEmpty) return '¡Nuevo récord personal!';
    if (r.streak >= 3) return '¡Racha de ${r.streak} días!';
    return '¡Entreno completado!';
  }

  Future<void> _share() async {
    if (_sharing || _shared) return;
    final r = widget.result;
    final w = r.workout;
    final workingCount =
        w.workingSetsCount > 0 ? w.workingSetsCount : w.sets.length;
    final exercises = w.sets
        .where((s) => s.isWorking)
        .map((s) => s.exerciseName)
        .toSet();
    final lines = [
      'Entreno completado: $workingCount series efectivas · ${w.totalVolume.toStringAsFixed(0)} kg de volumen'
          '${w.durationMinutes != null ? ' en ${w.durationMinutes} min' : ''}.',
      if (exercises.isNotEmpty) 'Ejercicios: ${exercises.join(', ')}.',
      for (final pr in r.records)
        'Nuevo PR en ${pr.exerciseName}: ${pr.oneRM.toStringAsFixed(1)} kg (1RM).',
      for (final c in r.rankChanges.where((c) => c.from != null && c.from != c.to))
        '${muscleName(c.muscle)} sube a ${RankInfo.of(c.to).label}.',
    ];
    setState(() => _sharing = true);
    try {
      await ref.read(socialRepositoryProvider).createPost(
            content: lines.join('\n'),
            referenceId: w.id,
            postType: 'WORKOUT_SUMMARY',
          );
      if (!mounted) return;
      ref.invalidate(feedProvider(0));
      AppTheme.impact();
      setState(() => _shared = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
    if (mounted) setState(() => _sharing = false);
  }

  Future<void> _logPostWorkoutRefuel() async {
    if (_refueling || _refueled) return;
    setState(() => _refueling = true);
    var anyPersisted = false;
    try {
      final repo = ref.read(wellnessRepositoryProvider);
      if (!_waterRefueled) {
        await repo.updateMetrics(addWaterMl: 500);
        _waterRefueled = true;
        anyPersisted = true;
      }
      if (!_mealRefueled) {
        await repo.addMeal(
          mealType: 'POST_WORKOUT',
          name: 'Batido Proteína Post-Entreno',
          calories: 260,
          proteinG: 28,
          carbsG: 30,
          fatG: 3,
        );
        _mealRefueled = true;
        anyPersisted = true;
      }
      if (!mounted) return;
      AppTheme.impact();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Recarga registrada: +500 ml agua y +28g proteína'),
          ),
        );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    } finally {
      if (mounted) {
        if (anyPersisted) {
          ref
            ..invalidate(wellnessOverviewProvider)
            ..invalidate(progressProvider)
            ..invalidate(leagueProvider)
            ..invalidate(badgesProvider)
            ..invalidate(recoveryProvider);
        }
        setState(() => _refueling = false);
      }
    }
  }

  static Widget _maybeAnimate(
    Widget child,
    bool disableAnimations,
    Widget Function(Widget) animate,
  ) =>
      disableAnimations ? child : animate(child);

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final r = widget.result;
    final w = r.workout;
    final upgrades =
        r.rankChanges.where((c) => c.from == null || c.from != c.to).toList();
    final gains =
        r.rankChanges.where((c) => c.from != null && c.from == c.to).toList();
    final bossHit = r.bossHit;
    final effectiveSets =
        w.workingSetsCount > 0 ? w.workingSetsCount : w.sets.length;
    final seriesLabel =
        w.warmupSetsCount > 0 ? 'EFECTIVAS (+${w.warmupSetsCount} W)' : 'SERIES';

    return Scaffold(
      body: AuroraBackground(
        colors: [brand.primary, AppTheme.success, AppTheme.fire],
        child: Stack(
          children: [
            SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                children: [
                  ResponsiveContainer(
                    maxWidth: 760,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: _maybeAnimate(
                            Container(
                              width: 110,
                              height: 110,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: AppTheme.successGradient,
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        AppTheme.success.withValues(alpha: 0.5),
                                    blurRadius: 40,
                                  ),
                                ],
                              ),
                              child: Icon(
                                Icons.emoji_events_rounded,
                                size: 58,
                                color: pickOnGradient(
                                  AppTheme.successGradient.colors,
                                ),
                              ),
                            ),
                            disableAnimations,
                            (c) => c.animate().scale(
                                  duration: 700.ms,
                                  curve: Curves.elasticOut,
                                ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        _maybeAnimate(
                          Text(
                            _headline,
                            textAlign: TextAlign.center,
                            style: AppTheme.display(42),
                          ),
                          disableAnimations,
                          (c) =>
                              c.animate().fadeIn(delay: 200.ms).slideY(begin: 0.3),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          r.streak > 0
                              ? 'Racha actual: ${r.streak} ${r.streak == 1 ? 'día' : 'días'}'
                              : '',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppTheme.textSecondary),
                        ),
                        const SizedBox(height: 24),
                        _maybeAnimate(
                          Row(
                            children: [
                              _stat(
                                Icons.timer_rounded,
                                'MINUTOS',
                                (w.durationMinutes ?? 0).toDouble(),
                                '',
                              ),
                              const SizedBox(width: 10),
                              _stat(
                                Icons.stacked_bar_chart_rounded,
                                'VOLUMEN',
                                w.totalVolume,
                                ' kg',
                              ),
                              const SizedBox(width: 10),
                              _stat(
                                Icons.repeat_rounded,
                                seriesLabel,
                                effectiveSets.toDouble(),
                                '',
                              ),
                            ],
                          ),
                          disableAnimations,
                          (c) => c.animate().fadeIn(delay: 350.ms),
                        ),
                        if (w.notes != null && w.notes!.trim().isNotEmpty) ...[
                          const SizedBox(height: 14),
                          AppCard(
                            variant: AppCardVariant.subtle,
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.sticky_note_2_rounded,
                                  size: 16,
                                  color: brand.secondary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    w.notes!.trim(),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (r.xp != null) ...[
                          const SizedBox(height: 16),
                          _maybeAnimate(
                            _XpCard(award: r.xp!),
                            disableAnimations,
                            (c) => c
                                .animate()
                                .fadeIn(delay: 420.ms)
                                .slideY(begin: 0.1),
                          ),
                        ],
                        if (bossHit != null) ...[
                          const SizedBox(height: 12),
                          _maybeAnimate(
                            AppCard(
                              glow: bossHit.critical || bossHit.justDefeated
                                  ? AppTheme.fire
                                  : AppTheme.hot,
                              onTap: () => context.push('/boss'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      IconBadge(
                                        bossHit.justDefeated
                                            ? Icons.emoji_events_rounded
                                            : Icons.whatshot_rounded,
                                        gradient: AppTheme.fireGradient,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              bossHit.justDefeated
                                                  ? (bossHit.rewardXp > 0
                                                      ? '¡BOSS DERROTADO! (+${bossHit.rewardXp} XP)'
                                                      : '¡BOSS DERROTADO!')
                                                  : 'DAÑO AL BOSS · ${bossHit.bossName}',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTheme.label
                                                  .copyWith(color: AppTheme.fire),
                                            ),
                                            if (bossHit.damage > 0)
                                              Text(
                                                '-${bossHit.damage.toStringAsFixed(0)} HP',
                                                style: AppTheme.display(
                                                  30,
                                                  color: AppTheme.warning,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    bossHit.headline,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppTheme.textSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            disableAnimations,
                            (c) => c
                                .animate()
                                .fadeIn(delay: 440.ms)
                                .slideY(begin: 0.1),
                          ),
                        ],
                        if (upgrades.isNotEmpty) ...[
                          const SectionHeader('Rangos'),
                          for (final (i, c) in upgrades.indexed)
                            _maybeAnimate(
                              _RankUpCard(change: c),
                              disableAnimations,
                              (w) => w
                                  .animate()
                                  .fadeIn(delay: (450 + i * 120).ms)
                                  .slideX(begin: 0.15),
                            ),
                        ],
                        if (gains.isNotEmpty) ...[
                          const SectionHeader('Puntos ganados'),
                          _maybeAnimate(
                            AppCard(
                              child: Column(
                                children: [
                                  for (final c in gains)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 6,
                                      ),
                                      child: Row(
                                        children: [
                                          RankEmblem(
                                            c.to,
                                            size: 32,
                                            glow: false,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              muscleName(c.muscle),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            c.pointsGained >= 0
                                                ? '+${c.pointsGained} pts'
                                                : '${c.pointsGained} pts',
                                            style: TextStyle(
                                              color: c.pointsGained >= 0
                                                  ? AppTheme.success
                                                  : AppTheme.textSecondary,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            disableAnimations,
                            (c) => c.animate().fadeIn(delay: 500.ms),
                          ),
                        ],
                        if (r.records.isNotEmpty) ...[
                          const SectionHeader('Récords personales'),
                          for (final (i, pr) in r.records.indexed)
                            _maybeAnimate(
                              AppCard(
                                glow: AppTheme.warning,
                                child: Row(
                                  children: [
                                    Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        ExercisePhoto(
                                          pr.exerciseName,
                                          width: 56,
                                          height: 56,
                                          radius: 14,
                                          shade: false,
                                        ),
                                        Positioned(
                                          right: -6,
                                          bottom: -6,
                                          child: Container(
                                            padding: const EdgeInsets.all(4),
                                            decoration: const BoxDecoration(
                                              gradient: AppTheme.fireGradient,
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              Icons.emoji_events_rounded,
                                              size: 14,
                                              color: pickOnGradient(
                                                AppTheme.fireGradient.colors,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              Text(
                                                pr.exerciseName,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              if (pr.verified)
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: AppTheme.success
                                                        .withValues(
                                                      alpha: 0.18,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(6),
                                                    border: Border.all(
                                                      color: AppTheme.success,
                                                    ),
                                                  ),
                                                  child: const Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        Icons.verified_rounded,
                                                        size: 11,
                                                        color: AppTheme.success,
                                                      ),
                                                      SizedBox(width: 3),
                                                      Text(
                                                        'VERIFICADO',
                                                        style: TextStyle(
                                                          fontSize: 9,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color:
                                                              AppTheme.success,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                          Text(
                                            '${pr.weight.toStringAsFixed(1)} kg × ${pr.reps} · 1RM anterior: ${pr.previous.toStringAsFixed(1)} kg',
                                            style: const TextStyle(
                                              color: AppTheme.textSecondary,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          pr.oneRM.toStringAsFixed(1),
                                          style: AppTheme.display(
                                            26,
                                            color: AppTheme.warning,
                                          ),
                                        ),
                                        Text(
                                          '1RM KG',
                                          style:
                                              AppTheme.label.copyWith(fontSize: 8),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              disableAnimations,
                              (c) => c
                                  .animate()
                                  .fadeIn(delay: (550 + i * 120).ms)
                                  .slideX(begin: 0.15),
                            ),
                        ],
                        if (r.newBadges.isNotEmpty) ...[
                          const SectionHeader('Insignias desbloqueadas'),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final b in r.newBadges)
                                _maybeAnimate(
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.card,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: AppTheme.warning
                                            .withValues(alpha: 0.6),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const GradientIcon(
                                          Icons.workspace_premium_rounded,
                                          gradient: LinearGradient(
                                            colors: [
                                              Color(0xFFFFE27A),
                                              Color(0xFFE09A00),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            b.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  disableAnimations,
                                  (c) => c.animate().scale(
                                        delay: 650.ms,
                                        duration: 500.ms,
                                        curve: Curves.elasticOut,
                                      ),
                                ),
                            ],
                          ),
                        ],

                        // 1-Tap Post-Workout Refuel Card (Workout -> Wellness loop)
                        const SizedBox(height: 16),
                        _maybeAnimate(
                          AppCard(
                            margin: EdgeInsets.zero,
                            glow: _refueled ? AppTheme.success : brand.secondary,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    IconBadge(
                                      _refueled
                                          ? Icons.check_circle_rounded
                                          : Icons.blender_rounded,
                                      size: 42,
                                      gradient: _refueled
                                          ? AppTheme.successGradient
                                          : null,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'RECARGA POST-ENTRENO',
                                            style: AppTheme.label.copyWith(
                                              color: _refueled
                                                  ? AppTheme.success
                                                  : brand.secondary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          const Text(
                                            '+500 ml agua · Batido Proteína (+28g P)',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                          const Text(
                                            'Registra tu hidratación y recuperación muscular en 1 toque',
                                            style: TextStyle(
                                              color: AppTheme.textSecondary,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: _refueled
                                          ? AppTheme.success
                                          : brand.secondary,
                                      side: BorderSide(
                                        color: (_refueled
                                                ? AppTheme.success
                                                : brand.secondary)
                                            .withValues(alpha: 0.6),
                                      ),
                                    ),
                                    onPressed: (_refueling || _refueled)
                                        ? null
                                        : _logPostWorkoutRefuel,
                                    icon: _refueling
                                        ? AppSpinner(
                                            size: 16,
                                            strokeWidth: 2,
                                            color: brand.primary,
                                          )
                                        : Icon(
                                            _refueled
                                                ? Icons.check_rounded
                                                : Icons.water_drop_rounded,
                                            size: 18,
                                          ),
                                    label: Text(
                                      _refueled
                                          ? 'Recarga registrada en Bienestar'
                                          : 'Registrar recarga ahora',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          disableAnimations,
                          (c) => c
                              .animate()
                              .fadeIn(delay: 480.ms)
                              .slideY(begin: 0.08),
                        ),

                        const SizedBox(height: 22),
                        GradientButton(
                          label: _shared
                              ? 'Compartido en tu feed'
                              : 'Compartir en el feed',
                          icon: _shared
                              ? Icons.check_rounded
                              : Icons.ios_share_rounded,
                          loading: _sharing,
                          gradient: _shared ? AppTheme.successGradient : null,
                          onPressed: _shared ? null : _share,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => context.push('/card'),
                          icon: Icon(
                            Icons.auto_awesome_rounded,
                            size: 18,
                            color: brand.secondary,
                          ),
                          label: const Text('Ver mi Carta Holográfica 3D'),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () => context.go('/'),
                          child: const Text('Volver al inicio'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.topCenter,
              child: ConfettiWidget(
                confettiController: _confetti,
                blastDirectionality: BlastDirectionality.explosive,
                numberOfParticles: 50,
                gravity: 0.2,
                maxBlastForce: 30,
                minBlastForce: 10,
                colors: [
                  brand.primary,
                  brand.secondary,
                  AppTheme.warning,
                  AppTheme.hot,
                  AppTheme.success,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(IconData icon, String label, double value, String suffix) =>
      Expanded(
        child: AppCard(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
          child: Column(
            children: [
              GradientIcon(icon, size: 22),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedCount(
                  value,
                  suffix: suffix,
                  style: AppTheme.display(24),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: AppTheme.label.copyWith(fontSize: 10),
                ),
              ),
            ],
          ),
        ),
      );
}

class _XpCard extends StatelessWidget {
  final XpAward award;
  const _XpCard({required this.award});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final level = award.level;
    final from = award.leveledUp || level.levelXpNeeded == 0
        ? 0.0
        : ((level.levelXp - award.total) / level.levelXpNeeded).clamp(0.0, 1.0);
    return AppCard(
      glow: brand.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const GradientIcon(Icons.bolt_rounded, size: 34),
                        const SizedBox(width: 6),
                        AnimatedCount(
                          award.total.toDouble(),
                          style: AppTheme.display(46),
                        ),
                        const SizedBox(width: 6),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            'XP',
                            style: AppTheme.display(22, color: brand.secondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (award.multiplier > 1) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    gradient: AppTheme.fireGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'x${award.multiplier.toStringAsFixed(1)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: pickOnGradient(AppTheme.fireGradient.colors),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          for (final (i, item) in award.items.indexed) ...[
            (() {
              final row = Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '+${item.amount}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppTheme.success,
                      ),
                    ),
                  ],
                ),
              );
              return disableAnimations
                  ? row
                  : row
                      .animate()
                      .fadeIn(delay: (600 + 110 * i).ms)
                      .slideX(begin: 0.1);
            })(),
          ],
          const Divider(height: 24, color: AppTheme.border),
          Row(
            children: [
              LevelBadge(award.levelAfter, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'NIVEL ${award.levelAfter}',
                          style:
                              AppTheme.label.copyWith(color: brand.secondary),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${level.levelXp}/${level.levelXpNeeded} XP',
                            textAlign: TextAlign.end,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    XpBar(level.fraction, from: from),
                  ],
                ),
              ),
            ],
          ),
          if (award.leveledUp) ...[
            const SizedBox(height: 14),
            (() {
              final banner = Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                decoration: BoxDecoration(
                  gradient: brand.brandGradient,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  '¡NIVEL ${award.levelAfter} DESBLOQUEADO!',
                  textAlign: TextAlign.center,
                  style: AppTheme.display(24, color: brand.onBrandGradient),
                ),
              );
              return disableAnimations
                  ? banner
                  : banner
                      .animate()
                      .scale(
                        delay: 1300.ms,
                        duration: 700.ms,
                        curve: Curves.elasticOut,
                      )
                      .then()
                      .shimmer(
                        duration: 1500.ms,
                        color: Colors.white.withValues(alpha: 0.5),
                      );
            })(),
          ],
        ],
      ),
    );
  }
}

class _RankUpCard extends StatelessWidget {
  final RankChange change;
  const _RankUpCard({required this.change});

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final to = RankInfo.of(change.to);
    Widget emblem = RankEmblem(change.to, size: 56);
    if (!disableAnimations) {
      emblem = emblem
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .scaleXY(end: 1.08, duration: 900.ms);
    }
    return AppCard(
      glow: to.style.glow,
      child: Row(
        children: [
          if (change.from != null) ...[
            RankEmblem(change.from!, size: 44, glow: false),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Icon(
                Icons.arrow_forward_rounded,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
          emblem,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  muscleName(change.muscle),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                Text(
                  change.from == null
                      ? 'Rango desbloqueado: ${to.label}'
                      : '¡Ahora eres ${to.label}!',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: to.style.main,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
