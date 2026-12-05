import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/exercise_cues.dart';
import '../config/ranks.dart';
import '../config/theme.dart';
import '../features/anatomy3d/anatomy3d.dart';
import '../models/stats.dart';
import '../providers/stats_provider.dart';
import '../repositories/api_client.dart';
import 'charts/progression_chart.dart';
import 'charts/strength_standards_card.dart';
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
    ),
  );
}

class _TechniqueSheet extends ConsumerStatefulWidget {
  final int exerciseId;
  final String name;
  final String muscleGroup;
  final String? category;
  final String? description;

  const _TechniqueSheet({
    required this.exerciseId,
    required this.name,
    required this.muscleGroup,
    this.category,
    this.description,
  });

  @override
  ConsumerState<_TechniqueSheet> createState() => _TechniqueSheetState();
}

class _TechniqueSheetState extends ConsumerState<_TechniqueSheet> {
  _TechniqueHeroTab _heroTab = _TechniqueHeroTab.demo3d;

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

    // 1. Exact normalized lift name match.
    for (final lift in standards.lifts) {
      final normLift = _norm(lift.liftName);
      if (normLift.isNotEmpty && normName == normLift) {
        return lift;
      }
    }

    // 2. Canonical Big-6 parity match (with strict variant exclusions).
    final targetKey = _matchBigSixKey(exerciseName);
    if (targetKey == null) return null;
    for (final lift in standards.lifts) {
      if (_canonicalLiftKey(lift) == targetKey) {
        return lift;
      }
    }
    return null;
  }

  static bool _isBodyweightExercise(String name, ExerciseEquipment equipment) {
    final n = _norm(name);
    if (n.contains('mancuerna') ||
        n.contains('barra') ||
        n.contains('polea') ||
        n.contains('maquina') ||
        n.contains('cable')) {
      return false;
    }
    if (equipment == ExerciseEquipment.bodyweight ||
        equipment == ExerciseEquipment.pullUpRig) {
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

  static double _inferBarWeight(String name, ExerciseEquipment equipment) {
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
        n.contains('fondos')) {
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

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final progression = ref.watch(progressionProvider(widget.exerciseId));
    final standards = ref.watch(strengthStandardsProvider).valueOrNull;
    final matchedLift = _matchStrengthStandard(standards, widget.name);
    final cues = _lookupCues(widget.name);
    final detected = ExerciseAnimationType.detect(
      widget.name,
      muscleGroup: widget.muscleGroup,
    );
    final lastEntry = progression.valueOrNull?.isNotEmpty == true
        ? progression.valueOrNull!.last
        : null;
    final hasLastWeight =
        lastEntry != null && lastEntry.weight.isFinite && lastEntry.weight > 0;
    final isBodyweight = _isBodyweightExercise(widget.name, detected.equipment);
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;

    final heroSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HeroSegmentBar(
          selected: _heroTab,
          brand: brand,
          disableAnimations: disableAnimations,
          onSelect: (tab) {
            AppTheme.tap();
            setState(() => _heroTab = tab);
          },
        ),
        const SizedBox(height: 12),
        _buildHeroViewport(brand, detected),
        if (matchedLift != null) ...[
          const SizedBox(height: 12),
          _StrengthStandardStrip(lift: matchedLift),
        ],
        if (widget.description != null && widget.description!.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            widget.description!,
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
              final weight = hasLastWeight
                  ? lastEntry.weight
                  : (isBodyweight ? 0.0 : 60.0);
              final reps = (lastEntry != null && lastEntry.reps > 0)
                  ? lastEntry.reps.clamp(1, 30)
                  : 8;
              showWarmupCalculatorSheet(
                context,
                initialWeightKg: weight,
                workingReps: reps,
                initialBarWeightKg:
                    _inferBarWeight(widget.name, detected.equipment),
                exerciseName: widget.name,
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
              hasLastWeight
                  ? 'Generar calentamiento (${_fmtKg(lastEntry.weight)} kg × ${lastEntry.reps})'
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
              onRetry: () => ref.invalidate(progressionProvider(widget.exerciseId)),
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
          // Header with responsive 2-line title, TÉCNICA pill, and dark 0.72 close scrim
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.name,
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
                        _tag(_displayMuscleName(widget.muscleGroup), brand),
                        if (widget.category != null &&
                            widget.category!.trim().isNotEmpty)
                          _tag(categoryName(widget.category!), brand),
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
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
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
                      const SizedBox(width: 8),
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

  Widget _buildHeroViewport(BrandTheme brand, ExerciseAnimationType detected) {
    return switch (_heroTab) {
      _TechniqueHeroTab.demo3d => ExerciseDemo3D(
          exerciseName: widget.name,
          muscleGroup: widget.muscleGroup,
          height: 260,
          accentColor: brand.primary,
        ),
      _TechniqueHeroTab.photos => ExercisePhoto(
          widget.name,
          height: 230,
          width: double.infinity,
          radius: 22,
          animate: true,
          shade: true,
        ),
      _TechniqueHeroTab.muscles => () {
          final normPrimary =
              AnatomyMuscleGroups.fromBackendCode(widget.muscleGroup);
          final secondary = detected.primaryMuscle == normPrimary
              ? detected.secondaryMuscles
              : const <String>[];
          return Container(
            decoration: BoxDecoration(
              color: AppTheme.surface.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: brand.primary.withValues(alpha: 0.35)),
            ),
            child: AnatomyViewer3D.target(
              primaryMuscle: widget.muscleGroup,
              secondaryMuscles: secondary,
              primaryColor: brand.primary,
              secondaryColor: brand.secondary,
              height: 250,
              compact: true,
              accentColor: brand.primary,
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
}

class _HeroSegmentBar extends StatelessWidget {
  final _TechniqueHeroTab selected;
  final BrandTheme brand;
  final bool disableAnimations;
  final ValueChanged<_TechniqueHeroTab> onSelect;

  const _HeroSegmentBar({
    required this.selected,
    required this.brand,
    required this.disableAnimations,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    const items = [
      (_TechniqueHeroTab.demo3d, '3D Animado', Icons.view_in_ar_rounded),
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
                      gradient: selected == item.$1 ? brand.brandGradient : null,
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
    final safe1Rm = lift.best1RmKg.isFinite && lift.best1RmKg > 0
        ? lift.best1RmKg
        : 0.0;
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
          if (lift.nextTierName != null && safeKgToNext > 0) ...[
            const SizedBox(height: 8),
            AnimatedProgressBar(
              value: progress,
              height: 6,
              borderRadius: 6,
              color: tier.color,
              trackColor: AppTheme.cardHigh,
              semanticLabel:
                  'Progreso hacia ${StrengthTier.parse(lift.nextTierName).label}',
            ),
            const SizedBox(height: 4),
            Text(
              '+${safeKgToNext.toStringAsFixed(1)} kg para ${StrengthTier.parse(lift.nextTierName).label}',
              style: const TextStyle(
                fontSize: 11,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
