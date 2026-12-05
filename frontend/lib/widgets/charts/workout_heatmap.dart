import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../ui/animated_counter.dart';
import '../ui/app_card.dart';

/// Pure-UI day datum for [WorkoutHeatmapCard] (zero dependency on API/Wave 4 models).
class HeatmapDayItem {
  final DateTime date;
  final int workoutCount;
  final double volumeKg;
  final int totalSets;

  /// Optional explicit intensity `0..4`. When `null`, calculated automatically
  /// from [workoutCount], [volumeKg], and [totalSets].
  final int? intensity;

  const HeatmapDayItem({
    required this.date,
    this.workoutCount = 0,
    this.volumeKg = 0.0,
    this.totalSets = 0,
    this.intensity,
  });

  /// Canonical local calendar key (`YYYY-MM-DD`).
  String get dateKey => formatHeatmapDateKey(date);
}

/// Formats a [DateTime] into a canonical `YYYY-MM-DD` map key.
String formatHeatmapDateKey(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// 16-week GitHub/Strava-style training consistency heatmap card.
///
/// Features Spanish weekday labels (`L`, `M`, `X`, `J`, `V`, `S`, `D`),
/// 5 brand-tinted intensity glow levels, month headers, tap-on-any-day floating
/// detail pill, and responsive layout from 360px phone @ 1.25x to 1440px Desktop.
class WorkoutHeatmapCard extends StatefulWidget {
  final List<HeatmapDayItem> days;
  final int totalWorkouts;
  final int activeDays;
  final int longestStreak;
  final double totalVolumeKg;
  final int weeks;
  final DateTime? endDate;
  final String title;
  final String? subtitle;
  final ValueChanged<HeatmapDayItem>? onDaySelected;
  final VoidCallback? onSelectionCleared;

  const WorkoutHeatmapCard({
    super.key,
    required this.days,
    required this.totalWorkouts,
    required this.activeDays,
    required this.longestStreak,
    required this.totalVolumeKg,
    this.weeks = 16,
    this.endDate,
    this.title = 'Mapa de consistencia',
    this.subtitle,
    this.onDaySelected,
    this.onSelectionCleared,
  });

  @override
  State<WorkoutHeatmapCard> createState() => _WorkoutHeatmapCardState();
}

class _WorkoutHeatmapCardState extends State<WorkoutHeatmapCard> {
  static const List<String> _weekdayLabels = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
  static const List<String> _monthShortEs = [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sep',
    'oct',
    'nov',
    'dic',
  ];

  final ScrollController _scrollController = ScrollController();
  String? _selectedKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  static DateTime _dayOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  /// Pure calendar-day arithmetic immune to DST 23h/25h transitions.
  static DateTime _addDays(DateTime date, int days) =>
      DateTime(date.year, date.month, date.day + days);

  static String formatVolume(double kg) {
    if (!kg.isFinite || kg <= 0) return '0 kg';
    if (kg >= 999.5) {
      final tons = kg / 1000.0;
      return '${tons.toStringAsFixed(tons >= 100 ? 0 : 1)}t';
    }
    return '${kg.round()} kg';
  }

  static String formatDetailText(HeatmapDayItem item) {
    final dayLabel = '${item.date.day} ${_monthShortEs[item.date.month - 1]}';
    if (item.workoutCount <= 0) {
      return '$dayLabel · Día de descanso';
    }
    final wLabel = item.workoutCount == 1
        ? '1 entreno'
        : '${item.workoutCount} entrenos';
    final parts = <String>[dayLabel, wLabel];
    if (item.volumeKg > 0) {
      parts.add(formatVolume(item.volumeKg));
    }
    if (item.totalSets > 0) {
      parts.add(
        item.totalSets == 1 ? '1 serie' : '${item.totalSets} series',
      );
    }
    return parts.join(' · ');
  }

  Map<String, HeatmapDayItem> _buildDayMap() {
    final map = <String, HeatmapDayItem>{};
    for (final item in widget.days) {
      final normalizedDate = _dayOnly(item.date);
      final key = formatHeatmapDateKey(normalizedDate);
      final existing = map[key];
      if (existing == null) {
        map[key] = HeatmapDayItem(
          date: normalizedDate,
          workoutCount: item.workoutCount,
          volumeKg: item.volumeKg,
          totalSets: item.totalSets,
          intensity: item.intensity,
        );
      } else {
        map[key] = HeatmapDayItem(
          date: normalizedDate,
          workoutCount: existing.workoutCount + item.workoutCount,
          volumeKg: existing.volumeKg + item.volumeKg,
          totalSets: existing.totalSets + item.totalSets,
          intensity: item.intensity != null && existing.intensity != null
              ? math.max(item.intensity!, existing.intensity!)
              : (item.intensity ?? existing.intensity),
        );
      }
    }
    return map;
  }

  DateTime _resolveAnchorEnd(Map<String, HeatmapDayItem> dayMap) {
    if (widget.endDate != null) return _dayOnly(widget.endDate!);
    if (dayMap.isEmpty) return _dayOnly(DateTime.now());
    DateTime latest = dayMap.values.first.date;
    for (final item in dayMap.values) {
      if (item.date.isAfter(latest)) latest = item.date;
    }
    final today = _dayOnly(DateTime.now());
    return latest.isAfter(today) ? latest : today;
  }

  int _resolveIntensity(HeatmapDayItem? item, double maxVolume) {
    if (item == null || item.workoutCount <= 0) return 0;
    if (item.intensity != null) return item.intensity!.clamp(0, 4);
    if (maxVolume > 0 && item.volumeKg > 0) {
      final ratio = item.volumeKg / maxVolume;
      if (ratio > 0.78) return 4;
      if (ratio > 0.52) return 3;
      if (ratio > 0.25) return 2;
      return 1;
    }
    if (item.totalSets >= 22 || item.workoutCount >= 3) return 4;
    if (item.totalSets >= 14 || item.workoutCount == 2) return 3;
    if (item.totalSets >= 7) return 2;
    return 1;
  }

  Color _levelColor(int level, Color primary) {
    switch (level) {
      case 1:
        return primary.withValues(alpha: 0.28);
      case 2:
        return primary.withValues(alpha: 0.52);
      case 3:
        return primary.withValues(alpha: 0.78);
      case 4:
        return primary;
      default:
        return AppTheme.surface;
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final dayMap = _buildDayMap();
    final anchorEnd = _resolveAnchorEnd(dayMap);
    final weekCount = widget.weeks.clamp(4, 52);

    // Preserve the full `weekCount * 7`-day backend window `[windowStart .. anchorEnd]`
    // while aligning columns Monday..Sunday using pure calendar arithmetic
    // (never Duration(days:) on local DateTime, which drifts across DST).
    final windowStart = _addDays(anchorEnd, -(weekCount * 7 - 1));
    final gridStart = _addDays(windowStart, -(windowStart.weekday - 1));
    final endSunday = _addDays(anchorEnd, 7 - anchorEnd.weekday);
    final spanDays = DateTime.utc(endSunday.year, endSunday.month, endSunday.day)
            .difference(DateTime.utc(gridStart.year, gridStart.month, gridStart.day))
            .inDays +
        1;
    final columnCount = spanDays ~/ 7;

    var maxVolume = 0.0;
    for (final item in dayMap.values) {
      if (item.volumeKg > maxVolume) maxVolume = item.volumeKg;
    }

    // Build month labels above columns where a new month begins (min 2-col gap).
    final monthLabels = List<String?>.filled(columnCount, null);
    int? lastLabeledMonth;
    int lastLabeledCol = -10;
    for (var col = 0; col < columnCount; col++) {
      final colStart = _addDays(gridStart, col * 7);
      // Pick the month of the Monday (or Thursday / windowStart for first column clarity).
      final colMid = _addDays(colStart, 3);
      final sampleDate = col == 0
          ? (windowStart.isAfter(colMid) ? windowStart : colMid)
          : colStart;
      if (sampleDate.month != lastLabeledMonth && (col - lastLabeledCol) >= 2) {
        monthLabels[col] = _monthShortEs[sampleDate.month - 1];
        lastLabeledMonth = sampleDate.month;
        lastLabeledCol = col;
      }
    }

    HeatmapDayItem? selectedItem;
    int selectedLevel = 0;
    if (_selectedKey != null) {
      final existing = dayMap[_selectedKey];
      if (existing != null) {
        selectedItem = existing;
      } else {
        final parsed = DateTime.tryParse(_selectedKey!);
        if (parsed != null) {
          selectedItem = HeatmapDayItem(date: parsed);
        }
      }
      selectedLevel = _resolveIntensity(selectedItem, maxVolume);
    }

    final safeLongestStreak = math.max(0, widget.longestStreak);
    final scaledMonthFont = MediaQuery.textScalerOf(context).scale(10.0);
    final monthRowHeight = math.max(18.0, scaledMonthFont * 1.25 + 4.0);

    return AppCard(
      variant: AppCardVariant.glass,
      padding: const EdgeInsets.all(18),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 460;
          const weekdayColWidth = 22.0;
          final availableGridWidth =
              math.max(120.0, constraints.maxWidth - weekdayColWidth - 6);
          final gap = isWide ? 5.0 : 3.5;
          final idealCell =
              (availableGridWidth - (columnCount - 1) * gap) / columnCount;
          final cellSize = isWide
              ? idealCell.clamp(14.0, 26.0)
              : idealCell.clamp(13.5, 16.5);
          final colStride = cellSize + gap;
          final gridContentWidth =
              columnCount * cellSize + (columnCount - 1) * gap;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: brand.primary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: brand.primary.withValues(alpha: 0.34),
                      ),
                    ),
                    child: Icon(
                      Icons.grid_view_rounded,
                      color: brand.primary,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        Text(
                          widget.subtitle ?? 'Últimas $weekCount semanas',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: brand.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: brand.primary.withValues(alpha: 0.30),
                      ),
                    ),
                    child: Text(
                      '${safeLongestStreak}d racha',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: brand.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Summary stats strip (2x2 on narrow phones, 4-across on wide)
              _buildSummaryGrid(isWide: isWide, brand: brand),
              const SizedBox(height: 16),

              // Calendar grid: pinned Spanish weekday column + scrollable week columns
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: weekdayColWidth,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(height: monthRowHeight + 4),
                        for (var r = 0; r < 7; r++) ...[
                          if (r > 0) SizedBox(height: gap),
                          SizedBox(
                            height: cellSize,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  _weekdayLabels[r],
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.textMuted,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(right: 24),
                      physics: const BouncingScrollPhysics(),
                      child: SizedBox(
                        width: gridContentWidth,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Month labels row
                            SizedBox(
                              height: monthRowHeight,
                              width: gridContentWidth,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  for (var col = 0; col < columnCount; col++)
                                    if (monthLabels[col] != null)
                                      Positioned(
                                        left: col * colStride,
                                        top: 0,
                                        child: Text(
                                          monthLabels[col]!,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.textSecondary,
                                            height: 1.1,
                                          ),
                                        ),
                                      ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 4),
                            // 7xN grid
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (var col = 0; col < columnCount; col++) ...[
                                  if (col > 0) SizedBox(width: gap),
                                  Column(
                                    children: [
                                      for (var row = 0; row < 7; row++) ...[
                                        if (row > 0) SizedBox(height: gap),
                                        _buildDayCell(
                                          date: _addDays(
                                            gridStart,
                                            col * 7 + row,
                                          ),
                                          windowStart: windowStart,
                                          anchorEnd: anchorEnd,
                                          dayMap: dayMap,
                                          maxVolume: maxVolume,
                                          cellSize: cellSize,
                                          primary: brand.primary,
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              // Floating tap-on-day detail pill
              if (selectedItem != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const Key('heatmap_detail_pill'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        brand.primary.withValues(alpha: 0.16),
                        AppTheme.cardHigh.withValues(alpha: 0.92),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: brand.primary.withValues(alpha: 0.36),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: selectedLevel == 0
                              ? AppTheme.textMuted
                              : _levelColor(selectedLevel, brand.primary),
                          borderRadius: BorderRadius.circular(3),
                          boxShadow: selectedLevel >= 3
                              ? [
                                  BoxShadow(
                                    color: brand.primary.withValues(alpha: 0.55),
                                    blurRadius: 6,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          formatDetailText(selectedItem),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: 'Cerrar detalle',
                        child: InkWell(
                          key: const Key('heatmap_detail_close'),
                          onTap: () {
                            AppTheme.tap();
                            setState(() => _selectedKey = null);
                            widget.onSelectionCleared?.call();
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: const Padding(
                            padding: EdgeInsets.all(2),
                            child: Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 14),

              // Legend row: Menos [0][1][2][3][4] Más
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: [
                  const Text(
                    'Toca un día para ver detalle',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.textMuted,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Menos',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      for (var lvl = 0; lvl <= 4; lvl++)
                        Container(
                          width: 11,
                          height: 11,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            color: _levelColor(lvl, brand.primary),
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(
                              color: lvl == 0
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : brand.primary.withValues(alpha: 0.45),
                              width: 0.7,
                            ),
                            boxShadow: lvl == 4
                                ? [
                                    BoxShadow(
                                      color: brand.primary.withValues(alpha: 0.45),
                                      blurRadius: 6,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      const SizedBox(width: 6),
                      const Text(
                        'Más',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDayCell({
    required DateTime date,
    required DateTime windowStart,
    required DateTime anchorEnd,
    required Map<String, HeatmapDayItem> dayMap,
    required double maxVolume,
    required double cellSize,
    required Color primary,
  }) {
    final isOutOfWindow = date.isBefore(windowStart) || date.isAfter(anchorEnd);
    if (isOutOfWindow) {
      return Container(
        width: cellSize,
        height: cellSize,
        decoration: BoxDecoration(
          color: AppTheme.surface.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(4),
        ),
      );
    }

    final key = formatHeatmapDateKey(date);
    final item = dayMap[key] ?? HeatmapDayItem(date: date);
    final level = _resolveIntensity(item, maxVolume);
    final isSelected = _selectedKey == key;
    final fill = _levelColor(level, primary);

    return Semantics(
      button: true,
      selected: isSelected,
      label: formatDetailText(item),
      child: GestureDetector(
        key: Key('heatmap_cell_$key'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AppTheme.tap();
          if (isSelected) {
            setState(() => _selectedKey = null);
            widget.onSelectionCleared?.call();
          } else {
            setState(() => _selectedKey = key);
            widget.onDaySelected?.call(item);
          }
        },
        child: Container(
          width: cellSize,
          height: cellSize,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: isSelected
                  ? Colors.white
                  : (level == 0
                      ? Colors.white.withValues(alpha: 0.06)
                      : primary.withValues(alpha: level >= 3 ? 0.65 : 0.30)),
              width: isSelected ? 1.6 : 0.7,
            ),
            boxShadow: level >= 3
                ? [
                    BoxShadow(
                      color: primary.withValues(alpha: level == 4 ? 0.50 : 0.28),
                      blurRadius: level == 4 ? 8 : 5,
                    ),
                  ]
                : null,
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryGrid({required bool isWide, required BrandTheme brand}) {
    final safeWorkouts = math.max(0, widget.totalWorkouts);
    final safeActiveDays = math.max(0, widget.activeDays);
    final safeStreak = math.max(0, widget.longestStreak);
    final safeVolume =
        widget.totalVolumeKg.isFinite ? math.max(0.0, widget.totalVolumeKg) : 0.0;
    final tiles = [
      _HeatmapStatTile(
        label: 'Entrenos',
        value: safeWorkouts.toDouble(),
        accent: brand.primary,
      ),
      _HeatmapStatTile(
        label: 'Días activos',
        value: safeActiveDays.toDouble(),
        accent: brand.secondary,
      ),
      _HeatmapStatTile(
        label: 'Mejor racha',
        value: safeStreak.toDouble(),
        suffix: 'd',
        accent: AppTheme.fire,
      ),
      _HeatmapStatTile(
        label: 'Volumen',
        value: safeVolume,
        formatter: formatVolume,
        accent: AppTheme.success,
      ),
    ];

    if (isWide) {
      return Row(
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: tiles[i]),
          ],
        ],
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: tiles[0]),
            const SizedBox(width: 8),
            Expanded(child: tiles[1]),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: tiles[2]),
            const SizedBox(width: 8),
            Expanded(child: tiles[3]),
          ],
        ),
      ],
    );
  }
}

class _HeatmapStatTile extends StatelessWidget {
  final String label;
  final double value;
  final String suffix;
  final String Function(double)? formatter;
  final Color accent;

  const _HeatmapStatTile({
    required this.label,
    required this.value,
    required this.accent,
    this.suffix = '',
    this.formatter,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedCounter(
              value: value,
              suffix: suffix,
              formatter: formatter,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: accent,
                height: 1.05,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
