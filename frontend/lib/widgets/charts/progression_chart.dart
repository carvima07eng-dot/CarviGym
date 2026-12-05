import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../models/stats.dart';
import 'chart_style.dart';

class ProgressionChart extends StatefulWidget {
  final List<ProgressionData> data;
  const ProgressionChart({super.key, required this.data});

  @override
  State<ProgressionChart> createState() => _ProgressionChartState();
}

class _ProgressionChartState extends State<ProgressionChart> {
  static const _shortMonthsEs = [
    'ene', 'feb', 'mar', 'abr', 'may', 'jun',
    'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
  ];

  int _lastScrubIndex = -1;

  @override
  void didUpdateWidget(covariant ProgressionChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_lastScrubIndex >= widget.data.length) {
      _lastScrubIndex = -1;
    }
  }

  static String _formatShortDate(String raw) {
    final dt = DateTime.tryParse(raw);
    if (dt == null) return '';
    return '${dt.day} ${_shortMonthsEs[dt.month - 1]}';
  }

  static double _niceYInterval(double span) {
    if (!span.isFinite || span <= 0) return 5.0;
    final raw = span / 3.5;
    if (raw <= 1.0) return 1.0;
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final norm = raw / mag;
    final step = norm <= 1.0
        ? 1.0
        : norm <= 2.0
            ? 2.0
            : norm <= 2.5
                ? 2.5
                : norm <= 5.0
                    ? 5.0
                    : 10.0;
    return math.max(1.0, (step * mag).roundToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final data = [
      for (final d in widget.data)
        if (d.estimated1RM.isFinite && d.estimated1RM >= 0) d,
    ];
    if (data.isEmpty) {
      return const ObsidianChartEmpty(
        icon: Icons.show_chart_rounded,
        message: 'Registra series de este ejercicio para ver tu curva de 1RM.',
      );
    }

    final brand = BrandTheme.of(context);
    final values = data.map((d) => d.estimated1RM);
    final minVal = values.reduce(math.min);
    final maxVal = values.reduce(math.max);
    final spread = maxVal - minVal;
    final bottomPad = spread < 5 ? 5.0 : spread * 0.18;
    // Extra top headroom ensures the PR line label stays unclipped even at 1.5x text scale.
    final topPad = spread < 5 ? 6.0 : math.max(bottomPad, spread * 0.24);
    final minY = math.max(0.0, (minVal - bottomPad).floorToDouble());
    final maxY = (maxVal + topPad).ceilToDouble();
    final safeMaxY = maxY <= minY ? minY + 10.0 : maxY;
    final yInterval = _niceYInterval(safeMaxY - minY);
    final bottomReserved = ObsidianChartStyle.scaledReservedSize(context, 24, min: 22, max: 40);
    final leftReserved = ObsidianChartStyle.scaledReservedSize(context, 42, min: 36, max: 60);

    return LineChart(
      LineChartData(
        minX: data.length == 1 ? -0.5 : 0.0,
        maxX: data.length == 1 ? 0.5 : (data.length - 1).toDouble(),
        minY: minY,
        maxY: safeMaxY,
        extraLinesData: data.length >= 2 && maxVal > 0
            ? ExtraLinesData(
                horizontalLines: [
                  HorizontalLine(
                    y: maxVal,
                    color: AppTheme.warning.withValues(alpha: 0.50),
                    strokeWidth: 1.1,
                    dashArray: const [5, 4],
                    label: HorizontalLineLabel(
                      show: true,
                      alignment: Alignment.topRight,
                      padding: const EdgeInsets.only(right: 4, bottom: 2),
                      style: const TextStyle(
                        fontFamily: AppTheme.fontBody,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.warning,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      labelResolver: (_) => 'PR ${maxVal.toStringAsFixed(1)} kg',
                    ),
                  ),
                ],
              )
            : const ExtraLinesData(),
        lineBarsData: [
          LineChartBarData(
            spots: List.generate(
              data.length,
              (i) => FlSpot(i.toDouble(), data[i].estimated1RM),
            ),
            isCurved: data.length > 2,
            preventCurveOverShooting: true,
            gradient: LinearGradient(
              colors: [brand.primary, brand.secondary],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            barWidth: 3.2,
            isStrokeCapRound: true,
            dotData: FlDotData(
              show: data.length <= 12,
              getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                radius: data.length <= 4 ? 4.5 : 3.2,
                color: brand.secondary,
                strokeWidth: 2,
                strokeColor: AppTheme.card,
              ),
            ),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                colors: [
                  brand.primary.withValues(alpha: 0.28),
                  brand.secondary.withValues(alpha: 0.08),
                  Colors.transparent,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        ],
        titlesData: FlTitlesData(
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: data.length >= 2,
              reservedSize: bottomReserved,
              interval: math.max(1, (data.length / 4).ceilToDouble()),
              getTitlesWidget: (v, _) {
                final i = v.round();
                if ((v - i).abs() > 0.01 || i < 0 || i >= data.length) {
                  return const SizedBox.shrink();
                }
                final label = _formatShortDate(data[i].date);
                if (label.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ObsidianChartStyle.axisLabelStyle(size: 10),
                  ),
                );
              },
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: leftReserved,
              interval: yInterval,
              getTitlesWidget: (v, meta) {
                if (!v.isFinite || v == meta.min || v == meta.max) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    '${v.round()}',
                    maxLines: 1,
                    textAlign: TextAlign.right,
                    style: ObsidianChartStyle.axisLabelStyle(
                      color: AppTheme.textSecondary,
                      size: 10,
                    ),
                  ),
                );
              },
            ),
          ),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: yInterval,
          getDrawingHorizontalLine: (_) => ObsidianChartStyle.gridLine(),
        ),
        lineTouchData: LineTouchData(
          handleBuiltInTouches: true,
          touchSpotThreshold: 24,
          touchCallback: (event, response) {
            if (!event.isInterestedForInteractions ||
                response == null ||
                response.lineBarSpots == null ||
                response.lineBarSpots!.isEmpty) {
              _lastScrubIndex = -1;
              return;
            }
            final idx = response.lineBarSpots!.first.spotIndex;
            if (idx != _lastScrubIndex) {
              _lastScrubIndex = idx;
              AppTheme.tap();
            }
          },
          getTouchedSpotIndicator: (barData, spotIndexes) => spotIndexes.map((_) {
            return TouchedSpotIndicatorData(
              FlLine(
                color: brand.secondary.withValues(alpha: 0.65),
                strokeWidth: 1.5,
                dashArray: const [4, 4],
              ),
              FlDotData(
                show: true,
                getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                  radius: 5.5,
                  color: Colors.white,
                  strokeWidth: 3.0,
                  strokeColor: brand.secondary,
                ),
              ),
            );
          }).toList(),
          touchTooltipData: ObsidianChartStyle.lineTooltip(
            brand,
            getTooltipItems: (spots) => spots.map((s) {
              final idx = s.x.round();
              final item = idx >= 0 && idx < data.length ? data[idx] : null;
              final dateLabel = item != null ? _formatShortDate(item.date) : '';
              final setLabel = item != null && item.weight > 0
                  ? '${item.weight == item.weight.roundToDouble() ? item.weight.toStringAsFixed(0) : item.weight.toStringAsFixed(1)} kg × ${item.reps}'
                  : '';
              return LineTooltipItem(
                '${s.y.toStringAsFixed(1)} kg 1RM',
                const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                children: [
                  if (setLabel.isNotEmpty || dateLabel.isNotEmpty)
                    TextSpan(
                      text:
                          '\n${[if (setLabel.isNotEmpty) setLabel, if (dateLabel.isNotEmpty) dateLabel].join(' · ')}',
                      style: TextStyle(
                        color: brand.secondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              );
            }).toList(),
          ),
        ),
      ),
      duration: ObsidianChartStyle.animationDuration(context),
      curve: ObsidianChartStyle.animationCurve,
    );
  }
}
