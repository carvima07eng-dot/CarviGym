import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../models/stats.dart';

class VolumeChart extends StatelessWidget {
  final List<VolumeData> data;
  const VolumeChart({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final maxVolume = data.fold(0.0, (m, d) => d.totalVolume > m ? d.totalVolume : m);
    if (maxVolume == 0) return const Center(child: Text('Sin datos'));
    return BarChart(BarChartData(
      alignment: BarChartAlignment.spaceAround,
      maxY: maxVolume * 1.2,
      barTouchData: BarTouchData(
        touchTooltipData: BarTouchTooltipData(
          getTooltipItem: (g, gi, r, ri) => BarTooltipItem(
            '${r.toY.toStringAsFixed(0)} kg', const TextStyle(color: Colors.white)),
        ),
      ),
      titlesData: FlTitlesData(
        show: true,
        bottomTitles: AxisTitles(sideTitles: SideTitles(
          showTitles: true, getTitlesWidget: (v, _) {
            final i = v.toInt();
            if (i < 0 || i >= data.length) return const SizedBox.shrink();
            // Label every third week (and the latest) so dates don't overlap on phones
            if (i % 3 != 0 && i != data.length - 1) return const SizedBox.shrink();
            return Text(data[i].weekLabel.split(' - ').first,
              style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary));
          },
        )),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      ),
      borderData: FlBorderData(show: false),
      gridData: const FlGridData(show: false),
      barGroups: List.generate(data.length, (i) => BarChartGroupData(
        x: i,
        barRods: [BarChartRodData(
          toY: data[i].totalVolume,
          gradient: const LinearGradient(colors: [AppTheme.primary, AppTheme.accent],
            begin: Alignment.bottomCenter, end: Alignment.topCenter),
          width: 14, borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          backDrawRodData: BackgroundBarChartRodData(show: true, toY: maxVolume * 1.2,
            color: AppTheme.surface),
        )],
      )),
    ));
  }
}
