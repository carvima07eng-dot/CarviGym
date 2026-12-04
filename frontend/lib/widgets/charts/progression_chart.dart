import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../models/stats.dart';

class ProgressionChart extends StatelessWidget {
  final List<ProgressionData> data;
  const ProgressionChart({super.key, required this.data});

  static const _shortMonthsEs = [
    'ene', 'feb', 'mar', 'abr', 'may', 'jun',
    'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
  ];

  static String _formatShortDate(String raw) {
    final dt = DateTime.tryParse(raw);
    if (dt == null) return '';
    return '${dt.day} ${_shortMonthsEs[dt.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) {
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
                child: const Icon(Icons.show_chart_rounded, size: 22, color: AppTheme.textMuted),
              ),
              const SizedBox(height: 10),
              const Text(
                'Registra series de este ejercicio para ver tu curva de 1RM.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
              ),
            ],
          ),
        ),
      );
    }

    final brand = BrandTheme.of(context);
    final values = data.map((d) => d.estimated1RM);
    final minVal = values.reduce(math.min);
    final maxVal = values.reduce(math.max);
    final spread = maxVal - minVal;
    final pad = spread < 5 ? 5.0 : spread * 0.16;
    final minY = math.max(0.0, (minVal - pad).floorToDouble());
    final maxY = (maxVal + pad).ceilToDouble();

    return LineChart(
      LineChartData(
        minX: data.length == 1 ? -0.5 : 0.0,
        maxX: data.length == 1 ? 0.5 : (data.length - 1).toDouble(),
        minY: minY,
        maxY: maxY <= minY ? minY + 10 : maxY,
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
              reservedSize: 22,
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
                    style: const TextStyle(fontSize: 9.5, color: AppTheme.textMuted),
                  ),
                );
              },
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              getTitlesWidget: (v, meta) {
                if (v == meta.min || v == meta.max) return const SizedBox.shrink();
                return Text(
                  '${v.round()}',
                  style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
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
          getDrawingHorizontalLine: (_) => FlLine(
            color: AppTheme.border.withValues(alpha: 0.45),
            strokeWidth: 1,
            dashArray: const [4, 4],
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            tooltipBgColor: AppTheme.cardHigh,
            tooltipRoundedRadius: 12,
            tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            tooltipBorder: BorderSide(color: brand.secondary.withValues(alpha: 0.55)),
            fitInsideHorizontally: true,
            fitInsideVertically: true,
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
                ),
                children: [
                  if (setLabel.isNotEmpty || dateLabel.isNotEmpty)
                    TextSpan(
                      text: '\n${[if (setLabel.isNotEmpty) setLabel, if (dateLabel.isNotEmpty) dateLabel].join(' · ')}',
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
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }
}
