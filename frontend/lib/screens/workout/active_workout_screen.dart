import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;
import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/app_prefs.dart';
import '../../config/exercise_cues.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../config/tokens.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../features/form_coach/pose_analyzer.dart';
import '../../features/workout/exercise_swap_service.dart';
import '../../models/exercise.dart';
import '../../models/routine.dart';
import '../../models/workout.dart';
import '../../models/workout_set.dart';
import '../../providers/avatar_morphology_provider.dart';
import '../../providers/exercise_provider.dart';
import '../../providers/routine_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/workout_repository.dart';
import '../../services/workout_sound_service.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/exercise_picker.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';
import '../../widgets/workout/exercise_history_sheet.dart';
import '../../widgets/workout/overload_coach_banner.dart';
import '../../widgets/workout/plate_calculator_sheet.dart';
import '../../widgets/workout/rest_preset_sheet.dart';
import '../../widgets/workout/rpe_picker_sheet.dart';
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

Color _supersetColor(String group) {
  final key = group.trim().toUpperCase();
  if (key.startsWith('A')) return AppTheme.accent;
  if (key.startsWith('B')) return const Color(0xFFA78BFA);
  if (key.startsWith('C')) return AppTheme.warning;
  if (key.startsWith('D')) return const Color(0xFFFB7185);
  return AppTheme.accent;
}

Color _setTypeColor(SetType type) => switch (type) {
      SetType.warmup => AppTheme.warning,
      SetType.dropset => const Color(0xFFA78BFA),
      SetType.failure => AppTheme.error,
      SetType.normal => AppTheme.textMuted,
    };

String _foldForLookup(String raw) => raw
    .toLowerCase()
    .trim()
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ü', 'u')
    .replaceAll('ñ', 'n');

List<String> _lookupExerciseCues(String name) {
  final direct = exerciseCues[name];
  if (direct != null && direct.isNotEmpty) return direct;
  final norm = _foldForLookup(name);
  if (norm.isEmpty) return const [];
  for (final entry in exerciseCues.entries) {
    if (_foldForLookup(entry.key) == norm) return entry.value;
  }
  return const [];
}

class ActiveWorkoutScreen extends ConsumerStatefulWidget {
  const ActiveWorkoutScreen({super.key});

  @override
  ConsumerState<ActiveWorkoutScreen> createState() =>
      _ActiveWorkoutScreenState();
}

class _ActiveWorkoutScreenState extends ConsumerState<ActiveWorkoutScreen> {
  bool _finishing = false;

  Future<void> _executeFinish(String? notes) async {
    if (_finishing) return;
    setState(() => _finishing = true);
    final router = GoRouter.maybeOf(context);
    try {
      final result = await ref
          .read(activeWorkoutProvider.notifier)
          .finish(notes: notes);
      if (!mounted) return;
      setState(() => _finishing = false);
      router?.go('/workout/summary', extra: result);
    } catch (e) {
      if (mounted) {
        setState(() => _finishing = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  Future<void> _executeDiscard() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    try {
      await ref.read(activeWorkoutProvider.notifier).discard();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(activeWorkoutProvider);
    return state.when(
      loading: () => const _WorkoutLoadingView(),
      error: (e, _) => Scaffold(
        body: ErrorState(
          apiErrorMessage(e),
          onRetry: () => ref.read(activeWorkoutProvider.notifier).refresh(),
        ),
      ),
      data: (session) {
        if (session == null) {
          return _finishing ? const _WorkoutLoadingView() : const _IdleView();
        }
        return _ActiveView(
          session: session,
          finishing: _finishing,
          onFinish: _executeFinish,
          onDiscard: _executeDiscard,
        );
      },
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
    final width = MediaQuery.sizeOf(context).width;
    final twoColRoutines = width >= 720;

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
      body: HeroAtmosphere(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
          children: [
            ResponsiveContainer(
              maxWidth: 1040,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('¿Qué toca\nhoy?', style: AppTheme.display(46)),
                  const SizedBox(height: 8),
                  const Text(
                    'Empieza libre y añade ejercicios sobre la marcha, o carga una de tus rutinas.',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 22),
                  GradientButton(
                    label: 'Entrenamiento libre',
                    icon: Icons.bolt_rounded,
                    onPressed: () => notifier.start(),
                  ),
                  const SizedBox(height: 12),
                  AppCard(
                    onTap: () => context.push('/form-scanner'),
                    glow: brand.secondary,
                    child: Row(
                      children: [
                        const IconBadge(Icons.videocam_rounded),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Spotter IA en Vivo',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Escanea tu técnica con la cámara, corrige ángulos por voz y verifica PRs.',
                                style: TextStyle(
                                  color: AppTheme.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: brand.secondary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  SectionHeader(
                    'Desde una rutina',
                    action: 'Nueva',
                    onAction: () => context.push('/routines/create'),
                  ),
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
                          child: const Row(
                            children: [
                              IconBadge(
                                Icons.playlist_add_rounded,
                                gradient: AppTheme.successGradient,
                              ),
                              SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  'Crea tu primera rutina para empezar con un toque.',
                                  style:
                                      TextStyle(color: AppTheme.textSecondary),
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      final ordered = [
                        ...list.where((r) => r.isCoachAssigned),
                        ...list.where((r) => !r.isCoachAssigned),
                      ];

                      if (twoColRoutines) {
                        return LayoutBuilder(
                          builder: (ctx, c) {
                            final cardW = math.max(
                              280.0,
                              ((c.maxWidth - 14) / 2).floorToDouble(),
                            );
                            return Wrap(
                              spacing: 14,
                              runSpacing: 14,
                              children: [
                                for (final (i, r) in ordered.indexed)
                                  () {
                                    final card = SizedBox(
                                      width: cardW,
                                      child: _RoutineCard(
                                        routine: r,
                                        margin: EdgeInsets.zero,
                                        onStart: () => notifier.start(
                                          routine: r,
                                          routineId: r.id,
                                        ),
                                      ),
                                    );
                                    return disableAnimations
                                        ? card
                                        : card
                                            .animate()
                                            .fadeIn(
                                              delay: (40 * i.clamp(0, 6)).ms,
                                            )
                                            .slideY(begin: 0.05);
                                  }(),
                              ],
                            );
                          },
                        );
                      }

                      return Column(
                        children: [
                          for (final (i, r) in ordered.indexed)
                            () {
                              final card = _RoutineCard(
                                routine: r,
                                onStart: () => notifier.start(
                                  routine: r,
                                  routineId: r.id,
                                ),
                              );
                              return disableAnimations
                                  ? card
                                  : card
                                      .animate()
                                      .fadeIn(delay: (40 * i.clamp(0, 6)).ms)
                                      .slideX(begin: 0.08);
                            }(),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoutineCard extends StatelessWidget {
  final Routine routine;
  final VoidCallback onStart;
  final EdgeInsetsGeometry margin;
  const _RoutineCard({
    required this.routine,
    required this.onStart,
    this.margin = const EdgeInsets.only(bottom: 14),
  });

  @override
  Widget build(BuildContext context) {
    final muscles = routine.exercises.map((e) => e.muscleGroup).toSet().take(3);
    final previews = routine.exercises.take(3).toList();
    final brand = BrandTheme.of(context);

    return AppCard(
      margin: margin,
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: brand.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: brand.primary.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.verified_user_rounded,
                        size: 11,
                        color: brand.primary,
                      ),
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
                if (routine.targetDaysPerWeek != null &&
                    routine.targetDaysPerWeek! > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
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
          Row(
            children: [
              SizedBox(
                width: 74,
                height: 54,
                child: Stack(
                  children: [
                    for (final (i, e) in previews.indexed)
                      Positioned(
                        left: i * 10.0,
                        top: i * 2.0,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppTheme.card, width: 2),
                          ),
                          child: ExercisePhoto(
                            e.exerciseName,
                            width: 50,
                            height: 50,
                            radius: 10,
                            shade: false,
                          ),
                        ),
                      ),
                    if (previews.isEmpty)
                      const IconBadge(Icons.list_alt_rounded),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      routine.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${routine.exercises.length} ejercicios · ${muscles.map(muscleName).join(', ')}',
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.play_circle_fill_rounded,
                color: brand.primary,
                size: 36,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Workout in progress

/// Contiguous grouping of exercises for rendering superset/circuit vertical rails.
class _ExerciseRun {
  final String? supersetGroup;
  final List<PlannedExercise> items;

  const _ExerciseRun({required this.supersetGroup, required this.items});

  bool get isSuperset => supersetGroup != null && items.length >= 2;
}

class _ActiveView extends ConsumerStatefulWidget {
  final WorkoutSession session;
  final bool finishing;
  final Future<void> Function(String? notes) onFinish;
  final Future<void> Function() onDiscard;

  const _ActiveView({
    required this.session,
    required this.finishing,
    required this.onFinish,
    required this.onDiscard,
  });

  @override
  ConsumerState<_ActiveView> createState() => _ActiveViewState();
}

class _ActiveViewState extends ConsumerState<_ActiveView> {
  final _confetti = ConfettiController(duration: const Duration(milliseconds: 900));
  final Map<int, GlobalKey> _exerciseKeys = {};
  String? _prBanner;
  Timer? _bannerTimer;
  bool _manualRestStop = false;

  @override
  void dispose() {
    _confetti.dispose();
    _bannerTimer?.cancel();
    super.dispose();
  }

  GlobalKey _keyForExercise(int exerciseId) =>
      _exerciseKeys.putIfAbsent(exerciseId, () => GlobalKey());

  void _celebratePR(WorkoutSet set) {
    unawaited(ref.read(workoutSoundServiceProvider).playPrCelebration());
    if (!MediaQuery.disableAnimationsOf(context)) {
      _confetti.play();
    }
    final e1rmText = (set.estimated1RM != null && set.estimated1RM! > 0)
        ? (set.weight > 0
            ? '${set.estimated1RM!.toStringAsFixed(1)} kg'
            : '${set.estimated1RM!.toStringAsFixed(0)} reps')
        : (set.weight > 0
            ? '${set.weight == set.weight.roundToDouble() ? set.weight.toStringAsFixed(0) : set.weight.toStringAsFixed(1)} kg × ${set.reps}'
            : '${set.reps} reps');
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
      unawaited(ref.read(activeWorkoutProvider.notifier).syncDraftRestTimer());
    }
  }

  Future<void> _addExercise() async {
    final exclude =
        widget.session.orderedExercises.map((e) => e.exerciseId).toSet();
    final picked = await showExercisePicker(context, exclude: exclude);
    if (picked != null && mounted) {
      await ref.read(activeWorkoutProvider.notifier).addExercise(picked);
    }
  }

  void _advanceToSupersetExercise(
    PlannedExercise nextExercise,
    String groupLabel,
  ) {
    final ctx = _exerciseKeys[nextExercise.exerciseId]?.currentContext;
    if (ctx != null) {
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: 0.12,
        ),
      );
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(
              'Superserie $groupLabel · Siguiente: ${nextExercise.name}',
            ),
          ),
        );
    }
  }

  static List<_ExerciseRun> _groupExercises(List<PlannedExercise> exercises) {
    final runs = <_ExerciseRun>[];
    for (final ex in exercises) {
      final rawGroup = ex.supersetGroup?.trim().toUpperCase();
      final group = (rawGroup != null && rawGroup.isNotEmpty) ? rawGroup : null;
      if (group != null &&
          runs.isNotEmpty &&
          runs.last.supersetGroup == group) {
        runs.last.items.add(ex);
      } else {
        runs.add(_ExerciseRun(supersetGroup: group, items: [ex]));
      }
    }
    return runs;
  }

  Future<void> _finish() async {
    if (widget.finishing) return;
    final session = widget.session;

    // 1. No sets at all -> prompt to discard or keep going
    if (session.workout.sets.isEmpty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Aún no hay series'),
          content: const Text(
            'Registra al menos una serie para guardar el entrenamiento, o descártalo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(
                'Descartar',
                style: TextStyle(color: AppTheme.error),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Seguir'),
            ),
          ],
        ),
      );
      if (discard == true && mounted) {
        await widget.onDiscard();
      }
      return;
    }

    // 2. Only warmup sets logged -> warn athlete clearly before backend rejection
    if (session.workingSetsCount == 0) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Solo series de calentamiento'),
          content: Text(
            'Has registrado ${session.warmupSetsCount} ${session.warmupSetsCount == 1 ? 'serie' : 'series'} de calentamiento (W), '
            'pero necesitas al menos 1 serie efectiva para guardar el entrenamiento.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(
                'Descartar',
                style: TextStyle(color: AppTheme.error),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Seguir'),
            ),
          ],
        ),
      );
      if (discard == true && mounted) {
        await widget.onDiscard();
      }
      return;
    }

    // 3. Normal finish dialog with optional session notes (maxLength: 500)
    // Owned by a StatefulWidget so TextEditingController disposes AFTER exit animation.
    final result = await showDialog<({bool confirmed, String notes})>(
      context: context,
      builder: (_) => _FinishWorkoutDialog(
        workingSetsCount: session.workingSetsCount,
        warmupSetsCount: session.warmupSetsCount,
        workingVolume: session.workingVolume,
        initialNotes: session.workout.notes ?? '',
      ),
    );
    if (result == null || !result.confirmed || !mounted) return;

    final finishNotes = result.notes.trim();
    final hadExistingNotes =
        session.workout.notes != null && session.workout.notes!.trim().isNotEmpty;
    final notesPayload =
        finishNotes.isNotEmpty ? finishNotes : (hadExistingNotes ? '' : null);
    await widget.onFinish(notesPayload);
  }

  Widget _buildExercisesColumn(
    WorkoutSession s,
    List<PlannedExercise> exercises,
    bool disableAnimations,
  ) {
    final runs = _groupExercises(exercises);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (exercises.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: EmptyState(
              icon: Icons.fitness_center_rounded,
              title: 'Añade tu primer ejercicio',
              message:
                  'Te mostraremos tu última marca y el peso sugerido para progresar.',
            ),
          ),
        for (final run in runs)
          if (run.isSuperset)
            _buildSupersetGroup(run, s, disableAnimations)
          else
            for (final ex in run.items)
              _wrapBlockAnimation(
                ex,
                _ExerciseBlock(
                  key: ValueKey(ex.exerciseId),
                  anchorKey: _keyForExercise(ex.exerciseId),
                  exercise: ex,
                  session: s,
                  onPR: _celebratePR,
                ),
                disableAnimations,
              ),
        _AddExerciseButton(onTap: _addExercise),
      ],
    );
  }

  Widget _buildSupersetGroup(
    _ExerciseRun run,
    WorkoutSession s,
    bool disableAnimations,
  ) {
    final group = run.supersetGroup!;
    final color = _supersetColor(group);
    return Container(
      key: Key('superset_rail_$group'),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border(
          left: BorderSide(color: color, width: 4),
        ),
        color: color.withValues(alpha: 0.04),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 0, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 2),
            child: Row(
              children: [
                Icon(Icons.link_rounded, size: 15, color: color),
                const SizedBox(width: 6),
                Text(
                  'SUPERSERIE $group · ${run.items.length} ejercicios',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: ensureDarkSurfaceLegibility(
                      color,
                      surface: AppTheme.background,
                      minContrast: 4.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final (idx, ex) in run.items.indexed)
            _wrapBlockAnimation(
              ex,
              _ExerciseBlock(
                key: ValueKey(ex.exerciseId),
                anchorKey: _keyForExercise(ex.exerciseId),
                exercise: ex,
                session: s,
                supersetBadge: '$group${idx + 1}',
                supersetColor: color,
                supersetNextExercise:
                    idx + 1 < run.items.length ? run.items[idx + 1] : null,
                onSupersetAdvance: idx + 1 < run.items.length
                    ? () => _advanceToSupersetExercise(run.items[idx + 1], group)
                    : null,
                onPR: _celebratePR,
              ),
              disableAnimations,
            ),
        ],
      ),
    );
  }

  Widget _wrapBlockAnimation(
    PlannedExercise ex,
    Widget block,
    bool disableAnimations,
  ) {
    if (disableAnimations) return block;
    return block
        .animate(key: ValueKey('anim-block-${ex.exerciseId}'))
        .fadeIn(duration: 280.ms)
        .slideY(begin: 0.05);
  }

  Widget _buildDesktopTelemetryCockpit(
    WorkoutSession s,
    RestTimerState rest,
    BrandTheme brand,
    AvatarMorphology morphology,
    bool disableAnimations,
  ) {
    final workedCounts = s.workedMuscleSetCounts;
    final maxSets = workedCounts.values.fold(0, math.max);
    final colors = <String, Color>{};
    final intensities = <String, double>{};
    for (final entry in workedCounts.entries) {
      final norm = AnatomyMuscleGroups.fromBackendCode(entry.key);
      final ratio = maxSets > 0 ? (entry.value / maxSets).clamp(0.3, 1.0) : 0.6;
      colors[norm] =
          Color.lerp(brand.secondary, brand.primary, ratio) ?? brand.primary;
      intensities[norm] = (0.45 + 0.50 * ratio).clamp(0.0, 1.0);
    }

    final primaryExercise =
        s.orderedExercises.isNotEmpty ? s.orderedExercises.first : null;

    return SingleChildScrollView(
      key: const Key('workout_desktop_cockpit'),
      padding: const EdgeInsets.only(bottom: 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SummaryStrip(session: s),
          const SizedBox(height: 12),
          if (rest.active) ...[
            _RestTimerBar(
              key: const ValueKey('rest'),
              state: rest,
              onSkip: _stopRestSilently,
            ),
            const SizedBox(height: 12),
          ],
          AppCard(
            variant: AppCardVariant.glass,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.accessibility_new_rounded,
                      size: 16,
                      color: brand.secondary,
                    ),
                    const SizedBox(width: 7),
                    const Expanded(
                      child: Text(
                        'Músculos activos en sesión',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    Text(
                      '${workedCounts.length} ${workedCounts.length == 1 ? 'grupo' : 'grupos'}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                AnatomyViewer3D(
                  compact: true,
                  height: 220,
                  muscleColors: colors,
                  muscleIntensity: intensities,
                  accentColor: brand.primary,
                  morphology: morphology,
                ),
              ],
            ),
          ),
          AppCard(
            variant: AppCardVariant.subtle,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('HERRAMIENTAS RÁPIDAS', style: AppTheme.label),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ActionChip(
                      icon: Icons.adjust_rounded,
                      label: 'Discos',
                      color: brand.primary,
                      onTap: () => showPlateCalculatorSheet(
                        context,
                        initialWeight: primaryExercise?.targetWeight ?? 60.0,
                      ),
                    ),
                    _ActionChip(
                      icon: Icons.local_fire_department_rounded,
                      label: 'Calentamiento',
                      color: AppTheme.fire,
                      onTap: () {
                        final catalog =
                            ref.read(allExercisesProvider).valueOrNull;
                        Exercise? match;
                        if (primaryExercise != null && catalog != null) {
                          for (final e in catalog) {
                            if (e.id == primaryExercise.exerciseId) {
                              match = e;
                              break;
                            }
                          }
                        }
                        final resolvedEq = match != null
                            ? ExerciseSwapService.resolveEquipment(match)
                            : (primaryExercise != null
                                ? ExerciseSwapService.inferEquipment(
                                    primaryExercise.name,
                                  )
                                : EquipmentType.barbell);
                        final barKg =
                            resolvedEq == EquipmentType.barbell ? 20.0 : 0.0;
                        showWarmupCalculatorSheet(
                          context,
                          initialWeightKg:
                              primaryExercise?.targetWeight ?? 60.0,
                          workingReps: int.tryParse(
                                primaryExercise?.targetReps
                                        ?.split('-')
                                        .first ??
                                    '',
                              ) ??
                              8,
                          initialBarWeightKg: barKg,
                          exerciseName: primaryExercise?.name,
                          onAddWarmupSets: primaryExercise == null
                              ? null
                              : (sets) => unawaited(
                                    _logCockpitWarmupSets(
                                      primaryExercise,
                                      sets,
                                    ),
                                  ),
                        );
                      },
                    ),
                    _ActionChip(
                      icon: Icons.videocam_rounded,
                      label: 'Spotter IA',
                      color: brand.secondary,
                      onTap: () => context.push(
                        '/form-scanner',
                        extra: primaryExercise == null
                            ? const FormScannerArgs()
                            : FormScannerArgs(
                                exerciseName: primaryExercise.name,
                                muscleGroup: primaryExercise.muscleGroup,
                                weight: primaryExercise.targetWeight,
                                exerciseCues:
                                    _lookupExerciseCues(primaryExercise.name),
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _logCockpitWarmupSets(
    PlannedExercise target,
    List<WarmupSet> warmupSets,
  ) async {
    if (warmupSets.isEmpty || !mounted) return;
    var added = 0;
    var queued = 0;
    try {
      final notifier = ref.read(activeWorkoutProvider.notifier);
      for (final ws in warmupSets) {
        if (!mounted) return;
        final saved = await notifier.addSet(
          ws.toSetRequest(
            target.exerciseId,
            supersetGroup: target.supersetGroup,
          ),
        );
        if (saved == null) {
          queued++;
        } else {
          added++;
        }
      }
      if (!mounted) return;
      if (added > 0) {
        unawaited(ref.read(workoutSoundServiceProvider).playSetLogged());
      }
      final total = warmupSets.length;
      final String message;
      if (queued == 0) {
        message = added == 1
            ? '1 serie de calentamiento añadida'
            : '$added series de calentamiento añadidas';
      } else if (added == 0) {
        message = queued == 1
            ? '1 serie de calentamiento en cola. Se sincronizará al volver la conexión.'
            : '$queued series de calentamiento en cola. Se sincronizarán al volver la conexión.';
      } else {
        message =
            'Se añadieron $added/$total series. $queued ${queued == 1 ? 'quedó en cola' : 'quedaron en cola'} y se sincronizará${queued == 1 ? '' : 'n'} al volver la conexión.';
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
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
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<RestTimerState>(restTimerProvider, (prev, next) {
      if (next.active) {
        _manualRestStop = false;
      } else if (prev != null && prev.active) {
        if (_manualRestStop || widget.finishing) {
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
    final morphology = ref.watch(avatarMorphologyProvider);
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final onSuccess = pickOnColor(AppTheme.success);
    final isDesktop =
        AppBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);
    final isAutoRegulated = s.deloadShieldActive ||
        s.isDeloadDay ||
        (s.readinessScore != null && s.readinessScore! < 55);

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
              soundsEnabled
                  ? Icons.volume_up_rounded
                  : Icons.volume_off_rounded,
              color: soundsEnabled ? brand.secondary : AppTheme.textSecondary,
              size: 21,
            ),
            onPressed: () {
              AppTheme.tap();
              unawaited(
                ref.read(workoutSoundsEnabledProvider.notifier).toggle(),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 38),
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.success,
                  foregroundColor: onSuccess,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: widget.finishing ? null : _finish,
                child: widget.finishing
                    ? AppSpinner(size: 18, strokeWidth: 2, color: onSuccess)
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
      body: HeroAtmosphere(
        child: Stack(
          children: [
            if (isDesktop)
              ResponsiveContainer.dashboard(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 7,
                      child: ListView(
                        padding: const EdgeInsets.only(bottom: 120),
                        children: [
                          if (isAutoRegulated) ...[
                            _AutoRegulationBanner(session: s),
                            const SizedBox(height: 12),
                          ],
                          _buildExercisesColumn(s, exercises, disableAnimations),
                        ],
                      ),
                    ),
                    const SizedBox(width: 22),
                    Expanded(
                      flex: 5,
                      child: _buildDesktopTelemetryCockpit(
                        s,
                        rest,
                        brand,
                        morphology,
                        disableAnimations,
                      ),
                    ),
                  ],
                ),
              )
            else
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
                        _buildExercisesColumn(s, exercises, disableAnimations),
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
                colors: [
                  brand.primary,
                  brand.secondary,
                  AppTheme.warning,
                  AppTheme.hot,
                  AppTheme.success,
                ],
              ),
            ),
            if (_prBanner != null)
              Positioned(
                top: 8,
                left: 16,
                right: 16,
                child: IgnorePointer(
                  child: ResponsiveContainer(
                    maxWidth: 880,
                    child: SizedBox(
                      width: double.infinity,
                      child: _PRBanner(text: _prBanner!),
                    ),
                  ),
                ),
              ),
            if (!isDesktop)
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
                        position: Tween(
                          begin: const Offset(0, 1.4),
                          end: Offset.zero,
                        ).animate(a),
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
          ],
        ),
      ),
    );
  }
}

class _FinishWorkoutDialog extends StatefulWidget {
  final int workingSetsCount;
  final int warmupSetsCount;
  final double workingVolume;
  final String initialNotes;

  const _FinishWorkoutDialog({
    required this.workingSetsCount,
    required this.warmupSetsCount,
    required this.workingVolume,
    required this.initialNotes,
  });

  @override
  State<_FinishWorkoutDialog> createState() => _FinishWorkoutDialogState();
}

class _FinishWorkoutDialogState extends State<_FinishWorkoutDialog> {
  late final TextEditingController _notesCtrl;

  @override
  void initState() {
    super.initState();
    _notesCtrl = TextEditingController(text: widget.initialNotes);
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('¿Terminar entrenamiento?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.workingSetsCount} ${widget.workingSetsCount == 1 ? 'serie efectiva' : 'series efectivas'}'
              '${widget.warmupSetsCount > 0 ? ' (+${widget.warmupSetsCount} cal.)' : ''}'
              ' · ${widget.workingVolume.toStringAsFixed(0)} de volumen',
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('finish_workout_notes_input'),
              controller: _notesCtrl,
              maxLength: 500,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Notas de la sesión (opcional)',
                hintText: 'Sensaciones, sueño, molestias, ritmo...',
                isDense: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.pop(context, (confirmed: false, notes: '')),
          child: const Text('Seguir'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(
            context,
            (confirmed: true, notes: _notesCtrl.text),
          ),
          child: const Text('Terminar'),
        ),
      ],
    );
  }
}

class _AutoRegulationBanner extends StatelessWidget {
  final WorkoutSession session;
  const _AutoRegulationBanner({required this.session});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final isDeload = session.deloadShieldActive || session.isDeloadDay;
    final color = isDeload ? brand.secondary : AppTheme.warning;
    final detail = isDeload
        ? 'Modo Descarga activo · cargas sugeridas reducidas un 15%.'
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
          Icon(
            isDeload ? Icons.shield_rounded : Icons.favorite_rounded,
            size: 17,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              detail,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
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
    final start = (widget.startedAt != null
            ? DateTime.tryParse(widget.startedAt!)
            : null) ??
        DateTime.now();
    final raw = DateTime.now().difference(start);
    final d = raw.isNegative ? Duration.zero : raw;
    final h = d.inHours;
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final sec = (d.inSeconds % 60).toString().padLeft(2, '0');
    Widget liveDot = Container(
      width: 8,
      height: 8,
      decoration:
          const BoxDecoration(color: AppTheme.error, shape: BoxShape.circle),
    );
    if (!disableAnimations) {
      liveDot = liveDot
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .fadeOut(duration: 800.ms);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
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
      ],
    );
  }
}

class _SummaryStrip extends StatelessWidget {
  final WorkoutSession session;
  const _SummaryStrip({required this.session});

  @override
  Widget build(BuildContext context) {
    final workingSets = session.workingSetsCount;
    final warmupSets = session.warmupSetsCount;
    final exercises = session.workout.sets
        .where((s) => s.isWorking)
        .map((s) => s.exerciseId)
        .toSet()
        .length;
    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(vertical: 16),
      gradient: BrandTheme.of(context).heroGradient,
      child: Row(
        children: [
          _item('VOLUMEN', session.workingVolume, ''),
          _divider(),
          _item(
            warmupSets > 0 ? 'EFECTIVAS (+$warmupSets W)' : 'SERIES',
            workingSets.toDouble(),
            '',
          ),
          _divider(),
          _item('EJERCICIOS', exercises.toDouble(), ''),
        ],
      ),
    );
  }

  Widget _item(String label, double value, String suffix) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedCount(
                  value,
                  suffix: suffix,
                  style: AppTheme.display(26),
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

  Widget _divider() => Container(width: 1, height: 34, color: AppTheme.border);
}

class _ExerciseBlock extends ConsumerStatefulWidget {
  final GlobalKey? anchorKey;
  final PlannedExercise exercise;
  final WorkoutSession session;
  final String? supersetBadge;
  final Color? supersetColor;
  final PlannedExercise? supersetNextExercise;
  final VoidCallback? onSupersetAdvance;
  final ValueChanged<WorkoutSet> onPR;

  const _ExerciseBlock({
    super.key,
    this.anchorKey,
    required this.exercise,
    required this.session,
    this.supersetBadge,
    this.supersetColor,
    this.supersetNextExercise,
    this.onSupersetAdvance,
    required this.onPR,
  });

  @override
  ConsumerState<_ExerciseBlock> createState() => _ExerciseBlockState();
}

class _ExerciseBlockState extends ConsumerState<_ExerciseBlock> {
  final _weight = TextEditingController();
  final _reps = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _saving = false;
  bool _weightPrefilled = false;
  bool _repsPrefilled = false;
  bool _showNoteInput = false;
  int _xpBursts = 0;
  int _lastBurstXp = 5;
  FormScanResult? _pendingScan;
  double? _pendingRpe;
  SetType _selectedSetType = SetType.normal;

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
      _noteCtrl.clear();
      _showNoteInput = false;
      _pendingScan = null;
      _pendingRpe = null;
      _selectedSetType = SetType.normal;
      _prefill();
    } else if (oldWidget.session.history != widget.session.history ||
        oldWidget.session.recentSessions != widget.session.recentSessions) {
      _prefill();
    }
  }

  @override
  void dispose() {
    _weight.dispose();
    _reps.dispose();
    _noteCtrl.dispose();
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

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  void _cycleSetType() {
    final next = switch (_selectedSetType) {
      SetType.normal => SetType.warmup,
      SetType.warmup => SetType.dropset,
      SetType.dropset => SetType.failure,
      SetType.failure => SetType.normal,
    };
    setState(() => _selectedSetType = next);
  }

  Future<void> _openRpePicker() async {
    final res = await showRpePickerSheet(
      context,
      currentRpe: _pendingRpe,
      targetRpe: widget.session.targetRpe,
    );
    if (res != null && mounted) {
      setState(() => _pendingRpe = res.rpe);
    }
  }

  Future<void> _openRestPresetSheet() async {
    final res = await showRestPresetSheet(
      context,
      currentSeconds: widget.exercise.restSeconds,
      exerciseName: widget.exercise.name,
    );
    if (res != null && mounted) {
      ref
          .read(activeWorkoutProvider.notifier)
          .setExerciseRestSeconds(widget.exercise.exerciseId, res.seconds);
    }
  }

  void _openHistorySheet() {
    final sessions = widget.session.sessionsFor(widget.exercise.exerciseId);
    showExerciseHistorySheet(
      context,
      exerciseName: widget.exercise.name,
      sessions: sessions,
      onCopySet: (weight, reps, rpe) {
        if (!mounted) return;
        setState(() {
          _weight.text = _fmt(weight);
          _reps.text = '$reps';
          _weightPrefilled = true;
          _repsPrefilled = true;
          if (rpe != null) _pendingRpe = rpe;
        });
      },
    );
  }

  Future<void> _openEditSetSheet(WorkoutSet target) async {
    final res = await showObsidianSheet<_SetEditOutcome>(
      context: context,
      maxWidth: 520,
      useRootNavigator: true,
      builder: (ctx) => _EditSetSheetBody(
        set: target,
        targetRpe: widget.session.targetRpe,
      ),
    );
    if (res == null || !mounted) return;

    final notifier = ref.read(activeWorkoutProvider.notifier);
    try {
      if (res.deleted) {
        await notifier.deleteSet(target.id);
      } else if (res.request != null) {
        await notifier.updateSet(target.id, res.request!);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  Future<void> _openFormScanner() async {
    if (_saving) return;
    final currentWeight = double.tryParse(_weight.text.replaceAll(',', '.'));
    final args = FormScannerArgs(
      exerciseName: widget.exercise.name,
      muscleGroup: widget.exercise.muscleGroup,
      weight: currentWeight,
      exerciseCues: _lookupExerciseCues(widget.exercise.name),
      returnResultOnFinish: true,
    );
    final result = await ref.read(formScanLauncherProvider)(context, args);
    if (result == null || !mounted) return;

    // Anti-cheat guard: refuse to attach simulated / demo Spotter telemetry!
    if (result.isSimulated) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Modo demo no verificable · Usa la cámara real para adjuntar puntuación técnica',
            ),
          ),
        );
      return;
    }

    final derivedRpe = result.estimatedRir != null
        ? (10 - result.estimatedRir!).clamp(1, 10).toDouble()
        : null;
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
              ? 'Técnica verificada (${result.formScore}/100${derivedRpe != null ? ' · RPE ${formatRpe(derivedRpe)}' : ''}) · Pulsa ✓ para guardar'
              : 'Escaneo listo (${result.formScore}/100${derivedRpe != null ? ' · RPE ${formatRpe(derivedRpe)}' : ''}) · Pulsa ✓ para guardar',
        ),
      ),
    );
  }

  Future<void> _openPlateCalculator() async {
    final currentWeight =
        double.tryParse(_weight.text.replaceAll(',', '.')) ?? 60.0;
    final selected =
        await showPlateCalculatorSheet(context, initialWeight: currentWeight);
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
    final catalog = ref.read(allExercisesProvider).valueOrNull;
    Exercise? catalogMatch;
    if (catalog != null) {
      for (final e in catalog) {
        if (e.id == widget.exercise.exerciseId) {
          catalogMatch = e;
          break;
        }
      }
    }
    final resolvedEq = catalogMatch != null
        ? ExerciseSwapService.resolveEquipment(catalogMatch)
        : ExerciseSwapService.inferEquipment(widget.exercise.name);
    final initialBarKg = resolvedEq == EquipmentType.barbell ? 20.0 : 0.0;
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
    var queued = 0;
    try {
      final notifier = ref.read(activeWorkoutProvider.notifier);
      for (final ws in warmupSets) {
        if (!mounted) return;
        final saved = await notifier.addSet(
          ws.toSetRequest(
            widget.exercise.exerciseId,
            supersetGroup: widget.exercise.supersetGroup,
          ),
        );
        if (saved == null) {
          queued++;
        } else {
          added++;
        }
      }
      if (!mounted) return;
      if (added > 0) {
        unawaited(ref.read(workoutSoundServiceProvider).playSetLogged());
      }
      final total = warmupSets.length;
      final String message;
      if (queued == 0) {
        message = added == 1
            ? '1 serie de calentamiento añadida'
            : '$added series de calentamiento añadidas';
      } else if (added == 0) {
        message = queued == 1
            ? '1 serie de calentamiento en cola. Se sincronizará al volver la conexión.'
            : '$queued series de calentamiento en cola. Se sincronizarán al volver la conexión.';
      } else {
        message =
            'Se añadieron $added/$total series. $queued ${queued == 1 ? 'quedó en cola' : 'quedaron en cola'} y se sincronizará${queued == 1 ? '' : 'n'} al volver la conexión.';
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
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
      final exclude =
          widget.session.orderedExercises.map((e) => e.exerciseId).toSet();
      final currentWeight = double.tryParse(_weight.text.replaceAll(',', '.'));
      Exercise? currentEx;
      for (final e in catalog) {
        if (e.id == widget.exercise.exerciseId) {
          currentEx = e;
          break;
        }
      }
      final initialCandidates = ExerciseSwapService.findCandidates(
        currentName: widget.exercise.name,
        currentMuscleGroup: widget.exercise.muscleGroup,
        currentExercise: currentEx,
        catalog: catalog,
        excludeIds: exclude,
        currentWeight: currentWeight,
      );

      // Best-effort batch fetch of athlete's real history for swap candidates
      Map<int, List<ExerciseSessionHistory>>? histories;
      if (initialCandidates.isNotEmpty) {
        try {
          histories = await ref
              .read(workoutRepositoryProvider)
              .getBatchExerciseHistory(
                initialCandidates.map((c) => c.exercise.id).toList(),
                sessions: 1,
              )
              .timeout(const Duration(seconds: 2));
        } catch (_) {
          histories = null;
        }
      }
      if (!mounted) return;
      candidates = histories != null && histories.isNotEmpty
          ? ExerciseSwapService.findCandidates(
              currentName: widget.exercise.name,
              currentMuscleGroup: widget.exercise.muscleGroup,
              currentExercise: currentEx,
              catalog: catalog,
              excludeIds: exclude,
              currentWeight: currentWeight,
              exerciseHistories: histories,
            )
          : initialCandidates;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
      return;
    }

    if (!mounted) return;
    final morphology = ref.read(avatarMorphologyProvider);
    final picked = await showObsidianSheet<SwapCandidate>(
      context: context,
      maxWidth: 620,
      useRootNavigator: true,
      builder: (ctx) => _SwapSheetBody(
        currentMuscleGroup: widget.exercise.muscleGroup,
        candidates: candidates,
        morphology: morphology,
      ),
    );

    if (picked != null && mounted) {
      // Only let didUpdateWidget apply new weight when replacing in-place (hasSets == false).
      // When hasSets == true, replaceExercise inserts replacement at idx+1 and this block
      // keeps its existing exercise + weight untouched!
      final hadSets =
          widget.session.setsFor(widget.exercise.exerciseId).isNotEmpty;
      await ref.read(activeWorkoutProvider.notifier).replaceExercise(
            widget.exercise.exerciseId,
            picked.exercise,
            suggestedWeight: picked.suggestedWeight,
          );
      if (!hadSets && mounted && picked.suggestedWeight != null) {
        setState(() {
          _weight.text = _fmt(picked.suggestedWeight!);
          _weightPrefilled = true;
        });
      }
    }
  }

  Future<void> _log() async {
    if (_saving) return;
    final weight = double.tryParse(_weight.text.replaceAll(',', '.'));
    final reps = int.tryParse(_reps.text);
    if (weight == null ||
        reps == null ||
        reps <= 0 ||
        reps > 200 ||
        weight < 0 ||
        weight > 600) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Introduce un peso (0–600 kg) y unas repeticiones válidas (1–200)',
          ),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    final scan = _pendingScan;
    final validScan = (scan != null && !scan.isSimulated) ? scan : null;
    final rpe = _pendingRpe ??
        (validScan?.estimatedRir != null
            ? (10 - validScan!.estimatedRir!).clamp(6, 10).toDouble()
            : null);
    final setType = _selectedSetType;
    final note = _noteCtrl.text.trim();
    try {
      final set = await ref.read(activeWorkoutProvider.notifier).addSet(
            WorkoutSetRequest(
              exerciseId: widget.exercise.exerciseId,
              weight: weight,
              reps: reps,
              rpe: rpe,
              setType: setType,
              supersetGroup: widget.exercise.supersetGroup,
              notes: note.isEmpty ? null : note,
              formScore: validScan?.formScore,
              avgVelocity: validScan != null && validScan.avgVelocity > 0
                  ? validScan.avgVelocity
                  : null,
              formFeedback: validScan?.feedback,
            ),
          );
      if (!mounted) return;
      if (set == null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Serie guardada en cola. Se sincronizará cuando vuelva la conexión.',
              ),
            ),
          );
        setState(() {
          _saving = false;
          _pendingScan = null;
          _pendingRpe = null;
          _noteCtrl.clear();
          _showNoteInput = false;
          if (_selectedSetType == SetType.warmup) {
            _selectedSetType = SetType.normal;
          }
        });
        return;
      }
      final session = ref.read(activeWorkoutProvider).valueOrNull;
      final isPr = set.isWorking && session != null && session.isPR(set);
      if (isPr) {
        widget.onPR(set);
      } else {
        unawaited(ref.read(workoutSoundServiceProvider).playSetLogged());
      }
      ScaffoldMessenger.of(context).hideCurrentSnackBar();

      if (set.isWorking) {
        // Supersets auto-advance to next sibling without triggering full rest mid-round!
        if (widget.onSupersetAdvance != null) {
          widget.onSupersetAdvance!();
        } else {
          final autoStart = ref.read(restAutoStartProvider);
          final restSec = widget.exercise.restSeconds;
          if (autoStart && restSec > 0) {
            ref.read(restTimerProvider.notifier).start(restSec);
            unawaited(
              ref.read(activeWorkoutProvider.notifier).syncDraftRestTimer(),
            );
          }
        }
      }

      setState(() {
        if (set.isWorking) {
          _lastBurstXp = set.verified ? 20 : 5;
          _xpBursts++;
        }
        _pendingScan = null;
        _pendingRpe = null;
        _noteCtrl.clear();
        _showNoteInput = false;
        if (_selectedSetType == SetType.warmup) {
          _selectedSetType = SetType.normal;
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final ex = widget.exercise;
    final s = widget.session;
    final sets = s.setsFor(ex.exerciseId);
    final workingSets = s.workingSetsFor(ex.exerciseId);
    final nextWorkingNumber = workingSets.length + 1;
    final last = s.lastPerformance(ex.exerciseId);
    final latestSession = s.latestSession(ex.exerciseId);
    final ghost = s.ghostTarget(ex.exerciseId);
    final currentVol = s.currentExerciseVolume(ex.exerciseId);
    final target =
        ex.targetSets != null ? '${ex.targetSets} × ${ex.targetReps ?? '-'}' : null;
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final onSuccess = pickOnGradient(AppTheme.successGradient.colors);

    var workingRowCounter = 0;

    return Container(
      key: widget.anchorKey,
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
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
                  child: Stack(
                    children: [
                      ExercisePhoto(
                        ex.name,
                        width: 52,
                        height: 52,
                        radius: 14,
                        animate: true,
                        shade: false,
                      ),
                      Positioned(
                        right: 2,
                        bottom: 2,
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.info_outline_rounded,
                            size: 12,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (widget.supersetBadge != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: (widget.supersetColor ?? AppTheme.accent)
                                    .withValues(alpha: 0.20),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: (widget.supersetColor ??
                                          AppTheme.accent)
                                      .withValues(alpha: 0.65),
                                ),
                              ),
                              child: Text(
                                widget.supersetBadge!,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: ensureDarkSurfaceLegibility(
                                    widget.supersetColor ?? AppTheme.accent,
                                    surface: AppTheme.card,
                                    minContrast: 4.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          Expanded(
                            child: Text(
                              ex.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        [
                          muscleName(ex.muscleGroup),
                          if (target != null) 'Objetivo $target',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      if (ex.routineNotes != null &&
                          ex.routineNotes!.trim().isNotEmpty)
                        Text(
                          ex.routineNotes!.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 11,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  key: Key('history_btn_${ex.exerciseId}'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  tooltip: 'Historial de ${ex.name}',
                  icon: Icon(
                    Icons.history_rounded,
                    color: s.sessionsFor(ex.exerciseId).isNotEmpty
                        ? brand.secondary
                        : AppTheme.textMuted,
                    size: 19,
                  ),
                  onPressed: _openHistorySheet,
                ),
                if (sets.isEmpty)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 32, minHeight: 32),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppTheme.textMuted,
                      size: 20,
                    ),
                    tooltip: 'Quitar',
                    onPressed: () => ref
                        .read(activeWorkoutProvider.notifier)
                        .removeExercise(ex.exerciseId),
                  ),
              ],
            ),
            const SizedBox(height: 10),

            // Quick smart tools bar + tappable rest preset badge
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                _ActionChip(
                  key: Key('rest_preset_badge_${ex.exerciseId}'),
                  icon: Icons.timer_outlined,
                  label: formatRestPresetLabel(ex.restSeconds),
                  color: ex.restSeconds > 0
                      ? brand.secondary
                      : AppTheme.textSecondary,
                  onTap: _openRestPresetSheet,
                ),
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
              ],
            ),
            const SizedBox(height: 10),

            // Ghost Mode live race bar (working volume only)
            if (ghost != null) ...[
              _GhostRaceBar(currentVolume: currentVol, ghost: ghost),
              const SizedBox(height: 10),
            ],

            // Smart Progressive Overload Coach Banner (2-line pre-S1, 1-line post-S1)
            OverloadCoachBanner(
              completedWorkingSets: workingSets.length,
              lastPerformance: last,
              latestSession: latestSession,
              deloadShieldActive: s.deloadShieldActive,
              isDeloadDay: s.isDeloadDay,
              readinessScore: s.readinessScore,
              targetRpe: s.targetRpe,
              onOpenHistory:
                  s.sessionsFor(ex.exerciseId).isNotEmpty ? _openHistorySheet : null,
              onApply: (w, r) => setState(() {
                _weight.text = _fmt(w);
                _reps.text = '$r';
                _weightPrefilled = true;
                _repsPrefilled = true;
              }),
            ),

            // Pending AI Form Scanner badge ready to log
            if (_pendingScan != null) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: (_pendingScan!.verified
                          ? AppTheme.success
                          : brand.secondary)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (_pendingScan!.verified
                            ? AppTheme.success
                            : brand.secondary)
                        .withValues(alpha: 0.6),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _pendingScan!.verified
                          ? Icons.verified_rounded
                          : Icons.videocam_rounded,
                      size: 18,
                      color: _pendingScan!.verified
                          ? AppTheme.success
                          : brand.secondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Spotter IA: ${_pendingScan!.formScore}%'
                        '${_pendingScan!.verified ? ' VERIFICADA' : ''}'
                        '${_pendingScan!.avgVelocity > 0 ? ' · ${_pendingScan!.avgVelocity.toStringAsFixed(2)} m/s' : ''}'
                        '${_pendingRpe != null ? ' · RPE ${formatRpe(_pendingRpe!)}' : ''}'
                        '${_pendingScan!.estimatedRir != null ? ' (RIR ~${_pendingScan!.estimatedRir})' : ''}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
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
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (sets.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final set in sets)
                () {
                  if (set.isWorking) workingRowCounter++;
                  return _SetRow(
                    key: ValueKey(set.id),
                    workingIndex: set.isWorking ? workingRowCounter : null,
                    set: set,
                    pr: s.isPR(set),
                    onTap: () => _openEditSetSheet(set),
                    onDelete: () => ref
                        .read(activeWorkoutProvider.notifier)
                        .deleteSet(set.id),
                  );
                }(),
            ],
            const SizedBox(height: 12),

            // Compact meta row: tappable SetType (1/W/D/F), RPE pill, & expandable note icon
            Row(
              children: [
                Pressable(
                  key: Key('set_type_toggle_${ex.exerciseId}'),
                  tooltip: 'Tipo de serie: ${_selectedSetType.label} (tocar para cambiar)',
                  borderRadius: BorderRadius.circular(8),
                  onTap: _cycleSetType,
                  child: Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _selectedSetType == SetType.normal
                          ? AppTheme.surface
                          : _setTypeColor(_selectedSetType)
                              .withValues(alpha: 0.20),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _selectedSetType == SetType.normal
                            ? AppTheme.border
                            : _setTypeColor(_selectedSetType)
                                .withValues(alpha: 0.72),
                      ),
                    ),
                    child: Text(
                      _selectedSetType == SetType.normal
                          ? '$nextWorkingNumber'
                          : _selectedSetType.badge,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _selectedSetType == SetType.normal
                            ? AppTheme.textPrimary
                            : _setTypeColor(_selectedSetType),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Pressable(
                  key: Key('rpe_pill_${ex.exerciseId}'),
                  tooltip: 'Seleccionar RPE',
                  borderRadius: BorderRadius.circular(9),
                  onTap: _openRpePicker,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: _pendingRpe != null
                          ? brand.primary.withValues(alpha: 0.16)
                          : AppTheme.surface,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: _pendingRpe != null
                            ? brand.primary.withValues(alpha: 0.55)
                            : AppTheme.border,
                      ),
                    ),
                    child: Text(
                      _pendingRpe != null
                          ? 'RPE ${formatRpe(_pendingRpe!)}'
                          : 'RPE —',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _pendingRpe != null
                            ? ensureDarkSurfaceLegibility(
                                brand.primary,
                                surface: AppTheme.card,
                                minContrast: 4.5,
                              )
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                if (_selectedSetType != SetType.normal)
                  Expanded(
                    child: Text(
                      _selectedSetType.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _setTypeColor(_selectedSetType),
                      ),
                    ),
                  )
                else
                  const Spacer(),
                IconButton(
                  key: Key('set_note_toggle_${ex.exerciseId}'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  tooltip: 'Añadir nota a la serie',
                  icon: Icon(
                    _showNoteInput || _noteCtrl.text.isNotEmpty
                        ? Icons.sticky_note_2_rounded
                        : Icons.sticky_note_2_outlined,
                    size: 18,
                    color: _showNoteInput || _noteCtrl.text.isNotEmpty
                        ? brand.secondary
                        : AppTheme.textSecondary,
                  ),
                  onPressed: () {
                    AppTheme.tap();
                    setState(() => _showNoteInput = !_showNoteInput);
                  },
                ),
              ],
            ),
            if (_showNoteInput) ...[
              const SizedBox(height: 8),
              TextField(
                key: Key('set_note_input_${ex.exerciseId}'),
                controller: _noteCtrl,
                maxLength: 255,
                style: const TextStyle(fontSize: 12.5),
                decoration: const InputDecoration(
                  hintText: 'Nota de la serie (pausa, agarre, tempo...)',
                  isDense: true,
                  counterText: '',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
            ],
            const SizedBox(height: 8),

            // Ergonomic set input bar: wide 40px stepper targets on every viewport!
            LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 430;
                final xpBurst = (_xpBursts > 0 && !disableAnimations)
                    ? Positioned(
                        top: -6,
                        child: IgnorePointer(
                          child: Text(
                            '+$_lastBurstXp XP',
                            style: AppTheme.display(18, color: brand.secondary),
                          )
                              .animate(key: ValueKey(_xpBursts))
                              .fadeIn(duration: 120.ms)
                              .moveY(
                                begin: 0,
                                end: -36,
                                duration: 900.ms,
                                curve: Curves.easeOut,
                              )
                              .then()
                              .fadeOut(duration: 250.ms),
                        ),
                      )
                    : null;

                final logLabel = _selectedSetType == SetType.warmup
                    ? 'Registrar calentamiento (W)'
                    : 'Registrar serie $nextWorkingNumber';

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
                              minValue: 0,
                              maxValue: 600,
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
                              minValue: 1,
                              maxValue: 200,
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
                            tooltip: logLabel,
                            borderRadius: BorderRadius.circular(15),
                            onTap: _saving ? null : _log,
                            child: Container(
                              height: 48,
                              decoration: BoxDecoration(
                                gradient: _selectedSetType == SetType.warmup
                                    ? LinearGradient(
                                        colors: [
                                          AppTheme.warning,
                                          AppTheme.fire,
                                        ],
                                      )
                                    : AppTheme.successGradient,
                                borderRadius: BorderRadius.circular(15),
                              ),
                              alignment: Alignment.center,
                              child: _saving
                                  ? AppSpinner(
                                      size: 20,
                                      strokeWidth: 2.4,
                                      color: onSuccess,
                                    )
                                  : Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                      ),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.check_rounded,
                                              color: onSuccess,
                                              size: 22,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              logLabel,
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

                return Row(
                  children: [
                    Expanded(
                      child: _Stepper(
                        controller: _weight,
                        label: 'KG',
                        step: 2.5,
                        decimals: true,
                        minValue: 0,
                        maxValue: 600,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _Stepper(
                        controller: _reps,
                        label: 'REPS',
                        step: 1,
                        minValue: 1,
                        maxValue: 200,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        Pressable(
                          tooltip: logLabel,
                          semanticLabel: logLabel,
                          borderRadius: BorderRadius.circular(16),
                          onTap: _saving ? null : _log,
                          child: Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              gradient: _selectedSetType == SetType.warmup
                                  ? const LinearGradient(
                                      colors: [AppTheme.warning, AppTheme.fire],
                                    )
                                  : AppTheme.successGradient,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            alignment: Alignment.center,
                            child: _saving
                                ? AppSpinner(
                                    size: 22,
                                    strokeWidth: 2.5,
                                    color: onSuccess,
                                  )
                                : Icon(
                                    Icons.check_rounded,
                                    color: onSuccess,
                                    size: 30,
                                  ),
                          ),
                        ),
                        if (xpBurst != null) xpBurst,
                      ],
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tap-to-Edit Set Obsidian Sheet

class _SetEditOutcome {
  final WorkoutSetUpdateRequest? request;
  final bool deleted;
  const _SetEditOutcome.save(this.request) : deleted = false;
  const _SetEditOutcome.delete()
      : request = null,
        deleted = true;
}

class _EditSetSheetBody extends StatefulWidget {
  final WorkoutSet set;
  final double? targetRpe;

  const _EditSetSheetBody({
    required this.set,
    this.targetRpe,
  });

  @override
  State<_EditSetSheetBody> createState() => _EditSetSheetBodyState();
}

class _EditSetSheetBodyState extends State<_EditSetSheetBody> {
  late final TextEditingController _weightCtrl;
  late final TextEditingController _repsCtrl;
  late final TextEditingController _notesCtrl;
  late SetType _setType;
  double? _rpe;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final s = widget.set;
    _weightCtrl = TextEditingController(
      text: s.weight == s.weight.roundToDouble()
          ? s.weight.toStringAsFixed(0)
          : s.weight.toStringAsFixed(1),
    );
    _repsCtrl = TextEditingController(text: '${s.reps}');
    _notesCtrl = TextEditingController(text: s.notes ?? '');
    _setType = s.setType;
    _rpe = s.rpe;
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _repsCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final w = double.tryParse(_weightCtrl.text.replaceAll(',', '.'));
    final r = int.tryParse(_repsCtrl.text);
    if (w == null || r == null || w < 0 || w > 600 || r < 1 || r > 200) {
      setState(
        () => _validationError =
            'Peso (0–600 kg) o repeticiones (1–200) no válidos',
      );
      return;
    }
    if (_validationError != null) {
      setState(() => _validationError = null);
    }
    Navigator.of(context).pop(
      _SetEditOutcome.save(
        WorkoutSetUpdateRequest(
          weight: w,
          reps: r,
          rpe: _rpe,
          setType: _setType,
          supersetGroup: widget.set.supersetGroup,
          notes: _notesCtrl.text.trim(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Editar serie',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton.icon(
                key: const Key('edit_set_delete_btn'),
                style: TextButton.styleFrom(foregroundColor: AppTheme.error),
                onPressed: () =>
                    Navigator.of(context).pop(const _SetEditOutcome.delete()),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Eliminar'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _Stepper(
                  controller: _weightCtrl,
                  label: 'KG',
                  step: 2.5,
                  decimals: true,
                  minValue: 0,
                  maxValue: 600,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Stepper(
                  controller: _repsCtrl,
                  label: 'REPS',
                  step: 1,
                  minValue: 1,
                  maxValue: 200,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('TIPO DE SERIE', style: AppTheme.label),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in SetType.values)
                ChoiceChip(
                  key: Key('edit_set_type_${t.apiValue}'),
                  label: Text(
                    t.badge.isEmpty ? t.label : '${t.badge} · ${t.label}',
                  ),
                  selected: _setType == t,
                  onSelected: (_) {
                    AppTheme.tap();
                    setState(() => _setType = t);
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Text('RPE', style: AppTheme.label),
              const SizedBox(width: 10),
              ActionChip(
                key: const Key('edit_set_rpe_btn'),
                label: Text(
                  _rpe != null ? 'RPE ${formatRpe(_rpe!)}' : 'Seleccionar RPE',
                ),
                backgroundColor:
                    _rpe != null ? brand.primary.withValues(alpha: 0.16) : null,
                onPressed: () async {
                  final res = await showRpePickerSheet(
                    context,
                    currentRpe: _rpe,
                    targetRpe: widget.targetRpe,
                  );
                  if (res != null && mounted) {
                    setState(() => _rpe = res.rpe);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('edit_set_notes_input'),
            controller: _notesCtrl,
            maxLength: 255,
            decoration: const InputDecoration(
              labelText: 'Nota de la serie',
              isDense: true,
              counterText: '',
            ),
          ),
          if (_validationError != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('edit_set_validation_error'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.error),
              ),
              child: Text(
                _validationError!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.error,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          GradientButton(
            key: const Key('edit_set_save_btn'),
            label: 'Guardar cambios',
            icon: Icons.check_rounded,
            height: 48,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Swap 2.0 Sheet with Inline Expandable ExerciseDemo3D Preview

class _SwapSheetBody extends StatefulWidget {
  final String currentMuscleGroup;
  final List<SwapCandidate> candidates;
  final AvatarMorphology morphology;

  const _SwapSheetBody({
    required this.currentMuscleGroup,
    required this.candidates,
    required this.morphology,
  });

  @override
  State<_SwapSheetBody> createState() => _SwapSheetBodyState();
}

class _SwapSheetBodyState extends State<_SwapSheetBody> {
  int? _expandedExerciseId;

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.swap_horiz_rounded, color: AppTheme.warning),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '¿Máquina ocupada?',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Alternativas inteligentes para ${muscleName(widget.currentMuscleGroup)} · Toca 3D para previsualizar:',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          if (widget.candidates.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No hay más ejercicios disponibles para este grupo muscular.',
                style: TextStyle(color: AppTheme.textSecondary),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 430),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: widget.candidates.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final c = widget.candidates[i];
                  final expanded = _expandedExerciseId == c.exercise.id;
                  return Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: expanded
                            ? brand.primary.withValues(alpha: 0.55)
                            : AppTheme.border,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            ExercisePhoto(
                              c.exercise.name,
                              width: 44,
                              height: 44,
                              radius: 10,
                              shade: false,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => Navigator.of(context).pop(c),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.exercise.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      c.conversionNote,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: brand.secondary,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            IconButton(
                              key: Key('swap_3d_preview_${c.exercise.id}'),
                              visualDensity: VisualDensity.compact,
                              tooltip: expanded
                                  ? 'Ocultar vista 3D'
                                  : 'Previsualizar en 3D',
                              icon: Icon(
                                Icons.view_in_ar_rounded,
                                size: 19,
                                color: expanded
                                    ? brand.primary
                                    : AppTheme.textSecondary,
                              ),
                              onPressed: () {
                                AppTheme.tap();
                                setState(
                                  () => _expandedExerciseId =
                                      expanded ? null : c.exercise.id,
                                );
                              },
                            ),
                            IconButton(
                              key: Key('swap_pick_${c.exercise.id}'),
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Cambiar por ${c.exercise.name}',
                              icon: Icon(
                                Icons.swap_horiz_rounded,
                                color: brand.primary,
                              ),
                              onPressed: () => Navigator.of(context).pop(c),
                            ),
                          ],
                        ),
                        if (expanded) ...[
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: ExerciseDemo3D(
                              exerciseName: c.exercise.name,
                              muscleGroup: c.exercise.muscleGroup,
                              height: 155,
                              showControls: false,
                              interactive: false,
                              accentColor: brand.primary,
                              morphology: widget.morphology,
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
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
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_fix_high_rounded, size: 14, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  ahead
                      ? 'Modo Fantasma · ¡Superado por +$delta kg!'
                      : 'Modo Fantasma · A $delta kg de tu mejor sesión (${target.toStringAsFixed(0)} kg)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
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
            ],
          ),
          const SizedBox(height: 6),
          AnimatedProgressBar(
            value: ratio,
            height: 6,
            gradient: ahead ? AppTheme.successGradient : brand.brandGradient,
            trackColor: AppTheme.surface,
            showGlowDot: ratio > 0.02,
            semanticLabel: 'Progreso Modo Fantasma',
          ),
        ],
      ),
    );
  }
}

class _SetRow extends StatelessWidget {
  final int? workingIndex;
  final WorkoutSet set;
  final bool pr;
  final VoidCallback onTap;
  final Future<bool> Function() onDelete;

  const _SetRow({
    super.key,
    required this.workingIndex,
    required this.set,
    required this.pr,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final onFire = pickOnGradient(AppTheme.fireGradient.colors);
    final hasBadges = set.formScore != null ||
        pr ||
        set.rpe != null ||
        set.setType != SetType.normal;
    final weightLabel = set.weight == set.weight.roundToDouble()
        ? set.weight.toStringAsFixed(0)
        : set.weight.toStringAsFixed(1);
    final typeColor = _setTypeColor(set.setType);
    final tagLabel = set.setType == SetType.normal
        ? '${workingIndex ?? set.setNumber}'
        : set.setType.badge;

    final Widget row = Dismissible(
      key: ValueKey('dismiss-${set.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        try {
          return await onDelete();
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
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
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key('set_row_${set.id}'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: pr
                  ? AppTheme.warning.withValues(alpha: 0.1)
                  : (!set.isWorking
                      ? AppTheme.surface.withValues(alpha: 0.65)
                      : AppTheme.surface),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: pr
                    ? AppTheme.warning.withValues(alpha: 0.6)
                    : (set.setType != SetType.normal
                        ? typeColor.withValues(alpha: 0.35)
                        : Colors.transparent),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: set.setType == SetType.normal
                          ? null
                          : BoxDecoration(
                              color: typeColor.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: typeColor.withValues(alpha: 0.6),
                              ),
                            ),
                      child: Text(
                        tagLabel,
                        style: set.setType == SetType.normal
                            ? AppTheme.display(18, color: AppTheme.textMuted)
                            : TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: typeColor,
                              ),
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '$weightLabel kg × ${set.reps}',
                            maxLines: 1,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: set.isWorking
                                  ? AppTheme.textPrimary
                                  : AppTheme.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (set.isWorking)
                      Text(
                        '1RM ${set.estimated1RM?.toStringAsFixed(1) ?? '-'}',
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      )
                    else
                      const Text(
                        'Calent.',
                        style: TextStyle(
                          color: AppTheme.warning,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.check_circle_rounded,
                      color:
                          set.isWorking ? AppTheme.success : AppTheme.warning,
                      size: 18,
                    ),
                  ],
                ),
                if (hasBadges) ...[
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(left: 30),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (pr)
                          Container(
                            key: Key('pr_pill_${set.id}'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              gradient: AppTheme.fireGradient,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'PR',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: onFire,
                              ),
                            ),
                          ),
                        if (set.setType != SetType.normal)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: typeColor.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: typeColor.withValues(alpha: 0.50),
                              ),
                            ),
                            child: Text(
                              set.setType.label,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: typeColor,
                              ),
                            ),
                          ),
                        if (set.formScore != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: (set.verified
                                      ? AppTheme.success
                                      : brand.secondary)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: (set.verified
                                        ? AppTheme.success
                                        : brand.secondary)
                                    .withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (set.verified) ...[
                                  const Icon(
                                    Icons.verified_rounded,
                                    size: 11,
                                    color: AppTheme.success,
                                  ),
                                  const SizedBox(width: 3),
                                ],
                                Text(
                                  set.verified
                                      ? 'Verificada ${set.formScore}%'
                                      : 'Técnica ${set.formScore}%',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: set.verified
                                        ? AppTheme.success
                                        : brand.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (set.rpe != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.cardHigh,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppTheme.border),
                            ),
                            child: Text(
                              'RPE ${formatRpe(set.rpe!)}',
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
                if (set.notes != null && set.notes!.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.only(left: 30),
                    child: Text(
                      set.notes!.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return disableAnimations
        ? row
        : row
            .animate(key: ValueKey('anim-${set.id}'))
            .fadeIn(duration: 250.ms)
            .slideX(begin: -0.05);
  }
}

class _Stepper extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final double step;
  final bool decimals;
  final double minValue;
  final double maxValue;
  final double buttonWidth;

  const _Stepper({
    required this.controller,
    required this.label,
    required this.step,
    this.decimals = false,
    this.minValue = 0,
    this.maxValue = 600,
    this.buttonWidth = 40.0,
  });

  void _bump(int dir) {
    AppTheme.tap();
    final current = double.tryParse(controller.text.replaceAll(',', '.')) ?? 0;
    final next = (current + step * dir).clamp(minValue, maxValue).toDouble();
    controller.text = decimals && next != next.roundToDouble()
        ? next.toStringAsFixed(1)
        : next.toStringAsFixed(0);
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
        child: Row(
          children: [
            _btn(Icons.remove_rounded, () => _bump(-1),
                tooltip: 'Restar $label'),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextField(
                    controller: controller,
                    textAlign: TextAlign.center,
                    keyboardType:
                        TextInputType.numberWithOptions(decimal: decimals),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(decimals ? r'[0-9.,]' : r'[0-9]'),
                      ),
                    ],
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
                    child: Text(
                      label,
                      maxLines: 1,
                      style: AppTheme.label.copyWith(fontSize: 9),
                    ),
                  ),
                ],
              ),
            ),
            _btn(Icons.add_rounded, () => _bump(1), tooltip: 'Sumar $label'),
          ],
        ),
      );

  Widget _btn(IconData icon, VoidCallback onTap, {required String tooltip}) =>
      Tooltip(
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
          border: Border.all(
            color: brand.primary.withValues(alpha: 0.6),
            width: 1.5,
          ),
          color: brand.primary.withValues(alpha: 0.08),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_rounded, color: brand.primary),
                const SizedBox(width: 8),
                Text(
                  'Añadir ejercicio',
                  style: TextStyle(
                    color: brand.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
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
        boxShadow: [
          BoxShadow(color: AppTheme.fire.withValues(alpha: 0.5), blurRadius: 24),
        ],
      ),
      child: Row(
        children: [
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
        ],
      ),
    );
    return disableAnimations
        ? banner
        : banner
            .animate()
            .scale(duration: 450.ms, curve: Curves.elasticOut)
            .fadeIn();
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
                    final scaledChipPx =
                        MediaQuery.textScalerOf(context).scale(12);
                    final isCompact =
                        constraints.maxWidth < 310 || scaledChipPx > 15.5;
                    final stackControls =
                        constraints.maxWidth < 310 && scaledChipPx >= 21.0;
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
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );

                    final skipButton = IconButton(
                      onPressed: onSkip,
                      visualDensity: isCompact
                          ? VisualDensity.compact
                          : VisualDensity.standard,
                      padding: isCompact ? EdgeInsets.zero : null,
                      constraints: isCompact
                          ? const BoxConstraints(minWidth: 36, minHeight: 36)
                          : null,
                      icon: const Icon(Icons.skip_next_rounded),
                      tooltip: 'Saltar',
                    );

                    final minusChip = _chip(
                      '-15',
                      () {
                        timer.add(-15);
                        unawaited(
                          ref
                              .read(activeWorkoutProvider.notifier)
                              .syncDraftRestTimer(),
                        );
                      },
                      tooltip: 'Restar 15 segundos',
                      compact: isCompact,
                    );
                    final plusChip = _chip(
                      '+15',
                      () {
                        timer.add(15);
                        unawaited(
                          ref
                              .read(activeWorkoutProvider.notifier)
                              .syncDraftRestTimer(),
                        );
                      },
                      tooltip: 'Sumar 15 segundos',
                      compact: isCompact,
                    );

                    if (stackControls) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              ring,
                              SizedBox(width: gapAfterRing),
                              readout,
                              skipButton,
                            ],
                          ),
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

                    return Row(
                      children: [
                        ring,
                        SizedBox(width: gapAfterRing),
                        readout,
                        SizedBox(width: chipGap),
                        minusChip,
                        SizedBox(width: chipGap),
                        plusChip,
                        SizedBox(width: chipGap),
                        skipButton,
                      ],
                    );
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
