import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../models/stats.dart';

class MuscleDistributionChart extends StatelessWidget {
  final List<MuscleDistribution> data;
  const MuscleDistributionChart({super.key, required this.data});

  static const _colors = [
    AppTheme.primary, AppTheme.accent, AppTheme.success,
    AppTheme.warning, AppTheme.error, Colors.purple,
    Colors.teal, Colors.orange, Colors.pink, Colors.indigo,
    Colors.lime, Colors.brown, Colors.cyan, Colors.deepOrange,
  ];

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) return const Center(child: Text('Sin datos'));
    return Row(children: [
      Expanded(
        child: PieChart(PieChartData(
          sectionsSpace: 2,
          centerSpaceRadius: 30,
          sections: List.generate(data.length, (i) => PieChartSectionData(
            value: data[i].percentage,
            color: _colors[i % _colors.length],
            title: '${data[i].percentage.toStringAsFixed(0)}%',
            titleStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
            radius: 50,
          )),
        )),
      ),
      const SizedBox(width: 16),
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List.generate(data.length > 6 ? 6 : data.length, (i) =>
          Padding(padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [
              Container(width: 12, height: 12, color: _colors[i % _colors.length]),
              const SizedBox(width: 6),
              Text(muscleName(data[i].muscleGroup), style: const TextStyle(fontSize: 11)),
            ]),
          ),
        ),
      ),
    ]);
  }
}
