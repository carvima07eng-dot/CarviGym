import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../models/stats.dart';
import 'chart_style.dart';

class VolumeChart extends StatefulWidget {
  final List<VolumeData> data;
  const VolumeChart({super.key, required this.data});

  @override
  State<VolumeChart> createState() => _VolumeChartState();
}

class _VolumeChartState extends State<VolumeChart> {
  int _touchedIndex = -1;

  @override
  void didUpdateWidget(covariant VolumeChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_touchedIndex >= widget.data.length) {
      _touchedIndex = -1;
    }
  }

  static String _formatVolume(double v) =>
      v >= 10000 ? '${(v / 1000).toStringAsFixed(1)} t' : '${v.toStringAsFixed(0)} kg';

  static double _safeVolume(double v) => v.isFinite && v > 0 ? v : 0.0;

  /// Picks a clean human-readable Y-axis tick interval producing 2–4 ticks (`0`, `5t`, `10t`).
  static double _niceInterval(double maxVal) {
    if (!maxVal.isFinite || maxVal <= 0) return 1000.0;
    final raw = maxVal / 2.4;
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
    return math.max(1.0, step * mag);
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final volumes = [for (final d in data) _safeVolume(d.totalVolume)];
    final maxVolume = volumes.fold(0.0, (m, v) => v > m ? v : m);
    if (data.isEmpty || !maxVolume.isFinite || maxVolume <= 0) {
      return const ObsidianChartEmpty(
        icon: Icons.bar_chart_rounded,
        message: 'Registra entrenamientos para ver tu volumen semanal.',
      );
    }

    final brand = BrandTheme.of(context);
    final yInterval = _niceInterval(maxVolume);
    final ceiling = math.max(maxVolume * 1.15, (maxVolume / yInterval).ceil() * yInterval);
    final leftReserved = ObsidianChartStyle.scaledReservedSize(context, 34, min: 30, max: 52);
    final bottomReserved = ObsidianChartStyle.scaledReservedSize(context, 24, min: 22, max: 40);

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableW = constraints.maxWidth.isFinite ? constraints.maxWidth : 300.0;
        final plotW = math.max(80.0, availableW - leftReserved - 8.0);
        final slotW = plotW / math.max(1, data.length);
        final maxBase = math.max(2.0, math.min(22.0, slotW * 0.65));
        final minBase = math.min(6.0, maxBase);
        final baseWidth = (slotW * 0.52).clamp(minBase, maxBase);
        final touchedWidth = math.max(
          baseWidth,
          math.min(slotW * 0.80, baseWidth + 3.0),
        );

        return BarChart(
          BarChartData(
            alignment: BarChartAlignment.spaceAround,
            maxY: ceiling,
            barTouchData: BarTouchData(
              enabled: true,
              touchCallback: (event, response) {
                if (!event.isInterestedForInteractions ||
                    response == null ||
                    response.spot == null) {
                  if (_touchedIndex != -1) setState(() => _touchedIndex = -1);
                  return;
                }
                final idx = response.spot!.touchedBarGroupIndex;
                if (idx != _touchedIndex) {
                  AppTheme.tap();
                  setState(() => _touchedIndex = idx);
                }
              },
              touchTooltipData: ObsidianChartStyle.barTooltip(
                brand,
                getTooltipItem: (group, groupIndex, rod, rodIndex) {
                  final label = groupIndex >= 0 && groupIndex < data.length
                      ? data[groupIndex].weekLabel.split(' - ').first
                      : '';
                  return BarTooltipItem(
                    '${_formatVolume(rod.toY)}\n',
                    const TextStyle(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                    children: [
                      TextSpan(
                        text: label,
                        style: TextStyle(
                          color: brand.secondary,
                          fontWeight: FontWeight.w600,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            titlesData: FlTitlesData(
              show: true,
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: bottomReserved,
                  getTitlesWidget: (v, _) {
                    final i = v.toInt();
                    if (i < 0 || i >= data.length) return const SizedBox.shrink();
                    final isLast = i == data.length - 1;
                    final show =
                        data.length <= 5 || i % 3 == 0 || (isLast && i % 3 != 1);
                    if (!show) return const SizedBox.shrink();
                    final isTouched = i == _touchedIndex;
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        data[i].weekLabel.split(' - ').first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ObsidianChartStyle.axisLabelStyle(
                          size: 10,
                          weight: isTouched ? FontWeight.w700 : FontWeight.w500,
                          color: isTouched ? brand.secondary : AppTheme.textSecondary,
                        ),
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
                    if (v > ceiling - yInterval * 0.15 && v != 0) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(
                        ObsidianChartStyle.compactVolumeTick(v),
                        maxLines: 1,
                        textAlign: TextAlign.right,
                        style: ObsidianChartStyle.axisLabelStyle(size: 10),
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
            barGroups: List.generate(data.length, (i) {
              final isTouched = i == _touchedIndex;
              return BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: volumes[i],
                    gradient: LinearGradient(
                      colors: isTouched
                          ? [brand.secondary, AppTheme.success]
                          : [brand.primary, brand.secondary],
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                    ),
                    width: isTouched ? touchedWidth : baseWidth,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
                    backDrawRodData: BackgroundBarChartRodData(
                      show: true,
                      toY: ceiling,
                      color: AppTheme.surface.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              );
            }),
          ),
          swapAnimationDuration: ObsidianChartStyle.animationDuration(context),
          swapAnimationCurve: ObsidianChartStyle.animationCurve,
        );
      },
    );
  }
}
