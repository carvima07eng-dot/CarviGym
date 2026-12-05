import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../config/theme.dart';
import '../models/ranking.dart';
import 'ui/pressable.dart';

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

class SymmetryRadar extends StatefulWidget {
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
  State<SymmetryRadar> createState() => _SymmetryRadarState();
}

class _SymmetryRadarState extends State<SymmetryRadar> {
  int _selectedZone = -1;

  void _selectZone(int next) {
    if (next == _selectedZone) return;
    if (next >= 0 && next < _zones.length) {
      AppTheme.tap();
    }
    setState(() => _selectedZone = next);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final safeSize = widget.size.isFinite ? math.max(80.0, widget.size) : 220.0;
    final values = _zoneValues(widget.ranks);
    final compareValues =
        widget.compareRanks != null ? _zoneValues(widget.compareRanks!) : null;

    var top = values.fold(0.0, math.max);
    if (compareValues != null) {
      top = math.max(top, compareValues.fold(0.0, math.max));
    }

    // Empty-state guard: never render a collapsed zero polygon when all zones are 0.
    if (!top.isFinite || top <= 0) {
      return Container(
        key: const Key('symmetry_radar_empty'),
        constraints: BoxConstraints(minHeight: math.min(safeSize, 170)),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.surface,
                border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              ),
              child: Icon(
                Icons.radar_rounded,
                size: 24,
                color: brand.primaryText,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Entrena distintos grupos para ver tu simetría muscular.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ],
        ),
      );
    }

    final normalized = values.map((v) => (v / top) * 100.0).toList();
    final compareNormalized =
        compareValues?.map((v) => (v / top) * 100.0).toList();

    // Extra vertical clearance keeps top/bottom titles unclipped at 1.25x+ text scale.
    final textScale = (MediaQuery.textScalerOf(context).scale(11) / 11.0).clamp(1.0, 2.0);
    final verticalPad = (14.0 * textScale).clamp(14.0, 28.0);
    final extraHeight = ((textScale - 1.0).clamp(0.0, 0.6)) * 24.0;
    final hasSelection = _selectedZone >= 0 && _selectedZone < _zones.length;

    final chart = Padding(
      padding: EdgeInsets.symmetric(vertical: verticalPad, horizontal: 12),
      child: SizedBox(
        height: safeSize + extraHeight,
        child: RadarChart(
          RadarChartData(
            radarShape: RadarShape.polygon,
            tickCount: 3,
            ticksTextStyle:
                const TextStyle(color: Colors.transparent, fontSize: 1),
            radarBorderData: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
            gridBorderData: BorderSide(
              color: Colors.white.withValues(alpha: 0.08),
              width: 1,
            ),
            tickBorderData: BorderSide(
              color: Colors.white.withValues(alpha: 0.08),
              width: 1,
            ),
            titlePositionPercentageOffset: 0.15,
            titleTextStyle: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
            getTitle: (i, _) => RadarChartTitle(text: _zones[i].label),
            radarTouchData: RadarTouchData(
              enabled: true,
              touchSpotThreshold: 24,
              touchCallback: (event, response) {
                final touched = response?.touchedSpot;
                if (event is FlPointerExitEvent) {
                  _selectZone(-1);
                  return;
                }
                if (event is FlTapUpEvent) {
                  if (touched == null) {
                    _selectZone(-1);
                    return;
                  }
                  final idx = touched.touchedRadarEntryIndex;
                  if (idx >= 0 && idx < _zones.length) {
                    _selectZone(idx == _selectedZone ? -1 : idx);
                  }
                  return;
                }
                if (event is FlPanUpdateEvent ||
                    event is FlLongPressMoveUpdate ||
                    event is FlPointerHoverEvent) {
                  if (touched == null) return;
                  final idx = touched.touchedRadarEntryIndex;
                  if (idx >= 0 && idx < _zones.length) {
                    _selectZone(idx);
                  }
                }
              },
            ),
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
                  entryRadius: 3.2,
                ),
              RadarDataSet(
                dataEntries: [
                  for (final v in normalized) RadarEntry(value: math.max(v, 4)),
                ],
                fillColor: brand.primary.withValues(alpha: 0.28),
                borderColor: brand.secondary,
                borderWidth: 2.5,
                entryRadius: 3.4,
              ),
            ],
          ),
          swapAnimationDuration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 520),
          swapAnimationCurve: Curves.easeOutCubic,
        ),
      ),
    );

    final readoutPill = hasSelection
        ? Pressable(
            key: const Key('symmetry_radar_readout_pill'),
            onTap: () => _selectZone(-1),
            borderRadius: BorderRadius.circular(999),
            semanticLabel: 'Cerrar detalle de ${_zones[_selectedZone].label}',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.cardHigh,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: brand.secondary.withValues(alpha: 0.50),
                ),
                boxShadow: [
                  BoxShadow(
                    color: brand.primary.withValues(alpha: 0.18),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: brand.secondary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Text(
                    _zones[_selectedZone].label,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  Text(
                    '${values[_selectedZone].round()} pts (${normalized[_selectedZone].round()}%)',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: brand.primaryText,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (compareValues != null)
                    Text(
                      '· vs ${compareValues[_selectedZone].round()} pts',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.hot,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
          )
        : Text(
            'Toca una zona del radar para inspeccionarla',
            key: const Key('symmetry_radar_hint'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11,
              color: AppTheme.textMutedAccessible,
            ),
          );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        chart,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: AnimatedSwitcher(
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 180),
            child: readoutPill,
          ),
        ),
        if (compareNormalized != null) ...[
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 16,
            runSpacing: 6,
            children: [
              _legendDot(brand.secondary, widget.primaryLabel),
              _legendDot(AppTheme.hot, widget.compareLabel),
            ],
          ),
        ],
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
