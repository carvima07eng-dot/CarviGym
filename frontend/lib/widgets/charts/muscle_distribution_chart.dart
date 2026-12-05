import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/stats.dart';
import '../ui/pressable.dart';
import 'chart_style.dart';

class MuscleDistributionChart extends StatefulWidget {
  final List<MuscleDistribution> data;
  const MuscleDistributionChart({super.key, required this.data});

  @override
  State<MuscleDistributionChart> createState() => _MuscleDistributionChartState();
}

class _MuscleDistributionChartState extends State<MuscleDistributionChart> {
  static const List<Color> _tailPalette = [
    Color(0xFF22D39B), // Neon Mint
    Color(0xFFFF4D8D), // Neon Rose
    Color(0xFFFFC53D), // Cyber Gold
    Color(0xFF4F7BFF), // Cobalt Glow
    Color(0xFFFF8A00), // Solar Ember
    Color(0xFF9E7BFF), // Lavender Glow
    Color(0xFF00B4D8), // Deep Cyan
    Color(0xFF34E5B8), // Aqua Mint
    Color(0xFFFF6B9D), // Rose Pulse
    Color(0xFFFFA94D), // Amber Glow
    Color(0xFF6366F1), // Indigo Neon
    Color(0xFF38BDF8), // Sky Electric
  ];

  int _touchedIndex = -1;

  @override
  void didUpdateWidget(covariant MuscleDistributionChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_touchedIndex >= widget.data.length) {
      _touchedIndex = -1;
    }
  }

  List<Color> _paletteFor(BrandTheme brand) => [
        brand.primary,
        brand.secondary,
        ..._tailPalette,
      ];

  @override
  Widget build(BuildContext context) {
    final data = [
      for (final d in widget.data)
        if (d.percentage.isFinite && d.percentage > 0) d,
    ];
    final totalPct = data.fold(0.0, (s, d) => s + d.percentage);
    if (data.isEmpty || !totalPct.isFinite || totalPct <= 0) {
      return const ObsidianChartEmpty(
        icon: Icons.donut_large_rounded,
        message: 'Completa entrenos para ver tu distribución muscular.',
      );
    }

    final brand = BrandTheme.of(context);
    final palette = _paletteFor(brand);
    final swapDuration = ObsidianChartStyle.animationDuration(
      context,
      normal: const Duration(milliseconds: 220),
    );
    final legendDuration = ObsidianChartStyle.animationDuration(
      context,
      normal: const Duration(milliseconds: 180),
    );
    final textScale = ObsidianChartStyle.textScale(context);

    final active = _touchedIndex >= 0 && _touchedIndex < data.length
        ? data[_touchedIndex]
        : null;
    final activeColor = active != null
        ? palette[_touchedIndex % palette.length]
        : AppTheme.textSecondary;
    final activeTextColor = active != null
        ? ensureDarkSurfaceLegibility(
            activeColor,
            surface: AppTheme.card,
            minContrast: 4.5,
          )
        : AppTheme.textPrimary;

    Widget buildDonut() {
      return LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 180.0;
          final maxH = constraints.maxHeight.isFinite ? constraints.maxHeight : 180.0;
          final box = math.min(maxW, maxH);
          final maxOuter = math.max(8.0, (box / 2) - 2.0);
          final centerR = math.min(maxOuter * 0.44, 36.0);
          final maxSlice = math.max(4.0, maxOuter - centerR);
          final activeR = math.min(54.0, maxSlice);
          final baseR = math.max(
            4.0,
            math.min(44.0, activeR - math.min(6.0, activeR * 0.22)),
          );
          final centerBox = math.max(16.0, math.min(centerR * 1.72, 68.0));

          return Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  pieTouchData: PieTouchData(
                    touchCallback: (event, response) {
                      if (!event.isInterestedForInteractions ||
                          response == null ||
                          response.touchedSection == null) {
                        if (_touchedIndex != -1) {
                          setState(() => _touchedIndex = -1);
                        }
                        return;
                      }
                      final idx = response.touchedSection!.touchedSectionIndex;
                      if (idx != _touchedIndex) {
                        if (idx >= 0 && idx < data.length) {
                          AppTheme.tap();
                        }
                        setState(() => _touchedIndex = idx);
                      }
                    },
                  ),
                  sectionsSpace: 2.5,
                  centerSpaceRadius: centerR,
                  sections: List.generate(data.length, (i) {
                    final isTouched = i == _touchedIndex;
                    final color = palette[i % palette.length];
                    final pct = data[i].percentage;
                    final fg = pickOnColor(color);
                    return PieChartSectionData(
                      value: pct,
                      color: color,
                      title: pct >= 7 || isTouched ? '${pct.toStringAsFixed(0)}%' : '',
                      titleStyle: TextStyle(
                        fontSize: isTouched ? 12 : 10,
                        fontWeight: FontWeight.w800,
                        color: fg,
                      ),
                      radius: isTouched ? activeR : baseR,
                      borderSide: isTouched
                          ? const BorderSide(color: Colors.white, width: 2)
                          : BorderSide(
                              color: AppTheme.card.withValues(alpha: 0.6),
                              width: 1,
                            ),
                    );
                  }),
                ),
                swapAnimationDuration: swapDuration,
                swapAnimationCurve: ObsidianChartStyle.animationCurve,
              ),
              IgnorePointer(
                child: SizedBox(
                  width: centerBox,
                  height: centerBox,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          active != null
                              ? '${active.percentage.toStringAsFixed(0)}%'
                              : '${data.length}',
                          style: AppTheme.display(
                            18,
                            color: activeTextColor,
                          ).copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          maxLines: 1,
                        ),
                        Text(
                          active != null ? muscleName(active.muscleGroup) : 'GRUPOS',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textSecondary,
                          ),
                          maxLines: 1,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    }

    Widget buildLegendItem(int i, {required bool compactChip}) {
      final isSelected = i == _touchedIndex;
      final color = palette[i % palette.length];
      final legibleColor = ensureDarkSurfaceLegibility(
        color,
        surface: AppTheme.card,
        minContrast: 4.5,
      );
      final label = muscleName(data[i].muscleGroup);
      final pctText = '${data[i].percentage.toStringAsFixed(0)}%';

      final item = Pressable(
        onTap: () => setState(() => _touchedIndex = isSelected ? -1 : i),
        borderRadius: BorderRadius.circular(8),
        pressedScale: 0.97,
        semanticLabel: '$label $pctText',
        child: AnimatedContainer(
          duration: legendDuration,
          curve: Curves.easeOut,
          padding: EdgeInsets.symmetric(
            horizontal: compactChip ? 8 : 6,
            vertical: compactChip ? 4 : 3,
          ),
          decoration: BoxDecoration(
            color: isSelected
                ? color.withValues(alpha: 0.18)
                : (compactChip
                    ? AppTheme.surface.withValues(alpha: 0.72)
                    : Colors.transparent),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected
                  ? color.withValues(alpha: 0.65)
                  : (compactChip
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.transparent),
            ),
          ),
          child: Row(
            mainAxisSize: compactChip ? MainAxisSize.min : MainAxisSize.max,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                  boxShadow: isSelected
                      ? [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 6)]
                      : null,
                ),
              ),
              const SizedBox(width: 6),
              if (compactChip)
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected ? AppTheme.textPrimary : AppTheme.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                )
              else
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected ? AppTheme.textPrimary : AppTheme.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
              const SizedBox(width: 4),
              Text(
                pctText,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: isSelected ? legibleColor : AppTheme.textMutedAccessible,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      );

      if (compactChip) return item;
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: item,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final stackVertically = constraints.maxWidth < 340 || textScale >= 1.3;
        if (stackVertically) {
          final legendWrap = SingleChildScrollView(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: List.generate(
                data.length,
                (i) => buildLegendItem(i, compactChip: true),
              ),
            ),
          );

          if (constraints.maxHeight.isFinite) {
            return Column(
              key: const Key('muscle_dist_stacked'),
              children: [
                Expanded(flex: 6, child: buildDonut()),
                const SizedBox(height: 8),
                Expanded(flex: 4, child: legendWrap),
              ],
            );
          }

          return Column(
            key: const Key('muscle_dist_stacked'),
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 168, child: buildDonut()),
              const SizedBox(height: 12),
              legendWrap,
            ],
          );
        }

        return Row(
          key: const Key('muscle_dist_row'),
          children: [
            Expanded(flex: 6, child: buildDonut()),
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: List.generate(
                    data.length,
                    (i) => buildLegendItem(i, compactChip: false),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
