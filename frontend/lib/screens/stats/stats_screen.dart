import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../models/stats.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/stats_provider.dart';
import '../../repositories/api_client.dart';
import '../../services/report_exporter.dart';
import '../../widgets/charts/muscle_distribution_chart.dart';
import '../../widgets/charts/strength_standards_card.dart';
import '../../widgets/charts/volume_chart.dart';
import '../../widgets/charts/workout_heatmap.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';
import '../wellness/wellness_screen.dart' show readinessTierColor;

class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  bool _muscle3d = false;
  bool _showAllPrs = false;
  String? _selected3dMuscle;
  String? _selectedPrMuscle;
  HeatmapDayItem? _selectedHeatmapDay;
  int? _selectedHeatmapReadiness;

  Future<void> _refresh() async {
    try {
      if (!mounted) return;
      await Future.wait([
        ref.refresh(weeklyVolumeProvider.future).then<void>((_) {}, onError: (_) {}),
        ref.refresh(muscleDistributionProvider.future).then<void>((_) {}, onError: (_) {}),
        ref.refresh(personalRecordsProvider.future).then<void>((_) {}, onError: (_) {}),
        ref.refresh(weeklySummaryProvider.future).then<void>((_) {}, onError: (_) {}),
        ref.refresh(trainingHeatmapProvider.future).then<void>((_) {}, onError: (_) {}),
        ref.refresh(strengthStandardsProvider.future).then<void>((_) {}, onError: (_) {}),
      ]);
    } catch (_) {
      // Pull-to-refresh must never leak uncaught errors into Flutter.
    }
  }

  Widget _enter(Widget child, int order, bool disableAnimations) {
    if (disableAnimations) return child;
    return child
        .animate()
        .fadeIn(delay: (40 * order).ms, duration: 280.ms)
        .slideY(begin: 0.04, curve: Curves.easeOut);
  }

  Future<void> _showSharePrSheet(
    PersonalRecord pr,
    int rankIndex,
    BrandTheme brand,
  ) async {
    await showObsidianSheet<void>(
      context: context,
      useRootNavigator: true,
      maxWidth: 520,
      builder: (_) => _PrShareSheetBody(
        pr: pr,
        rankIndex: rankIndex,
        brand: brand,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final volume = ref.watch(weeklyVolumeProvider);
    final distribution = ref.watch(muscleDistributionProvider);
    final records = ref.watch(personalRecordsProvider);
    final summary = ref.watch(weeklySummaryProvider).valueOrNull;
    final heatmap = ref.watch(trainingHeatmapProvider);
    final standards = ref.watch(strengthStandardsProvider);
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Estadísticas',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: HeroAtmosphere(
        height: 300,
        child: RefreshIndicator(
          color: brand.primary,
          backgroundColor: AppTheme.card,
          onRefresh: _refresh,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop = constraints.maxWidth >= 840;
              final hPad = constraints.maxWidth < 400 ? 16.0 : 20.0;

              final volumeSection = _buildVolumeSection(volume);
              final distributionSection =
                  _buildDistributionSection(distribution, brand, disableAnimations);

              return ListView(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 120),
                children: [
                  ResponsiveContainer.dashboard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (summary != null) ...[
                          _enter(
                            Builder(
                              builder: (_) {
                                final deltaPct = summary.volumeChangePercent.isFinite
                                    ? summary.volumeChangePercent
                                    : 0.0;
                                final roundedDelta = deltaPct.round();
                                return Row(
                                  children: [
                                    _tile(
                                      'ENTRENOS',
                                      summary.totalWorkouts.toDouble(),
                                      '',
                                      Icons.event_available_rounded,
                                      gradient: brand.brandGradient,
                                    ),
                                    const SizedBox(width: 10),
                                    _tile(
                                      'VOLUMEN',
                                      summary.totalVolume / 1000,
                                      ' t',
                                      Icons.stacked_bar_chart_rounded,
                                      decimals: 1,
                                      gradient: brand.brandGradient,
                                    ),
                                    const SizedBox(width: 10),
                                    _tile(
                                      'VS SEM. ANT.',
                                      deltaPct,
                                      '%',
                                      deltaPct >= 0
                                          ? Icons.trending_up_rounded
                                          : Icons.trending_down_rounded,
                                      prefix: roundedDelta > 0 ? '+' : '',
                                      gradient: deltaPct >= 0
                                          ? AppTheme.successGradient
                                          : AppTheme.fireGradient,
                                    ),
                                  ],
                                );
                              },
                            ),
                            0,
                            disableAnimations,
                          ),
                          const SizedBox(height: 14),
                        ],

                        // 16-Week Consistency Heatmap + preserved Wellness readinessScore
                        _enter(
                          heatmap.when(
                            loading: () => const ChartSkeleton(height: 220),
                            error: (_, __) => const SizedBox.shrink(),
                            data: (hm) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                WorkoutHeatmapCard(
                                  days: hm.toHeatmapDayItems(),
                                  totalWorkouts: hm.totalWorkouts,
                                  activeDays: hm.activeDays,
                                  longestStreak: hm.longestStreakInWindow,
                                  totalVolumeKg: hm.totalVolumeKg,
                                  weeks: hm.weeks,
                                  endDate: hm.parsedEndDate,
                                  onDaySelected: (day) {
                                    final readiness = day is ReadinessHeatmapDayItem
                                        ? day.readinessScore
                                        : hm.readinessByDateKey[day.dateKey];
                                    setState(() {
                                      _selectedHeatmapDay = day;
                                      _selectedHeatmapReadiness = readiness;
                                    });
                                  },
                                  onSelectionCleared: () {
                                    setState(() {
                                      _selectedHeatmapDay = null;
                                      _selectedHeatmapReadiness = null;
                                    });
                                  },
                                ),
                                if (_selectedHeatmapDay != null &&
                                    _selectedHeatmapReadiness != null) ...[
                                  const SizedBox(height: 8),
                                  _HeatmapReadinessPill(
                                    dateKey: _selectedHeatmapDay!.dateKey,
                                    readinessScore: _selectedHeatmapReadiness!,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          1,
                          disableAnimations,
                        ),

                        // Volume + Muscle Distribution (2-column on desktop >= 840px)
                        if (isDesktop)
                          _enter(
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: volumeSection),
                                const SizedBox(width: 16),
                                Expanded(child: distributionSection),
                              ],
                            ),
                            2,
                            disableAnimations,
                          )
                        else ...[
                          _enter(volumeSection, 2, disableAnimations),
                          _enter(distributionSection, 3, disableAnimations),
                        ],

                        // Big-6 Strength Standards Card (card owns its title; stays silent on error)
                        _enter(
                          standards.when(
                            loading: () => const Padding(
                              padding: EdgeInsets.only(top: 12),
                              child: ChartSkeleton(height: 250),
                            ),
                            error: (_, __) => const SizedBox.shrink(),
                            data: (std) => Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: StrengthStandardsCard(
                                bodyWeightKg: std.bodyWeightKg,
                                overallScore: std.overallScore.toDouble(),
                                overallTier: std.overallTier,
                                powerTotalKg: std.powerTotalKg,
                                dotsScore: std.dotsScore,
                                lifts: std.toLiftStandardItems(),
                              ),
                            ),
                          ),
                          4,
                          disableAnimations,
                        ),

                        // Flagship PR Trophy Room
                        SectionHeader(
                          'PR Trophy Room',
                          action: 'Progresión',
                          onAction: () => context.push('/exercises'),
                        ),
                        ...records.when(
                          loading: () => const [
                            ListCardsSkeleton(
                              count: 4,
                              height: 88,
                              padding: EdgeInsets.zero,
                            ),
                          ],
                          error: (e, _) => [
                            ErrorState(
                              apiErrorMessage(e),
                              onRetry: () => ref.invalidate(personalRecordsProvider),
                            ),
                          ],
                          data: (list) => _buildPrTrophyRoom(
                            context,
                            list,
                            brand,
                            disableAnimations,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildVolumeSection(AsyncValue<List<VolumeData>> volume) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Volumen semanal'),
        volume.when(
          loading: () => const ChartSkeleton(height: 210),
          error: (e, _) => AppCard(
            child: ErrorState(
              apiErrorMessage(e),
              onRetry: () => ref.invalidate(weeklyVolumeProvider),
            ),
          ),
          data: (data) => AppCard(
            child: SizedBox(height: 220, child: VolumeChart(data: data)),
          ),
        ),
      ],
    );
  }

  Widget _buildDistributionSection(
    AsyncValue<List<MuscleDistribution>> distribution,
    BrandTheme brand,
    bool disableAnimations,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 10),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              const Text(
                'Distribución muscular',
                style: TextStyle(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.25,
                ),
              ),
              _DistributionModePill(
                is3d: _muscle3d,
                brand: brand,
                onChanged: (next3d) {
                  AppTheme.tap();
                  setState(() {
                    _muscle3d = next3d;
                    if (!next3d) _selected3dMuscle = null;
                  });
                },
              ),
            ],
          ),
        ),
        distribution.when(
          loading: () => const ChartSkeleton(height: 220),
          error: (e, _) => AppCard(
            child: ErrorState(
              apiErrorMessage(e),
              onRetry: () => ref.invalidate(muscleDistributionProvider),
            ),
          ),
          data: (data) => AppCard(
            child: AnimatedSwitcher(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              child: _muscle3d
                  ? _build3dDistribution(data, brand)
                  : SizedBox(
                      key: const ValueKey('dist-chart'),
                      height: 220,
                      child: MuscleDistributionChart(data: data),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _build3dDistribution(List<MuscleDistribution> data, BrandTheme brand) {
    final totalPct = data.fold(0.0, (s, d) => s + d.percentage);
    if (data.isEmpty || totalPct <= 0) {
      return const SizedBox(
        key: ValueKey('dist-3d-empty'),
        height: 220,
        child: Center(
          child: Text(
            'Completa entrenos para ver tu distribución muscular en 3D.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
          ),
        ),
      );
    }

    final byCanon = <String, MuscleDistribution>{};
    for (final d in data) {
      if (d.percentage <= 0) continue;
      final norm = AnatomyMuscleGroups.fromBackendCode(d.muscleGroup);
      final prev = byCanon[norm];
      if (prev == null) {
        byCanon[norm] = d;
      } else {
        byCanon[norm] = MuscleDistribution(
          muscleGroup: prev.muscleGroup,
          volume: prev.volume + d.volume,
          percentage: prev.percentage + d.percentage,
        );
      }
    }

    final maxPct =
        byCanon.values.fold(0.0, (m, d) => d.percentage > m ? d.percentage : m);
    final colors = <String, Color>{};
    final intensities = <String, double>{};

    for (final entry in byCanon.entries) {
      final ratio =
          maxPct > 0 ? (entry.value.percentage / maxPct).clamp(0.0, 1.0) : 0.0;
      final heatColor = ratio >= 0.70
          ? Color.lerp(brand.primary, AppTheme.fire, (ratio - 0.70) / 0.30)!
          : Color.lerp(brand.secondary, brand.primary, ratio / 0.70)!;
      colors[entry.key] = heatColor;
      intensities[entry.key] = (0.35 + 0.62 * ratio).clamp(0.35, 0.97);
    }

    // Backend groups lower back under BACK; mirror its heat color onto the 3D LOWER_BACK mesh.
    if (colors.containsKey('BACK') && !colors.containsKey('LOWER_BACK')) {
      colors['LOWER_BACK'] = colors['BACK']!;
      intensities['LOWER_BACK'] = intensities['BACK']!;
    }

    final selectedCanon = _selected3dMuscle != null
        ? AnatomyMuscleGroups.normalize(_selected3dMuscle!)
        : null;
    final selectedData = selectedCanon == null
        ? null
        : (byCanon[selectedCanon] ??
            (selectedCanon == 'LOWER_BACK' ? byCanon['BACK'] : null));

    return Column(
      key: const ValueKey('dist-3d'),
      mainAxisSize: MainAxisSize.min,
      children: [
        AnatomyViewer3D(
          muscleColors: colors,
          muscleIntensity: intensities,
          selectedMuscle: _selected3dMuscle,
          height: 240,
          onMuscleTap: (m) => setState(() => _selected3dMuscle = m),
        ),
        if (selectedCanon != null) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('stats_3d_selected_muscle_bar'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: (selectedData != null ? brand.primary : AppTheme.border)
                    .withValues(alpha: selectedData != null ? 0.45 : 1.0),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    selectedData != null
                        ? muscleName(selectedData.muscleGroup)
                        : AnatomyMuscleGroups.label(selectedCanon),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  selectedData != null
                      ? '${selectedData.percentage.toStringAsFixed(1)}% · ${(selectedData.volume / 1000).toStringAsFixed(1)} t'
                      : '0.0% · Sin volumen',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: selectedData != null
                        ? brand.secondary
                        : AppTheme.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildPrTrophyRoom(
    BuildContext context,
    List<PersonalRecord> list,
    BrandTheme brand,
    bool disableAnimations,
  ) {
    if (list.isEmpty) {
      return const [
        AppCard(
          child: Text(
            'Completa un entrenamiento para ver tus récords.',
            style: TextStyle(color: AppTheme.textSecondary),
          ),
        ),
      ];
    }

    // Collect distinct muscle groups in stable order for filter pills.
    final muscleCounts = <String, int>{};
    for (final pr in list) {
      final code = pr.muscleGroup.trim().toUpperCase();
      if (code.isEmpty) continue;
      muscleCounts[code] = (muscleCounts[code] ?? 0) + 1;
    }
    final activeFilter = (_selectedPrMuscle != null &&
            muscleCounts.containsKey(_selectedPrMuscle))
        ? _selectedPrMuscle
        : null;

    final filtered = activeFilter == null
        ? list
        : list
            .where((p) => p.muscleGroup.trim().toUpperCase() == activeFilter)
            .toList();

    final visible = _showAllPrs ? filtered : filtered.take(10).toList();

    return [
      if (muscleCounts.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SingleChildScrollView(
            key: const Key('stats_pr_filter_bar'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _PrFilterChip(
                  key: const Key('stats_pr_filter_ALL'),
                  label: 'Todos (${list.length})',
                  selected: activeFilter == null,
                  brand: brand,
                  onTap: () => setState(() => _selectedPrMuscle = null),
                ),
                for (final entry in muscleCounts.entries) ...[
                  const SizedBox(width: 8),
                  _PrFilterChip(
                    key: Key('stats_pr_filter_${entry.key}'),
                    label: '${muscleName(entry.key)} (${entry.value})',
                    selected: activeFilter == entry.key,
                    brand: brand,
                    onTap: () => setState(() => _selectedPrMuscle = entry.key),
                  ),
                ],
              ],
            ),
          ),
        ),
      for (final (i, pr) in visible.indexed)
        () {
          final Widget card = _PrTrophyCard(
            key: ValueKey('pr-trophy-${pr.exerciseId}'),
            pr: pr,
            rankIndex: i,
            brand: brand,
            onTap: () => showTechniqueSheet(
              context,
              exerciseId: pr.exerciseId,
              name: pr.exerciseName,
              muscleGroup: pr.muscleGroup,
            ),
            onShareTap: () => _showSharePrSheet(pr, i, brand),
          );
          if (disableAnimations) return card;
          return card
              .animate(key: ValueKey('pr-anim-${pr.exerciseId}'))
              .fadeIn(delay: (35 * i.clamp(0, 8)).ms)
              .slideX(begin: 0.05);
        }(),
      if (filtered.length > 10)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Center(
            child: OutlinedButton.icon(
              key: const Key('stats_toggle_all_prs_btn'),
              onPressed: () {
                AppTheme.tap();
                setState(() => _showAllPrs = !_showAllPrs);
              },
              icon: Icon(
                _showAllPrs
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 18,
              ),
              label: Text(
                _showAllPrs ? 'Mostrar menos' : 'Ver todos (${filtered.length})',
              ),
            ),
          ),
        ),
    ];
  }

  Widget _tile(
    String label,
    double value,
    String suffix,
    IconData icon, {
    int decimals = 0,
    String prefix = '',
    required Gradient gradient,
  }) =>
      Expanded(
        child: AppCard(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GradientIcon(icon, gradient: gradient),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: AnimatedCounter(
                  value: value,
                  decimals: decimals,
                  prefix: prefix,
                  suffix: suffix,
                  style: AppTheme.display(24),
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  maxLines: 1,
                  style: AppTheme.label.copyWith(fontSize: 9),
                ),
              ),
            ],
          ),
        ),
      );
}

List<Color> _tierColors(int rankIndex) => switch (rankIndex) {
      0 => const [Color(0xFFFFE27A), Color(0xFFD49200)],
      1 => const [Color(0xFFE6ECF7), Color(0xFF9AA8BE)],
      2 => const [Color(0xFFF0A76B), Color(0xFFB06229)],
      _ => const [Color(0xFF3E4661), Color(0xFF23283A)],
    };

String _tierLabel(int rankIndex) => switch (rankIndex) {
      0 => 'ORO',
      1 => 'PLATA',
      2 => 'BRONCE',
      _ => 'TROFEO',
    };

class _HeatmapReadinessPill extends StatelessWidget {
  final String dateKey;
  final int readinessScore;

  const _HeatmapReadinessPill({
    required this.dateKey,
    required this.readinessScore,
  });

  @override
  Widget build(BuildContext context) {
    final color = readinessTierColor(readinessScore);
    final safeText = ensureDarkSurfaceLegibility(
      color,
      surface: AppTheme.card,
      minContrast: 4.5,
    );
    return Container(
      key: const Key('stats_heatmap_readiness_pill'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(Icons.favorite_rounded, size: 15, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Readiness $readinessScore/100 · $dateKey',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: safeText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final BrandTheme brand;
  final VoidCallback onTap;

  const _PrFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.brand,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          gradient: selected ? brand.brandGradient : null,
          color: selected ? null : AppTheme.card,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? brand.primary.withValues(alpha: 0.65)
                : AppTheme.border,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? brand.onBrandGradient : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _PrTrophyCard extends StatelessWidget {
  final PersonalRecord pr;
  final int rankIndex;
  final BrandTheme brand;
  final VoidCallback onTap;
  final VoidCallback onShareTap;

  const _PrTrophyCard({
    super.key,
    required this.pr,
    required this.rankIndex,
    required this.brand,
    required this.onTap,
    required this.onShareTap,
  });

  @override
  Widget build(BuildContext context) {
    final tierColors = _tierColors(rankIndex);
    final isPodium = rankIndex < 3;
    final hasDelta = pr.delta1RM != null && pr.delta1RM!.isFinite && pr.delta1RM != 0;
    final deltaVal = pr.delta1RM ?? 0.0;
    final deltaPct = pr.deltaPercent;
    final hasDeltaPct =
        deltaPct != null && deltaPct.isFinite && deltaPct.abs() >= 0.05;
    final deltaPositive = deltaVal > 0;
    final deltaColor = deltaPositive ? AppTheme.success : AppTheme.warning;
    final safeDeltaColor = ensureDarkSurfaceLegibility(
      deltaColor,
      surface: AppTheme.card,
      minContrast: 4.5,
    );

    return AppCard(
      padding: const EdgeInsets.all(14),
      glow: isPodium ? tierColors.first : null,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // Metallic Tier Medal Badge
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: tierColors,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: isPodium ? 0.38 : 0.14),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (isPodium)
                      const Icon(
                        Icons.emoji_events_rounded,
                        size: 14,
                        color: Color(0xFF151722),
                      ),
                    Text(
                      '#${rankIndex + 1}',
                      style: TextStyle(
                        fontSize: isPodium ? 10.5 : 13,
                        fontWeight: FontWeight.w900,
                        color: isPodium
                            ? const Color(0xFF151722)
                            : AppTheme.textSecondary,
                        height: 1.05,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            pr.exerciseName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (pr.verified) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.success.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppTheme.success),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.verified_rounded,
                                  size: 11,
                                  color: AppTheme.success,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  pr.bestFormScore != null
                                      ? '${pr.bestFormScore}%'
                                      : 'VERIF.',
                                  style: const TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.success,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      () {
                        final mg = muscleName(pr.muscleGroup);
                        final max = pr.maxWeight > 0
                            ? 'máx. ${pr.maxWeight.toStringAsFixed(1)} kg × ${pr.maxReps} reps'
                            : 'máx. ${pr.maxReps} reps (peso corporal)';
                        return '$mg · $max';
                      }(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    pr.maxWeight > 0
                        ? pr.best1RM.toStringAsFixed(1)
                        : pr.best1RM.toStringAsFixed(0),
                    style: AppTheme.display(24, color: brand.secondary),
                  ),
                  Text(pr.maxWeight > 0 ? '1RM KG' : 'REPS',
                      style: AppTheme.label.copyWith(fontSize: 9)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (isPodium)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: tierColors.first.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: tierColors.first.withValues(alpha: 0.50),
                          ),
                        ),
                        child: Text(
                          _tierLabel(rankIndex),
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                            color: ensureDarkSurfaceLegibility(
                              tierColors.first,
                              surface: AppTheme.card,
                              minContrast: 4.5,
                            ),
                          ),
                        ),
                      ),
                    if (hasDelta)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: deltaColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: deltaColor.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          pr.maxWeight > 0
                              ? '${deltaPositive ? '+' : ''}${deltaVal.toStringAsFixed(1)} kg'
                              : '${deltaPositive ? '+' : ''}${deltaVal.toStringAsFixed(0)} reps',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: safeDeltaColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    if (hasDeltaPct)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: deltaColor.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${deltaPct > 0 ? '+' : ''}${deltaPct.toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: safeDeltaColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    if (pr.prCount > 1)
                      Text(
                        '${pr.prCount} PRs',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              if (pr.sparkline.isNotEmpty) ...[
                const SizedBox(width: 8),
                PrSparkline(
                  key: Key('pr_sparkline_${pr.exerciseId}'),
                  points: pr.sparkline,
                  color: isPodium ? tierColors.first : brand.secondary,
                  width: 68,
                  height: 26,
                ),
              ],
              const SizedBox(width: 6),
              Pressable(
                key: Key('pr_share_btn_${pr.exerciseId}'),
                tooltip: 'Compartir tarjeta PR 3× HD',
                semanticLabel: 'Compartir récord ${pr.exerciseName}',
                borderRadius: BorderRadius.circular(10),
                onTap: onShareTap,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Icon(
                    Icons.ios_share_rounded,
                    size: 16,
                    color: brand.secondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Custom-painted 1RM progression sparkline safe for 0, 1, flat, and NaN points.
class PrSparkline extends StatelessWidget {
  final List<PrSparklinePoint> points;
  final Color color;
  final double width;
  final double height;

  const PrSparkline({
    super.key,
    required this.points,
    required this.color,
    this.width = 68,
    this.height = 26,
  });

  @override
  Widget build(BuildContext context) {
    final values = points
        .map((p) => p.estimated1RM)
        .where((v) => v.isFinite && v >= 0)
        .toList();
    if (values.isEmpty) return SizedBox(width: width, height: height);
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _PrSparklinePainter(values: values, color: color),
      ),
    );
  }
}

class _PrSparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;

  const _PrSparklinePainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;

    const padX = 4.0;
    const padY = 4.0;
    final drawW = math.max(1.0, size.width - padX * 2);
    final drawH = math.max(1.0, size.height - padY * 2);

    if (values.length == 1) {
      final cy = size.height / 2;
      canvas.drawLine(
        Offset(padX, cy),
        Offset(size.width - padX, cy),
        Paint()
          ..color = color.withValues(alpha: 0.45)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(
        Offset(size.width - padX, cy),
        3.2,
        Paint()..color = color,
      );
      return;
    }

    var minV = values.first;
    var maxV = values.first;
    for (final v in values) {
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
    final range = maxV - minV;

    final offsets = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = padX + (i / (values.length - 1)) * drawW;
      final norm = range > 1e-6 ? (values[i] - minV) / range : 0.5;
      final y = padY + (1.0 - norm) * drawH;
      offsets.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (var i = 1; i < offsets.length; i++) {
      linePath.lineTo(offsets[i].dx, offsets[i].dy);
    }

    final fillPath = Path.from(linePath)
      ..lineTo(offsets.last.dx, size.height)
      ..lineTo(offsets.first.dx, size.height)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.28),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      linePath,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(
      offsets.last,
      3.0,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_PrSparklinePainter oldDelegate) =>
      oldDelegate.color != color || !listEquals(oldDelegate.values, values);
}

class _PrShareSheetBody extends StatefulWidget {
  final PersonalRecord pr;
  final int rankIndex;
  final BrandTheme brand;

  const _PrShareSheetBody({
    required this.pr,
    required this.rankIndex,
    required this.brand,
  });

  @override
  State<_PrShareSheetBody> createState() => _PrShareSheetBodyState();
}

class _PrShareSheetBodyState extends State<_PrShareSheetBody> {
  final GlobalKey _boundaryKey = GlobalKey();
  bool _exporting = false;
  String? _statusMessage;
  bool _isError = false;

  Future<void> _exportPng() async {
    if (_exporting) return;
    setState(() {
      _exporting = true;
      _statusMessage = null;
      _isError = false;
    });

    ui.Image? image;
    try {
      final renderObj = _boundaryKey.currentContext?.findRenderObject();
      if (renderObj is! RenderRepaintBoundary) {
        throw StateError('No se pudo capturar la tarjeta PR');
      }
      image = await renderObj.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Error codificando imagen PNG');
      }
      final bytes = byteData.buffer.asUint8List();
      final filename = 'carvigym_pr_${widget.pr.exerciseId}.png';
      final savedPath = await ReportExporter.exportPngBytes(bytes, filename);
      if (!mounted) return;
      if (savedPath != null && savedPath.isNotEmpty) {
        AppTheme.celebrate();
        setState(() {
          _statusMessage = 'Guardada en alta definición (3× HD): $savedPath';
          _isError = false;
        });
      } else {
        setState(() {
          _statusMessage = kIsWeb
              ? 'La descarga directa de PNG no está disponible en navegador; haz una captura de la tarjeta.'
              : 'No se pudo guardar la imagen PNG en este dispositivo';
          _isError = true;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e is StateError ? e.message : apiErrorMessage(e);
        _isError = true;
      });
    } finally {
      image?.dispose();
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pr = widget.pr;
    final tierColors = _tierColors(widget.rankIndex);
    final isPodium = widget.rankIndex < 3;
    final accent = isPodium ? tierColors.first : widget.brand.secondary;
    final hasDelta = pr.delta1RM != null && pr.delta1RM!.isFinite && pr.delta1RM != 0;
    final deltaVal = pr.delta1RM ?? 0.0;
    final deltaPct = pr.deltaPercent;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Tarjeta PR 3× HD',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          const Text(
            'Comparte tu récord personal en alta definición',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 14),
          RepaintBoundary(
          key: _boundaryKey,
          child: Container(
            key: const Key('pr_share_card_preview'),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF141827),
                  Color.lerp(const Color(0xFF0B0D14), accent, 0.14)!,
                  const Color(0xFF0A0B10),
                ],
              ),
              border: Border.all(
                color: accent.withValues(alpha: 0.55),
                width: 1.4,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: tierColors),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${_tierLabel(widget.rankIndex)} #${widget.rankIndex + 1}',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: isPodium
                              ? const Color(0xFF151722)
                              : Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'CARVIGYM · PR TROPHY',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.label.copyWith(
                          fontSize: 9.5,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    if (pr.verified)
                      const Icon(
                        Icons.verified_rounded,
                        size: 18,
                        color: AppTheme.success,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  pr.exerciseName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  muscleName(pr.muscleGroup),
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        pr.maxWeight > 0
                            ? '${pr.best1RM.toStringAsFixed(1)} kg'
                            : '${pr.best1RM.toStringAsFixed(0)} reps',
                        style: AppTheme.display(36, color: accent),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        pr.maxWeight > 0 ? '1RM ESTIMADO' : 'MEJOR MARCA',
                        style: AppTheme.label.copyWith(
                          fontSize: 10,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      pr.maxWeight > 0
                          ? 'Máx. ${pr.maxWeight.toStringAsFixed(1)} kg × ${pr.maxReps} reps'
                          : 'Máx. ${pr.maxReps} reps (peso corporal)',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    if (hasDelta)
                      Text(
                        pr.maxWeight > 0
                            ? '${deltaVal > 0 ? '+' : ''}${deltaVal.toStringAsFixed(1)} kg${deltaPct != null && deltaPct.isFinite ? ' (${deltaPct > 0 ? '+' : ''}${deltaPct.toStringAsFixed(1)}%)' : ''}'
                            : '${deltaVal > 0 ? '+' : ''}${deltaVal.toStringAsFixed(0)} reps${deltaPct != null && deltaPct.isFinite ? ' (${deltaPct > 0 ? '+' : ''}${deltaPct.toStringAsFixed(1)}%)' : ''}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: deltaVal > 0
                              ? AppTheme.success
                              : AppTheme.warning,
                        ),
                      ),
                  ],
                ),
                if (pr.sparkline.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  PrSparkline(
                    points: pr.sparkline,
                    color: accent,
                    width: double.infinity,
                    height: 64,
                  ),
                ],
                const SizedBox(height: 12),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'CarviGym v4.0',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white54,
                      ),
                    ),
                    Text(
                      '3× HD',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white54,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (_statusMessage != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: (_isError ? AppTheme.error : AppTheme.success)
                  .withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: (_isError ? AppTheme.error : AppTheme.success)
                    .withValues(alpha: 0.45),
              ),
            ),
            child: Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _isError ? AppTheme.error : AppTheme.success,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        GradientButton(
          key: const Key('pr_export_png_btn'),
          label: 'Exportar PNG 3× HD',
          icon: Icons.download_rounded,
          loading: _exporting,
          onPressed: _exporting ? null : _exportPng,
        ),
      ],
      ),
    );
  }
}

class _DistributionModePill extends StatelessWidget {
  final bool is3d;
  final BrandTheme brand;
  final ValueChanged<bool> onChanged;

  const _DistributionModePill({
    required this.is3d,
    required this.brand,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _seg(
            key: const Key('stats_dist_chart_btn'),
            label: 'Gráfico',
            active: !is3d,
            disableAnimations: disableAnimations,
            onTap: () => onChanged(false),
          ),
          _seg(
            key: const Key('stats_dist_3d_btn'),
            label: '3D',
            active: is3d,
            disableAnimations: disableAnimations,
            onTap: () => onChanged(true),
          ),
        ],
      ),
    );
  }

  Widget _seg({
    required Key key,
    required String label,
    required bool active,
    required bool disableAnimations,
    required VoidCallback onTap,
  }) {
    return Pressable(
      key: key,
      borderRadius: BorderRadius.circular(999),
      haptic: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          gradient: active ? brand.brandGradient : null,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? brand.onBrandGradient : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}
