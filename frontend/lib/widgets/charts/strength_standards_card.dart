import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../ui/animated_counter.dart';
import '../ui/app_card.dart';
import '../ui/progress_ring.dart';

/// Six-tier strength classification scale in Spanish.
enum StrengthTier {
  novice('Novato', 'Nov', Color(0xFF8C92AC)),
  beginner('Principiante', 'Pri', Color(0xFF38BDF8)),
  intermediate('Intermedio', 'Int', Color(0xFF22D39B)),
  advanced('Avanzado', 'Ava', Color(0xFF7C5CFF)),
  elite('Élite', 'Éli', Color(0xFFFF8A00)),
  worldClass('Mundial', 'Mun', Color(0xFFFFC53D));

  final String label;
  final String shortLabel;
  final Color color;

  const StrengthTier(this.label, this.shortLabel, this.color);

  StrengthTier? get nextTier =>
      index + 1 < StrengthTier.values.length ? StrengthTier.values[index + 1] : null;

  /// Parses English or Spanish backend tier names safely.
  static StrengthTier parse(String? raw) {
    final norm = (raw ?? '').trim().toUpperCase();
    return switch (norm) {
      'WORLD' ||
      'WORLD_CLASS' ||
      'WORLDCLASS' ||
      'WORLD CLASS' ||
      'WORLD-CLASS' ||
      'MUNDIAL' =>
        StrengthTier.worldClass,
      'ELITE' || 'ÉLITE' => StrengthTier.elite,
      'ADVANCED' || 'AVANZADO' => StrengthTier.advanced,
      'INTERMEDIATE' || 'INTERMEDIO' => StrengthTier.intermediate,
      'BEGINNER' || 'PRINCIPIANTE' => StrengthTier.beginner,
      _ => StrengthTier.novice,
    };
  }
}

/// Value object describing an athlete's strength standard for a single compound lift.
class LiftStandardItem {
  final String name;
  final double estimated1RmKg;
  final double bodyWeightRatio;
  final String tier;
  final String? nextTier;
  final double? nextTierKg;
  final double? kgToNextTier;

  /// Fractional progress (`0.0..1.0`) or percentage (`0..100`) inside the
  /// current tier segment (values `> 1.0` are normalized automatically).
  final double? tierProgress;
  final IconData? icon;
  final bool verified;

  const LiftStandardItem({
    required this.name,
    required this.estimated1RmKg,
    required this.bodyWeightRatio,
    required this.tier,
    this.nextTier,
    this.nextTierKg,
    this.kgToNextTier,
    this.tierProgress,
    this.icon,
    this.verified = false,
  });

  double get safeEstimated1RmKg =>
      estimated1RmKg.isFinite ? math.max(0.0, estimated1RmKg) : 0.0;

  double get safeBodyWeightRatio =>
      bodyWeightRatio.isFinite ? math.max(0.0, bodyWeightRatio) : 0.0;

  StrengthTier get parsedTier => StrengthTier.parse(tier);

  String? get resolvedNextTierLabel {
    if (nextTier != null && nextTier!.trim().isNotEmpty) {
      return StrengthTier.parse(nextTier).label;
    }
    return parsedTier.nextTier?.label;
  }

  double? get resolvedKgToNext {
    if (parsedTier == StrengthTier.worldClass) return null;
    if (kgToNextTier != null && kgToNextTier!.isFinite && kgToNextTier! > 0) {
      return kgToNextTier;
    }
    if (nextTierKg != null && nextTierKg!.isFinite) {
      final delta = nextTierKg! - safeEstimated1RmKg;
      return delta > 0 ? delta : null;
    }
    return null;
  }

  double get resolvedSegmentProgress {
    if (parsedTier == StrengthTier.worldClass) return 1.0;
    if (tierProgress != null && tierProgress!.isFinite) {
      if (tierProgress! <= 0.0) return 0.0;
      final normalized =
          tierProgress! > 1.0 ? (tierProgress! / 100.0) : tierProgress!;
      return normalized.clamp(0.0, 1.0);
    }
    if (safeEstimated1RmKg <= 0.0) return 0.0;
    if (nextTierKg != null && nextTierKg!.isFinite && nextTierKg! > 0) {
      // Smooth proportional estimate inside current bracket.
      return (safeEstimated1RmKg / nextTierKg!).clamp(0.05, 0.98);
    }
    return 0.55;
  }
}

/// Executive Strength Standards visual card displaying Power Score hero ring,
/// DOTS badge, Big 3 Power Total (`Sentadilla + Banca + Peso Muerto`), and
/// per-lift 6-tier segmented progress bars with exact `"+X kg para [Nivel]"` pills.
class StrengthStandardsCard extends StatelessWidget {
  final double bodyWeightKg;
  final double overallScore;
  final String overallTier;
  final double powerTotalKg;
  final double dotsScore;
  final List<LiftStandardItem> lifts;
  final String title;
  final ValueChanged<LiftStandardItem>? onLiftTap;

  const StrengthStandardsCard({
    super.key,
    required this.bodyWeightKg,
    required this.overallScore,
    required this.overallTier,
    required this.powerTotalKg,
    required this.dotsScore,
    required this.lifts,
    this.title = 'Estándares de Fuerza',
    this.onLiftTap,
  });

  static String _fmtKg(double value) {
    if (!value.isFinite) return '0';
    if ((value - value.roundToDouble()).abs() < 0.05) {
      return value.round().toString();
    }
    return value.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final tier = StrengthTier.parse(overallTier);
    final safeScore = overallScore.isFinite ? overallScore.clamp(0.0, 100.0) : 0.0;
    final safeDots = dotsScore.isFinite ? math.max(0.0, dotsScore) : 0.0;
    final safeTotal = powerTotalKg.isFinite ? math.max(0.0, powerTotalKg) : 0.0;
    final safeBw = bodyWeightKg.isFinite ? math.max(0.0, bodyWeightKg) : 0.0;
    final totalRatio = safeBw > 0 ? safeTotal / safeBw : 0.0;

    final scoreGradient = LinearGradient(
      colors: [brand.primary, tier.color],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

    return AppCard(
      variant: AppCardVariant.hero,
      glow: tier.color,
      padding: const EdgeInsets.all(18),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 340;
          final isWide = constraints.maxWidth >= 520;

          final heroRing = ProgressRing(
            value: safeScore / 100.0,
            size: isCompact ? 88 : 98,
            stroke: 9.5,
            gradient: scoreGradient,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedCounter(
                  value: safeScore,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: isCompact ? 28 : 32,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
                    height: 1.0,
                  ),
                ),
                const Text(
                  'POWER',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          );

          final heroDetails = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // DOTS & Tier pills
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: tier.color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: tier.color.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      tier.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: tier.color,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: brand.secondary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: brand.secondary.withValues(alpha: 0.36),
                      ),
                    ),
                    child: Text(
                      'DOTS ${safeDots.toStringAsFixed(1)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: brand.secondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'TOTAL BIG 3',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                  color: AppTheme.textMuted,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: AnimatedCounter(
                        value: safeTotal,
                        formatter: _fmtKg,
                        suffix: ' kg',
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),
                  if (totalRatio > 0) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${totalRatio.toStringAsFixed(1)}× PC',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              const Text(
                'Sentadilla + Banca + Peso Muerto',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Card header
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  if (safeBw > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.09),
                        ),
                      ),
                      child: Text(
                        '${_fmtKg(safeBw)} kg PC',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),

              // Hero Power Ring + DOTS + Big 3
              if (isCompact)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: heroRing),
                    const SizedBox(height: 14),
                    heroDetails,
                  ],
                )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    heroRing,
                    const SizedBox(width: 16),
                    Expanded(child: heroDetails),
                  ],
                ),

              const SizedBox(height: 16),
              Divider(
                height: 1,
                color: Colors.white.withValues(alpha: 0.08),
              ),
              const SizedBox(height: 14),

              // Per-lift segmented tier bars
              if (lifts.isEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.surface.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Text(
                    'Registra tus levantamientos básicos para desbloquear tus estándares de fuerza.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                )
              else
                for (var i = 0; i < lifts.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  _LiftStandardRow(
                    item: lifts[i],
                    isWide: isWide,
                    fmtKg: _fmtKg,
                    onTap: onLiftTap == null
                        ? null
                        : () => onLiftTap!(lifts[i]),
                  ),
                ],
            ],
          );
        },
      ),
    );
  }
}

class _LiftStandardRow extends StatelessWidget {
  final LiftStandardItem item;
  final bool isWide;
  final String Function(double) fmtKg;
  final VoidCallback? onTap;

  const _LiftStandardRow({
    required this.item,
    required this.isWide,
    required this.fmtKg,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final currentTier = item.parsedTier;
    final nextLabel = item.resolvedNextTierLabel;
    final deltaKg = item.resolvedKgToNext;
    final progressInSegment = item.resolvedSegmentProgress;

    final content = Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.74),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: currentTier.color.withValues(alpha: 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top line: Lift name + tier badge + 1RM kg & BW ratio
          Row(
            children: [
              if (item.icon != null) ...[
                Icon(item.icon, size: 16, color: currentTier.color),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      item.name,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: currentTier.color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        currentTier.label,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: currentTier.color,
                        ),
                      ),
                    ),
                    if (item.verified)
                      Tooltip(
                        message: 'Marca verificada con Spotter IA',
                        child: Icon(
                          Icons.verified_rounded,
                          size: 14,
                          color: AppTheme.accent,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${fmtKg(item.safeEstimated1RmKg)} kg',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPrimary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    '${item.safeBodyWeightRatio.toStringAsFixed(2)}× PC',
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppTheme.textSecondary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),

          // 6-segment horizontal tier progress bar (Novato -> Mundial)
          Row(
            children: [
              for (var idx = 0; idx < StrengthTier.values.length; idx++) ...[
                if (idx > 0) const SizedBox(width: 4),
                Expanded(
                  child: _TierSegment(
                    tier: StrengthTier.values[idx],
                    fillFraction: idx < currentTier.index
                        ? 1.0
                        : (idx == currentTier.index ? progressInSegment : 0.0),
                    isCurrent: idx == currentTier.index,
                    showFullLabel: isWide,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 9),

          // Motivation pill
          if (currentTier == StrengthTier.worldClass)
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: StrengthTier.worldClass.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: StrengthTier.worldClass.color.withValues(alpha: 0.42),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.workspace_premium_rounded,
                      size: 13,
                      color: StrengthTier.worldClass.color,
                    ),
                    const SizedBox(width: 5),
                    const Flexible(
                      child: Text(
                        'Nivel máximo Mundial alcanzado',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFFFC53D),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (deltaKg != null && nextLabel != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: currentTier.color.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: currentTier.color.withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.trending_up_rounded,
                      size: 13,
                      color: currentTier.color,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        '+${fmtKg(deltaKg)} kg para $nextLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );

    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: content,
    );
  }
}

class _TierSegment extends StatelessWidget {
  final StrengthTier tier;
  final double fillFraction;
  final bool isCurrent;
  final bool showFullLabel;

  const _TierSegment({
    required this.tier,
    required this.fillFraction,
    required this.isCurrent,
    required this.showFullLabel,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = fillFraction.clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: isCurrent ? 7 : 5.5,
          decoration: BoxDecoration(
            color: AppTheme.cardHigh.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(4),
          ),
          clipBehavior: Clip.antiAlias,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: clamped,
              heightFactor: 1.0,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      tier.color.withValues(alpha: 0.82),
                      tier.color,
                    ],
                  ),
                  boxShadow: isCurrent && clamped > 0
                      ? [
                          BoxShadow(
                            color: tier.color.withValues(alpha: 0.55),
                            blurRadius: 6,
                          ),
                        ]
                      : null,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          showFullLabel ? tier.label : tier.shortLabel,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: showFullLabel ? 9.5 : 8.5,
            fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
            color: isCurrent ? tier.color : AppTheme.textMuted,
          ),
        ),
      ],
    );
  }
}
