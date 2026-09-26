import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../config/theme.dart';
import '../models/ranking.dart';

class _Zone {
  final String label;
  final List<String> muscles;
  const _Zone(this.label, this.muscles);
}

const _zones = [
  _Zone('Pecho', ['CHEST']),
  _Zone('Espalda', ['BACK', 'LATS', 'TRAPS']),
  _Zone('Hombros', ['SHOULDERS']),
  _Zone('Brazos', ['BICEPS', 'TRICEPS', 'FOREARMS']),
  _Zone('Core', ['ABS', 'CORE']),
  _Zone('Piernas', ['QUADRICEPS', 'HAMSTRINGS', 'GLUTES', 'CALVES']),
];

List<double> _zoneValues(List<UserRank> ranks) {
  final byMuscle = {for (final r in ranks) r.muscleGroup: r.rankPoints.toDouble()};
  return [
    for (final z in _zones) z.muscles.map((m) => byMuscle[m] ?? 0).fold(0.0, math.max),
  ];
}

/// 0-100: how evenly developed the six zones are (average relative to the strongest zone).
int symmetryScore(List<UserRank> ranks) {
  final values = _zoneValues(ranks);
  final top = values.fold(0.0, math.max);
  if (top == 0) return 0;
  return (values.map((v) => v / top).reduce((a, b) => a + b) / values.length * 100).round();
}

String weakestZone(List<UserRank> ranks) {
  final values = _zoneValues(ranks);
  var idx = 0;
  for (var i = 1; i < values.length; i++) {
    if (values[i] < values[idx]) idx = i;
  }
  return _zones[idx].label;
}

class SymmetryRadar extends StatelessWidget {
  final List<UserRank> ranks;
  final double size;
  const SymmetryRadar({super.key, required this.ranks, this.size = 220});

  @override
  Widget build(BuildContext context) {
    final values = _zoneValues(ranks);
    final top = values.fold(0.0, math.max);
    final normalized = values.map((v) => top == 0 ? 0.0 : v / top * 100).toList();
    return SizedBox(height: size, child: RadarChart(
      RadarChartData(
        radarShape: RadarShape.polygon,
        tickCount: 3,
        ticksTextStyle: const TextStyle(color: Colors.transparent, fontSize: 1),
        radarBorderData: const BorderSide(color: AppTheme.border),
        gridBorderData: const BorderSide(color: AppTheme.border, width: 1),
        tickBorderData: const BorderSide(color: AppTheme.border, width: 1),
        titlePositionPercentageOffset: 0.12,
        titleTextStyle: const TextStyle(color: AppTheme.textSecondary, fontSize: 11,
          fontWeight: FontWeight.w600),
        getTitle: (i, _) => RadarChartTitle(text: _zones[i].label),
        dataSets: [
          // Invisible 100% set keeps the scale fixed.
          RadarDataSet(
            dataEntries: List.filled(_zones.length, const RadarEntry(value: 100)),
            fillColor: Colors.transparent, borderColor: Colors.transparent, entryRadius: 0),
          RadarDataSet(
            dataEntries: [for (final v in normalized) RadarEntry(value: math.max(v, 4))],
            fillColor: AppTheme.primary.withValues(alpha: 0.28),
            borderColor: AppTheme.accent, borderWidth: 2.5, entryRadius: 3),
        ],
      ),
      swapAnimationDuration: const Duration(milliseconds: 700),
      swapAnimationCurve: Curves.easeOutCubic,
    ));
  }
}
