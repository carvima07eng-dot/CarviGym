import 'package:flutter/material.dart';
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
import '../../widgets/charts/muscle_distribution_chart.dart';
import '../../widgets/charts/strength_standards_card.dart';
import '../../widgets/charts/volume_chart.dart';
import '../../widgets/charts/workout_heatmap.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';

class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  bool _muscle3d = false;
  bool _showAllPrs = false;
  String? _selected3dMuscle;

  Future<void> _refresh() async {
    await Future.wait([
      ref.refresh(weeklyVolumeProvider.future).then<void>((_) {}, onError: (_) {}),
      ref.refresh(muscleDistributionProvider.future).then<void>((_) {}, onError: (_) {}),
      ref.refresh(personalRecordsProvider.future).then<void>((_) {}, onError: (_) {}),
      ref.refresh(weeklySummaryProvider.future).then<void>((_) {}, onError: (_) {}),
      ref.refresh(trainingHeatmapProvider.future).then<void>((_) {}, onError: (_) {}),
      ref.refresh(strengthStandardsProvider.future).then<void>((_) {}, onError: (_) {}),
    ]);
  }

  Widget _enter(Widget child, int order, bool disableAnimations) {
    if (disableAnimations) return child;
    return child
        .animate()
        .fadeIn(delay: (40 * order).ms, duration: 280.ms)
        .slideY(begin: 0.04, curve: Curves.easeOut);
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
      body: RefreshIndicator(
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

                      // 16-Week Consistency Heatmap
                      _enter(
                        heatmap.when(
                          loading: () => const ChartSkeleton(height: 220),
                          error: (_, __) => const SizedBox.shrink(),
                          data: (hm) => WorkoutHeatmapCard(
                            days: hm.toHeatmapDayItems(),
                            totalWorkouts: hm.totalWorkouts,
                            activeDays: hm.activeDays,
                            longestStreak: hm.longestStreakInWindow,
                            totalVolumeKg: hm.totalVolumeKg,
                            weeks: hm.weeks,
                            endDate: hm.parsedEndDate,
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

                      // Personal Records
                      SectionHeader(
                        'Récords personales',
                        action: 'Progresión',
                        onAction: () => context.push('/exercises'),
                      ),
                      ...records.when(
                        loading: () => const [
                          ListCardsSkeleton(count: 4, height: 74, padding: EdgeInsets.zero),
                        ],
                        error: (e, _) => [
                          ErrorState(
                            apiErrorMessage(e),
                            onRetry: () => ref.invalidate(personalRecordsProvider),
                          ),
                        ],
                        data: (list) => _buildPrList(context, list, brand, disableAnimations),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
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

    final maxPct = byCanon.values.fold(0.0, (m, d) => d.percentage > m ? d.percentage : m);
    final colors = <String, Color>{};
    final intensities = <String, double>{};

    for (final entry in byCanon.entries) {
      final ratio = maxPct > 0 ? (entry.value.percentage / maxPct).clamp(0.0, 1.0) : 0.0;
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
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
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
                    color: selectedData != null ? brand.secondary : AppTheme.textSecondary,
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

  List<Widget> _buildPrList(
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

    final visible = _showAllPrs ? list : list.take(10).toList();
    return [
      for (final (i, pr) in visible.indexed)
        () {
          final Widget card = AppCard(
            padding: const EdgeInsets.all(14),
            onTap: () => showTechniqueSheet(
              context,
              exerciseId: pr.exerciseId,
              name: pr.exerciseName,
              muscleGroup: pr.muscleGroup,
            ),
            child: Row(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 32),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      '${i + 1}',
                      style: AppTheme.display(
                        24,
                        color: i < 3 ? AppTheme.warning : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ),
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
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.success.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppTheme.success),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.verified_rounded, size: 11, color: AppTheme.success),
                                  const SizedBox(width: 3),
                                  Text(
                                    pr.bestFormScore != null ? '${pr.bestFormScore}%' : 'VERIF.',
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
                        '${muscleName(pr.muscleGroup)} · máx. ${pr.maxWeight.toStringAsFixed(1)} kg · ${pr.maxReps} reps',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      pr.best1RM.toStringAsFixed(1),
                      style: AppTheme.display(24, color: brand.secondary),
                    ),
                    Text('1RM KG', style: AppTheme.label.copyWith(fontSize: 9)),
                  ],
                ),
              ],
            ),
          );
          if (disableAnimations) return card;
          return card.animate().fadeIn(delay: (35 * i.clamp(0, 8)).ms).slideX(begin: 0.06);
        }(),
      if (list.length > 10)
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
                _showAllPrs ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                size: 18,
              ),
              label: Text(
                _showAllPrs ? 'Mostrar menos' : 'Ver todos (${list.length})',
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
                child: Text(label, maxLines: 1, style: AppTheme.label.copyWith(fontSize: 9)),
              ),
            ],
          ),
        ),
      );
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
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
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
