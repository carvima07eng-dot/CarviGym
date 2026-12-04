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

String _normalizeRadarMuscle(String raw) {
  final upper = raw.trim().toUpperCase().replaceAll(' ', '_');
  return switch (upper) {
    'QUADS' || 'QUAD' => 'QUADRICEPS',
    'LOWER_BACK' || 'LOWERBACK' || 'LUMBAR' => 'BACK',
    'HAMS' || 'ISQUIOS' => 'HAMSTRINGS',
    'PECS' || 'PECTORALS' => 'CHEST',
    'DELTS' || 'DELTOIDS' => 'SHOULDERS',
    'OBLIQUES' => 'CORE',
    'ABDOMINALS' => 'ABS',
    _ => upper,
  };
}

List<double> _zoneValues(List<UserRank> ranks) {
  final byMuscle = <String, double>{};
  for (final r in ranks) {
    final key = _normalizeRadarMuscle(r.muscleGroup);
    final pts = math.max(0.0, r.rankPoints.toDouble());
    final prev = byMuscle[key] ?? 0.0;
    if (pts > prev) byMuscle[key] = pts;
  }
  return [
    for (final z in _zones)
      z.muscles.map((m) => byMuscle[m] ?? 0.0).fold(0.0, math.max),
  ];
}

/// 0-100: how evenly developed the six zones are (average relative to the strongest zone).
int symmetryScore(List<UserRank> ranks) {
  final values = _zoneValues(ranks);
  final top = values.fold(0.0, math.max);
  if (top <= 0) return 0;
  return (values.map((v) => v / top).reduce((a, b) => a + b) /
          values.length *
          100)
      .round();
}

/// Returns the weakest zone label, or `'Sin datos'` when all six zones are 0.
String weakestZone(List<UserRank> ranks) {
  final values = _zoneValues(ranks);
  final top = values.fold(0.0, math.max);
  if (top <= 0) return 'Sin datos';
  var idx = 0;
  for (var i = 1; i < values.length; i++) {
    if (values[i] < values[idx]) idx = i;
  }
  return _zones[idx].label;
}

class SymmetryRadar extends StatelessWidget {
  final List<UserRank> ranks;

  /// Optional opponent ranks overlay rendered as a dual polygon in [AppTheme.hot].
  final List<UserRank>? compareRanks;
  final String primaryLabel;
  final String compareLabel;
  final double size;

  const SymmetryRadar({
    super.key,
    required this.ranks,
    this.compareRanks,
    this.primaryLabel = 'Tú',
    this.compareLabel = 'Rival',
    this.size = 220,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final values = _zoneValues(ranks);
    final compareValues =
        compareRanks != null ? _zoneValues(compareRanks!) : null;

    var top = values.fold(0.0, math.max);
    if (compareValues != null) {
      top = math.max(top, compareValues.fold(0.0, math.max));
    }

    final normalized =
        values.map((v) => top <= 0 ? 0.0 : (v / top) * 100.0).toList();
    final compareNormalized = compareValues
        ?.map((v) => top <= 0 ? 0.0 : (v / top) * 100.0)
        .toList();

    // Extra vertical clearance keeps top/bottom titles unclipped at 1.25x+ text scale.
    final textScale = MediaQuery.textScalerOf(context).scale(11) / 11.0;
    final verticalPad = (14.0 * textScale).clamp(14.0, 28.0);
    final extraHeight = ((textScale - 1.0).clamp(0.0, 0.6)) * 24.0;

    final chart = Padding(
      padding: EdgeInsets.symmetric(vertical: verticalPad, horizontal: 12),
      child: SizedBox(
        height: size + extraHeight,
        child: RadarChart(
          RadarChartData(
            radarShape: RadarShape.polygon,
            tickCount: 3,
            ticksTextStyle:
                const TextStyle(color: Colors.transparent, fontSize: 1),
            radarBorderData: const BorderSide(color: AppTheme.border),
            gridBorderData: const BorderSide(color: AppTheme.border, width: 1),
            tickBorderData: const BorderSide(color: AppTheme.border, width: 1),
            titlePositionPercentageOffset: 0.14,
            titleTextStyle: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
            getTitle: (i, _) => RadarChartTitle(text: _zones[i].label),
            dataSets: [
              // Invisible 100% set keeps the scale fixed.
              RadarDataSet(
                dataEntries:
                    List.filled(_zones.length, const RadarEntry(value: 100)),
                fillColor: Colors.transparent,
                borderColor: Colors.transparent,
                entryRadius: 0,
              ),
              if (compareNormalized != null)
                RadarDataSet(
                  dataEntries: [
                    for (final v in compareNormalized)
                      RadarEntry(value: math.max(v, 4)),
                  ],
                  fillColor: AppTheme.hot.withValues(alpha: 0.24),
                  borderColor: AppTheme.hot,
                  borderWidth: 2.2,
                  entryRadius: 3,
                ),
              RadarDataSet(
                dataEntries: [
                  for (final v in normalized) RadarEntry(value: math.max(v, 4)),
                ],
                fillColor: brand.primary.withValues(alpha: 0.28),
                borderColor: brand.secondary,
                borderWidth: 2.5,
                entryRadius: 3,
              ),
            ],
          ),
          swapAnimationDuration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 700),
          swapAnimationCurve: Curves.easeOutCubic,
        ),
      ),
    );

    if (compareNormalized == null) return chart;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        chart,
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 16,
          runSpacing: 6,
          children: [
            _legendDot(brand.secondary, primaryLabel),
            _legendDot(AppTheme.hot, compareLabel),
          ],
        ),
      ],
    );
  }

  Widget _legendDot(Color color, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      );
}
