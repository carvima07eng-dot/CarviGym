import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../models/workout.dart';
import '../../models/workout_set.dart';
import '../../providers/workout_provider.dart';
import '../ui/pressable.dart';

enum OverloadMode { progress, holdHighRpe, holdLowReadiness, deload }

/// Pure double-progression + RPE/readiness/deload recommendation computed for an exercise.
class OverloadPlan {
  final OverloadMode mode;
  final double lastWeight;
  final int lastReps;
  final double? lastRpe;
  final double loadStepKg;
  final double weightPathKg;
  final int weightPathReps;
  final double repPathKg;
  final int repPathReps;
  final double recommendedWeight;
  final int recommendedReps;
  final String headline;
  final String? badgeLabel;

  const OverloadPlan({
    required this.mode,
    required this.lastWeight,
    required this.lastReps,
    this.lastRpe,
    required this.loadStepKg,
    required this.weightPathKg,
    required this.weightPathReps,
    required this.repPathKg,
    required this.repPathReps,
    required this.recommendedWeight,
    required this.recommendedReps,
    required this.headline,
    this.badgeLabel,
  });

  bool get isBodyweight => lastWeight <= 0;
}

/// Pure unit-testable progressive overload & auto-regulation calculator.
class OverloadCoachEngine {
  static String formatWeight(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  static double roundLoad(double raw) {
    if (!raw.isFinite || raw <= 0) return 0.0;
    final step = raw >= 20 ? 2.5 : 0.5;
    return (raw / step).round() * step;
  }

  static OverloadPlan compute({
    required double lastWeight,
    required int lastReps,
    double? lastRpe,
    bool deloadShieldActive = false,
    bool isDeloadDay = false,
    int? readinessScore,
    double? targetRpe,
  }) {
    final safeWeight = lastWeight.isFinite && lastWeight > 0 ? lastWeight : 0.0;
    final safeReps = lastReps.clamp(1, 200);
    final step = safeWeight <= 0 ? 0.0 : (safeWeight >= 20 ? 2.5 : 1.0);
    final rpeSuffix =
        lastRpe != null ? ' (RPE ${formatRpe(lastRpe)})' : '';
    final lastSummary = safeWeight > 0
        ? '${formatWeight(safeWeight)} kg × $safeReps$rpeSuffix'
        : 'Corporal × $safeReps$rpeSuffix';

    if (deloadShieldActive || isDeloadDay) {
      final recW = safeWeight > 0 ? roundLoad(safeWeight * 0.85) : 0.0;
      final recR =
          safeWeight > 0 ? safeReps : (safeReps > 2 ? safeReps - 1 : safeReps);
      final targetStr = recW > 0
          ? '${formatWeight(recW)} kg × $recR'
          : 'Corporal × $recR';
      return OverloadPlan(
        mode: OverloadMode.deload,
        lastWeight: safeWeight,
        lastReps: safeReps,
        lastRpe: lastRpe,
        loadStepKg: step,
        weightPathKg: recW,
        weightPathReps: recR,
        repPathKg: recW,
        repPathReps: recR,
        recommendedWeight: recW,
        recommendedReps: recR,
        headline: 'Última vez: $lastSummary · Descarga hoy: $targetStr',
        badgeLabel: 'Ajustado por recuperación / descarga',
      );
    }

    if (readinessScore != null && readinessScore < 55) {
      final isVeryLow = readinessScore < 40;
      final recW = isVeryLow && safeWeight > 0
          ? roundLoad(safeWeight * 0.95)
          : safeWeight;
      final targetStr = recW > 0
          ? '${formatWeight(recW)} kg × $safeReps'
          : 'Corporal × $safeReps';
      return OverloadPlan(
        mode: OverloadMode.holdLowReadiness,
        lastWeight: safeWeight,
        lastReps: safeReps,
        lastRpe: lastRpe,
        loadStepKg: step,
        weightPathKg: recW,
        weightPathReps: safeReps,
        repPathKg: recW,
        repPathReps: safeReps,
        recommendedWeight: recW,
        recommendedReps: safeReps,
        headline: 'Última vez: $lastSummary · Objetivo seguro: $targetStr',
        badgeLabel: isVeryLow ? 'Recuperación baja -5%' : 'Mantener carga',
      );
    }

    if (lastRpe != null && lastRpe >= 9.5) {
      final targetStr = safeWeight > 0
          ? '${formatWeight(safeWeight)} kg × $safeReps'
          : 'Corporal × $safeReps';
      return OverloadPlan(
        mode: OverloadMode.holdHighRpe,
        lastWeight: safeWeight,
        lastReps: safeReps,
        lastRpe: lastRpe,
        loadStepKg: step,
        weightPathKg: safeWeight,
        weightPathReps: safeReps,
        repPathKg: safeWeight,
        repPathReps: (safeReps + 1).clamp(1, 200),
        recommendedWeight: safeWeight,
        recommendedReps: safeReps,
        headline:
            'Última vez: $lastSummary · Consolida hoy: $targetStr (controla RPE)',
        badgeLabel: 'Consolidar · RPE alto',
      );
    }

    if (safeWeight <= 0) {
      final nextReps = (safeReps + 1).clamp(1, 200);
      return OverloadPlan(
        mode: OverloadMode.progress,
        lastWeight: 0.0,
        lastReps: safeReps,
        lastRpe: lastRpe,
        loadStepKg: 0.0,
        weightPathKg: 0.0,
        weightPathReps: nextReps,
        repPathKg: 0.0,
        repPathReps: nextReps,
        recommendedWeight: 0.0,
        recommendedReps: nextReps,
        headline:
            'Última vez: $lastSummary · Objetivo hoy: Corporal × $nextReps',
        badgeLabel: targetRpe != null ? 'RPE ${formatRpe(targetRpe)}' : null,
      );
    }

    final plusWeight = (safeWeight + step).clamp(0.0, 600.0);
    final plusRep = (safeReps + 1).clamp(1, 200);
    final preferWeight = safeReps >= 8;
    final recW = preferWeight ? plusWeight : safeWeight;
    final recR = preferWeight ? safeReps : plusRep;

    return OverloadPlan(
      mode: OverloadMode.progress,
      lastWeight: safeWeight,
      lastReps: safeReps,
      lastRpe: lastRpe,
      loadStepKg: step,
      weightPathKg: plusWeight,
      weightPathReps: safeReps,
      repPathKg: safeWeight,
      repPathReps: plusRep,
      recommendedWeight: recW,
      recommendedReps: recR,
      headline:
          'Última vez: $lastSummary · Objetivo hoy: ${formatWeight(plusWeight)} kg × $safeReps o ${formatWeight(safeWeight)} kg × $plusRep',
      badgeLabel: targetRpe != null ? 'Objetivo RPE ${formatRpe(targetRpe)}' : null,
    );
  }
}

/// Zero-bloat progressive overload coach banner for [ActiveWorkoutScreen].
///
/// - Before working set #1: compact 2-line coach card + 1-tap `[+2.5 kg]` / `[+1 rep]` / `[Auto-rellenar]` chips.
/// - After working set #1: collapses to a sleek 1-line strip referencing the matching previous set `S#`.
class OverloadCoachBanner extends StatelessWidget {
  final int completedWorkingSets;
  final LastPerformance? lastPerformance;
  final ExerciseSessionHistory? latestSession;
  final bool deloadShieldActive;
  final bool isDeloadDay;
  final int? readinessScore;
  final double? targetRpe;
  final void Function(double weight, int reps) onApply;
  final VoidCallback? onOpenHistory;

  const OverloadCoachBanner({
    super.key,
    required this.completedWorkingSets,
    required this.lastPerformance,
    this.latestSession,
    this.deloadShieldActive = false,
    this.isDeloadDay = false,
    this.readinessScore,
    this.targetRpe,
    required this.onApply,
    this.onOpenHistory,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final last = lastPerformance;

    if (last == null) {
      if (completedWorkingSets > 0) return const SizedBox.shrink();
      return Container(
        key: const Key('overload_first_time_pill'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.border),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_awesome_rounded,
              size: 14,
              color: AppTheme.textSecondary,
            ),
            SizedBox(width: 6),
            Flexible(
              child: Text(
                'Primera vez: ¡marca tu punto de partida!',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
              ),
            ),
          ],
        ),
      );
    }

    // After working set #1 -> sleek 1-line previous-matching-set strip
    if (completedWorkingSets > 0) {
      final prevWorking = latestSession?.workingSets ?? const <ExerciseSessionSet>[];
      final targetIndex = completedWorkingSets; // 0-based index of upcoming set
      final matching = prevWorking.isNotEmpty
          ? prevWorking[targetIndex.clamp(0, prevWorking.length - 1)]
          : null;
      final refWeight = matching?.weight ?? last.weight;
      final refReps = matching?.reps ?? last.reps;
      final refRpe = matching?.rpe ?? last.rpe;
      final setNumLabel = completedWorkingSets + 1;
      final loadText = refWeight > 0
          ? '${OverloadCoachEngine.formatWeight(refWeight)} kg × $refReps'
          : 'Corporal × $refReps';
      final rpeText =
          refRpe != null ? ' (RPE ${formatRpe(refRpe)})' : '';

      return Container(
        decoration: BoxDecoration(
          color: brand.secondary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: brand.secondary.withValues(alpha: 0.34)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Pressable(
                key: const Key('overload_compact_strip'),
                onTap: () => onApply(refWeight, refReps),
                borderRadius: BorderRadius.circular(11),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.history_rounded,
                        size: 14,
                        color: brand.secondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Anterior S$setNumLabel: $loadText$rpeText · tocar para rellenar',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (onOpenHistory != null)
              Pressable(
                key: const Key('overload_strip_history_btn'),
                tooltip: 'Ver últimas 3 sesiones',
                semanticLabel: 'Ver últimas 3 sesiones',
                borderRadius: BorderRadius.circular(9),
                onTap: onOpenHistory,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 7,
                  ),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: brand.secondary,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    final plan = OverloadCoachEngine.compute(
      lastWeight: last.weight,
      lastReps: last.reps,
      lastRpe: last.rpe,
      deloadShieldActive: deloadShieldActive,
      isDeloadDay: isDeloadDay,
      readinessScore: readinessScore,
      targetRpe: targetRpe,
    );

    final Color accent = switch (plan.mode) {
      OverloadMode.progress => brand.primary,
      OverloadMode.deload => brand.secondary,
      OverloadMode.holdLowReadiness || OverloadMode.holdHighRpe =>
        AppTheme.warning,
    };
    final IconData icon = switch (plan.mode) {
      OverloadMode.progress => Icons.trending_up_rounded,
      OverloadMode.deload => Icons.shield_rounded,
      OverloadMode.holdLowReadiness => Icons.favorite_rounded,
      OverloadMode.holdHighRpe => Icons.tune_rounded,
    };

    return Container(
      key: const Key('overload_coach_banner'),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: accent.withValues(alpha: 0.40)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(icon, size: 15, color: accent),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  plan.headline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    height: 1.32,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (plan.mode == OverloadMode.progress && !plan.isBodyweight) ...[
                _CoachChip(
                  key: const Key('overload_chip_weight'),
                  label: '+${OverloadCoachEngine.formatWeight(plan.loadStepKg)} kg',
                  accent: accent,
                  onTap: () => onApply(plan.weightPathKg, plan.weightPathReps),
                ),
                _CoachChip(
                  key: const Key('overload_chip_rep'),
                  label: '+1 rep',
                  accent: brand.secondary,
                  onTap: () => onApply(plan.repPathKg, plan.repPathReps),
                ),
                _CoachChip(
                  key: const Key('overload_chip_autofill'),
                  label: 'Auto-rellenar',
                  accent: accent,
                  solid: true,
                  onTap: () =>
                      onApply(plan.recommendedWeight, plan.recommendedReps),
                ),
              ] else if (plan.mode == OverloadMode.progress &&
                  plan.isBodyweight) ...[
                _CoachChip(
                  key: const Key('overload_chip_rep'),
                  label: '+1 rep',
                  accent: accent,
                  solid: true,
                  onTap: () => onApply(plan.repPathKg, plan.repPathReps),
                ),
              ] else ...[
                if (plan.badgeLabel != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      plan.badgeLabel!,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: ensureDarkSurfaceLegibility(
                          accent,
                          surface: AppTheme.card,
                          minContrast: 4.5,
                        ),
                      ),
                    ),
                  ),
                _CoachChip(
                  key: const Key('overload_chip_autofill'),
                  label: plan.mode == OverloadMode.deload
                      ? (plan.recommendedWeight > 0
                          ? 'Sugerido: ${OverloadCoachEngine.formatWeight(plan.recommendedWeight)} kg × ${plan.recommendedReps}'
                          : 'Sugerido: Corporal × ${plan.recommendedReps}')
                      : 'Auto-rellenar',
                  accent: accent,
                  solid: true,
                  onTap: () =>
                      onApply(plan.recommendedWeight, plan.recommendedReps),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _CoachChip extends StatelessWidget {
  final String label;
  final Color accent;
  final bool solid;
  final VoidCallback onTap;

  const _CoachChip({
    super.key,
    required this.label,
    required this.accent,
    this.solid = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = solid
        ? pickOnColor(accent)
        : ensureDarkSurfaceLegibility(
            accent,
            surface: AppTheme.surface,
            minContrast: 4.6,
          );
    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: solid ? accent : AppTheme.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: solid ? accent : accent.withValues(alpha: 0.50),
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: fg,
          ),
        ),
      ),
    );
  }
}
