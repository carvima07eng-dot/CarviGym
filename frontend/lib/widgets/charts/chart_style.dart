import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';

/// Shared obsidian styling helpers for `fl_chart 0.66.2` analytics visualizations.
abstract final class ObsidianChartStyle {
  /// Returns `Duration.zero` under reduced motion and [normal] otherwise.
  static Duration animationDuration(
    BuildContext context, {
    Duration normal = const Duration(milliseconds: 240),
  }) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : normal;

  static const Curve animationCurve = Curves.easeOutCubic;

  /// Effective text scale factor clamped safely for axis reservation math.
  static double textScale(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(11) / 11.0).clamp(1.0, 2.0);

  /// Computes a `textScale`-aware `reservedSize` for fl_chart side titles.
  static double scaledReservedSize(
    BuildContext context,
    double base, {
    double min = 20.0,
    double max = 64.0,
  }) =>
      (base * textScale(context)).clamp(min, max);

  /// Subtle dashed white@0.08 horizontal gridline for obsidian surfaces.
  static FlLine gridLine() => FlLine(
        color: Colors.white.withValues(alpha: 0.08),
        strokeWidth: 1,
        dashArray: const [4, 4],
      );

  /// Tabular-figure axis label style meeting WCAG AA legibility on obsidian cards.
  static TextStyle axisLabelStyle({
    Color color = AppTheme.textMutedAccessible,
    FontWeight weight = FontWeight.w500,
    double size = 10.5,
  }) =>
      TextStyle(
        fontFamily: AppTheme.fontBody,
        fontSize: size,
        fontWeight: weight,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// Shared obsidian tooltip styling for `LineChart` (fl_chart 0.66.2 `tooltipBgColor`).
  static LineTouchTooltipData lineTooltip(
    BrandTheme brand, {
    required List<LineTooltipItem?> Function(List<LineBarSpot>) getTooltipItems,
  }) =>
      LineTouchTooltipData(
        tooltipBgColor: AppTheme.cardHigh,
        tooltipRoundedRadius: 12,
        tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        tooltipBorder: BorderSide(color: brand.secondary.withValues(alpha: 0.55)),
        fitInsideHorizontally: true,
        fitInsideVertically: true,
        getTooltipItems: getTooltipItems,
      );

  /// Shared obsidian tooltip styling for `BarChart` (fl_chart 0.66.2 `tooltipBgColor`).
  static BarTouchTooltipData barTooltip(
    BrandTheme brand, {
    required BarTooltipItem? Function(
      BarChartGroupData group,
      int groupIndex,
      BarChartRodData rod,
      int rodIndex,
    ) getTooltipItem,
  }) =>
      BarTouchTooltipData(
        tooltipBgColor: AppTheme.cardHigh,
        tooltipRoundedRadius: 12,
        tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        tooltipBorder: BorderSide(color: brand.secondary.withValues(alpha: 0.55)),
        fitInsideHorizontally: true,
        fitInsideVertically: true,
        getTooltipItem: getTooltipItem,
      );

  /// Formats compact volume ticks (`0`, `500`, `2.5t`, `5t`, `10t`).
  static String compactVolumeTick(double value) {
    if (!value.isFinite || value <= 0) return '0';
    if (value >= 1000) {
      final tons = value / 1000.0;
      if ((tons - tons.roundToDouble()).abs() < 0.05) {
        return '${tons.round()}t';
      }
      return '${tons.toStringAsFixed(1)}t';
    }
    return '${value.round()}';
  }
}

/// Shared compact empty-state presentation for obsidian chart cards.
class ObsidianChartEmpty extends StatelessWidget {
  final IconData icon;
  final String message;

  const ObsidianChartEmpty({
    super.key,
    required this.icon,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppTheme.surface,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              ),
              child: Icon(icon, size: 22, color: AppTheme.textMutedAccessible),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
