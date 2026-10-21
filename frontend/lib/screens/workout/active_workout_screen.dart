import 'dart:async';
import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/routine.dart';
import '../../models/workout_set.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/progress_provider.dart';
import '../../providers/ranking_provider.dart';
import '../../providers/routine_provider.dart';
import '../../providers/stats_provider.dart';
import '../../providers/user_provider.dart';
import '../../providers/workout_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/exercise_picker.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';

class ActiveWorkoutScreen extends ConsumerWidget {
  const ActiveWorkoutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(activeWorkoutProvider);
    return state.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: ErrorState(apiErrorMessage(e),
        onRetry: () => ref.read(activeWorkoutProvider.notifier).refresh())),
      data: (session) => session == null ? const _IdleView() : _ActiveView(session: session),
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
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => context.go('/')),
        title: const Text('Entrenar'),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
        Text('¿Qué toca\nhoy?', style: AppTheme.display(46)),
        const SizedBox(height: 8),
        const Text('Empieza libre y añade ejercicios sobre la marcha, o carga una de tus rutinas.',
          style: TextStyle(color: AppTheme.textSecondary)),
        const SizedBox(height: 24),
        GradientButton(label: 'Entrenamiento libre', icon: Icons.bolt_rounded,
          onPressed: () { AppTheme.impact(); notifier.start(); }),
        const SizedBox(height: 28),
        SectionHeader('Desde una rutina', action: 'Nueva', onAction: () => context.go('/routines/create')),
        routines.when(
          loading: () => const Skeleton(height: 90, radius: 20),
          error: (e, _) => Text(apiErrorMessage(e)),
          data: (list) => list.isEmpty
            ? AppCard(onTap: () => context.go('/routines/create'), child: const Row(children: [
                IconBadge(Icons.playlist_add_rounded, gradient: AppTheme.successGradient),
                SizedBox(width: 14),
                Expanded(child: Text('Crea tu primera rutina para empezar con un toque.',
                  style: TextStyle(color: AppTheme.textSecondary))),
              ]))
            : Column(children: [
                for (final (i, r) in list.indexed)
                  _RoutineCard(routine: r, onStart: () { AppTheme.impact(); notifier.start(routine: r); })
                    .animate().fadeIn(delay: (60 * i).ms).slideX(begin: 0.1),
              ]),
        ),
      ]),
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
    return AppCard(
      onTap: onStart,
      child: Row(children: [
        SizedBox(width: 74, height: 54, child: Stack(children: [
          for (final (i, e) in previews.indexed)
            Positioned(left: i * 10.0, top: i * 2.0, child: Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.card, width: 2)),
              child: ExercisePhoto(e.exerciseName, width: 50, height: 50, radius: 10, shade: false))),
          if (previews.isEmpty) const IconBadge(Icons.list_alt_rounded),
        ])),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(routine.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 4),
          Text('${routine.exercises.length} ejercicios · ${muscles.map(muscleName).join(', ')}',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
            maxLines: 1, overflow: TextOverflow.ellipsis),
        ])),
        const Icon(Icons.play_circle_fill_rounded, color: AppTheme.primary, size: 36),
      ]),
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

  @override
  void dispose() {
    _confetti.dispose();
    _bannerTimer?.cancel();
    super.dispose();
  }

  void _celebratePR(WorkoutSet set) {
    AppTheme.celebrate();
    _confetti.play();
    setState(() => _prBanner = '${set.exerciseName} · ${set.estimated1RM!.toStringAsFixed(1)} kg');
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _prBanner = null);
    });
  }

  Future<void> _addExercise() async {
    final exclude = widget.session.orderedExercises.map((e) => e.exerciseId).toSet();
    final picked = await showExercisePicker(context, exclude: exclude);
    if (picked != null) ref.read(activeWorkoutProvider.notifier).addExercise(picked);
  }

  Future<void> _finish() async {
    final session = widget.session;
    if (session.workout.sets.isEmpty) {
      final discard = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Aún no hay series'),
        content: const Text('Registra al menos una serie para guardar el entrenamiento, o descártalo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Descartar', style: TextStyle(color: AppTheme.error))),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Seguir')),
        ],
      ));
      if (discard == true) {
        ref.read(restTimerProvider.notifier).stop();
        await ref.read(activeWorkoutProvider.notifier).discard();
      }
      return;
    }
    final confirm = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('¿Terminar entrenamiento?'),
      content: Text('${session.workout.sets.length} series · '
          '${session.workout.totalVolume.toStringAsFixed(0)} kg de volumen'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Seguir')),
        ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Terminar')),
      ],
    ));
    if (confirm != true || !mounted) return;
    setState(() => _finishing = true);
    try {
      ref.read(restTimerProvider.notifier).stop();
      final result = await ref.read(activeWorkoutProvider.notifier).finish();
      ref
        ..invalidate(myRanksProvider)
        ..invalidate(weeklySummaryProvider)
        ..invalidate(streakProvider)
        ..invalidate(badgesProvider)
        ..invalidate(challengesProvider)
        ..invalidate(myProfileProvider)
        ..invalidate(personalRecordsProvider)
        ..invalidate(weeklyVolumeProvider)
        ..invalidate(muscleDistributionProvider)
        ..invalidate(workoutHistoryProvider)
        ..invalidate(progressProvider)
        ..invalidate(leagueProvider)
        ..invalidate(recoveryProvider);
      if (mounted) context.go('/workout/summary', extra: result);
    } catch (e) {
      if (mounted) {
        setState(() => _finishing = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final exercises = s.orderedExercises;
    final rest = ref.watch(restTimerProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
          tooltip: 'Minimizar', onPressed: () => context.go('/')),
        title: _ElapsedTimer(startedAt: s.workout.startedAt),
        actions: [
          Padding(padding: const EdgeInsets.only(right: 12), child: SizedBox(height: 38,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.success,
                padding: const EdgeInsets.symmetric(horizontal: 18)),
              onPressed: _finishing ? null : _finish,
              child: _finishing
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Terminar')))),
        ],
      ),
      body: Stack(children: [
        ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 160), children: [
          _SummaryStrip(session: s),
          const SizedBox(height: 16),
          if (exercises.isEmpty)
            const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: EmptyState(
              icon: Icons.fitness_center_rounded, title: 'Añade tu primer ejercicio',
              message: 'Te mostraremos tu última marca y el peso sugerido para progresar.')),
          for (final ex in exercises)
            _ExerciseBlock(key: ValueKey(ex.exerciseId), exercise: ex, session: s, onPR: _celebratePR)
              .animate().fadeIn(duration: 300.ms).slideY(begin: 0.06),
          _AddExerciseButton(onTap: _addExercise),
        ]),
        Align(alignment: Alignment.topCenter, child: ConfettiWidget(
          confettiController: _confetti, blastDirectionality: BlastDirectionality.explosive,
          numberOfParticles: 36, gravity: 0.25, emissionFrequency: 0.05,
          colors: const [AppTheme.primary, AppTheme.accent, AppTheme.warning, AppTheme.hot, AppTheme.success],
        )),
        if (_prBanner != null)
          Positioned(top: 8, left: 24, right: 24, child: _PRBanner(text: _prBanner!)),
        Positioned(left: 16, right: 16, bottom: 16 + MediaQuery.of(context).padding.bottom,
          child: AnimatedSwitcher(
            duration: 300.ms,
            transitionBuilder: (c, a) => SlideTransition(
              position: Tween(begin: const Offset(0, 1.4), end: Offset.zero).animate(a), child: c),
            child: rest.active ? _RestTimerBar(key: const ValueKey('rest'), state: rest)
                : const SizedBox.shrink(key: ValueKey('none')),
          )),
      ]),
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
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() { _t?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final start = widget.startedAt != null ? DateTime.parse(widget.startedAt!) : DateTime.now();
    final d = DateTime.now().difference(start);
    final h = d.inHours;
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final sec = (d.inSeconds % 60).toString().padLeft(2, '0');
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppTheme.error, shape: BoxShape.circle))
        .animate(onPlay: (c) => c.repeat(reverse: true)).fadeOut(duration: 800.ms),
      const SizedBox(width: 10),
      Text(h > 0 ? '$h:$m:$sec' : '$m:$sec', style: AppTheme.display(28)),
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
      margin: EdgeInsets.zero, padding: const EdgeInsets.symmetric(vertical: 16),
      gradient: const LinearGradient(colors: [Color(0xFF211A55), Color(0xFF13203A)]),
      child: Row(children: [
        _item('VOLUMEN', w.totalVolume, ' kg'),
        _divider(),
        _item('SERIES', w.sets.length.toDouble(), ''),
        _divider(),
        _item('EJERCICIOS', exercises.toDouble(), ''),
      ]),
    );
  }

  Widget _item(String label, double value, String suffix) => Expanded(child: Column(children: [
    AnimatedCount(value, suffix: suffix, style: AppTheme.display(26)),
    const SizedBox(height: 2),
    Text(label, style: AppTheme.label.copyWith(fontSize: 10)),
  ]));

  Widget _divider() => Container(width: 1, height: 34, color: AppTheme.border);
}

class _ExerciseBlock extends ConsumerStatefulWidget {
  final PlannedExercise exercise;
  final WorkoutSession session;
  final ValueChanged<WorkoutSet> onPR;
  const _ExerciseBlock({super.key, required this.exercise, required this.session, required this.onPR});

  @override
  ConsumerState<_ExerciseBlock> createState() => _ExerciseBlockState();
}

class _ExerciseBlockState extends ConsumerState<_ExerciseBlock> {
  final _weight = TextEditingController();
  final _reps = TextEditingController();
  bool _saving = false;
  bool _prefilled = false;
  int _xpBursts = 0;

  @override
  void dispose() { _weight.dispose(); _reps.dispose(); super.dispose(); }

  /// Fills the inputs once, as soon as there is a suggestion (history loads asynchronously).
  void _prefill() {
    if (_prefilled || _weight.text.isNotEmpty || _reps.text.isNotEmpty) return;
    final ex = widget.exercise;
    final sug = widget.session.suggestion(ex.exerciseId);
    final w = sug?.weight ?? ex.targetWeight;
    final r = sug?.reps ?? int.tryParse(ex.targetReps?.split('-').first ?? '');
    if (w == null && r == null) return;
    if (w != null) _weight.text = _fmt(w);
    if (r != null) _reps.text = '$r';
    _prefilled = true;
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  Future<void> _log() async {
    final weight = double.tryParse(_weight.text.replaceAll(',', '.'));
    final reps = int.tryParse(_reps.text);
    if (weight == null || reps == null || reps <= 0 || weight < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Introduce un peso y unas repeticiones válidas')));
      return;
    }
    setState(() => _saving = true);
    try {
      final set = await ref.read(activeWorkoutProvider.notifier).addSet(
        WorkoutSetRequest(exerciseId: widget.exercise.exerciseId, weight: weight, reps: reps));
      final session = ref.read(activeWorkoutProvider).valueOrNull;
      if (session != null && session.isPR(set)) {
        widget.onPR(set);
      } else {
        AppTheme.impact();
      }
      ref.read(restTimerProvider.notifier).start(widget.exercise.restSeconds);
      if (mounted) setState(() => _xpBursts++);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    _prefill();
    final ex = widget.exercise;
    final s = widget.session;
    final sets = s.setsFor(ex.exerciseId);
    final last = s.lastPerformance(ex.exerciseId);
    final sug = s.suggestion(ex.exerciseId);
    final target = ex.targetSets != null ? '${ex.targetSets} × ${ex.targetReps ?? '-'}' : null;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Pressable(
            onTap: () => showTechniqueSheet(context, exerciseId: ex.exerciseId, name: ex.name,
              muscleGroup: ex.muscleGroup),
            child: Stack(children: [
              ExercisePhoto(ex.name, width: 52, height: 52, radius: 14, animate: true, shade: false),
              Positioned(right: 2, bottom: 2, child: Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                child: const Icon(Icons.info_outline_rounded, size: 12, color: Colors.white))),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ex.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            Text([muscleName(ex.muscleGroup), if (target != null) 'Objetivo $target'].join(' · '),
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
          ])),
          if (sets.isEmpty) IconButton(
            icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted, size: 20),
            tooltip: 'Quitar', onPressed: () =>
              ref.read(activeWorkoutProvider.notifier).removeExercise(ex.exerciseId)),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (last != null) _Pill(icon: Icons.history_rounded,
            text: 'Última vez: ${_fmt(last.weight)} kg × ${last.reps}'),
          if (sug != null && sets.isEmpty) _Pill(icon: Icons.trending_up_rounded, highlight: true,
            text: 'Sugerido: ${_fmt(sug.weight)} kg × ${sug.reps}',
            onTap: () => setState(() { _weight.text = _fmt(sug.weight); _reps.text = '${sug.reps}'; })),
          if (last == null && sets.isEmpty) const _Pill(icon: Icons.auto_awesome_rounded,
            text: 'Primera vez: ¡marca tu punto de partida!'),
        ]),
        if (sets.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final (i, set) in sets.indexed) _SetRow(index: i + 1, set: set, pr: s.isPR(set),
            onDelete: () => ref.read(activeWorkoutProvider.notifier).deleteSet(set.id)),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Text('${sets.length + 1}', style: AppTheme.display(22, color: AppTheme.textMuted)),
          const SizedBox(width: 12),
          Expanded(child: _Stepper(controller: _weight, label: 'KG', step: 2.5, decimals: true)),
          const SizedBox(width: 8),
          Expanded(child: _Stepper(controller: _reps, label: 'REPS', step: 1)),
          const SizedBox(width: 10),
          Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            Pressable(onTap: _saving ? null : _log, child: Container(
              width: 52, height: 52,
              decoration: BoxDecoration(gradient: AppTheme.successGradient,
                borderRadius: BorderRadius.circular(16)),
              child: _saving
                ? const Padding(padding: EdgeInsets.all(15),
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : const Icon(Icons.check_rounded, color: Colors.white, size: 30),
            )),
            // Each logged set earns XP; float it up from the button
            if (_xpBursts > 0) Positioned(top: -4, child: IgnorePointer(
              child: Text('+5 XP', style: AppTheme.display(18, color: AppTheme.accent))
                .animate(key: ValueKey(_xpBursts))
                .fadeIn(duration: 120.ms)
                .moveY(begin: 0, end: -36, duration: 900.ms, curve: Curves.easeOut)
                .then().fadeOut(duration: 250.ms))),
          ]),
        ]),
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool highlight;
  final VoidCallback? onTap;
  const _Pill({required this.icon, required this.text, this.highlight = false, this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(onTap: onTap, child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: highlight ? AppTheme.primary.withValues(alpha: 0.16) : AppTheme.surface,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: highlight ? AppTheme.primary.withValues(alpha: 0.6) : AppTheme.border)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: highlight ? AppTheme.primary : AppTheme.textSecondary),
      const SizedBox(width: 6),
      Text(text, style: TextStyle(fontSize: 12,
        color: highlight ? AppTheme.textPrimary : AppTheme.textSecondary,
        fontWeight: highlight ? FontWeight.w600 : FontWeight.w400)),
    ]),
  ));
}

class _SetRow extends StatelessWidget {
  final int index;
  final WorkoutSet set;
  final bool pr;
  final VoidCallback onDelete;
  const _SetRow({required this.index, required this.set, required this.pr, required this.onDelete});

  @override
  Widget build(BuildContext context) => Dismissible(
    key: ValueKey(set.id),
    direction: DismissDirection.endToStart,
    onDismissed: (_) => onDelete(),
    background: Container(
      alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 16),
      decoration: BoxDecoration(color: AppTheme.error.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(12)),
      child: const Icon(Icons.delete_outline_rounded, color: AppTheme.error)),
    child: Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: pr ? AppTheme.warning.withValues(alpha: 0.1) : AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pr ? AppTheme.warning.withValues(alpha: 0.6) : Colors.transparent)),
      child: Row(children: [
        SizedBox(width: 24, child: Text('$index', style: AppTheme.display(18, color: AppTheme.textMuted))),
        Expanded(child: Text(
          '${set.weight == set.weight.roundToDouble() ? set.weight.toStringAsFixed(0) : set.weight} kg × ${set.reps}',
          style: const TextStyle(fontWeight: FontWeight.w600))),
        if (pr) Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(gradient: AppTheme.fireGradient, borderRadius: BorderRadius.circular(8)),
          child: const Text('PR', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800))),
        Text('1RM ${set.estimated1RM?.toStringAsFixed(1) ?? '-'}',
          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
        const SizedBox(width: 6),
        const Icon(Icons.check_circle_rounded, color: AppTheme.success, size: 18),
      ]),
    ),
  ).animate().fadeIn(duration: 250.ms).slideX(begin: -0.05);
}

class _Stepper extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final double step;
  final bool decimals;
  const _Stepper({required this.controller, required this.label, required this.step, this.decimals = false});

  void _bump(int dir) {
    AppTheme.tap();
    final current = double.tryParse(controller.text.replaceAll(',', '.')) ?? 0;
    final next = (current + step * dir).clamp(0, 999).toDouble();
    controller.text = decimals && next != next.roundToDouble()
        ? next.toStringAsFixed(1) : next.toStringAsFixed(0);
  }

  @override
  Widget build(BuildContext context) => Container(
    height: 52,
    decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppTheme.border)),
    child: Row(children: [
      _btn(Icons.remove_rounded, () => _bump(-1)),
      Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        TextField(
          controller: controller, textAlign: TextAlign.center,
          keyboardType: TextInputType.numberWithOptions(decimal: decimals),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(decimals ? r'[0-9.,]' : r'[0-9]'))],
          style: AppTheme.display(22),
          decoration: const InputDecoration(isDense: true, filled: false, border: InputBorder.none,
            enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.zero, hintText: '0'),
        ),
        Text(label, style: AppTheme.label.copyWith(fontSize: 9)),
      ])),
      _btn(Icons.add_rounded, () => _bump(1)),
    ]),
  );

  Widget _btn(IconData icon, VoidCallback onTap) => InkWell(
    onTap: onTap, borderRadius: BorderRadius.circular(12),
    child: SizedBox(width: 30, height: 52, child: Icon(icon, size: 18, color: AppTheme.textSecondary)));
}

class _AddExerciseButton extends StatelessWidget {
  final VoidCallback onTap;
  const _AddExerciseButton({required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(onTap: onTap, child: Container(
    height: 64,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: AppTheme.primary.withValues(alpha: 0.6), width: 1.5),
      color: AppTheme.primary.withValues(alpha: 0.08)),
    child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(Icons.add_rounded, color: AppTheme.primary),
      SizedBox(width: 8),
      Text('Añadir ejercicio', style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w700)),
    ]),
  ));
}

class _PRBanner extends StatelessWidget {
  final String text;
  const _PRBanner({required this.text});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    decoration: BoxDecoration(gradient: AppTheme.fireGradient, borderRadius: BorderRadius.circular(20),
      boxShadow: [BoxShadow(color: AppTheme.fire.withValues(alpha: 0.5), blurRadius: 24)]),
    child: Row(children: [
      const Icon(Icons.emoji_events_rounded, color: Colors.white, size: 32),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
        children: [
          Text('¡NUEVO RÉCORD!', style: AppTheme.display(24)),
          Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
        ])),
    ]),
  ).animate().scale(duration: 450.ms, curve: Curves.elasticOut).fadeIn();
}

class _RestTimerBar extends ConsumerWidget {
  final RestTimerState state;
  const _RestTimerBar({super.key, required this.state});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.read(restTimerProvider.notifier);
    final m = state.remaining ~/ 60;
    final s = (state.remaining % 60).toString().padLeft(2, '0');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppTheme.cardHigh, borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.accent.withValues(alpha: 0.5)),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24)]),
      child: Row(children: [
        ProgressRing(value: state.progress, size: 52, stroke: 5, gradient: AppTheme.successGradient,
          child: const Icon(Icons.hourglass_bottom_rounded, size: 20, color: AppTheme.accent)),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('DESCANSO', style: AppTheme.label),
          Text('$m:$s', style: AppTheme.display(32)),
        ])),
        _chip('-15', () => timer.add(-15)),
        const SizedBox(width: 6),
        _chip('+15', () => timer.add(15)),
        const SizedBox(width: 6),
        IconButton(onPressed: timer.stop, icon: const Icon(Icons.skip_next_rounded), tooltip: 'Saltar'),
      ]),
    );
  }

  Widget _chip(String label, VoidCallback onTap) => Pressable(onTap: onTap, child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(10)),
    child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))));
}
