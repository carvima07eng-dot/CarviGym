import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../models/stats.dart';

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

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final maxVolume = data.fold(0.0, (m, d) => d.totalVolume > m ? d.totalVolume : m);
    if (data.isEmpty || maxVolume <= 0) {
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
                child: const Icon(Icons.bar_chart_rounded, size: 22, color: AppTheme.textMuted),
              ),
              const SizedBox(height: 10),
              const Text(
                'Registra entrenamientos para ver tu volumen semanal.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
              ),
            ],
          ),
        ),
      );
    }

    final brand = BrandTheme.of(context);
    final ceiling = maxVolume * 1.18;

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
            if (idx != _touchedIndex) setState(() => _touchedIndex = idx);
          },
          touchTooltipData: BarTouchTooltipData(
            tooltipBgColor: AppTheme.cardHigh,
            tooltipRoundedRadius: 12,
            tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            tooltipBorder: BorderSide(color: brand.secondary.withValues(alpha: 0.5)),
            fitInsideHorizontally: true,
            fitInsideVertically: true,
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
              reservedSize: 24,
              getTitlesWidget: (v, _) {
                final i = v.toInt();
                if (i < 0 || i >= data.length) return const SizedBox.shrink();
                final isLast = i == data.length - 1;
                final show = data.length <= 5 || i % 3 == 0 || (isLast && i % 3 != 1);
                if (!show) return const SizedBox.shrink();
                final isTouched = i == _touchedIndex;
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    data[i].weekLabel.split(' - ').first,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: isTouched ? FontWeight.w700 : FontWeight.w500,
                      color: isTouched ? brand.secondary : AppTheme.textSecondary,
                    ),
                  ),
                );
              },
            ),
          ),
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: ceiling / 3,
          getDrawingHorizontalLine: (_) => FlLine(
            color: AppTheme.border.withValues(alpha: 0.45),
            strokeWidth: 1,
            dashArray: const [4, 4],
          ),
        ),
        barGroups: List.generate(data.length, (i) {
          final isTouched = i == _touchedIndex;
          final baseWidth = data.length > 10 ? 10.0 : 14.0;
          return BarChartGroupData(
            x: i,
            barRods: [
              BarChartRodData(
                toY: data[i].totalVolume,
                gradient: LinearGradient(
                  colors: isTouched
                      ? [brand.secondary, AppTheme.success]
                      : [brand.primary, brand.secondary],
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                ),
                width: isTouched ? baseWidth + 3.0 : baseWidth,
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
      swapAnimationDuration: const Duration(milliseconds: 240),
      swapAnimationCurve: Curves.easeOutCubic,
    );
  }
}
