import 'dart:async';
import 'dart:ui' show FontFeature, ImageFilter;
import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/form_coach/pose_analyzer.dart';
import '../../features/workout/exercise_swap_service.dart';
import '../../models/routine.dart';
import '../../models/workout_set.dart';
import '../../providers/exercise_provider.dart';
import '../../providers/routine_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../services/workout_sound_service.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/exercise_picker.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';
import '../../widgets/workout/plate_calculator_sheet.dart';
import '../../widgets/workout/warmup_calculator_sheet.dart';
import '../form_coach/form_scanner_screen.dart';

typedef FormScanLauncher = Future<FormScanResult?> Function(
  BuildContext context,
  FormScannerArgs args,
);

/// Default launcher pushing [FormScannerScreen] for a set result; overridable in tests.
final formScanLauncherProvider = Provider<FormScanLauncher>(
  (_) => (context, args) => Navigator.of(context).push<FormScanResult>(
        MaterialPageRoute(builder: (_) => FormScannerScreen(args: args)),
      ),
);

class ActiveWorkoutScreen extends ConsumerWidget {
  const ActiveWorkoutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(activeWorkoutProvider);
    return state.when(
      loading: () => const _WorkoutLoadingView(),
      error: (e, _) => Scaffold(
        body: ErrorState(
          apiErrorMessage(e),
          onRetry: () => ref.read(activeWorkoutProvider.notifier).refresh(),
        ),
      ),
      data: (session) => session == null ? const _IdleView() : _ActiveView(session: session),
    );
  }
}

class _WorkoutLoadingView extends StatelessWidget {
  const _WorkoutLoadingView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Semantics(
          label: 'Cargando entrenamiento',
          child: const ExcludeSemantics(
            child: SingleChildScrollView(
              physics: NeverScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, 14, 16, 24),
              child: ResponsiveContainer(
                maxWidth: 880,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        ShimmerBox.circle(size: 36),
                        SizedBox(width: 12),
                        ShimmerBox(width: 96, height: 26, radius: 10),
                        Spacer(),
                        ShimmerBox(width: 92, height: 36, radius: 14),
                      ],
                    ),
                    SizedBox(height: 18),
                    ShimmerBox(height: 82, radius: 22),
                    SizedBox(height: 16),
                    ListCardsSkeleton(
                      count: 3,
                      height: 112,
                      padding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// No workout in progress

class _IdleView extends ConsumerWidget {
  const _IdleView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routines = ref.watch(myRoutinesProvider);
    final notifier = ref.read(activeWorkoutProvider.notifier);
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Volver al inicio',
          onPressed: () => context.go('/'),
        ),
        title: const Text(
          'Entrenar',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          ResponsiveContainer(
            maxWidth: 880,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('¿Qué toca\nhoy?', style: AppTheme.display(46)),
                const SizedBox(height: 8),
                const Text(
                  'Empieza libre y añade ejercicios sobre la marcha, o carga una de tus rutinas.',
                  style: TextStyle(color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 24),
                GradientButton(
                  label: 'Entrenamiento libre',
                  icon: Icons.bolt_rounded,
                  onPressed: () {
                    AppTheme.impact();
                    notifier.start();
                  },
                ),
                const SizedBox(height: 12),
                AppCard(
                  onTap: () => context.push('/form-scanner'),
                  glow: brand.secondary,
                  child: Row(children: [
                    const IconBadge(Icons.videocam_rounded),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Spotter IA en Vivo', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        SizedBox(height: 2),
                        Text(
                          'Escanea tu técnica con la cámara, corrige ángulos por voz y verifica PRs.',
                          style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                        ),
                      ]),
                    ),
                    Icon(Icons.chevron_right_rounded, color: brand.secondary),
                  ]),
                ),
                const SizedBox(height: 20),
                SectionHeader('Desde una rutina', action: 'Nueva', onAction: () => context.push('/routines/create')),
                routines.when(
                  loading: () => const ListCardsSkeleton(
                    count: 2,
                    height: 84,
                    padding: EdgeInsets.zero,
                  ),
                  error: (e, _) => Text(apiErrorMessage(e)),
                  data: (list) {
                    if (list.isEmpty) {
                      return AppCard(
                        onTap: () => context.push('/routines/create'),
                        child: const Row(children: [
                          IconBadge(Icons.playlist_add_rounded, gradient: AppTheme.successGradient),
                          SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              'Crea tu primera rutina para empezar con un toque.',
                              style: TextStyle(color: AppTheme.textSecondary),
                            ),
                          ),
                        ]),
                      );
                    }
                    final ordered = [
                      ...list.where((r) => r.isCoachAssigned),
                      ...list.where((r) => !r.isCoachAssigned),
                    ];
                    return Column(children: [
                      for (final (i, r) in ordered.indexed)
                        () {
                          final card = _RoutineCard(
                            routine: r,
                            onStart: () {
                              AppTheme.impact();
                              notifier.start(routine: r, routineId: r.id);
                            },
                          );
                          return disableAnimations
                              ? card
                              : card.animate().fadeIn(delay: (40 * i.clamp(0, 6)).ms).slideX(begin: 0.08);
                        }(),
                    ]);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoutineCard extends StatelessWidget {
  final Routine routine;
  final VoidCallback onStart;
  const _RoutineCard({required this.routine, required this.onStart});

  @override
  Widget build(BuildContext context) {
    final muscles = routine.exercises.map((e) => e.muscleGroup).toSet().take(3);
    final previews = routine.exercises.take(3).toList();
    final brand = BrandTheme.of(context);

    return AppCard(
      glow: routine.isCoachAssigned ? brand.primary : null,
      onTap: onStart,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (routine.isCoachAssigned) ...[
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: brand.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: brand.primary.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.verified_user_rounded, size: 11, color: brand.primary),
                      const SizedBox(width: 4),
                      Text(
                        'Asignada por tu entrenador',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: brand.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (routine.targetDaysPerWeek != null && routine.targetDaysPerWeek! > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: brand.secondary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      routine.targetDaysPerWeek == 1
                          ? '1 día/semana'
                          : '${routine.targetDaysPerWeek} días/semana',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: brand.secondary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Row(children: [
            SizedBox(
              width: 74,
              height: 54,
              child: Stack(children: [
                for (final (i, e) in previews.indexed)
                  Positioned(
                    left: i * 10.0,
                    top: i * 2.0,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.card, width: 2),
                      ),
                      child: ExercisePhoto(e.exerciseName, width: 50, height: 50, radius: 10, shade: false),
                    ),
                  ),
                if (previews.isEmpty) const IconBadge(Icons.list_alt_rounded),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  routine.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(height: 4),
                Text(
                  '${routine.exercises.length} ejercicios · ${muscles.map(muscleName).join(', ')}',
                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ]),
            ),
            Icon(Icons.play_circle_fill_rounded, color: brand.primary, size: 36),
          ]),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Workout in progress

class _ActiveView extends ConsumerStatefulWidget {
  final WorkoutSession session;
  const _ActiveView({required this.session});

  @override
  ConsumerState<_ActiveView> createState() => _ActiveViewState();
}

class _ActiveViewState extends ConsumerState<_ActiveView> {
  final _confetti = ConfettiController(duration: const Duration(milliseconds: 900));
  String? _prBanner;
  Timer? _bannerTimer;
  bool _finishing = false;
  bool _manualRestStop = false;

  @override
  void dispose() {
    _confetti.dispose();
    _bannerTimer?.cancel();
    super.dispose();
  }

  void _celebratePR(WorkoutSet set) {
    unawaited(ref.read(workoutSoundServiceProvider).playPrCelebration());
    if (!MediaQuery.disableAnimationsOf(context)) {
      _confetti.play();
    }
    final e1rmText = set.estimated1RM != null
        ? '${set.estimated1RM!.toStringAsFixed(1)} kg'
        : '${set.weight == set.weight.roundToDouble() ? set.weight.toStringAsFixed(0) : set.weight.toStringAsFixed(1)} kg × ${set.reps}';
    setState(() => _prBanner = '${set.exerciseName} · $e1rmText');
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _prBanner = null);
    });
  }

  void _stopRestSilently() {
    if (ref.read(restTimerProvider).active) {
      _manualRestStop = true;
      ref.read(restTimerProvider.notifier).stop();
    }
  }

  Future<void> _addExercise() async {
    final exclude = widget.session.orderedExercises.map((e) => e.exerciseId).toSet();
    final picked = await showExercisePicker(context, exclude: exclude);
    if (picked != null && mounted) ref.read(activeWorkoutProvider.notifier).addExercise(picked);
  }

  Future<void> _finish() async {
    final session = widget.session;
    if (session.workout.sets.isEmpty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Aún no hay series'),
          content: const Text('Registra al menos una serie para guardar el entrenamiento, o descártalo.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Descartar', style: TextStyle(color: AppTheme.error)),
            ),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Seguir')),
          ],
        ),
      );
      if (discard == true && mounted) {
        setState(() => _finishing = true);
        try {
          _stopRestSilently();
          await ref.read(activeWorkoutProvider.notifier).discard();
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
          }
        } finally {
          if (mounted) setState(() => _finishing = false);
        }
      }
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Terminar entrenamiento?'),
        content: Text(
          '${session.workout.sets.length} series · '
          '${session.workout.totalVolume.toStringAsFixed(0)} kg de volumen',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Seguir')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Terminar')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _finishing = true);
    final router = GoRouter.of(context);
    try {
      _stopRestSilently();
      final result = await ref.read(activeWorkoutProvider.notifier).finish();
      router.go('/workout/summary', extra: result);
    } catch (e) {
      if (mounted) {
        setState(() => _finishing = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<RestTimerState>(restTimerProvider, (prev, next) {
      if (next.active) {
        _manualRestStop = false;
      } else if (prev != null && prev.active) {
        if (_manualRestStop) {
          _manualRestStop = false;
        } else {
          unawaited(ref.read(workoutSoundServiceProvider).playRestFinished());
        }
      }
    });

    final s = widget.session;
    final exercises = s.orderedExercises;
    final rest = ref.watch(restTimerProvider);
    final soundsEnabled = ref.watch(workoutSoundsEnabledProvider);
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final onSuccess = pickOnColor(AppTheme.success);
    final isAutoRegulated =
        s.deloadShieldActive || (s.readinessScore != null && s.readinessScore! < 55);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
          tooltip: 'Minimizar',
          onPressed: () => context.go('/'),
        ),
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: _ElapsedTimer(startedAt: s.workout.startedAt),
        ),
        actions: [
          IconButton(
            key: const Key('workout_sound_toggle_btn'),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            tooltip: soundsEnabled
                ? 'Silenciar sonidos de entreno'
                : 'Activar sonidos de entreno',
            icon: Icon(
              soundsEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              color: soundsEnabled ? brand.secondary : AppTheme.textSecondary,
              size: 21,
            ),
            onPressed: () {
              AppTheme.tap();
              unawaited(ref.read(workoutSoundsEnabledProvider.notifier).toggle());
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: SizedBox(
              height: 38,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.success,
                  foregroundColor: onSuccess,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: _finishing ? null : _finish,
                child: _finishing
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: onSuccess,
                        ),
                      )
                    : const Text(
                        'Terminar',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
              ),
            ),
          ),
        ],
      ),
      body: Stack(children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 160),
          children: [
            ResponsiveContainer(
              maxWidth: 880,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SummaryStrip(session: s),
                  if (isAutoRegulated) ...[
                    const SizedBox(height: 10),
                    _AutoRegulationBanner(session: s),
                  ],
                  const SizedBox(height: 14),
                  if (exercises.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: EmptyState(
                        icon: Icons.fitness_center_rounded,
                        title: 'Añade tu primer ejercicio',
                        message: 'Te mostraremos tu última marca y el peso sugerido para progresar.',
                      ),
                    ),
                  for (final ex in exercises)
                    if (disableAnimations)
                      _ExerciseBlock(
                        key: ValueKey(ex.exerciseId),
                        exercise: ex,
                        session: s,
                        onPR: _celebratePR,
                      )
                    else
                      _ExerciseBlock(exercise: ex, session: s, onPR: _celebratePR)
                          .animate(key: ValueKey(ex.exerciseId))
                          .fadeIn(duration: 280.ms)
                          .slideY(begin: 0.05),
                  _AddExerciseButton(onTap: _addExercise),
                ],
              ),
            ),
          ],
        ),
        Align(
          alignment: Alignment.topCenter,
          child: ConfettiWidget(
            confettiController: _confetti,
            blastDirectionality: BlastDirectionality.explosive,
            numberOfParticles: 36,
            gravity: 0.25,
            emissionFrequency: 0.05,
            colors: [brand.primary, brand.secondary, AppTheme.warning, AppTheme.hot, AppTheme.success],
          ),
        ),
        if (_prBanner != null)
          Positioned(
            top: 8,
            left: 16,
            right: 16,
            child: ResponsiveContainer(
              maxWidth: 880,
              child: SizedBox(
                width: double.infinity,
                child: _PRBanner(text: _prBanner!),
              ),
            ),
          ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 16 + MediaQuery.of(context).padding.bottom,
          child: ResponsiveContainer(
            maxWidth: 880,
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: double.infinity,
              child: AnimatedSwitcher(
                duration: disableAnimations ? Duration.zero : 300.ms,
                transitionBuilder: (c, a) => SlideTransition(
                  position: Tween(begin: const Offset(0, 1.4), end: Offset.zero).animate(a),
                  child: c,
                ),
                child: rest.active
                    ? _RestTimerBar(
                        key: const ValueKey('rest'),
                        state: rest,
                        onSkip: _stopRestSilently,
                      )
                    : const SizedBox.shrink(key: ValueKey('none')),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _AutoRegulationBanner extends StatelessWidget {
  final WorkoutSession session;
  const _AutoRegulationBanner({required this.session});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final isDeload = session.deloadShieldActive;
    final color = isDeload ? brand.secondary : AppTheme.warning;
    final detail = isDeload
        ? 'Escudo de Descarga activo · cargas sugeridas reducidas un 15%.'
        : (session.readinessScore != null && session.readinessScore! < 40)
            ? 'Recuperación baja (${session.readinessScore}/100) · cargas ajustadas -5%.'
            : 'Recuperación moderada (${session.readinessScore}/100) · mantenemos tu carga segura.';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(isDeload ? Icons.shield_rounded : Icons.favorite_rounded, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              detail,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _ElapsedTimer extends StatefulWidget {
  final String? startedAt;
  const _ElapsedTimer({required this.startedAt});

  @override
  State<_ElapsedTimer> createState() => _ElapsedTimerState();
}

class _ElapsedTimerState extends State<_ElapsedTimer> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final start = (widget.startedAt != null ? DateTime.tryParse(widget.startedAt!) : null) ?? DateTime.now();
    final raw = DateTime.now().difference(start);
    final d = raw.isNegative ? Duration.zero : raw;
    final h = d.inHours;
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final sec = (d.inSeconds % 60).toString().padLeft(2, '0');
    Widget liveDot = Container(
      width: 8,
      height: 8,
      decoration: const BoxDecoration(color: AppTheme.error, shape: BoxShape.circle),
    );
    if (!disableAnimations) {
      liveDot = liveDot
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .fadeOut(duration: 800.ms);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      liveDot,
      const SizedBox(width: 10),
      Text(
        h > 0 ? '$h:$m:$sec' : '$m:$sec',
        key: const Key('elapsed_timer_readout'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTheme.display(28).copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ]);
  }
}

class _SummaryStrip extends StatelessWidget {
  final WorkoutSession session;
  const _SummaryStrip({required this.session});

  @override
  Widget build(BuildContext context) {
    final w = session.workout;
    final exercises = w.sets.map((s) => s.exerciseId).toSet().length;
    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(vertical: 16),
      gradient: BrandTheme.of(context).heroGradient,
      child: Row(children: [
        _item('VOLUMEN', w.totalVolume, ' kg'),
        _divider(),
        _item('SERIES', w.sets.length.toDouble(), ''),
        _divider(),
        _item('EJERCICIOS', exercises.toDouble(), ''),
      ]),
    );
  }

  Widget _item(String label, double value, String suffix) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedCount(value, suffix: suffix, style: AppTheme.display(26)),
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
          ]),
        ),
      );

  Widget _divider() => Container(width: 1, height: 34, color: AppTheme.border);
}

class _ExerciseBlock extends ConsumerStatefulWidget {
  final PlannedExercise exercise;
  final WorkoutSession session;
  final ValueChanged<WorkoutSet> onPR;
  const _ExerciseBlock({
    super.key,
    required this.exercise,
    required this.session,
    required this.onPR,
  });

  @override
  ConsumerState<_ExerciseBlock> createState() => _ExerciseBlockState();
}

class _ExerciseBlockState extends ConsumerState<_ExerciseBlock> {
  final _weight = TextEditingController();
  final _reps = TextEditingController();
  bool _saving = false;
  bool _weightPrefilled = false;
  bool _repsPrefilled = false;
  int _xpBursts = 0;
  int _lastBurstXp = 5;
  FormScanResult? _pendingScan;
  int? _pendingRpe;

  @override
  void initState() {
    super.initState();
    _prefill();
  }

  @override
  void didUpdateWidget(covariant _ExerciseBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.exercise.exerciseId != widget.exercise.exerciseId) {
      _weightPrefilled = false;
      _repsPrefilled = false;
      _weight.clear();
      _reps.clear();
      _pendingScan = null;
      _pendingRpe = null;
      _prefill();
    } else if (oldWidget.session.history != widget.session.history) {
      _prefill();
    }
  }

  @override
  void dispose() {
    _weight.dispose();
    _reps.dispose();
    super.dispose();
  }

  /// Fills weight and reps once each, as soon as history or routine targets are available.
  void _prefill() {
    final ex = widget.exercise;
    final sug = widget.session.suggestion(ex.exerciseId);
    if (!_weightPrefilled && _weight.text.isEmpty) {
      final w = sug?.weight ?? ex.targetWeight;
      if (w != null) {
        _weight.text = _fmt(w);
        _weightPrefilled = true;
      }
    }
    if (!_repsPrefilled && _reps.text.isEmpty) {
      final r = sug?.reps ?? int.tryParse(ex.targetReps?.split('-').first ?? '');
      if (r != null) {
        _reps.text = '$r';
        _repsPrefilled = true;
      }
    }
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  Future<void> _openFormScanner() async {
    if (_saving) return;
    final currentWeight = double.tryParse(_weight.text.replaceAll(',', '.'));
    final args = FormScannerArgs(
      exerciseName: widget.exercise.name,
      muscleGroup: widget.exercise.muscleGroup,
      weight: currentWeight,
      returnResultOnFinish: true,
    );
    final result = await ref.read(formScanLauncherProvider)(context, args);
    if (result != null && mounted) {
      final derivedRpe =
          result.estimatedRir != null ? (10 - result.estimatedRir!).clamp(1, 10) : null;
      setState(() {
        _pendingScan = result;
        _pendingRpe = derivedRpe;
        if (result.reps > 0) {
          _reps.text = '${result.reps}';
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.verified
                ? 'Técnica verificada (${result.formScore}/100${derivedRpe != null ? ' · RPE $derivedRpe' : ''}) · Pulsa ✓ para guardar'
                : 'Escaneo listo (${result.formScore}/100${derivedRpe != null ? ' · RPE $derivedRpe' : ''}) · Pulsa ✓ para guardar',
          ),
        ),
      );
    }
  }

  Future<void> _openPlateCalculator() async {
    final currentWeight = double.tryParse(_weight.text.replaceAll(',', '.')) ?? 60.0;
    final selected = await showPlateCalculatorSheet(context, initialWeight: currentWeight);
    if (selected != null && mounted) {
      setState(() => _weight.text = _fmt(selected));
    }
  }

  Future<void> _openWarmupCalculator() async {
    if (_saving) return;
    final currentWeight = double.tryParse(_weight.text.replaceAll(',', '.')) ??
        widget.exercise.targetWeight ??
        60.0;
    final currentReps = int.tryParse(_reps.text) ??
        int.tryParse(widget.exercise.targetReps?.split('-').first ?? '') ??
        5;
    final inferredEquipment = ExerciseSwapService.inferEquipment(widget.exercise.name);
    final initialBarKg = inferredEquipment == EquipmentType.barbell ? 20.0 : 0.0;
    await showWarmupCalculatorSheet(
      context,
      initialWeightKg: currentWeight,
      workingReps: currentReps.clamp(1, 30),
      initialBarWeightKg: initialBarKg,
      exerciseName: widget.exercise.name,
      onAddWarmupSets: (sets) => unawaited(_logWarmupSets(sets)),
    );
  }

  Future<void> _logWarmupSets(List<WarmupSet> warmupSets) async {
    if (_saving || warmupSets.isEmpty || !mounted) return;
    setState(() => _saving = true);
    var added = 0;
    try {
      final notifier = ref.read(activeWorkoutProvider.notifier);
      for (final ws in warmupSets) {
        await notifier.addSet(
          WorkoutSetRequest(
            exerciseId: widget.exercise.exerciseId,
            weight: ws.weightKg,
            reps: ws.reps,
          ),
        );
        added++;
      }
      if (!mounted) return;
      unawaited(ref.read(workoutSoundServiceProvider).playSetLogged());
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              added == 1
                  ? '1 serie de calentamiento añadida'
                  : '$added series de calentamiento añadidas',
            ),
          ),
        );
    } catch (e) {
      if (mounted) {
        final errMsg = apiErrorMessage(e);
        final message = added > 0
            ? 'Se añadieron $added/${warmupSets.length} series antes del error: $errMsg'
            : errMsg;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openSwapSheet() async {
    List<SwapCandidate> candidates;
    try {
      final catalog = await ref.read(allExercisesProvider.future);
      if (!mounted) return;
      final exclude = widget.session.orderedExercises.map((e) => e.exerciseId).toSet();
      final currentWeight = double.tryParse(_weight.text.replaceAll(',', '.'));
      candidates = ExerciseSwapService.findCandidates(
        currentName: widget.exercise.name,
        currentMuscleGroup: widget.exercise.muscleGroup,
        catalog: catalog,
        excludeIds: exclude,
        currentWeight: currentWeight,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
      return;
    }

    if (!mounted) return;
    final picked = await showModalBottomSheet<SwapCandidate>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(children: [
                Icon(Icons.swap_horiz_rounded, color: AppTheme.warning),
                SizedBox(width: 8),
                Expanded(
                  child: Text('¿Máquina ocupada?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
              ]),
              const SizedBox(height: 4),
              Text(
                'Alternativas para ${muscleName(widget.exercise.muscleGroup)} con conversión automática de carga:',
                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 14),
              if (candidates.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No hay más ejercicios disponibles para este grupo muscular.',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 380),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: candidates.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final c = candidates[i];
                      return InkWell(
                        onTap: () => Navigator.of(ctx).pop(c),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Row(children: [
                            ExercisePhoto(c.exercise.name, width: 44, height: 44, radius: 10, shade: false),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(c.exercise.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                                const SizedBox(height: 2),
                                Text(c.conversionNote, style: TextStyle(color: BrandTheme.of(ctx).secondary, fontSize: 12)),
                              ]),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppTheme.cardHigh,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                c.equipment.label,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (picked != null && mounted) {
      await ref.read(activeWorkoutProvider.notifier).replaceExercise(
            widget.exercise.exerciseId,
            picked.exercise,
            suggestedWeight: picked.suggestedWeight,
          );
      if (mounted && picked.suggestedWeight != null) {
        setState(() => _weight.text = _fmt(picked.suggestedWeight!));
      }
    }
  }

  Future<void> _log() async {
    if (_saving) return;
    final weight = double.tryParse(_weight.text.replaceAll(',', '.'));
    final reps = int.tryParse(_reps.text);
    if (weight == null || reps == null || reps <= 0 || weight < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Introduce un peso y unas repeticiones válidas')),
      );
      return;
    }
    setState(() => _saving = true);
    final scan = _pendingScan;
    final rpe = _pendingRpe ??
        (scan?.estimatedRir != null ? (10 - scan!.estimatedRir!).clamp(1, 10) : null);
    try {
      final set = await ref.read(activeWorkoutProvider.notifier).addSet(
            WorkoutSetRequest(
              exerciseId: widget.exercise.exerciseId,
              weight: weight,
              reps: reps,
              rpe: rpe,
              formScore: scan?.formScore,
              avgVelocity: scan != null && scan.avgVelocity > 0 ? scan.avgVelocity : null,
              formFeedback: scan?.feedback,
            ),
          );
      if (!mounted) return;
      final session = ref.read(activeWorkoutProvider).valueOrNull;
      if (session != null && session.isPR(set)) {
        widget.onPR(set);
      } else {
        unawaited(ref.read(workoutSoundServiceProvider).playSetLogged());
      }
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ref.read(restTimerProvider.notifier).start(widget.exercise.restSeconds);
      setState(() {
        _lastBurstXp = set.verified ? 20 : 5;
        _xpBursts++;
        _pendingScan = null;
        _pendingRpe = null;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final ex = widget.exercise;
    final s = widget.session;
    final sets = s.setsFor(ex.exerciseId);
    final last = s.lastPerformance(ex.exerciseId);
    final sug = s.suggestion(ex.exerciseId);
    final ghost = s.ghostTarget(ex.exerciseId);
    final currentVol = s.currentExerciseVolume(ex.exerciseId);
    final target = ex.targetSets != null ? '${ex.targetSets} × ${ex.targetReps ?? '-'}' : null;
    final downRegulated = sug != null &&
        sets.isEmpty &&
        (s.deloadShieldActive || (s.readinessScore != null && s.readinessScore! < 55));
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final onSuccess = pickOnGradient(AppTheme.successGradient.colors);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Pressable(
            tooltip: 'Ver técnica de ${ex.name}',
            semanticLabel: 'Ver técnica de ${ex.name}',
            borderRadius: BorderRadius.circular(14),
            onTap: () => showTechniqueSheet(
              context,
              exerciseId: ex.exerciseId,
              name: ex.name,
              muscleGroup: ex.muscleGroup,
            ),
            child: Stack(children: [
              ExercisePhoto(ex.name, width: 52, height: 52, radius: 14, animate: true, shade: false),
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                  child: const Icon(Icons.info_outline_rounded, size: 12, color: Colors.white),
                ),
              ),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                ex.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              Text(
                [muscleName(ex.muscleGroup), if (target != null) 'Objetivo $target'].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
              ),
            ]),
          ),
          if (sets.isEmpty)
            IconButton(
              icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted, size: 20),
              tooltip: 'Quitar',
              onPressed: () => ref.read(activeWorkoutProvider.notifier).removeExercise(ex.exerciseId),
            ),
        ]),
        const SizedBox(height: 10),

        // Quick smart tools bar: AI Form Scanner, "Máquina Ocupada" Swap, Plate Calculator, Warm-Up Generator
        Wrap(spacing: 8, runSpacing: 8, children: [
          _ActionChip(
            icon: Icons.videocam_rounded,
            label: 'Spotter IA',
            color: brand.secondary,
            onTap: _openFormScanner,
          ),
          _ActionChip(
            icon: Icons.swap_horiz_rounded,
            label: 'Ocupada',
            color: AppTheme.warning,
            onTap: _openSwapSheet,
          ),
          _ActionChip(
            icon: Icons.adjust_rounded,
            label: 'Discos',
            color: brand.primary,
            onTap: _openPlateCalculator,
          ),
          _ActionChip(
            key: Key('warmup_chip_${ex.exerciseId}'),
            icon: Icons.local_fire_department_rounded,
            label: 'Calentamiento',
            color: AppTheme.fire,
            onTap: _openWarmupCalculator,
          ),
        ]),
        const SizedBox(height: 10),

        // Ghost Mode live race bar
        if (ghost != null) ...[
          _GhostRaceBar(currentVolume: currentVol, ghost: ghost),
          const SizedBox(height: 10),
        ],

        Wrap(spacing: 8, runSpacing: 8, children: [
          if (last != null)
            _Pill(
              icon: Icons.history_rounded,
              text: 'Última vez: ${_fmt(last.weight)} kg × ${last.reps}',
            ),
          if (sug != null && sets.isEmpty)
            _Pill(
              icon: downRegulated ? Icons.shield_rounded : Icons.trending_up_rounded,
              highlight: true,
              accentColor: downRegulated ? AppTheme.warning : brand.primary,
              text: 'Sugerido: ${_fmt(sug.weight)} kg × ${sug.reps}',
              onTap: () => setState(() {
                _weight.text = _fmt(sug.weight);
                _reps.text = '${sug.reps}';
              }),
            ),
          if (downRegulated)
            _Pill(
              icon: s.deloadShieldActive ? Icons.shield_rounded : Icons.favorite_rounded,
              highlight: true,
              accentColor: s.deloadShieldActive ? brand.secondary : AppTheme.warning,
              text: 'Ajustado por recuperación / descarga',
            ),
          if (last == null && sets.isEmpty)
            const _Pill(
              icon: Icons.auto_awesome_rounded,
              text: 'Primera vez: ¡marca tu punto de partida!',
            ),
        ]),

        // Pending AI Form Scanner badge ready to log
        if (_pendingScan != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: (_pendingScan!.verified ? AppTheme.success : brand.secondary).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: (_pendingScan!.verified ? AppTheme.success : brand.secondary).withValues(alpha: 0.6),
              ),
            ),
            child: Row(children: [
              Icon(
                _pendingScan!.verified ? Icons.verified_rounded : Icons.videocam_rounded,
                size: 18,
                color: _pendingScan!.verified ? AppTheme.success : brand.secondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Spotter IA: ${_pendingScan!.formScore}%'
                  '${_pendingScan!.verified ? ' VERIFICADA' : ''}'
                  '${_pendingScan!.avgVelocity > 0 ? ' · ${_pendingScan!.avgVelocity.toStringAsFixed(2)} m/s' : ''}'
                  '${_pendingRpe != null ? ' · RPE $_pendingRpe' : ''}'
                  '${_pendingScan!.estimatedRir != null ? ' (RIR ~${_pendingScan!.estimatedRir})' : ''}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              Pressable(
                tooltip: 'Descartar escaneo IA',
                semanticLabel: 'Descartar escaneo IA',
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() {
                  _pendingScan = null;
                  _pendingRpe = null;
                }),
                child: const SizedBox(
                  width: 28,
                  height: 28,
                  child: Icon(Icons.close_rounded, size: 16, color: AppTheme.textSecondary),
                ),
              ),
            ]),
          ),
        ],

        if (sets.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final (i, set) in sets.indexed)
            _SetRow(
              key: ValueKey(set.id),
              index: i + 1,
              set: set,
              pr: s.isPR(set),
              onDelete: () => ref.read(activeWorkoutProvider.notifier).deleteSet(set.id),
            ),
        ],
        const SizedBox(height: 12),

        // Ergonomic set input bar: wide 40px stepper targets on every viewport!
        LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 430;
            final xpBurst = (_xpBursts > 0 && !disableAnimations)
                ? Positioned(
                    top: -6,
                    child: IgnorePointer(
                      child: Text('+$_lastBurstXp XP', style: AppTheme.display(18, color: brand.secondary))
                          .animate(key: ValueKey(_xpBursts))
                          .fadeIn(duration: 120.ms)
                          .moveY(begin: 0, end: -36, duration: 900.ms, curve: Curves.easeOut)
                          .then()
                          .fadeOut(duration: 250.ms),
                    ),
                  )
                : null;

            if (isCompact) {
              final narrowBtn = constraints.maxWidth < 275 ? 38.0 : 40.0;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 11,
                        child: _Stepper(
                          controller: _weight,
                          label: 'KG',
                          step: 2.5,
                          decimals: true,
                          buttonWidth: narrowBtn,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 10,
                        child: _Stepper(
                          controller: _reps,
                          label: 'REPS',
                          step: 1,
                          buttonWidth: narrowBtn,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Pressable(
                        tooltip: 'Registrar serie ${sets.length + 1}',
                        borderRadius: BorderRadius.circular(15),
                        onTap: _saving ? null : _log,
                        child: Container(
                          height: 48,
                          decoration: BoxDecoration(
                            gradient: AppTheme.successGradient,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          alignment: Alignment.center,
                          child: _saving
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: onSuccess,
                                  ),
                                )
                              : Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(Icons.check_rounded, color: onSuccess, size: 22),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Registrar serie ${sets.length + 1}',
                                          maxLines: 1,
                                          style: TextStyle(
                                            color: onSuccess,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      if (xpBurst != null) xpBurst,
                    ],
                  ),
                ],
              );
            }

            return Row(children: [
              SizedBox(
                width: 24,
                child: Text('${sets.length + 1}', style: AppTheme.display(22, color: AppTheme.textMuted)),
              ),
              const SizedBox(width: 8),
              Expanded(child: _Stepper(controller: _weight, label: 'KG', step: 2.5, decimals: true)),
              const SizedBox(width: 10),
              Expanded(child: _Stepper(controller: _reps, label: 'REPS', step: 1)),
              const SizedBox(width: 10),
              Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                Pressable(
                  tooltip: 'Registrar serie ${sets.length + 1}',
                  semanticLabel: 'Registrar serie ${sets.length + 1}',
                  borderRadius: BorderRadius.circular(16),
                  onTap: _saving ? null : _log,
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      gradient: AppTheme.successGradient,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: _saving
                        ? Padding(
                            padding: const EdgeInsets.all(15),
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: onSuccess),
                          )
                        : Icon(Icons.check_rounded, color: onSuccess, size: 30),
                  ),
                ),
                if (xpBurst != null) xpBurst,
              ]),
            ]);
          },
        ),
      ]),
    );
  }
}

class _ActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ActionChip({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
        ]),
      ),
    );
  }
}

class _GhostRaceBar extends StatelessWidget {
  final double currentVolume;
  final GhostTarget ghost;

  const _GhostRaceBar({required this.currentVolume, required this.ghost});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final target = ghost.bestSessionVolume;
    final ratio = target <= 0 ? 0.0 : (currentVolume / target).clamp(0.0, 1.0);
    final ahead = currentVolume >= target && currentVolume > 0;
    final delta = (currentVolume - target).abs().toStringAsFixed(0);
    final accent = ahead ? AppTheme.success : brand.secondary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.auto_fix_high_rounded, size: 14, color: accent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              ahead
                  ? 'Modo Fantasma · ¡Superado por +$delta kg!'
                  : 'Modo Fantasma · A $delta kg de tu mejor sesión (${target.toStringAsFixed(0)} kg)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: accent),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${(ratio * 100).round()}%',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: accent,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ]),
        const SizedBox(height: 6),
        AnimatedProgressBar(
          value: ratio,
          height: 6,
          gradient: ahead ? AppTheme.successGradient : brand.brandGradient,
          trackColor: AppTheme.surface,
          showGlowDot: ratio > 0.02,
          semanticLabel: 'Progreso Modo Fantasma',
        ),
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool highlight;
  final Color? accentColor;
  final VoidCallback? onTap;
  const _Pill({
    required this.icon,
    required this.text,
    this.highlight = false,
    this.accentColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = accentColor ?? BrandTheme.of(context).primary;
    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: highlight ? c.withValues(alpha: 0.16) : AppTheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: highlight ? c.withValues(alpha: 0.6) : AppTheme.border),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: highlight ? c : AppTheme.textSecondary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                color: highlight ? AppTheme.textPrimary : AppTheme.textSecondary,
                fontWeight: highlight ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _SetRow extends StatelessWidget {
  final int index;
  final WorkoutSet set;
  final bool pr;
  final Future<void> Function() onDelete;
  const _SetRow({super.key, required this.index, required this.set, required this.pr, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final onFire = pickOnGradient(AppTheme.fireGradient.colors);
    final hasBadges = set.formScore != null || pr || set.rpe != null;
    final weightLabel = set.weight == set.weight.roundToDouble()
        ? set.weight.toStringAsFixed(0)
        : set.weight.toStringAsFixed(1);

    final Widget row = Dismissible(
      key: ValueKey('dismiss-${set.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        try {
          await onDelete();
          return true;
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
          }
          return false;
        }
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        decoration: BoxDecoration(
          color: AppTheme.error.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete_outline_rounded, color: AppTheme.error),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: pr ? AppTheme.warning.withValues(alpha: 0.1) : AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: pr ? AppTheme.warning.withValues(alpha: 0.6) : Colors.transparent),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              SizedBox(width: 24, child: Text('$index', style: AppTheme.display(18, color: AppTheme.textMuted))),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$weightLabel kg × ${set.reps}',
                      maxLines: 1,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '1RM ${set.estimated1RM?.toStringAsFixed(1) ?? '-'}',
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 12,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.check_circle_rounded, color: AppTheme.success, size: 18),
            ]),
            if (hasBadges) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 24),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (pr)
                      Container(
                        key: Key('pr_pill_${set.id}'),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                        decoration: BoxDecoration(
                          gradient: AppTheme.fireGradient,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'PR',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: onFire),
                        ),
                      ),
                    if (set.formScore != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: (set.verified ? AppTheme.success : brand.secondary).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: (set.verified ? AppTheme.success : brand.secondary).withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (set.verified) ...[
                            const Icon(Icons.verified_rounded, size: 11, color: AppTheme.success),
                            const SizedBox(width: 3),
                          ],
                          Text(
                            set.verified ? 'Verificada ${set.formScore}%' : 'Técnica ${set.formScore}%',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: set.verified ? AppTheme.success : brand.secondary,
                            ),
                          ),
                        ]),
                      ),
                    if (set.rpe != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: AppTheme.cardHigh,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Text(
                          'RPE ${set.rpe}',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
    return disableAnimations
        ? row
        : row.animate(key: ValueKey('anim-${set.id}')).fadeIn(duration: 250.ms).slideX(begin: -0.05);
  }
}

class _Stepper extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final double step;
  final bool decimals;
  final double buttonWidth;
  const _Stepper({
    required this.controller,
    required this.label,
    required this.step,
    this.decimals = false,
    this.buttonWidth = 40.0,
  });

  void _bump(int dir) {
    AppTheme.tap();
    final current = double.tryParse(controller.text.replaceAll(',', '.')) ?? 0;
    final next = (current + step * dir).clamp(0, 999).toDouble();
    controller.text =
        decimals && next != next.roundToDouble() ? next.toStringAsFixed(1) : next.toStringAsFixed(0);
  }

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(vertical: 3),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(children: [
          _btn(Icons.remove_rounded, () => _bump(-1), tooltip: 'Restar $label'),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextField(
                  controller: controller,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.numberWithOptions(decimal: decimals),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(decimals ? r'[0-9.,]' : r'[0-9]'))],
                  style: AppTheme.display(22).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: '0',
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, maxLines: 1, style: AppTheme.label.copyWith(fontSize: 9)),
                ),
              ],
            ),
          ),
          _btn(Icons.add_rounded, () => _bump(1), tooltip: 'Sumar $label'),
        ]),
      );

  Widget _btn(IconData icon, VoidCallback onTap, {required String tooltip}) => Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: buttonWidth,
            height: 48,
            child: Icon(icon, size: 20, color: AppTheme.textSecondary),
          ),
        ),
      );
}

class _AddExerciseButton extends StatelessWidget {
  final VoidCallback onTap;
  const _AddExerciseButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        height: 64,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: brand.primary.withValues(alpha: 0.6), width: 1.5),
          color: brand.primary.withValues(alpha: 0.08),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.add_rounded, color: brand.primary),
              const SizedBox(width: 8),
              Text('Añadir ejercicio', style: TextStyle(color: brand.primary, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PRBanner extends StatelessWidget {
  final String text;
  const _PRBanner({required this.text});

  @override
  Widget build(BuildContext context) {
    final onFire = pickOnGradient(AppTheme.fireGradient.colors);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final Widget banner = Container(
      key: const Key('pr_celebration_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        gradient: AppTheme.fireGradient,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: AppTheme.fire.withValues(alpha: 0.5), blurRadius: 24)],
      ),
      child: Row(children: [
        Icon(Icons.emoji_events_rounded, color: onFire, size: 32),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('¡NUEVO RÉCORD!', style: AppTheme.display(24, color: onFire)),
              Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w600, color: onFire),
              ),
            ],
          ),
        ),
      ]),
    );
    return disableAnimations
        ? banner
        : banner.animate().scale(duration: 450.ms, curve: Curves.elasticOut).fadeIn();
  }
}

class _RestTimerBar extends ConsumerWidget {
  final RestTimerState state;
  final VoidCallback onSkip;
  const _RestTimerBar({super.key, required this.state, required this.onSkip});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.read(restTimerProvider.notifier);
    final brand = BrandTheme.of(context);
    final m = state.remaining ~/ 60;
    final s = (state.remaining % 60).toString().padLeft(2, '0');
    final borderTint =
        Color.lerp(Colors.white, brand.secondary, 0.35) ?? brand.secondary;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: brand.primary.withValues(alpha: 0.22),
            blurRadius: 28,
            spreadRadius: -6,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.56),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Stack(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppTheme.cardHigh.withValues(alpha: 0.80),
                      AppTheme.card.withValues(alpha: 0.70),
                      AppTheme.surface.withValues(alpha: 0.84),
                    ],
                  ),
                  border: Border.all(
                    color: borderTint.withValues(alpha: 0.28),
                    width: 1.0,
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final scaledChipPx = MediaQuery.textScalerOf(context).scale(12);
                    final isCompact = constraints.maxWidth < 310 || scaledChipPx > 15.5;
                    final stackControls = constraints.maxWidth < 310 && scaledChipPx >= 21.0;
                    final ringSize = isCompact ? 44.0 : 52.0;
                    final ringStroke = isCompact ? 4.5 : 5.0;
                    final gapAfterRing = isCompact ? 10.0 : 14.0;
                    final chipGap = isCompact ? 4.0 : 6.0;

                    final ring = ProgressRing(
                      value: state.progress,
                      size: ringSize,
                      stroke: ringStroke,
                      duration: const Duration(milliseconds: 280),
                      gradient: brand.brandGradient,
                      child: Icon(
                        Icons.hourglass_bottom_rounded,
                        size: isCompact ? 18 : 20,
                        color: brand.secondary,
                      ),
                    );

                    final readout = Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text('DESCANSO', style: AppTheme.label),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '$m:$s',
                              key: const Key('rest_timer_readout'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.display(32).copyWith(
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );

                    final skipButton = IconButton(
                      onPressed: onSkip,
                      visualDensity: isCompact ? VisualDensity.compact : VisualDensity.standard,
                      padding: isCompact ? EdgeInsets.zero : null,
                      constraints: isCompact
                          ? const BoxConstraints(minWidth: 36, minHeight: 36)
                          : null,
                      icon: const Icon(Icons.skip_next_rounded),
                      tooltip: 'Saltar',
                    );

                    final minusChip = _chip(
                      '-15',
                      () => timer.add(-15),
                      tooltip: 'Restar 15 segundos',
                      compact: isCompact,
                    );
                    final plusChip = _chip(
                      '+15',
                      () => timer.add(15),
                      tooltip: 'Sumar 15 segundos',
                      compact: isCompact,
                    );

                    if (stackControls) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            ring,
                            SizedBox(width: gapAfterRing),
                            readout,
                            skipButton,
                          ]),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              minusChip,
                              const SizedBox(width: 8),
                              plusChip,
                            ],
                          ),
                        ],
                      );
                    }

                    return Row(children: [
                      ring,
                      SizedBox(width: gapAfterRing),
                      readout,
                      SizedBox(width: chipGap),
                      minusChip,
                      SizedBox(width: chipGap),
                      plusChip,
                      SizedBox(width: chipGap),
                      skipButton,
                    ]);
                  },
                ),
              ),
              Positioned(
                top: 0,
                left: 24,
                right: 24,
                child: IgnorePointer(
                  child: Container(
                    height: 1.2,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          Colors.white.withValues(alpha: 0.48),
                          brand.secondary.withValues(alpha: 0.32),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(
    String label,
    VoidCallback onTap, {
    required String tooltip,
    bool compact = false,
  }) =>
      Pressable(
        onTap: onTap,
        tooltip: tooltip,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 7 : 10,
            vertical: compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Text(
            label,
            maxLines: 1,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 12,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      );
}
