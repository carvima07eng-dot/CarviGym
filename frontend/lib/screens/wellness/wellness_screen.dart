import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../models/organization.dart';
import '../../models/wellness.dart';
import '../../providers/organization_provider.dart';
import '../../providers/wellness_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/wellness_repository.dart';
import '../../widgets/ui/ui.dart';

/// Unified dynamic Readiness color tier across Dashboard and Wellness screens:
/// >=80 green, >=60 cyan, >=45 amber, <45 red.
Color readinessTierColor(int score) {
  if (score >= 80) return AppTheme.success;
  if (score >= 60) return AppTheme.accent;
  if (score >= 45) return AppTheme.warning;
  return AppTheme.error;
}

LinearGradient readinessTierGradient(int score) {
  final primary = readinessTierColor(score);
  final secondary = switch (score) {
    >= 80 => AppTheme.accent,
    >= 60 => AppTheme.primary,
    >= 45 => AppTheme.fire,
    _ => AppTheme.hot,
  };
  return LinearGradient(
    colors: [primary, secondary],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

Color _stressTierColor(int stress) {
  if (stress <= 2) return AppTheme.success;
  if (stress == 3) return AppTheme.warning;
  return AppTheme.error;
}

const _shortMonthsEs = [
  'ene', 'feb', 'mar', 'abr', 'may', 'jun',
  'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
];

String _isoDate(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

String _shortDateEs(String raw) {
  final dt = DateTime.tryParse(raw);
  if (dt == null) return raw;
  return '${dt.day} ${_shortMonthsEs[dt.month - 1]}';
}

final _wellnessByDateProvider =
    FutureProvider.autoDispose.family<WellnessOverview, String>((ref, date) async {
  return ref.read(wellnessRepositoryProvider).getToday(date: date);
});

enum _TrendMetric {
  readiness('Recuperación', '', AppTheme.success),
  weight('Peso (kg)', ' kg', AppTheme.accent),
  calories('Calorías', ' kcal', AppTheme.fire),
  sleep('Sueño (h)', ' h', AppTheme.primary);

  final String label;
  final String unit;
  final Color color;
  const _TrendMetric(this.label, this.unit, this.color);
}

class _QuickMealPreset {
  final String name;
  final String mealType;
  final int calories;
  final int protein;
  final int carbs;
  final int fat;
  final IconData icon;

  const _QuickMealPreset(
    this.name,
    this.mealType,
    this.calories,
    this.protein,
    this.carbs,
    this.fat,
    this.icon,
  );
}

const _quickMeals = [
  _QuickMealPreset('Batido Proteína + Plátano', 'POST_WORKOUT', 260, 28, 30, 3, Icons.blender_rounded),
  _QuickMealPreset('Pollo con Arroz Basmati', 'LUNCH', 620, 50, 72, 12, Icons.rice_bowl_rounded),
  _QuickMealPreset('Avena Proteica + Fruta', 'BREAKFAST', 440, 32, 54, 10, Icons.breakfast_dining_rounded),
  _QuickMealPreset('Salmón + Patata + Verdura', 'DINNER', 580, 42, 46, 22, Icons.set_meal_rounded),
  _QuickMealPreset('Yogur Griego + Nueces', 'SNACK', 290, 22, 18, 14, Icons.icecream_rounded),
  _QuickMealPreset('Tortilla 3 Huevos + Tostada', 'BREAKFAST', 410, 27, 28, 20, Icons.egg_alt_rounded),
];

const _mealLabels = {
  'BREAKFAST': 'Desayuno',
  'LUNCH': 'Comida',
  'DINNER': 'Cena',
  'SNACK': 'Snack',
  'PRE_WORKOUT': 'Pre-entreno',
  'POST_WORKOUT': 'Post-entreno',
};

const _stepsDailyGoal = 10000;

class WellnessScreen extends ConsumerStatefulWidget {
  const WellnessScreen({super.key});

  @override
  ConsumerState<WellnessScreen> createState() => _WellnessScreenState();
}

class _WellnessScreenState extends ConsumerState<WellnessScreen> {
  bool _saving = false;
  int _dayOffset = 0; // 0 = today, -1 = yesterday, ...
  _TrendMetric _selectedMetric = _TrendMetric.readiness;

  bool get _isToday => _dayOffset == 0;

  DateTime get _selectedDateTime {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).add(Duration(days: _dayOffset));
  }

  String get _selectedDateStr => _isoDate(_selectedDateTime);
  String? get _mutationDateParam => _isToday ? null : _selectedDateStr;

  String get _daySwitcherTitle {
    final dt = _selectedDateTime;
    final short = '${dt.day} ${_shortMonthsEs[dt.month - 1]}';
    if (_dayOffset == 0) return 'Hoy · $short';
    if (_dayOffset == -1) return 'Ayer · $short';
    return short;
  }

  Future<void> _refresh() async {
    if (_isToday) {
      ref.invalidate(wellnessOverviewProvider);
      await ref.read(wellnessOverviewProvider.future).then<void>((_) {}, onError: (_) {});
    } else {
      final date = _selectedDateStr;
      ref.invalidate(_wellnessByDateProvider(date));
      await ref.read(_wellnessByDateProvider(date).future).then<void>((_) {}, onError: (_) {});
    }
  }

  Future<void> _mutate(Future<WellnessOverview> Function() action, {String? toast}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      ref.invalidate(wellnessOverviewProvider);
      if (!_isToday) {
        ref.invalidate(_wellnessByDateProvider(_selectedDateStr));
      }
      if (mounted && toast != null) {
        AppTheme.tap();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(toast)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _shiftDay(int delta) {
    if (_saving) return;
    final next = (_dayOffset + delta).clamp(-30, 0);
    if (next == _dayOffset) return;
    AppTheme.tap();
    setState(() => _dayOffset = next);
  }

  void _openAddMealSheet() {
    if (_saving) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddMealSheet(
        onSave: ({
          required String mealType,
          required String name,
          required int calories,
          required int proteinG,
          required int carbsG,
          required int fatG,
        }) {
          _mutate(
            () => ref.read(wellnessRepositoryProvider).addMeal(
                  date: _mutationDateParam,
                  mealType: mealType,
                  name: name,
                  calories: calories,
                  proteinG: proteinG,
                  carbsG: carbsG,
                  fatG: fatG,
                ),
            toast: 'Comida registrada (+$calories kcal)',
          );
        },
      ),
    );
  }

  void _openBiometricsSheet(DailyWellness d) {
    if (_saving) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _BiometricsSheet(
        initial: d,
        onSave: ({
          double? sleepHours,
          required int energyLevel,
          required int stressLevel,
          int? sorenessLevel,
          double? bodyWeightKg,
          int? steps,
          String? notes,
        }) {
          _mutate(
            () => ref.read(wellnessRepositoryProvider).updateMetrics(
                  date: _mutationDateParam,
                  sleepHours: sleepHours,
                  energyLevel: energyLevel,
                  stressLevel: stressLevel,
                  sorenessLevel: sorenessLevel,
                  bodyWeightKg: bodyWeightKg,
                  steps: steps,
                  notes: notes,
                ),
            toast: 'Biometría diaria guardada',
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final overviewAsync = _isToday
        ? ref.watch(wellnessOverviewProvider)
        : ref.watch(_wellnessByDateProvider(_selectedDateStr));
    final orgs = ref.watch(myOrganizationsProvider).valueOrNull;
    OrganizationSummary? corporateOrg;
    if (orgs != null) {
      for (final org in orgs) {
        if (org.isCorporate) {
          corporateOrg = org;
          break;
        }
      }
    }
    final brand = BrandTheme.of(context);
    final showFab = overviewAsync.hasValue && !overviewAsync.hasError;

    return Scaffold(
      appBar: AppBar(
        leading: Navigator.canPop(context)
            ? null
            : IconButton(
                tooltip: 'Volver al inicio',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => context.go('/'),
              ),
        title: const Text('Nutrición & Bienestar'),
        actions: [
          if (_saving)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            ),
        ],
      ),
      floatingActionButton: showFab
          ? FloatingActionButton.extended(
              onPressed: _saving ? null : _openAddMealSheet,
              backgroundColor: _saving ? AppTheme.cardHigh : brand.primary,
              foregroundColor: _saving ? AppTheme.textMuted : brand.onPrimary,
              icon: const Icon(Icons.restaurant_rounded),
              label: const Text('Añadir comida'),
            )
          : null,
      body: RefreshIndicator(
        color: brand.primary,
        backgroundColor: AppTheme.card,
        onRefresh: _refresh,
        child: overviewAsync.when(
          loading: () => const SkeletonList(),
          error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: _refresh),
          data: (overview) => LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop = constraints.maxWidth >= 960;
              final hPad = constraints.maxWidth < 400 ? 16.0 : 20.0;
              final d = overview.today;

              final daySwitcher = _buildDaySwitcher(brand);
              final readinessCard = _buildReadinessHero(overview, d);
              final hydrationCard = _buildHydrationCard(d);
              final macrosCard = _buildMacrosSection(d);
              final trendCard = _buildSevenDayTrendSection(overview);
              final quickMeals = _buildQuickMealsSection();
              final loggedMeals = _buildLoggedMealsSection(overview);
              final privacyFooter = corporateOrg != null
                  ? _CorporatePrivacyCard(org: corporateOrg)
                  : const SizedBox.shrink();

              if (isDesktop) {
                return ListView(
                  padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 110),
                  children: [
                    ResponsiveContainer(
                      maxWidth: 1200,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          daySwitcher,
                          const SizedBox(height: 16),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 7,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    readinessCard,
                                    const SizedBox(height: 12),
                                    macrosCard,
                                    const SizedBox(height: 6),
                                    trendCard,
                                  ],
                                ),
                              ),
                              const SizedBox(width: 20),
                              Expanded(
                                flex: 5,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    hydrationCard,
                                    quickMeals,
                                    loggedMeals,
                                    if (corporateOrg != null) ...[
                                      const SizedBox(height: 8),
                                      privacyFooter,
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }

              return ListView(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 110),
                children: [
                  ResponsiveContainer(
                    maxWidth: 760,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        daySwitcher,
                        const SizedBox(height: 12),
                        readinessCard,
                        const SizedBox(height: 14),
                        hydrationCard,
                        macrosCard,
                        quickMeals,
                        loggedMeals,
                        trendCard,
                        if (corporateOrg != null) ...[
                          const SizedBox(height: 8),
                          privacyFooter,
                        ],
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

  Widget _buildDaySwitcher(BrandTheme brand) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Día anterior',
            icon: const Icon(Icons.chevron_left_rounded),
            visualDensity: VisualDensity.compact,
            onPressed: (_saving || _dayOffset <= -30) ? null : () => _shiftDay(-1),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: (_saving || _isToday)
                  ? null
                  : () {
                      AppTheme.tap();
                      setState(() => _dayOffset = 0);
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.calendar_today_rounded,
                      size: 14,
                      color: _isToday ? brand.secondary : AppTheme.warning,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        _daySwitcherTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                    ),
                    if (!_isToday) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: brand.primary.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Ir a hoy',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: brand.primary),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Día siguiente',
            icon: const Icon(Icons.chevron_right_rounded),
            visualDensity: VisualDensity.compact,
            onPressed: (_saving || _isToday) ? null : () => _shiftDay(1),
          ),
        ],
      ),
    );
  }

  Widget _buildReadinessHero(WellnessOverview overview, DailyWellness d) {
    final readinessColor = readinessTierColor(d.readinessScore);
    final readinessGrad = readinessTierGradient(d.readinessScore);
    final stepsFraction = (d.steps / _stepsDailyGoal).clamp(0.0, 1.0);
    final stressColor = _stressTierColor(d.stressLevel);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          colors: [
            Color.lerp(AppTheme.cardHigh, readinessColor, 0.18) ?? AppTheme.cardHigh,
            AppTheme.card,
            AppTheme.surface,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: readinessColor.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProgressRing(
                value: d.readinessScore / 100.0,
                size: 92,
                stroke: 9,
                gradient: readinessGrad,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${d.readinessScore}', style: AppTheme.display(30, color: readinessColor)),
                    Text('ÍNDICE', style: AppTheme.label.copyWith(fontSize: 9)),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _isToday ? 'BIENESTAR INTEGRAL HOY' : 'BIENESTAR · ${_shortDateEs(d.date).toUpperCase()}',
                            style: AppTheme.label.copyWith(color: readinessColor),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (d.wellnessXpEarnedToday > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.success.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppTheme.success.withValues(alpha: 0.5)),
                            ),
                            child: Text(
                              '+${d.wellnessXpEarnedToday} XP',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.success,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      d.readinessLabel.isNotEmpty ? d.readinessLabel : 'Estado diario registrado',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5),
                    ),
                    if (overview.coachInsight.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        overview.coachInsight,
                        style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.35),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Core biometrics row 1: Sleep, Energy, Stress, Weight
          Row(
            children: [
              _miniMetric(
                Icons.bedtime_rounded,
                d.sleepHours > 0 ? '${d.sleepHours.toStringAsFixed(1)} h' : '--',
                'Sueño',
                AppTheme.primary,
              ),
              const SizedBox(width: 6),
              _miniMetric(Icons.bolt_rounded, '${d.energyLevel}/5', 'Energía', AppTheme.success),
              const SizedBox(width: 6),
              _miniMetric(Icons.psychology_rounded, '${d.stressLevel}/5', 'Estrés', stressColor),
              const SizedBox(width: 6),
              _miniMetric(
                Icons.monitor_weight_rounded,
                d.bodyWeightKg != null ? '${d.bodyWeightKg!.toStringAsFixed(1)} kg' : '--',
                'Peso',
                AppTheme.accent,
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Steps progress bar + optional Soreness/Notes summary
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.surface.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.directions_walk_rounded, size: 16, color: AppTheme.accent),
                    const SizedBox(width: 6),
                    const Text('Pasos', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    Text(
                      '${d.steps} / $_stepsDailyGoal',
                      style: AppTheme.display(17, color: stepsFraction >= 1 ? AppTheme.success : AppTheme.textPrimary),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${(stepsFraction * 100).round()}%',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: stepsFraction >= 1 ? AppTheme.success : AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: stepsFraction,
                    minHeight: 6,
                    backgroundColor: AppTheme.card,
                    valueColor: AlwaysStoppedAnimation(
                      stepsFraction >= 1 ? AppTheme.success : AppTheme.accent,
                    ),
                  ),
                ),
                if (d.sorenessLevel != null || (d.notes != null && d.notes!.trim().isNotEmpty)) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (d.sorenessLevel != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: _stressTierColor(d.sorenessLevel!).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _stressTierColor(d.sorenessLevel!).withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            'Agujetas ${d.sorenessLevel}/5',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _stressTierColor(d.sorenessLevel!),
                            ),
                          ),
                        ),
                      if (d.notes != null && d.notes!.trim().isNotEmpty)
                        Text(
                          d.notes!.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _saving ? null : () => _openBiometricsSheet(d),
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: const Text('Actualizar biometría y sueño'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHydrationCard(DailyWellness d) {
    return AppCard(
      glow: AppTheme.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconBadge(Icons.water_drop_rounded, size: 40, gradient: AppTheme.brandGradient),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('HIDRATACIÓN', style: AppTheme.label),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${d.waterMl} / ${d.waterTargetMl} ml',
                        style: AppTheme.display(26, color: AppTheme.accent),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text('${(d.waterProgress * 100).round()}%', style: AppTheme.display(22)),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: d.waterProgress,
              minHeight: 9,
              backgroundColor: AppTheme.surface,
              valueColor: const AlwaysStoppedAnimation(AppTheme.accent),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                  ),
                  onPressed: (_saving || d.waterMl <= 0)
                      ? null
                      : () {
                          final removed = math.min(250, d.waterMl);
                          _mutate(
                            () => ref.read(wellnessRepositoryProvider).updateMetrics(
                                  date: _mutationDateParam,
                                  addWaterMl: -250,
                                ),
                            toast: '-$removed ml de agua',
                          );
                        },
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('-250 ml'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                  ),
                  onPressed: _saving
                      ? null
                      : () => _mutate(
                            () => ref.read(wellnessRepositoryProvider).updateMetrics(
                                  date: _mutationDateParam,
                                  addWaterMl: 250,
                                ),
                            toast: '+250 ml de agua',
                          ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('+250 ml'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                  ),
                  onPressed: _saving
                      ? null
                      : () => _mutate(
                            () => ref.read(wellnessRepositoryProvider).updateMetrics(
                                  date: _mutationDateParam,
                                  addWaterMl: 500,
                                ),
                            toast: '+500 ml de agua',
                          ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('+500 ml'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMacrosSection(DailyWellness d) {
    final hasTarget = d.caloriesTarget > 0;
    final surplus = d.caloriesConsumed - d.caloriesTarget;
    final hasSurplus = hasTarget && surplus > 0;
    final highSurplus = hasTarget && surplus > 350;
    final statusColor = !hasTarget
        ? AppTheme.textSecondary
        : hasSurplus
            ? (highSurplus ? AppTheme.error : AppTheme.warning)
            : (surplus == 0 ? AppTheme.success : AppTheme.textSecondary);
    final statusText = !hasTarget
        ? 'Sin objetivo calórico configurado'
        : hasSurplus
            ? '+$surplus kcal sobre objetivo'
            : surplus == 0
                ? 'Objetivo calórico cubierto'
                : _isToday
                    ? 'Te quedan ${-surplus} kcal hoy'
                    : 'Faltaron ${-surplus} kcal ese día';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Calorías y Macros'),
        AppCard(
          glow: highSurplus ? AppTheme.error : (hasSurplus ? AppTheme.warning : null),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ProgressRing(
                    value: d.caloriesProgress,
                    size: 74,
                    stroke: 7,
                    gradient: hasSurplus
                        ? LinearGradient(
                            colors: [
                              highSurplus ? AppTheme.error : AppTheme.warning,
                              AppTheme.fire,
                            ],
                          )
                        : AppTheme.fireGradient,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${d.caloriesConsumed}', style: AppTheme.display(20)),
                        Text('KCAL', style: AppTheme.label.copyWith(fontSize: 8)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Objetivo: ${d.caloriesTarget} kcal',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (hasSurplus) ...[
                              Icon(Icons.warning_amber_rounded, size: 15, color: statusColor),
                              const SizedBox(width: 5),
                            ],
                            Expanded(
                              child: Text(
                                statusText,
                                style: TextStyle(
                                  color: statusColor,
                                  fontSize: 12.5,
                                  fontWeight: hasSurplus ? FontWeight.w700 : FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _macroBar('Proteína', d.proteinG, d.proteinTargetG, d.proteinProgress, AppTheme.success),
              const SizedBox(height: 10),
              _macroBar('Carbohidratos', d.carbsG, d.carbsTargetG, d.carbsProgress, AppTheme.accent),
              const SizedBox(height: 10),
              _macroBar('Grasas', d.fatG, d.fatTargetG, d.fatProgress, AppTheme.warning),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSevenDayTrendSection(WellnessOverview overview) {
    final sorted = [...overview.recentDays]..sort((a, b) => a.date.compareTo(b.date));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Tendencia 7 días'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final m in _TrendMetric.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(m.label),
                          selected: _selectedMetric == m,
                          onSelected: (_) {
                            AppTheme.tap();
                            setState(() => _selectedMetric = m);
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _WellnessTrendChart(days: sorted, metric: _selectedMetric),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildQuickMealsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Registro rápido (1 toque)'),
        SizedBox(
          height: 122,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _quickMeals.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) {
              final m = _quickMeals[i];
              return SizedBox(
                width: 184,
                child: Opacity(
                  opacity: _saving ? 0.55 : 1.0,
                  child: AppCard(
                    margin: EdgeInsets.zero,
                    padding: const EdgeInsets.all(12),
                    onTap: _saving
                        ? null
                        : () => _mutate(
                              () => ref.read(wellnessRepositoryProvider).addMeal(
                                    date: _mutationDateParam,
                                    mealType: m.mealType,
                                    name: m.name,
                                    calories: m.calories,
                                    proteinG: m.protein,
                                    carbsG: m.carbs,
                                    fatG: m.fat,
                                  ),
                              toast: '${m.name} añadido (+${m.calories} kcal)',
                            ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(m.icon, size: 18, color: AppTheme.accent),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                m.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${m.calories} kcal · ${m.protein}g P · ${m.carbs}g C',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLoggedMealsSection(WellnessOverview overview) {
    final title = _isToday
        ? 'Comidas de hoy (${overview.meals.length})'
        : 'Comidas · ${_shortDateEs(overview.today.date)} (${overview.meals.length})';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title,
          action: 'Añadir',
          onAction: _saving ? null : _openAddMealSheet,
        ),
        if (overview.meals.isEmpty)
          const AppCard(
            child: Text(
              'Todavía no has registrado comidas este día. Usa un acceso rápido arriba o pulsa "Añadir comida".',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
          )
        else
          for (final meal in overview.meals)
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _mealLabels[meal.mealType] ?? meal.mealType,
                          style: AppTheme.label.copyWith(fontSize: 10, color: AppTheme.accent),
                        ),
                        Text(meal.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                        Text(
                          '${meal.calories} kcal · ${meal.proteinG}g P · ${meal.carbsG}g C · ${meal.fatG}g G',
                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Eliminar comida',
                    icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.textSecondary, size: 20),
                    onPressed: _saving
                        ? null
                        : () => _mutate(
                              () => ref.read(wellnessRepositoryProvider).deleteMeal(meal.id),
                              toast: 'Comida eliminada',
                            ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _miniMetric(IconData icon, String value, String label, Color color) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: AppTheme.display(17, color: Colors.white),
                  maxLines: 1,
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 9.5, color: AppTheme.textSecondary),
              ),
            ],
          ),
        ),
      );

  Widget _macroBar(String label, int current, int target, double fraction, Color color) => Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              Text(
                '${current}g / ${target}g',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 7,
              backgroundColor: AppTheme.surface,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ],
      );
}

class _WellnessTrendChart extends StatelessWidget {
  final List<DailyWellness> days;
  final _TrendMetric metric;

  const _WellnessTrendChart({required this.days, required this.metric});

  double? _extract(DailyWellness d) => switch (metric) {
        _TrendMetric.readiness => d.readinessScore.toDouble(),
        _TrendMetric.weight => d.bodyWeightKg,
        _TrendMetric.calories => d.caloriesConsumed.toDouble(),
        _TrendMetric.sleep => d.sleepHours,
      };

  String _formatValue(double v) => switch (metric) {
        _TrendMetric.readiness => '${v.round()}/100',
        _TrendMetric.weight => '${v.toStringAsFixed(1)} kg',
        _TrendMetric.calories => '${v.round()} kcal',
        _TrendMetric.sleep => '${v.toStringAsFixed(1)} h',
      };

  @override
  Widget build(BuildContext context) {
    final points = <(DailyWellness day, double value)>[];
    for (final d in days) {
      final v = _extract(d);
      if (v != null) points.add((d, v));
    }

    if (points.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppTheme.surface,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.border),
              ),
              child: const Icon(Icons.timeline_rounded, size: 19, color: AppTheme.textMuted),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                metric == _TrendMetric.weight
                    ? 'Registra tu peso corporal en Biometría para ver la tendencia de 7 días.'
                    : 'Tus últimos 7 días aparecerán aquí conforme registres tu progreso.',
                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
              ),
            ),
          ],
        ),
      );
    }

    final vals = points.map((p) => p.$2);
    final rawMin = vals.reduce(math.min);
    final rawMax = vals.reduce(math.max);
    final double minY;
    final double maxY;
    if (metric == _TrendMetric.readiness) {
      minY = 0;
      maxY = 100;
    } else {
      final spread = rawMax - rawMin;
      final pad = spread < 1 ? (metric == _TrendMetric.calories ? 200.0 : 2.0) : spread * 0.2;
      minY = math.max(0.0, (rawMin - pad).floorToDouble());
      maxY = (rawMax + pad).ceilToDouble();
    }

    final accent = metric.color;
    final secondary = metric == _TrendMetric.readiness ? AppTheme.accent : AppTheme.primary;

    return SizedBox(
      height: 185,
      child: LineChart(
        LineChartData(
          minX: points.length == 1 ? -0.5 : 0.0,
          maxX: points.length == 1 ? 0.5 : (points.length - 1).toDouble(),
          minY: minY,
          maxY: maxY <= minY ? minY + 10 : maxY,
          lineBarsData: [
            LineChartBarData(
              spots: [
                for (var i = 0; i < points.length; i++) FlSpot(i.toDouble(), points[i].$2),
              ],
              isCurved: points.length > 2,
              preventCurveOverShooting: true,
              gradient: LinearGradient(colors: [accent, secondary]),
              barWidth: 3,
              isStrokeCapRound: true,
              dotData: FlDotData(
                show: true,
                getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                  radius: 3.8,
                  color: accent,
                  strokeWidth: 2,
                  strokeColor: AppTheme.card,
                ),
              ),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  colors: [
                    accent.withValues(alpha: 0.26),
                    accent.withValues(alpha: 0.0),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ],
          titlesData: FlTitlesData(
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                interval: 1,
                getTitlesWidget: (v, _) {
                  final i = v.round();
                  if ((v - i).abs() > 0.01 || i < 0 || i >= points.length) {
                    return const SizedBox.shrink();
                  }
                  if (points.length > 5 && i.isOdd && i != points.length - 1) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      _shortDateEs(points[i].$1.date),
                      style: const TextStyle(fontSize: 9.5, color: AppTheme.textSecondary),
                    ),
                  );
                },
              ),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 38,
                getTitlesWidget: (v, meta) {
                  if (v == meta.min || v == meta.max) return const SizedBox.shrink();
                  final text = metric == _TrendMetric.sleep || metric == _TrendMetric.weight
                      ? (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1))
                      : '${v.round()}';
                  return Text(
                    text,
                    style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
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
            getDrawingHorizontalLine: (_) => FlLine(
              color: AppTheme.border.withValues(alpha: 0.45),
              strokeWidth: 1,
              dashArray: const [4, 4],
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              tooltipBgColor: AppTheme.cardHigh,
              tooltipRoundedRadius: 12,
              tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              tooltipBorder: BorderSide(color: accent.withValues(alpha: 0.6)),
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItems: (spots) => spots.map((s) {
                final idx = s.x.round();
                final dateStr = idx >= 0 && idx < points.length
                    ? _shortDateEs(points[idx].$1.date)
                    : '';
                return LineTooltipItem(
                  _formatValue(s.y),
                  const TextStyle(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                  children: [
                    if (dateStr.isNotEmpty)
                      TextSpan(
                        text: '\n$dateStr',
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w600,
                          fontSize: 10.5,
                        ),
                      ),
                  ],
                );
              }).toList(),
            ),
          ),
        ),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
  }
}

class _CorporatePrivacyCard extends StatelessWidget {
  final OrganizationSummary org;

  const _CorporatePrivacyCard({required this.org});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppTheme.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.verified_user_rounded, size: 18, color: AppTheme.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Privacidad Corporativa',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                const SizedBox(height: 3),
                Text(
                  org.myShareWellnessAggregate
                      ? 'Tus comidas, peso y notas son 100% privados. ${org.name} solo ve promedios anónimos por departamento.'
                      : 'Tus datos de nutrición, peso y sueño son estrictamente privados y no se comparten con ${org.name}.',
                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11.5, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AddMealSheet extends StatefulWidget {
  final void Function({
    required String mealType,
    required String name,
    required int calories,
    required int proteinG,
    required int carbsG,
    required int fatG,
  }) onSave;

  const _AddMealSheet({required this.onSave});

  @override
  State<_AddMealSheet> createState() => _AddMealSheetState();
}

class _AddMealSheetState extends State<_AddMealSheet> {
  final _nameCtrl = TextEditingController();
  final _kcalCtrl = TextEditingController(text: '450');
  final _protCtrl = TextEditingController(text: '35');
  final _carbCtrl = TextEditingController(text: '45');
  final _fatCtrl = TextEditingController(text: '12');
  String _mealType = 'LUNCH';
  String? _nameError;
  String? _kcalError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _kcalCtrl.dispose();
    _protCtrl.dispose();
    _carbCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    final rawKcal = int.tryParse(_kcalCtrl.text.trim());
    final String? nameErr = name.isEmpty
        ? 'Introduce el nombre de la comida'
        : (name.length > 120 ? 'Máximo 120 caracteres' : null);
    final String? kcalErr = (rawKcal == null || rawKcal < 0) ? 'Kcal inválidas' : null;
    if (nameErr != null || kcalErr != null) {
      setState(() {
        _nameError = nameErr;
        _kcalError = kcalErr;
      });
      return;
    }
    final clampedKcal = rawKcal!.clamp(0, 5000);
    final clampedProt = (int.tryParse(_protCtrl.text.trim()) ?? 0).clamp(0, 300);
    final clampedCarb = (int.tryParse(_carbCtrl.text.trim()) ?? 0).clamp(0, 600);
    final clampedFat = (int.tryParse(_fatCtrl.text.trim()) ?? 0).clamp(0, 250);

    Navigator.of(context).pop();
    widget.onSave(
      mealType: _mealType,
      name: name,
      calories: clampedKcal,
      proteinG: clampedProt,
      carbsG: clampedCarb,
      fatG: clampedFat,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Añadir comida', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _mealLabels.entries
                    .map(
                      (e) => ChoiceChip(
                        label: Text(e.value),
                        selected: _mealType == e.key,
                        onSelected: (_) => setState(() => _mealType = e.key),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                maxLength: 120,
                onChanged: (_) {
                  if (_nameError != null) setState(() => _nameError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Nombre de la comida',
                  hintText: 'Ej: Bowl de pavo y quinoa',
                  counterText: '',
                  errorText: _nameError,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _kcalCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) {
                        if (_kcalError != null) setState(() => _kcalError = null);
                      },
                      decoration: InputDecoration(labelText: 'Kcal', errorText: _kcalError),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _protCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Prot (g)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _carbCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Carbs (g)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _fatCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Grasa (g)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              GradientButton(
                label: 'Guardar comida',
                icon: Icons.check_rounded,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BiometricsSheet extends StatefulWidget {
  final DailyWellness initial;
  final void Function({
    double? sleepHours,
    required int energyLevel,
    required int stressLevel,
    int? sorenessLevel,
    double? bodyWeightKg,
    int? steps,
    String? notes,
  }) onSave;

  const _BiometricsSheet({required this.initial, required this.onSave});

  @override
  State<_BiometricsSheet> createState() => _BiometricsSheetState();
}

class _BiometricsSheetState extends State<_BiometricsSheet> {
  late double _sleep;
  late bool _sleepTouched;
  late int _energy;
  late int _stress;
  int? _soreness;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _stepsCtrl;
  late final TextEditingController _notesCtrl;
  String? _weightError;
  String? _stepsError;

  @override
  void initState() {
    super.initState();
    final d = widget.initial;
    _sleepTouched = d.sleepHours > 0;
    _sleep = d.sleepHours > 0 ? d.sleepHours.clamp(0.0, 12.0) : 7.5;
    _energy = d.energyLevel.clamp(1, 5);
    _stress = d.stressLevel.clamp(1, 5);
    _soreness = d.sorenessLevel?.clamp(1, 5);
    _weightCtrl = TextEditingController(
      text: d.bodyWeightKg != null ? d.bodyWeightKg!.toStringAsFixed(1) : '',
    );
    _stepsCtrl = TextEditingController(text: '${d.steps}');
    _notesCtrl = TextEditingController(text: d.notes ?? '');
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _stepsCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final rawWeight = _weightCtrl.text.trim().replaceAll(',', '.');
    final parsedWeight = rawWeight.isEmpty ? null : double.tryParse(rawWeight);
    final String? weightErr =
        rawWeight.isNotEmpty && (parsedWeight == null || parsedWeight < 30.0 || parsedWeight > 250.0)
            ? 'Entre 30 y 250 kg'
            : null;

    final rawSteps = _stepsCtrl.text.trim();
    final parsedStepsRaw = rawSteps.isEmpty ? null : int.tryParse(rawSteps);
    final String? stepsErr =
        rawSteps.isNotEmpty && (parsedStepsRaw == null || parsedStepsRaw < 0 || parsedStepsRaw > 100000)
            ? 'Entre 0 y 100.000'
            : null;

    if (weightErr != null || stepsErr != null) {
      setState(() {
        _weightError = weightErr;
        _stepsError = stepsErr;
      });
      return;
    }

    final trimmedNotes = _notesCtrl.text.trim();
    final hadInitialNotes = widget.initial.notes != null && widget.initial.notes!.trim().isNotEmpty;
    final String? notesPayload = trimmedNotes.isNotEmpty
        ? trimmedNotes
        : (hadInitialNotes ? '' : null);

    Navigator.of(context).pop();
    widget.onSave(
      sleepHours: _sleepTouched ? _sleep : null,
      energyLevel: _energy,
      stressLevel: _stress,
      sorenessLevel: _soreness,
      bodyWeightKg: parsedWeight,
      steps: parsedStepsRaw?.clamp(0, 100000),
      notes: notesPayload,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Sueño, Energía y Biometría', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(
                    child: Text('Horas de sueño', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _sleepTouched ? '${_sleep.toStringAsFixed(1)} h' : 'Sin registrar',
                    style: AppTheme.display(
                      20,
                      color: _sleepTouched ? AppTheme.accent : AppTheme.textMuted,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _sleep.clamp(0.0, 12.0),
                min: 0.0,
                max: 12.0,
                divisions: 24,
                activeColor: _sleepTouched ? AppTheme.accent : AppTheme.textMuted,
                onChangeStart: (_) {
                  if (!_sleepTouched) setState(() => _sleepTouched = true);
                },
                onChanged: (v) => setState(() {
                  _sleep = v;
                  _sleepTouched = true;
                }),
              ),
              Row(
                children: [
                  const Expanded(
                    child: Text('Nivel de energía', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  Text('$_energy / 5', style: AppTheme.display(20, color: AppTheme.success)),
                ],
              ),
              Slider(
                value: _energy.toDouble(),
                min: 1,
                max: 5,
                divisions: 4,
                onChanged: (v) => setState(() => _energy = v.round()),
              ),
              Row(
                children: [
                  const Expanded(
                    child: Text('Nivel de estrés', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  Text('$_stress / 5', style: AppTheme.display(20, color: _stressTierColor(_stress))),
                ],
              ),
              Slider(
                value: _stress.toDouble(),
                min: 1,
                max: 5,
                divisions: 4,
                onChanged: (v) => setState(() => _stress = v.round()),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Expanded(
                    child: Text('Agujetas / fatiga muscular', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _soreness != null ? '$_soreness / 5' : 'Opcional',
                    style: AppTheme.display(
                      18,
                      color: _soreness != null ? _stressTierColor(_soreness!) : AppTheme.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (var lvl = 1; lvl <= 5; lvl++)
                    ChoiceChip(
                      label: Text('$lvl'),
                      selected: _soreness == lvl,
                      onSelected: (selected) => setState(() => _soreness = selected ? lvl : null),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _weightCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) {
                        if (_weightError != null) setState(() => _weightError = null);
                      },
                      decoration: InputDecoration(
                        labelText: 'Peso corporal (kg)',
                        errorText: _weightError,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _stepsCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) {
                        if (_stepsError != null) setState(() => _stepsError = null);
                      },
                      decoration: InputDecoration(
                        labelText: 'Pasos hoy',
                        errorText: _stepsError,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                maxLines: 2,
                maxLength: 400,
                decoration: const InputDecoration(
                  labelText: 'Notas del día (opcional)',
                  hintText: 'Ej: Molestia leve en hombro, dormí del tirón...',
                ),
              ),
              const SizedBox(height: 12),
              GradientButton(
                label: 'Actualizar estado diario',
                icon: Icons.favorite_rounded,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
