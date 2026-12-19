import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../config/exercise_cues.dart';
import '../config/exercise_media.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../features/anatomy3d/anatomy3d.dart';
import '../models/exercise.dart';
import '../models/stats.dart';
import '../models/workout.dart';
import '../models/workout_set.dart';
import '../providers/avatar_morphology_provider.dart';
import '../providers/exercise_provider.dart';
import '../providers/stats_provider.dart';
import '../repositories/api_client.dart';
import '../repositories/exercise_repository.dart';
import 'charts/progression_chart.dart';
import 'charts/strength_standards_card.dart';
import 'exercise_creator_sheet.dart';
import 'exercise_photo.dart';
import 'ui/ui.dart';
import 'workout/warmup_calculator_sheet.dart';

enum _TechniqueHeroTab { demo3d, photos, muscles }

Future<void> showTechniqueSheet(
  BuildContext context, {
  required int exerciseId,
  required String name,
  required String muscleGroup,
  String? category,
  String? description,
  Exercise? exercise,
}) {
  final width = MediaQuery.sizeOf(context).width;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    constraints: BoxConstraints(
      maxWidth: width >= 960 ? 860 : 640,
    ),
    builder: (_) => _TechniqueSheet(
      exerciseId: exerciseId,
      name: name,
      muscleGroup: muscleGroup,
      category: category,
      description: description,
      exercise: exercise,
    ),
  );
}

class _TechniqueSheet extends ConsumerStatefulWidget {
  final int exerciseId;
  final String name;
  final String muscleGroup;
  final String? category;
  final String? description;
  final Exercise? exercise;

  const _TechniqueSheet({
    required this.exerciseId,
    required this.name,
    required this.muscleGroup,
    this.category,
    this.description,
    this.exercise,
  });

  @override
  ConsumerState<_TechniqueSheet> createState() => _TechniqueSheetState();
}

class _TechniqueSheetState extends ConsumerState<_TechniqueSheet> {
  _TechniqueHeroTab _heroTab = _TechniqueHeroTab.demo3d;
  bool? _favoriteOverride;
  bool _togglingFavorite = false;
  bool _historyExpanded = false;
  Exercise? _editedExercise;

  static String _norm(String raw) {
    final lower = raw.toLowerCase().trim();
    const map = {
      'á': 'a',
      'é': 'e',
      'í': 'i',
      'ó': 'o',
      'ú': 'u',
      'ü': 'u',
      'ñ': 'n',
    };
    final out = StringBuffer();
    for (var i = 0; i < lower.length; i++) {
      out.write(map[lower[i]] ?? lower[i]);
    }
    return out.toString();
  }

  static String _displayMuscleName(String raw) {
    final upper = raw.trim().toUpperCase().replaceAll(' ', '_');
    if (upper.isEmpty) return '';
    if (muscleNames.containsKey(upper)) return muscleNames[upper]!;
    if (upper == 'LOWER_BACK') return AnatomyMuscleGroups.label('LOWER_BACK');
    final backend = AnatomyMuscleGroups.toBackendCode(upper);
    return muscleNames[backend] ?? AnatomyMuscleGroups.label(upper);
  }

  static List<String> _lookupCues(String name) {
    final direct = exerciseCues[name];
    if (direct != null && direct.isNotEmpty) return direct;
    final normName = _norm(name);
    if (normName.isEmpty) return const [];
    for (final entry in exerciseCues.entries) {
      if (_norm(entry.key) == normName) return entry.value;
    }
    return const [];
  }

  /// Mirrors backend `StatsService.matchBigSixLiftKey` so dumbbell/incline/Bulgarian/RDL
  /// variants never falsely match barbell Big-6 strength standards.
  static String? _matchBigSixKey(String rawName) {
    final n = _norm(rawName);
    if (n.isEmpty) return null;
    if ((n.contains('sentadilla') || n.contains('squat')) &&
        !n.contains('bulgara') &&
        !n.contains('bulgarian') &&
        !n.contains('hack') &&
        !n.contains('frontal') &&
        !n.contains('front') &&
        !n.contains('sumo') &&
        !n.contains('goblet') &&
        !n.contains('split')) {
      return 'SQUAT';
    }
    if ((n.contains('press banca') ||
            n.contains('press de banca') ||
            n.contains('bench press')) &&
        !n.contains('mancuerna') &&
        !n.contains('dumbbell') &&
        !n.contains('inclinado') &&
        !n.contains('incline') &&
        !n.contains('declinado') &&
        !n.contains('decline') &&
        !n.contains('cerrado') &&
        !n.contains('close') &&
        !n.contains('maquina') &&
        !n.contains('machine')) {
      return 'BENCH';
    }
    if ((n.contains('peso muerto') || n.contains('deadlift')) &&
        !n.contains('rumano') &&
        !n.contains('romanian') &&
        !n.contains('rdl') &&
        !n.contains('rigidas') &&
        !n.contains('stiff')) {
      return 'DEADLIFT';
    }
    if ((n.contains('press militar') ||
            n.contains('overhead press') ||
            n.contains('military press') ||
            n == 'ohp') &&
        !n.contains('mancuerna') &&
        !n.contains('dumbbell') &&
        !n.contains('maquina') &&
        !n.contains('machine')) {
      return 'OHP';
    }
    if (n.contains('remo con barra') ||
        n.contains('barbell row') ||
        n.contains('pendlay row') ||
        n.contains('bent over row')) {
      return 'ROW';
    }
    if ((n.contains('dominada') ||
            n.contains('pull up') ||
            n.contains('pull-up') ||
            n.contains('pullup') ||
            n.contains('chin up') ||
            n.contains('chin-up')) &&
        !n.contains('asistida') &&
        !n.contains('assisted') &&
        !n.contains('maquina') &&
        !n.contains('machine')) {
      return 'PULL_UP';
    }
    return null;
  }

  static String? _canonicalLiftKey(LiftStandard lift) {
    final k = _norm(lift.liftKey).replaceAll('-', '_').replaceAll(' ', '_');
    if (k.contains('squat')) return 'SQUAT';
    if (k.contains('bench')) return 'BENCH';
    if (k.contains('deadlift')) return 'DEADLIFT';
    if (k == 'ohp' || k.contains('overhead') || k.contains('military')) {
      return 'OHP';
    }
    if (k.contains('row')) return 'ROW';
    if (k.contains('pull_up') || k.contains('pullup') || k.contains('chin')) {
      return 'PULL_UP';
    }
    return _matchBigSixKey(lift.liftName);
  }

  static LiftStandard? _matchStrengthStandard(
    StrengthStandards? standards,
    String exerciseName,
  ) {
    if (standards == null || standards.lifts.isEmpty) return null;
    final normName = _norm(exerciseName);
    if (normName.isEmpty) return null;

    for (final lift in standards.lifts) {
      final normLift = _norm(lift.liftName);
      if (normLift.isNotEmpty && normName == normLift) {
        return lift;
      }
    }

    final targetKey = _matchBigSixKey(exerciseName);
    if (targetKey == null) return null;
    for (final lift in standards.lifts) {
      if (_canonicalLiftKey(lift) == targetKey) {
        return lift;
      }
    }
    return null;
  }

  static bool _isBodyweightExercise(
    String name,
    ExerciseEquipment equipment, {
    String? dbEquipment,
  }) {
    final dbEq = dbEquipment?.trim().toUpperCase();
    if (dbEq == 'BODYWEIGHT') return true;
    if (dbEq == 'BARBELL' ||
        dbEq == 'DUMBBELL' ||
        dbEq == 'CABLE' ||
        dbEq == 'MACHINE' ||
        dbEq == 'KETTLEBELL') {
      return false;
    }
    final n = _norm(name);
    if (n.contains('mancuerna') ||
        n.contains('barra') ||
        n.contains('polea') ||
        n.contains('maquina') ||
        n.contains('cable')) {
      return false;
    }
    if (equipment == ExerciseEquipment.bodyweight ||
        equipment == ExerciseEquipment.pullUpRig ||
        equipment == ExerciseEquipment.dipStation) {
      return true;
    }
    return n.contains('flexion') ||
        n.contains('dominada') ||
        n.contains('plancha') ||
        n.contains('crunch') ||
        n.contains('fondos') ||
        n.contains('ab wheel') ||
        n.contains('puente de gluteo');
  }

  static double _inferBarWeight(
    String name,
    ExerciseEquipment equipment, {
    String? dbEquipment,
  }) {
    final dbEq = dbEquipment?.trim().toUpperCase();
    if (dbEq == 'BARBELL') return 20.0;
    if (dbEq != null && dbEq.isNotEmpty) return 0.0;
    final n = _norm(name);
    if (n.contains('mancuerna') ||
        n.contains('polea') ||
        n.contains('maquina') ||
        n.contains('prensa') ||
        n.contains('hack') ||
        n.contains('cable') ||
        n.contains('flexion') ||
        n.contains('dominada') ||
        n.contains('plancha') ||
        n.contains('crunch') ||
        n.contains('fondos') ||
        n.contains('puente de gluteo')) {
      return 0.0;
    }
    return switch (equipment) {
      ExerciseEquipment.barbell || ExerciseEquipment.benchBarbell => 20.0,
      _ => 0.0,
    };
  }

  static String _fmtKg(double kg) {
    if (!kg.isFinite) return '0';
    return kg == kg.roundToDouble()
        ? kg.toStringAsFixed(0)
        : kg.toStringAsFixed(1);
  }

  Exercise? _resolveCatalogExercise() {
    if (_editedExercise != null) return _editedExercise;
    if (widget.exercise != null) return widget.exercise;
    final catalog = ref.watch(allExercisesProvider).valueOrNull;
    if (catalog == null) return null;
    for (final e in catalog) {
      if (e.id == widget.exerciseId) return e;
    }
    return null;
  }

  Future<void> _toggleFavorite(bool current) async {
    if (_togglingFavorite) return;
    final next = !current;
    AppTheme.tap();
    setState(() {
      _togglingFavorite = true;
      _favoriteOverride = next;
    });
    try {
      final repo = ref.read(exerciseRepositoryProvider);
      if (next) {
        await repo.addFavorite(widget.exerciseId);
      } else {
        await repo.removeFavorite(widget.exerciseId);
      }
      if (!mounted) return;
      ref.invalidate(allExercisesProvider);
    } catch (e) {
      if (mounted) {
        setState(() => _favoriteOverride = current);
        ScaffoldMessenger.of(context).showSnackBar(
          errorSnackBar(apiErrorMessage(e)),
        );
      }
    } finally {
      if (mounted) setState(() => _togglingFavorite = false);
    }
  }

  Future<void> _editCustomExercise(Exercise target) async {
    final result = await showExerciseCreatorSheet(context, initial: target);
    if (!mounted || result == null) return;
    if (result is ExerciseDeletedResult) {
      Navigator.of(context).pop();
      return;
    }
    if (result is ExerciseSavedResult) {
      setState(() => _editedExercise = result.exercise);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final morphology = ref.watch(avatarMorphologyProvider);
    final resolvedExercise = _resolveCatalogExercise();
    final effectiveName = resolvedExercise?.name ?? widget.name;
    final effectiveMuscle = resolvedExercise?.muscleGroup ?? widget.muscleGroup;
    final effectiveCategory = resolvedExercise?.category ?? widget.category;
    final effectiveDescription =
        resolvedExercise?.description ?? widget.description;
    final isFavorite = _favoriteOverride ?? resolvedExercise?.isFavorite ?? false;
    final isCustom = resolvedExercise?.isCustom ?? false;
    final hasPhotos = exercisePhotos(effectiveName).isNotEmpty;

    final effectiveHeroTab =
        (!hasPhotos && _heroTab == _TechniqueHeroTab.photos)
            ? _TechniqueHeroTab.demo3d
            : _heroTab;

    final progression = ref.watch(progressionProvider(widget.exerciseId));
    final recentHistory =
        ref.watch(exerciseHistoryProvider(widget.exerciseId));
    final standards = ref.watch(strengthStandardsProvider).valueOrNull;
    final matchedLift = _matchStrengthStandard(standards, effectiveName);
    final cues = _lookupCues(effectiveName);
    final detected = ExerciseAnimationType.detect(
      effectiveName,
      muscleGroup: effectiveMuscle,
    );

    // Prefer top working set from latest session history; fall back to progression entry.
    final topWorkingFromHistory =
        recentHistory.valueOrNull?.isNotEmpty == true
            ? recentHistory.valueOrNull!.first.topWorkingSet
            : null;
    final lastProgEntry = progression.valueOrNull?.isNotEmpty == true
        ? progression.valueOrNull!.last
        : null;
    final double? seedWeight =
        (topWorkingFromHistory != null && topWorkingFromHistory.weight > 0)
            ? topWorkingFromHistory.weight
            : (lastProgEntry != null &&
                    lastProgEntry.weight.isFinite &&
                    lastProgEntry.weight > 0
                ? lastProgEntry.weight
                : null);
    final int? seedReps =
        (topWorkingFromHistory != null && topWorkingFromHistory.reps > 0)
            ? topWorkingFromHistory.reps
            : (lastProgEntry != null && lastProgEntry.reps > 0
                ? lastProgEntry.reps
                : null);
    final hasSeedWeight = seedWeight != null;
    final isBodyweight = _isBodyweightExercise(
      effectiveName,
      detected.equipment,
      dbEquipment: resolvedExercise?.equipment,
    );
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;

    final heroSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HeroSegmentBar(
          selected: effectiveHeroTab,
          hasPhotos: hasPhotos,
          brand: brand,
          disableAnimations: disableAnimations,
          onSelect: (tab) {
            AppTheme.tap();
            setState(() => _heroTab = tab);
          },
        ),
        const SizedBox(height: 12),
        _buildHeroViewport(
          brand: brand,
          detected: detected,
          tab: effectiveHeroTab,
          name: effectiveName,
          muscleGroup: effectiveMuscle,
          morphology: morphology,
        ),
        if (matchedLift != null) ...[
          const SizedBox(height: 12),
          _StrengthStandardStrip(lift: matchedLift),
        ],
        if (effectiveDescription != null &&
            effectiveDescription.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            effectiveDescription,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              height: 1.45,
            ),
          ),
        ],
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const Key('technique_warmup_button'),
            onPressed: () {
              AppTheme.tap();
              final weight =
                  hasSeedWeight ? seedWeight : (isBodyweight ? 0.0 : 60.0);
              final reps = (seedReps ?? 8).clamp(1, 30);
              showWarmupCalculatorSheet(
                context,
                initialWeightKg: weight,
                workingReps: reps,
                initialBarWeightKg: _inferBarWeight(
                  effectiveName,
                  detected.equipment,
                  dbEquipment: resolvedExercise?.equipment,
                ),
                exerciseName: effectiveName,
              );
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.textPrimary,
              side: BorderSide(color: brand.primary.withValues(alpha: 0.5)),
              backgroundColor: brand.primary.withValues(alpha: 0.08),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(
              Icons.local_fire_department_rounded,
              color: AppTheme.fire,
              size: 20,
            ),
            label: Text(
              hasSeedWeight
                  ? 'Generar calentamiento (${_fmtKg(seedWeight)} kg × ${seedReps ?? 8})'
                  : 'Generar calentamiento',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );

    final coachingAndProgression = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (cues.isNotEmpty) ...[
          const SectionHeader('Claves de técnica'),
          for (final (i, cue) in cues.indexed)
            _buildCueRow(
              index: i,
              cue: cue,
              brand: brand,
              disableAnimations: disableAnimations,
            ),
        ],
        const SectionHeader('Tu progresión (1RM estimado)'),
        AppCard(
          child: progression.when(
            loading: () => const ChartSkeleton(
              height: 180,
              showHeader: false,
              showLegend: false,
            ),
            error: (e, _) => ErrorState(
              apiErrorMessage(e),
              onRetry: () =>
                  ref.invalidate(progressionProvider(widget.exerciseId)),
            ),
            data: (data) => SizedBox(
              height: 180,
              child: data.isEmpty
                  ? const Center(
                      child: Text(
                        'Aún no has registrado series de este ejercicio',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    )
                  : ProgressionChart(data: data),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _buildRecentSessionsCard(recentHistory, brand),
      ],
    );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      effectiveName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.display(isDesktop ? 34 : 28).copyWith(
                        height: 1.08,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _tag(_displayMuscleName(effectiveMuscle), brand),
                        if (effectiveCategory != null &&
                            effectiveCategory.trim().isNotEmpty)
                          _tag(categoryName(effectiveCategory), brand),
                        if (resolvedExercise?.equipment != null &&
                            resolvedExercise!.equipment!.trim().isNotEmpty)
                          _subtleTag(
                            equipmentLabel(resolvedExercise.equipment),
                          ),
                        if (resolvedExercise?.difficulty != null &&
                            resolvedExercise!.difficulty!.trim().isNotEmpty)
                          _subtleTag(
                            difficultyLabel(resolvedExercise.difficulty),
                          ),
                        if (isCustom) _subtleTag('Propio', accent: brand.secondary),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isCustom && resolvedExercise != null) ...[
                        Material(
                          color: Colors.black.withValues(alpha: 0.72),
                          shape: const CircleBorder(),
                          child: InkWell(
                            key: const Key('technique_edit_custom_btn'),
                            customBorder: const CircleBorder(),
                            onTap: () => _editCustomExercise(resolvedExercise),
                            child: const Tooltip(
                              message: 'Editar ejercicio propio',
                              child: SizedBox(
                                width: 36,
                                height: 36,
                                child: Icon(
                                  Icons.edit_rounded,
                                  size: 18,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Material(
                        color: Colors.black.withValues(alpha: 0.72),
                        shape: const CircleBorder(),
                        child: InkWell(
                          key: const Key('technique_favorite_btn'),
                          customBorder: const CircleBorder(),
                          onTap: _togglingFavorite
                              ? null
                              : () => _toggleFavorite(isFavorite),
                          child: Tooltip(
                            message: isFavorite
                                ? 'Quitar de favoritos'
                                : 'Marcar como favorito',
                            child: SizedBox(
                              width: 36,
                              height: 36,
                              child: Icon(
                                isFavorite
                                    ? Icons.star_rounded
                                    : Icons.star_border_rounded,
                                size: 20,
                                color: isFavorite
                                    ? AppTheme.warning
                                    : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.play_circle_fill_rounded,
                              size: 14,
                              color: Colors.white,
                            ),
                            SizedBox(width: 4),
                            Text(
                              'TÉCNICA',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Material(
                        color: Colors.black.withValues(alpha: 0.72),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => Navigator.of(context).pop(),
                          child: const Tooltip(
                            message: 'Cerrar',
                            child: SizedBox(
                              width: 36,
                              height: 36,
                              child: Icon(
                                Icons.close_rounded,
                                size: 20,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (isDesktop)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 6, child: heroSection),
                const SizedBox(width: 22),
                Expanded(flex: 5, child: coachingAndProgression),
              ],
            )
          else ...[
            heroSection,
            const SizedBox(height: 8),
            coachingAndProgression,
          ],
        ],
      ),
    );
  }

  Widget _buildRecentSessionsCard(
    AsyncValue<List<ExerciseSessionHistory>> historyAsync,
    BrandTheme brand,
  ) {
    final sessions = historyAsync.valueOrNull ?? const <ExerciseSessionHistory>[];
    return AppCard(
      variant: AppCardVariant.subtle,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const Key('technique_recent_sessions_toggle'),
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              AppTheme.tap();
              setState(() => _historyExpanded = !_historyExpanded);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(Icons.history_rounded, size: 17, color: brand.secondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      sessions.isEmpty
                          ? 'Últimas 3 sesiones'
                          : 'Últimas 3 sesiones (${sessions.length})',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  Icon(
                    _historyExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: AppTheme.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (_historyExpanded) ...[
            const SizedBox(height: 10),
            historyAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Center(child: AppSpinner(size: 20, strokeWidth: 2.2)),
              ),
              error: (_, __) => const Text(
                'No se pudo cargar el historial reciente.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              data: (list) {
                if (list.isEmpty) {
                  return const Text(
                    'Aún no hay sesiones recientes registradas.',
                    style:
                        TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final s in list.take(3))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      s.date != null
                                          ? DateFormat('d MMM yyyy')
                                              .format(s.date!.toLocal())
                                          : 'Sesión',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  if (s.bestWorking1RM != null &&
                                      s.bestWorking1RM! > 0)
                                    Text(
                                      s.sets.any((set) => set.isWorking && set.weight <= 0)
                                          ? '${s.bestWorking1RM!.toStringAsFixed(0)} reps'
                                          : '1RM ${s.bestWorking1RM!.toStringAsFixed(1)} kg',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: brand.secondary,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  for (final set in s.sets)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppTheme.cardHigh,
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: Text(
                                        '${set.setType != SetType.normal ? '${set.setType.badge} ' : ''}'
                                        '${_fmtKg(set.weight)}×${set.reps}'
                                        '${set.rpe != null ? ' @${formatRpe(set.rpe!)}' : ''}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: set.isWorking
                                              ? AppTheme.textPrimary
                                              : AppTheme.textSecondary,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHeroViewport({
    required BrandTheme brand,
    required ExerciseAnimationType detected,
    required _TechniqueHeroTab tab,
    required String name,
    required String muscleGroup,
    required AvatarMorphology morphology,
  }) {
    return switch (tab) {
      _TechniqueHeroTab.demo3d => ExerciseDemo3D(
          exerciseName: name,
          muscleGroup: muscleGroup,
          height: 260,
          accentColor: brand.primary,
          morphology: morphology,
        ),
      _TechniqueHeroTab.photos => ExercisePhoto(
          name,
          height: 230,
          width: double.infinity,
          radius: 22,
          animate: true,
          shade: true,
        ),
      _TechniqueHeroTab.muscles => () {
          final normPrimary = AnatomyMuscleGroups.fromBackendCode(muscleGroup);
          final secondarySet = <String>{
            for (final m in detected.secondaryMuscles)
              if (AnatomyMuscleGroups.fromBackendCode(m) != normPrimary) m,
            if (AnatomyMuscleGroups.fromBackendCode(detected.primaryMuscle) !=
                normPrimary)
              detected.primaryMuscle,
          };
          return Container(
            decoration: BoxDecoration(
              color: AppTheme.surface.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: brand.primary.withValues(alpha: 0.35)),
            ),
            child: AnatomyViewer3D.target(
              primaryMuscle: muscleGroup,
              secondaryMuscles: secondarySet.toList(),
              primaryColor: brand.primary,
              secondaryColor: brand.secondary,
              height: 250,
              compact: true,
              accentColor: brand.primary,
              morphology: morphology,
              showCallouts: true,
            ),
          );
        }(),
    };
  }

  Widget _buildCueRow({
    required int index,
    required String cue,
    required BrandTheme brand,
    required bool disableAnimations,
  }) {
    final row = Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            padding: const EdgeInsets.all(4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: brand.brandGradient,
              shape: BoxShape.circle,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${index + 1}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  color: brand.onBrandGradient,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(cue, style: const TextStyle(height: 1.38)),
            ),
          ),
        ],
      ),
    );

    if (disableAnimations) return row;
    return row
        .animate()
        .fadeIn(delay: (100 + 70 * index).ms)
        .slideX(begin: 0.06);
  }

  Widget _tag(String text, BrandTheme brand) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: brand.primary,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: brand.onPrimary,
          ),
        ),
      );

  Widget _subtleTag(String text, {Color? accent}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: accent != null
              ? accent.withValues(alpha: 0.16)
              : AppTheme.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: accent != null
                ? accent.withValues(alpha: 0.48)
                : AppTheme.border,
          ),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: accent != null
                ? ensureDarkSurfaceLegibility(
                    accent,
                    surface: AppTheme.card,
                    minContrast: 4.5,
                  )
                : AppTheme.textSecondary,
          ),
        ),
      );
}

class _HeroSegmentBar extends StatelessWidget {
  final _TechniqueHeroTab selected;
  final bool hasPhotos;
  final BrandTheme brand;
  final bool disableAnimations;
  final ValueChanged<_TechniqueHeroTab> onSelect;

  const _HeroSegmentBar({
    required this.selected,
    required this.hasPhotos,
    required this.brand,
    required this.disableAnimations,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final items = [
      (_TechniqueHeroTab.demo3d, '3D Animado', Icons.view_in_ar_rounded),
      if (hasPhotos)
        (_TechniqueHeroTab.photos, 'Fotos', Icons.photo_library_rounded),
      (_TechniqueHeroTab.muscles, 'Músculos', Icons.accessibility_new_rounded),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => onSelect(item.$1),
                  borderRadius: BorderRadius.circular(10),
                  child: AnimatedContainer(
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      gradient:
                          selected == item.$1 ? brand.brandGradient : null,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            item.$3,
                            size: 15,
                            color: selected == item.$1
                                ? brand.onBrandGradient
                                : AppTheme.textSecondary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            item.$2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: selected == item.$1
                                  ? brand.onBrandGradient
                                  : AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StrengthStandardStrip extends StatelessWidget {
  final LiftStandard lift;
  const _StrengthStandardStrip({required this.lift});

  @override
  Widget build(BuildContext context) {
    final tier = StrengthTier.parse(lift.tier);
    final rawPct = lift.tierProgressPct.isFinite ? lift.tierProgressPct : 0.0;
    final progress = (rawPct / 100.0).clamp(0.0, 1.0);
    final safe1Rm =
        lift.best1RmKg.isFinite && lift.best1RmKg > 0 ? lift.best1RmKg : 0.0;
    final safeRatio = lift.bodyWeightRatio.isFinite && lift.bodyWeightRatio > 0
        ? lift.bodyWeightRatio
        : 0.0;
    final safeKgToNext = lift.kgToNextTier.isFinite && lift.kgToNextTier > 0
        ? lift.kgToNextTier
        : 0.0;
    final tierFg = pickOnColor(tier.color);

    return Container(
      key: const Key('technique_strength_standard_strip'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tier.color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: tier.color,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Estándar · ${tier.label}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: tierFg,
                  ),
                ),
              ),
              Text(
                safe1Rm > 0
                    ? '1RM ${safe1Rm.toStringAsFixed(1)} kg'
                    : 'Sin 1RM registrado',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: safe1Rm > 0
                      ? AppTheme.textPrimary
                      : AppTheme.textSecondary,
                ),
              ),
              if (safeRatio > 0)
                Text(
                  '${safeRatio.toStringAsFixed(2)}× PC',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
              if (lift.verified)
                const Icon(
                  Icons.verified_rounded,
                  size: 16,
                  color: AppTheme.accent,
                ),
            ],
          ),
          const SizedBox(height: 8),
          AnimatedProgressBar(
            value: progress,
            height: 6,
            gradient: LinearGradient(
              colors: [tier.color.withValues(alpha: 0.65), tier.color],
            ),
            trackColor: AppTheme.cardHigh,
          ),
          if (lift.nextTierName != null &&
              lift.nextTierName!.isNotEmpty &&
              safeKgToNext > 0) ...[
            const SizedBox(height: 6),
            Text(
              'A ${safeKgToNext.toStringAsFixed(1)} kg de ${StrengthTier.parse(lift.nextTierName!).label}',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
