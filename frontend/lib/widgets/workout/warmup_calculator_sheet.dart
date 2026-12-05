import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../models/workout_set.dart';
import '../ui/gradient_button.dart';
import 'plate_calculator_sheet.dart';

/// A single progressive warm-up set within a [WarmupPlan].
class WarmupSet {
  final int stepNumber;
  final String label;
  final double weightKg;
  final int reps;
  final double percentOfWorking;
  final int restSeconds;
  final List<double> platesPerSide;
  final bool isEmptyBar;

  const WarmupSet({
    required this.stepNumber,
    required this.label,
    required this.weightKg,
    required this.reps,
    required this.percentOfWorking,
    required this.restSeconds,
    required this.platesPerSide,
    this.isEmptyBar = false,
  });

  /// Warm-up calculator sets always carry `SetType.warmup` so they never skew working volume or PRs.
  SetType get setType => SetType.warmup;

  /// Converts this warm-up step into a typed [WorkoutSetRequest] tagged as [SetType.warmup].
  WorkoutSetRequest toSetRequest(int exerciseId, {String? supersetGroup}) =>
      WorkoutSetRequest(
        exerciseId: exerciseId,
        weight: weightKg,
        reps: reps,
        setType: SetType.warmup,
        supersetGroup: supersetGroup,
      );

  /// Grouped per-side plate breakdown (weight -> count) for concise display.
  Map<double, int> get groupedPlatesPerSide {
    final map = <double, int>{};
    for (final plate in platesPerSide) {
      map[plate] = (map[plate] ?? 0) + 1;
    }
    return map;
  }
}

/// Scientifically structured pyramid warm-up protocol computed in pure Dart.
class WarmupPlan {
  final double workingWeightKg;
  final int workingReps;
  final double barWeightKg;
  final List<WarmupSet> sets;

  const WarmupPlan({
    required this.workingWeightKg,
    required this.workingReps,
    required this.barWeightKg,
    required this.sets,
  });

  int get totalWarmupReps => sets.fold(0, (sum, s) => sum + s.reps);

  double get totalWarmupVolumeKg =>
      sets.fold(0.0, (sum, s) => sum + (s.weightKg * s.reps));

  /// Rough duration estimate in minutes (work ~3s/rep + rest periods).
  int get estimatedMinutes {
    if (sets.isEmpty) return 0;
    final totalSeconds = sets.fold<int>(
      0,
      (sum, s) => sum + (s.reps * 3) + s.restSeconds,
    );
    return math.max(1, (totalSeconds / 60).ceil());
  }

  /// Rounds [kg] to the nearest [increment] (default `2.5 kg`).
  static double roundToIncrement(double kg, {double increment = 2.5}) {
    if (!kg.isFinite || kg <= 0) return 0.0;
    return (kg / increment).round() * increment;
  }

  /// Generates a stepped pyramid warm-up plan rounded to nearest `2.5 kg`.
  ///
  /// Example (`100 kg × 5`, `barWeightKg = 20`):
  /// - Barra vacía: `20 kg × 10` (20%, 45s)
  /// - Activación: `50 kg × 6` (50%, 60s)
  /// - Aproximación: `70 kg × 4` (70%, 75s)
  /// - Potenciación: `85 kg × 2` (85%, 90s)
  /// - Último ajuste: `92.5 kg × 1` (92.5%, 120s)
  factory WarmupPlan.generate({
    required double workingWeightKg,
    required int workingReps,
    double barWeightKg = 20.0,
  }) {
    final safeWeight =
        workingWeightKg.isFinite ? workingWeightKg.clamp(0.0, 600.0) : 0.0;
    final safeReps = workingReps.clamp(1, 50);
    final safeBar =
        barWeightKg.isFinite ? barWeightKg.clamp(0.0, 50.0) : 20.0;

    // 1. Bodyweight / zero load: mobility & technique activation sets.
    if (safeWeight <= 0) {
      final firstReps = math.min(12, math.max(8, safeReps));
      final secondReps = math.min(8, math.max(5, (safeReps * 0.6).round()));
      return WarmupPlan(
        workingWeightKg: 0.0,
        workingReps: safeReps,
        barWeightKg: safeBar,
        sets: [
          WarmupSet(
            stepNumber: 1,
            label: 'Activación articular',
            weightKg: 0.0,
            reps: firstReps,
            percentOfWorking: 0.0,
            restSeconds: 45,
            platesPerSide: const [],
          ),
          WarmupSet(
            stepNumber: 2,
            label: 'Técnica controlada',
            weightKg: 0.0,
            reps: secondReps,
            percentOfWorking: 0.0,
            restSeconds: 60,
            platesPerSide: const [],
          ),
        ],
      );
    }

    // 2. Dumbbell / cable / machine mode (barWeightKg == 0).
    if (safeBar <= 0) {
      final includeHeavySingle = safeWeight >= 60.0 || safeReps <= 5;
      final candidates = <(double pct, int reps, int rest, String label)>[
        (0.50, 10, 45, 'Activación'),
        (0.70, 6, 60, 'Aproximación'),
        (0.85, 3, 75, 'Potenciación'),
        if (includeHeavySingle) (0.925, 1, 90, 'Último ajuste'),
      ];

      final built = <WarmupSet>[];
      double lastWeight = 0.0;
      for (final c in candidates) {
        final raw = safeWeight * c.$1;
        final rounded = safeWeight >= 5.0
            ? roundToIncrement(raw, increment: 2.5)
            : roundToIncrement(raw, increment: 0.5);
        if (rounded <= 0 || rounded >= safeWeight) continue;
        if (rounded <= lastWeight) continue;
        lastWeight = rounded;
        built.add(
          WarmupSet(
            stepNumber: built.length + 1,
            label: c.$4,
            weightKg: rounded,
            reps: c.$2,
            percentOfWorking: (rounded / safeWeight) * 100.0,
            restSeconds: c.$3,
            platesPerSide: const [],
          ),
        );
      }

      if (built.isEmpty) {
        final fallbackWeight = math.max(
          0.5,
          roundToIncrement(safeWeight * 0.5, increment: 0.5),
        );
        final capped = fallbackWeight < safeWeight ? fallbackWeight : safeWeight;
        built.add(
          WarmupSet(
            stepNumber: 1,
            label: 'Activación ligera',
            weightKg: capped,
            reps: 10,
            percentOfWorking: (capped / safeWeight) * 100.0,
            restSeconds: 45,
            platesPerSide: const [],
          ),
        );
      }

      return WarmupPlan(
        workingWeightKg: safeWeight,
        workingReps: safeReps,
        barWeightKg: 0.0,
        sets: List.unmodifiable(built),
      );
    }

    // 3. Light barbell working weight (<= barWeightKg): empty bar / technique.
    if (safeWeight <= safeBar) {
      final isExactBar = (safeWeight - safeBar).abs() < 0.01;
      final setWeight = isExactBar ? safeBar : safeWeight;
      return WarmupPlan(
        workingWeightKg: safeWeight,
        workingReps: safeReps,
        barWeightKg: safeBar,
        sets: [
          WarmupSet(
            stepNumber: 1,
            label: isExactBar ? 'Barra vacía · Técnica' : 'Carga ligera · Técnica',
            weightKg: setWeight,
            reps: math.min(10, math.max(6, safeReps)),
            percentOfWorking: 100.0,
            restSeconds: 45,
            platesPerSide: const [],
            isEmptyBar: isExactBar,
          ),
        ],
      );
    }

    // 4. Standard / medium / heavy barbell pyramid (> barWeightKg).
    final built = <WarmupSet>[
      WarmupSet(
        stepNumber: 1,
        label: 'Barra vacía',
        weightKg: safeBar,
        reps: 10,
        percentOfWorking: (safeBar / safeWeight) * 100.0,
        restSeconds: 45,
        platesPerSide: const [],
        isEmptyBar: true,
      ),
    ];

    final includeTopSingle = safeWeight >= 90.0 || safeReps <= 6;
    final blueprint = <(double pct, int reps, int rest, String label)>[
      (0.50, 6, 60, 'Activación'),
      (0.70, 4, 75, 'Aproximación'),
      (0.85, 2, 90, 'Potenciación'),
      if (includeTopSingle) (0.925, 1, 120, 'Último ajuste'),
    ];

    double prevWeight = safeBar;
    for (final step in blueprint) {
      final rounded = roundToIncrement(safeWeight * step.$1, increment: 2.5);
      // Guarantee strictly ascending weights above bar and strictly below working weight.
      if (rounded <= prevWeight || rounded >= safeWeight) continue;
      final breakdown = PlateBreakdown.calculate(rounded, barWeight: safeBar);
      final actualWeight =
          breakdown.remainder > 0 ? breakdown.achievedWeight : rounded;
      if (actualWeight <= prevWeight || actualWeight >= safeWeight) continue;
      prevWeight = actualWeight;
      built.add(
        WarmupSet(
          stepNumber: built.length + 1,
          label: step.$4,
          weightKg: actualWeight,
          reps: step.$2,
          percentOfWorking: (actualWeight / safeWeight) * 100.0,
          restSeconds: step.$3,
          platesPerSide: List.unmodifiable(breakdown.platesPerSide),
        ),
      );
    }

    return WarmupPlan(
      workingWeightKg: safeWeight,
      workingReps: safeReps,
      barWeightKg: safeBar,
      sets: List.unmodifiable(built),
    );
  }
}

/// Opens the dark-glass pyramid warm-up generator modal bottom sheet.
Future<List<WarmupSet>?> showWarmupCalculatorSheet(
  BuildContext context, {
  double initialWeightKg = 100.0,
  int workingReps = 5,
  double initialBarWeightKg = 20.0,
  String? exerciseName,
  void Function(List<WarmupSet> sets)? onAddWarmupSets,
}) {
  return showModalBottomSheet<List<WarmupSet>>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    showDragHandle: false,
    builder: (_) => WarmupCalculatorSheet(
      initialWeightKg: initialWeightKg,
      workingReps: workingReps,
      initialBarWeightKg: initialBarWeightKg,
      exerciseName: exerciseName,
      onAddWarmupSets: onAddWarmupSets,
    ),
  );
}

class WarmupCalculatorSheet extends StatefulWidget {
  final double initialWeightKg;
  final int workingReps;
  final double initialBarWeightKg;
  final String? exerciseName;
  final void Function(List<WarmupSet> sets)? onAddWarmupSets;

  const WarmupCalculatorSheet({
    super.key,
    this.initialWeightKg = 100.0,
    this.workingReps = 5,
    this.initialBarWeightKg = 20.0,
    this.exerciseName,
    this.onAddWarmupSets,
  });

  @override
  State<WarmupCalculatorSheet> createState() => _WarmupCalculatorSheetState();
}

class _WarmupCalculatorSheetState extends State<WarmupCalculatorSheet> {
  late double _workingWeight;
  late int _workingReps;
  late double _barWeight;
  bool _submitted = false;

  static const _barOptions = <(double, String)>[
    (20.0, 'Barra 20 kg'),
    (15.0, 'Barra 15 kg'),
    (10.0, 'Barra 10 kg'),
    (0.0, 'Sin barra (0 kg)'),
  ];

  @override
  void initState() {
    super.initState();
    _workingWeight = widget.initialWeightKg.isFinite
        ? widget.initialWeightKg.clamp(0.0, 600.0)
        : 100.0;
    _workingReps = widget.workingReps.clamp(1, 30);
    _barWeight = widget.initialBarWeightKg.isFinite
        ? widget.initialBarWeightKg.clamp(0.0, 50.0)
        : 20.0;
  }

  static String _fmtKg(double v) {
    if (!v.isFinite) return '0';
    if (v == v.roundToDouble()) return v.toStringAsFixed(0);
    if ((v * 2) == (v * 2).roundToDouble()) return v.toStringAsFixed(1);
    return v.toStringAsFixed(2);
  }

  static String _fmtPct(double pct) {
    if (!pct.isFinite) return '0%';
    if ((pct - pct.roundToDouble()).abs() < 0.05) {
      return '${pct.round()}%';
    }
    return '${pct.toStringAsFixed(1)}%';
  }

  void _adjustWeight(double delta) {
    AppTheme.tap();
    setState(() {
      _workingWeight = (_workingWeight + delta).clamp(0.0, 600.0);
    });
  }

  void _adjustReps(int delta) {
    AppTheme.tap();
    setState(() {
      _workingReps = (_workingReps + delta).clamp(1, 30);
    });
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final plan = WarmupPlan.generate(
      workingWeightKg: _workingWeight,
      workingReps: _workingReps,
      barWeightKg: _barWeight,
    );

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.90,
      ),
      padding: const EdgeInsets.fromLTRB(1, 1, 1, 0),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0.03),
          ],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: brand.primary.withValues(alpha: 0.18),
            blurRadius: 34,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF1D1D30), AppTheme.card, AppTheme.surface],
          ),
          borderRadius: BorderRadius.vertical(top: Radius.circular(27)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              10,
              20,
              MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      gradient: AppTheme.fireGradient,
                      borderRadius: BorderRadius.circular(13),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.fire.withValues(alpha: 0.35),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.local_fire_department_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Pirámide de calentamiento',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        Text(
                          widget.exerciseName ?? 'Aproximación progresiva óptima',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 116),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: brand.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: brand.primary.withValues(alpha: 0.38),
                        ),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${_fmtKg(_workingWeight)}×$_workingReps',
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: brand.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Working weight & reps interactive stepper panel
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.surface.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'PESO EFECTIVO',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.label,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'Reps: ',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                            _MiniStepButton(
                              icon: Icons.remove_rounded,
                              tooltip: 'Menos repeticiones',
                              onTap: () => _adjustReps(-1),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              child: Text(
                                '$_workingReps',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                            _MiniStepButton(
                              icon: Icons.add_rounded,
                              tooltip: 'Más repeticiones',
                              onTap: () => _adjustReps(1),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        for (final delta in const [-10.0, -2.5])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: _WeightDeltaButton(
                                label: _fmtKg(delta),
                                onTap: () => _adjustWeight(delta),
                              ),
                            ),
                          ),
                        Expanded(
                          flex: 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              vertical: 8,
                              horizontal: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.card,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: brand.primary.withValues(alpha: 0.32),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${_fmtKg(_workingWeight)} kg',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.textPrimary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        for (final delta in const [2.5, 10.0])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: _WeightDeltaButton(
                                label: '+${_fmtKg(delta)}',
                                onTap: () => _adjustWeight(delta),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Bar weight selector
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final option in _barOptions)
                    ChoiceChip(
                      label: Text(option.$2),
                      selected: _barWeight == option.$1,
                      onSelected: (_) {
                        AppTheme.tap();
                        setState(() => _barWeight = option.$1);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),

              // Summary KPI strip
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _SummaryChip(
                    icon: Icons.layers_rounded,
                    label:
                        '${plan.sets.length} ${plan.sets.length == 1 ? 'serie' : 'series'}',
                    color: brand.primary,
                  ),
                  _SummaryChip(
                    icon: Icons.schedule_rounded,
                    label: '~${plan.estimatedMinutes} min',
                    color: brand.secondary,
                  ),
                  _SummaryChip(
                    icon: Icons.repeat_rounded,
                    label: '${plan.totalWarmupReps} reps totales',
                    color: AppTheme.warning,
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Step-by-step pyramid cards
              for (var i = 0; i < plan.sets.length; i++)
                _WarmupStepCard(
                  step: plan.sets[i],
                  totalSteps: plan.sets.length,
                  brand: brand,
                  fmtKg: _fmtKg,
                  fmtPct: _fmtPct,
                ),

              const SizedBox(height: 14),

              // Primary CTA
              GradientButton(
                label: widget.onAddWarmupSets != null
                    ? 'Añadir al entreno'
                    : 'Aplicar calentamiento',
                icon: widget.onAddWarmupSets != null
                    ? Icons.add_task_rounded
                    : Icons.check_rounded,
                onPressed: () {
                  if (_submitted || !mounted) return;
                  _submitted = true;
                  AppTheme.impact();
                  widget.onAddWarmupSets?.call(plan.sets);
                  Navigator.of(context).pop(plan.sets);
                },
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _WarmupStepCard extends StatelessWidget {
  final WarmupSet step;
  final int totalSteps;
  final BrandTheme brand;
  final String Function(double) fmtKg;
  final String Function(double) fmtPct;

  const _WarmupStepCard({
    required this.step,
    required this.totalSteps,
    required this.brand,
    required this.fmtKg,
    required this.fmtPct,
  });

  @override
  Widget build(BuildContext context) {
    final intensityT = totalSteps <= 1
        ? 0.5
        : (step.stepNumber - 1) / math.max(1, totalSteps - 1);
    final accentColor = Color.lerp(
          brand.secondary,
          AppTheme.fire,
          intensityT.clamp(0.0, 1.0),
        ) ??
        brand.primary;
    final groupedPlates = step.groupedPlatesPerSide;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(AppTheme.card, accentColor, 0.08) ?? AppTheme.card,
            AppTheme.surface.withValues(alpha: 0.92),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final maxPillWidth = constraints.hasBoundedWidth
                  ? math.max(0.0, (constraints.maxWidth - 46) * 0.46)
                  : 160.0;
              return Row(
                children: [
                  // Step index pill
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: accentColor.withValues(alpha: 0.5)),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${step.stepNumber}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: accentColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  // Step label & % badge
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          step.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (step.percentOfWorking > 0)
                              Text(
                                fmtPct(step.percentOfWorking),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: accentColor,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            Text(
                              'Descanso ${step.restSeconds}s',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Weight x Reps readout
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxPillWidth),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.cardHigh,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                        ),
                        child: Text(
                          step.weightKg > 0
                              ? '${fmtKg(step.weightKg)} kg × ${step.reps}'
                              : 'Corporal × ${step.reps}',
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          if (groupedPlates.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Por lado:',
                  style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
                for (final entry in groupedPlates.entries)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: plateColor(entry.key).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: plateColor(entry.key).withValues(alpha: 0.75),
                      ),
                    ),
                    child: Text(
                      '${entry.value}× ${fmtKg(entry.key)} kg',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
              ],
            ),
          ] else if (step.isEmptyBar) ...[
            const SizedBox(height: 6),
            const Text(
              'Solo barra vacía · 0 discos por lado',
              style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

class _WeightDeltaButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _WeightDeltaButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
        minimumSize: const Size(0, 42),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class _MiniStepButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _MiniStepButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: AppTheme.cardHigh,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          ),
          child: Icon(icon, size: 15, color: AppTheme.textPrimary),
        ),
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _SummaryChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
