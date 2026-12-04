import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/stats.dart';

class MuscleDistributionChart extends StatefulWidget {
  final List<MuscleDistribution> data;
  const MuscleDistributionChart({super.key, required this.data});

  @override
  State<MuscleDistributionChart> createState() => _MuscleDistributionChartState();
}

class _MuscleDistributionChartState extends State<MuscleDistributionChart> {
  static const List<Color> _palette = [
    Color(0xFF7C5CFF), // Electric Violet
    Color(0xFF00D9FF), // Cyber Cyan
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

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final totalPct = data.fold(0.0, (s, d) => s + d.percentage);
    if (data.isEmpty || totalPct <= 0) {
      return const _ChartEmptyState(
        icon: Icons.donut_large_rounded,
        message: 'Completa entrenos para ver tu distribución muscular.',
      );
    }

    final active = _touchedIndex >= 0 && _touchedIndex < data.length
        ? data[_touchedIndex]
        : null;
    final activeColor = active != null
        ? _palette[_touchedIndex % _palette.length]
        : AppTheme.textSecondary;

    return Row(
      children: [
        Expanded(
          flex: 6,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final box = math.min(constraints.maxWidth, constraints.maxHeight);
              final maxOuter = math.max(40.0, (box / 2) - 4.0);
              final centerR = (maxOuter * 0.40).clamp(22.0, 36.0);
              final maxSlice = math.max(18.0, maxOuter - centerR);
              final activeR = math.min(56.0, maxSlice);
              final baseR = math.max(16.0, math.min(46.0, activeR - 8.0));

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
                            setState(() => _touchedIndex = idx);
                          }
                        },
                      ),
                      sectionsSpace: 2.5,
                      centerSpaceRadius: centerR,
                      sections: List.generate(data.length, (i) {
                        final isTouched = i == _touchedIndex;
                        final color = _palette[i % _palette.length];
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
                              : BorderSide(color: AppTheme.card.withValues(alpha: 0.6), width: 1),
                        );
                      }),
                    ),
                    swapAnimationDuration: const Duration(milliseconds: 220),
                    swapAnimationCurve: Curves.easeOutCubic,
                  ),
                  IgnorePointer(
                    child: SizedBox(
                      width: (centerR * 1.75).clamp(40.0, 68.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              active != null
                                  ? '${active.percentage.toStringAsFixed(0)}%'
                                  : '${data.length}',
                              style: AppTheme.display(
                                18,
                                color: active != null ? activeColor : AppTheme.textPrimary,
                              ),
                              maxLines: 1,
                            ),
                          ),
                          Text(
                            active != null ? muscleName(active.muscleGroup) : 'GRUPOS',
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 5,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: List.generate(data.length, (i) {
                final isSelected = i == _touchedIndex;
                final color = _palette[i % _palette.length];
                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    AppTheme.tap();
                    setState(() => _touchedIndex = isSelected ? -1 : i);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: isSelected ? color.withValues(alpha: 0.16) : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected ? color.withValues(alpha: 0.6) : Colors.transparent,
                      ),
                    ),
                    child: Row(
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
                        Expanded(
                          child: Text(
                            muscleName(data[i].muscleGroup),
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
                          '${data[i].percentage.toStringAsFixed(0)}%',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: isSelected ? color : AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ],
    );
  }
}

class _ChartEmptyState extends StatelessWidget {
  final IconData icon;
  final String message;

  const _ChartEmptyState({required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppTheme.surface,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.border),
              ),
              child: Icon(icon, size: 22, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
            ),
          ],
        ),
      ),
    );
  }
}
