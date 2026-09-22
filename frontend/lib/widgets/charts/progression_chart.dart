import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../models/stats.dart';

class ProgressionChart extends StatelessWidget {
  final List<ProgressionData> data;
  const ProgressionChart({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) return const Center(child: Text('Sin datos'));
    return LineChart(LineChartData(
      lineBarsData: [LineChartBarData(
        spots: List.generate(data.length, (i) =>
          FlSpot(i.toDouble(), data[i].estimated1RM)),
        isCurved: true, color: AppTheme.primary,
        barWidth: 3, dotData: const FlDotData(show: false),
        belowBarData: BarAreaData(show: true,
          color: AppTheme.primary.withValues(alpha: 0.1)),
      )],
      titlesData: FlTitlesData(
        bottomTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 40,
          getTitlesWidget: (v, _) => Text('${v.toInt()}', style: const TextStyle(fontSize: 10)))),
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      ),
      borderData: FlBorderData(show: false),
      gridData: FlGridData(
        show: true, drawVerticalLine: false,
        getDrawingHorizontalLine: (_) => FlLine(color: AppTheme.surface, strokeWidth: 1),
      ),
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          getTooltipItems: (spots) => spots.map((s) => LineTooltipItem(
            '${s.y.toStringAsFixed(1)} kg', const TextStyle(color: Colors.white),
          )).toList(),
        ),
      ),
    ));
  }
}
