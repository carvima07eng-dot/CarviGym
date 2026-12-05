import 'dart:async';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../models/body_measurement.dart';
import '../../models/organization.dart';
import '../../models/wellness.dart';
import '../../providers/auth_provider.dart';
import '../../providers/gamification_provider.dart';
import '../../providers/organization_provider.dart';
import '../../providers/progress_provider.dart';
import '../../providers/stats_provider.dart';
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

LinearGradient readinessTierGradient(int score, {BrandTheme? brand}) {
  final primary = readinessTierColor(score);
  final secondary = switch (score) {
    >= 80 => AppTheme.accent,
    >= 60 => brand?.primary ?? AppTheme.primary,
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
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return WellnessOverview.empty(date: date);
  return ref.read(wellnessRepositoryProvider).getToday(date: date);
});

enum _TrendMetric {
  readiness('Recuperación', ''),
  weight('Peso (kg)', ' kg'),
  calories('Calorías', ' kcal'),
  sleep('Sueño (h)', ' h');

  final String label;
  final String unit;
  const _TrendMetric(this.label, this.unit);

  Color colorFor(BrandTheme brand) => switch (this) {
        _TrendMetric.readiness => AppTheme.success,
        _TrendMetric.weight => brand.secondary,
        _TrendMetric.calories => AppTheme.fire,
        _TrendMetric.sleep => brand.primary,
      };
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

const _fallbackQuickMeals = [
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

IconData _iconForMealType(String mealType) => switch (mealType.toUpperCase()) {
      'BREAKFAST' => Icons.breakfast_dining_rounded,
      'LUNCH' => Icons.rice_bowl_rounded,
      'DINNER' => Icons.set_meal_rounded,
      'PRE_WORKOUT' => Icons.bolt_rounded,
      'POST_WORKOUT' => Icons.blender_rounded,
      _ => Icons.restaurant_rounded,
    };

const _stepsDailyGoal = 10000;

class WellnessScreen extends ConsumerStatefulWidget {
  const WellnessScreen({super.key});

  @override
  ConsumerState<WellnessScreen> createState() => _WellnessScreenState();
}

class _WellnessScreenState extends ConsumerState<WellnessScreen> {
  bool _saving = false;
  bool _showAllMeasurements = false;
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
    try {
      ref.invalidate(bodyMeasurementsProvider);
      ref.invalidate(mealPresetsProvider);
      ref.invalidate(recoveryProvider);
      if (_isToday) {
        ref.invalidate(wellnessOverviewProvider);
        await ref.read(wellnessOverviewProvider.future).then<void>((_) {}, onError: (_) {});
      } else {
        final date = _selectedDateStr;
        ref.invalidate(_wellnessByDateProvider(date));
        await ref.read(_wellnessByDateProvider(date).future).then<void>((_) {}, onError: (_) {});
      }
    } catch (_) {}
  }

  Future<void> _mutate(
    Future<WellnessOverview> Function() action, {
    String? toast,
    SnackBarAction? toastAction,
    bool rethrowOnError = false,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      if (!mounted) return;
      ref.invalidate(wellnessOverviewProvider);
      ref.invalidate(recoveryProvider);
      ref.invalidate(strengthStandardsProvider);
      ref.invalidate(trainingHeatmapProvider);
      ref.invalidate(progressProvider);
      ref.invalidate(leagueProvider);
      ref.invalidate(streakProvider);
      if (!_isToday) {
        ref.invalidate(_wellnessByDateProvider(_selectedDateStr));
      }
      if (toast != null) {
        AppTheme.tap();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(toast), action: toastAction));
      }
    } catch (e) {
      if (rethrowOnError) rethrow;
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
    showObsidianSheet<void>(
      context: context,
      useRootNavigator: true,
      maxWidth: 560,
      builder: (_) => _AddMealSheet(
        onSave: ({
          required String mealType,
          required String name,
          required int calories,
          required int proteinG,
          required int carbsG,
          required int fatG,
          required bool saveAsPreset,
        }) async {
          var presetSaved = false;
          var presetFailed = false;
          await _mutate(
            () async {
              final repo = ref.read(wellnessRepositoryProvider);
              final overview = await repo.addMeal(
                date: _mutationDateParam,
                mealType: mealType,
                name: name,
                calories: calories,
                proteinG: proteinG,
                carbsG: carbsG,
                fatG: fatG,
              );
              if (saveAsPreset) {
                try {
                  await repo.createMealPreset(
                    name: name,
                    mealType: mealType,
                    calories: calories,
                    proteinG: proteinG,
                    carbsG: carbsG,
                    fatG: fatG,
                  );
                  presetSaved = true;
                  if (mounted) ref.invalidate(mealPresetsProvider);
                } catch (_) {
                  presetFailed = true;
                }
              }
              return overview;
            },
            rethrowOnError: true,
          );
          if (mounted) {
            final msg = presetSaved
                ? 'Comida registrada y guardada en favoritos (+$calories kcal)'
                : presetFailed
                    ? 'Comida registrada (+$calories kcal), pero no se pudo guardar como favorito'
                    : 'Comida registrada (+$calories kcal)';
            AppTheme.tap();
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(msg)));
          }
        },
      ),
    );
  }

  void _openTdeeCalculatorSheet(DailyWellness d) {
    if (_saving) return;
    showObsidianSheet<void>(
      context: context,
      useRootNavigator: true,
      maxWidth: 600,
      builder: (_) => _TdeeCalculatorSheet(
        initialWeightKg: d.bodyWeightKg,
        onApplied: () {
          if (!mounted) return;
          ref.invalidate(wellnessOverviewProvider);
          ref.invalidate(recoveryProvider);
          if (!_isToday) {
            ref.invalidate(_wellnessByDateProvider(_selectedDateStr));
          }
          AppTheme.celebrate();
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(content: Text('Objetivos TDEE y macros aplicados')),
            );
        },
      ),
    );
  }

  void _openBiometricsSheet(DailyWellness d) {
    if (_saving) return;
    showObsidianSheet<void>(
      context: context,
      useRootNavigator: true,
      maxWidth: 560,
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
        }) async {
          await _mutate(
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
            rethrowOnError: true,
          );
        },
      ),
    );
  }

  Future<void> _deleteLoggedMeal(NutritionEntry meal) async {
    if (_saving) return;
    final ok = await showObsidianConfirmDialog(
      context: context,
      title: 'Eliminar comida',
      message: '¿Quitar "${meal.name}" (${meal.calories} kcal) del registro del día?',
      confirmLabel: 'Eliminar',
      cancelLabel: 'Cancelar',
      icon: Icons.delete_outline_rounded,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    await _mutate(
      () => ref.read(wellnessRepositoryProvider).deleteMeal(meal.id),
      toast: 'Comida eliminada',
      toastAction: SnackBarAction(
        label: 'Deshacer',
        onPressed: () {
          if (!mounted) return;
          unawaited(_mutate(
            () => ref.read(wellnessRepositoryProvider).addMeal(
                  date: meal.logDate.isNotEmpty ? meal.logDate : _mutationDateParam,
                  mealType: meal.mealType,
                  name: meal.name,
                  calories: meal.calories,
                  proteinG: meal.proteinG,
                  carbsG: meal.carbsG,
                  fatG: meal.fatG,
                ),
            toast: '${meal.name} restaurada',
          ));
        },
      ),
    );
  }

  Future<void> _deleteMealPreset(MealPreset preset) async {
    if (_saving || preset.global) return;
    final ok = await showObsidianConfirmDialog(
      context: context,
      title: 'Eliminar favorito',
      message: 'Se quitará "${preset.name}" de tus plantillas rápidas.',
      confirmLabel: 'Eliminar',
      cancelLabel: 'Cancelar',
      icon: Icons.bookmark_remove_rounded,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref.read(wellnessRepositoryProvider).deleteMealPreset(preset.id);
      if (!mounted) return;
      ref.invalidate(mealPresetsProvider);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Plantilla eliminada')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _mutateMeasurement(
    Future<BodyMeasurementOverview> Function() action, {
    String? toast,
    bool rethrowOnError = false,
  }) async {
    if (_saving) return false;
    setState(() => _saving = true);
    try {
      await action();
      if (!mounted) return false;
      ref.invalidate(bodyMeasurementsProvider);
      ref.invalidate(wellnessOverviewProvider);
      ref.invalidate(recoveryProvider);
      ref.invalidate(strengthStandardsProvider);
      ref.invalidate(trainingHeatmapProvider);
      if (!_isToday) {
        ref.invalidate(_wellnessByDateProvider(_selectedDateStr));
      }
      if (toast != null) {
        AppTheme.tap();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(toast)));
      }
      return true;
    } catch (e) {
      if (rethrowOnError) rethrow;
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _openBodyMeasurementSheet(BodyMeasurement? initial) {
    if (_saving) return;
    showObsidianSheet<void>(
      context: context,
      useRootNavigator: true,
      maxWidth: 580,
      builder: (_) => _BodyMeasurementSheet(
        initial: initial,
        onSave: ({
          double? weightKg,
          double? bodyFatPct,
          double? neckCm,
          double? shouldersCm,
          double? chestCm,
          double? waistCm,
          double? hipsCm,
          double? leftBicepCm,
          double? rightBicepCm,
          double? leftThighCm,
          double? rightThighCm,
          double? leftCalfCm,
          double? rightCalfCm,
          String? notes,
        }) async {
          await _mutateMeasurement(
            () => ref.read(wellnessRepositoryProvider).upsertMeasurement(
                  measuredOn: _selectedDateStr,
                  weightKg: weightKg,
                  bodyFatPct: bodyFatPct,
                  neckCm: neckCm,
                  shouldersCm: shouldersCm,
                  chestCm: chestCm,
                  waistCm: waistCm,
                  hipsCm: hipsCm,
                  leftBicepCm: leftBicepCm,
                  rightBicepCm: rightBicepCm,
                  leftThighCm: leftThighCm,
                  rightThighCm: rightThighCm,
                  leftCalfCm: leftCalfCm,
                  rightCalfCm: rightCalfCm,
                  notes: notes,
                ),
            toast: 'Medidas corporales registradas',
            rethrowOnError: true,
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
    final presetsAsync = ref.watch(mealPresetsProvider);
    final measurementsAsync = ref.watch(bodyMeasurementsProvider);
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
    final loadedToday = overviewAsync.valueOrNull?.today;

    return Scaffold(
      appBar: AppBar(
        leading: Navigator.canPop(context)
            ? null
            : IconButton(
                tooltip: 'Volver al inicio',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => context.go('/'),
              ),
        title: const Text(
          'Nutrición & Bienestar',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (loadedToday != null)
            IconButton(
              key: const Key('wellness_tdee_appbar_btn'),
              tooltip: 'Calculadora TDEE',
              icon: const Icon(Icons.calculate_outlined),
              onPressed: _saving ? null : () => _openTdeeCalculatorSheet(loadedToday),
            ),
          if (_saving)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: AppSpinner(size: 18, strokeWidth: 2),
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
      body: HeroAtmosphere(
        height: 240,
        intensity: 0.72,
        child: RefreshIndicator(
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
                final readinessCard = _buildReadinessHero(overview, d, brand);
                final hydrationCard = _buildHydrationCard(d, brand);
                final macrosCard = _buildMacrosSection(overview, d, brand);
                final trendCard = _buildSevenDayTrendSection(overview);
                final quickMeals = _buildQuickMealsSection(presetsAsync, brand);
                final loggedMeals = _buildLoggedMealsSection(overview);
                final measurementsSection = measurementsAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                  data: (bm) => _buildBodyMeasurementsSection(bm, brand),
                );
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
                            const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 7,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      readinessCard,
                                      const SizedBox(height: 8),
                                      macrosCard,
                                      trendCard,
                                      measurementsSection,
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
                  padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 120),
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
                          measurementsSection,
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
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: brand.primary,
                          ),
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

  Widget _buildReadinessHero(WellnessOverview overview, DailyWellness d, BrandTheme brand) {
    final logged = d.wellbeingCheckInLogged;
    final readinessColor = logged ? readinessTierColor(d.readinessScore) : AppTheme.textSecondary;
    final readinessGrad = logged
        ? readinessTierGradient(d.readinessScore, brand: brand)
        : LinearGradient(
            colors: [
              brand.primary.withValues(alpha: 0.45),
              brand.secondary.withValues(alpha: 0.35),
            ],
          );
    final stepsFraction = (d.steps / _stepsDailyGoal).clamp(0.0, 1.0);
    final stressColor = logged ? _stressTierColor(d.stressLevel) : AppTheme.textMuted;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          colors: [
            Color.lerp(AppTheme.cardHigh, readinessColor, logged ? 0.18 : 0.08) ??
                AppTheme.cardHigh,
            AppTheme.card,
            AppTheme.surface,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: logged
              ? readinessColor.withValues(alpha: 0.45)
              : AppTheme.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProgressRing(
                value: logged ? d.readinessScore / 100.0 : 0.0,
                size: 92,
                stroke: 9,
                gradient: readinessGrad,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      logged ? '${d.readinessScore}' : '--',
                      style: AppTheme.display(
                        30,
                        color: logged ? readinessColor : AppTheme.textMuted,
                      ),
                    ),
                    Text(
                      logged ? 'ÍNDICE' : 'PENDIENTE',
                      style: AppTheme.label.copyWith(fontSize: 9),
                    ),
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
                            _isToday
                                ? 'BIENESTAR INTEGRAL HOY'
                                : 'BIENESTAR · ${_shortDateEs(d.date).toUpperCase()}',
                            style: AppTheme.label.copyWith(
                              color: logged ? readinessColor : brand.secondary,
                            ),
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
                    if (!logged)
                      Container(
                        key: const Key('wellness_unlogged_prompt_chip'),
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: brand.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: brand.primary.withValues(alpha: 0.42)),
                        ),
                        child: Text(
                          'Haz tu check-in diario',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: brand.secondary,
                          ),
                        ),
                      )
                    else
                      Text(
                        d.readinessLabel.isNotEmpty
                            ? d.readinessLabel
                            : 'Estado diario registrado',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5),
                      ),
                    if (overview.coachInsight.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        overview.coachInsight,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ] else if (!logged) ...[
                      const SizedBox(height: 4),
                      const Text(
                        'Registra tu sueño, energía y estrés para calcular tu índice real.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Core biometrics row 1: Sleep, Energy, Stress, Weight (honest unlogged state!)
          Row(
            children: [
              _miniMetric(
                Icons.bedtime_rounded,
                logged
                    ? (d.sleepHours > 0 ? '${d.sleepHours.toStringAsFixed(1)} h' : '--')
                    : 'Sin registrar',
                'Sueño',
                logged ? brand.primary : AppTheme.textMuted,
              ),
              const SizedBox(width: 6),
              _miniMetric(
                Icons.bolt_rounded,
                logged ? '${d.energyLevel}/5' : 'Sin registrar',
                'Energía',
                logged ? AppTheme.success : AppTheme.textMuted,
              ),
              const SizedBox(width: 6),
              _miniMetric(
                Icons.psychology_rounded,
                logged ? '${d.stressLevel}/5' : 'Sin registrar',
                'Estrés',
                stressColor,
              ),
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
                      style: AppTheme.display(
                        17,
                        color: stepsFraction >= 1 ? AppTheme.success : AppTheme.textPrimary,
                      ),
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
                AnimatedProgressBar(
                  value: stepsFraction,
                  height: 6,
                  color: stepsFraction >= 1 ? AppTheme.success : AppTheme.accent,
                  trackColor: AppTheme.card,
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

  Widget _buildHydrationCard(DailyWellness d, BrandTheme brand) {
    return AppCard(
      glow: AppTheme.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(Icons.water_drop_rounded, size: 40, gradient: brand.brandGradient),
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
          AnimatedProgressBar(
            value: d.waterProgress,
            height: 9,
            color: AppTheme.accent,
            trackColor: AppTheme.surface,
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

  Widget _buildMacrosSection(WellnessOverview overview, DailyWellness d, BrandTheme brand) {
    final hasTarget = d.caloriesTarget > 0;
    final hasMealsLogged = overview.meals.isNotEmpty || d.caloriesConsumed > 0;
    final surplus = d.caloriesConsumed - d.caloriesTarget;
    final hasSurplus = hasTarget && surplus > 0;
    final highSurplus = hasTarget && surplus > 350;
    final statusColor = !hasTarget || !hasMealsLogged
        ? AppTheme.textSecondary
        : hasSurplus
            ? (highSurplus ? AppTheme.error : AppTheme.warning)
            : (surplus == 0 ? AppTheme.success : AppTheme.textSecondary);
    final statusText = !hasTarget
        ? 'Sin objetivo calórico configurado'
        : !hasMealsLogged
            ? 'Sin comidas registradas aún'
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
        SectionHeader(
          'Calorías y Macros',
          action: 'Calcular TDEE',
          onAction: _saving ? null : () => _openTdeeCalculatorSheet(d),
        ),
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
                        Text(
                          hasMealsLogged ? '${d.caloriesConsumed}' : '--',
                          style: AppTheme.display(20),
                        ),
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

  Widget _buildQuickMealsSection(
    AsyncValue<List<MealPreset>> presetsAsync,
    BrandTheme brand,
  ) {
    final apiPresets = presetsAsync.valueOrNull ?? const <MealPreset>[];
    final useApiPresets = apiPresets.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'Registro rápido (1 toque)',
          action: useApiPresets ? '${apiPresets.length} plantillas' : null,
        ),
        SizedBox(
          height: 124,
          child: ListView.separated(
            key: const Key('wellness_meal_presets_strip'),
            scrollDirection: Axis.horizontal,
            itemCount: useApiPresets ? apiPresets.length : _fallbackQuickMeals.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) {
              if (useApiPresets) {
                final p = apiPresets[i];
                return SizedBox(
                  width: 192,
                  child: Opacity(
                    opacity: _saving ? 0.55 : 1.0,
                    child: AppCard(
                      key: ValueKey('meal-preset-${p.id}'),
                      margin: EdgeInsets.zero,
                      padding: const EdgeInsets.all(12),
                      onTap: _saving
                          ? null
                          : () => _mutate(
                                () async {
                                  final res = await ref
                                      .read(wellnessRepositoryProvider)
                                      .logMealPreset(p.id, date: _mutationDateParam);
                                  if (mounted) ref.invalidate(mealPresetsProvider);
                                  return res;
                                },
                                toast: '${p.name} añadido (+${p.calories} kcal)',
                              ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _iconForMealType(p.mealType),
                                size: 18,
                                color: p.global ? AppTheme.accent : brand.secondary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  p.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              if (!p.global)
                                InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: _saving ? null : () => _deleteMealPreset(p),
                                  child: const Padding(
                                    padding: EdgeInsets.all(2),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 14,
                                      color: AppTheme.textMuted,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!p.global)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(
                                    'FAVORITO',
                                    style: AppTheme.label.copyWith(
                                      fontSize: 8.5,
                                      color: brand.secondary,
                                    ),
                                  ),
                                ),
                              Text(
                                '${p.calories} kcal · ${p.proteinG}g P · ${p.carbsG}g C',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              final m = _fallbackQuickMeals[i];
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
              key: ValueKey('logged-meal-${meal.id}'),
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
                        Text(
                          meal.name,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        Text(
                          '${meal.calories} kcal · ${meal.proteinG}g P · ${meal.carbsG}g C · ${meal.fatG}g G',
                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Eliminar comida',
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: AppTheme.textSecondary,
                      size: 20,
                    ),
                    onPressed: _saving ? null : () => _deleteLoggedMeal(meal),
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
                  style: value == 'Sin registrar'
                      ? const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textMuted,
                        )
                      : AppTheme.display(17, color: Colors.white),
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
          AnimatedProgressBar(
            value: fraction,
            height: 7,
            color: color,
            trackColor: AppTheme.surface,
          ),
        ],
      );

  static double? _computeSymmetryPct(double? left, double? right) {
    if (left == null || right == null || left <= 0 || right <= 0) return null;
    final lo = math.min(left, right);
    final hi = math.max(left, right);
    return (lo / hi) * 100.0;
  }

  static String _fmtPairCm(double? left, double? right) {
    if (left != null && right != null) {
      return '${left.toStringAsFixed(1)} / ${right.toStringAsFixed(1)} cm';
    }
    final single = left ?? right;
    if (single != null) return '${single.toStringAsFixed(1)} cm';
    return '--';
  }

  static String _historySummaryLine(BodyMeasurement m) {
    final parts = <String>[];
    if (m.weightKg != null) parts.add('${m.weightKg!.toStringAsFixed(1)} kg');
    if (m.bodyFatPct != null) parts.add('${m.bodyFatPct!.toStringAsFixed(1)}% grasa');
    if (m.chestCm != null) parts.add('Pecho ${m.chestCm!.toStringAsFixed(1)}');
    if (m.waistCm != null) parts.add('Cintura ${m.waistCm!.toStringAsFixed(1)}');
    if (m.avgBicepCm != null) parts.add('Bíceps ${m.avgBicepCm!.toStringAsFixed(1)}');
    if (m.avgThighCm != null) parts.add('Muslo ${m.avgThighCm!.toStringAsFixed(1)}');
    if (parts.isEmpty) {
      return m.notes?.trim().isNotEmpty == true ? m.notes!.trim() : 'Medición corporal';
    }
    return parts.take(4).join(' · ');
  }

  Widget _buildBodyMeasurementsSection(BodyMeasurementOverview overview, BrandTheme brand) {
    final latest = overview.latest;
    final baseline = overview.baseline;
    final deltas = overview.deltas;
    final shouldersDelta = (latest?.shouldersCm != null &&
            baseline?.shouldersCm != null &&
            baseline!.id != latest!.id)
        ? latest.shouldersCm! - baseline.shouldersCm!
        : null;
    final bicepSym = overview.bicepSymmetryPct ??
        _computeSymmetryPct(latest?.leftBicepCm, latest?.rightBicepCm);
    final thighSym = overview.thighSymmetryPct ??
        _computeSymmetryPct(latest?.leftThighCm, latest?.rightThighCm);
    final calfSym = overview.calfSymmetryPct ??
        _computeSymmetryPct(latest?.leftCalfCm, latest?.rightCalfCm);
    final hasSymmetry = bicepSym != null || thighSym != null || calfSym != null;
    final newestFirst = overview.history.reversed.toList();
    final visibleHistory = _showAllMeasurements ? newestFirst : newestFirst.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Medidas Corporales y Simetría'),
        AppCard(
          variant: AppCardVariant.glass,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (latest == null) ...[
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: brand.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: brand.primary.withValues(alpha: 0.35)),
                      ),
                      child: Icon(Icons.straighten_rounded, size: 20, color: brand.secondary),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Registra tu % de grasa y perímetros (pecho, cintura, bíceps, muslo) para seguir tu recomposición y simetría I/D.',
                        style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5, height: 1.35),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ] else ...[
                Row(
                  children: [
                    Icon(Icons.straighten_rounded, size: 17, color: brand.secondary),
                    const SizedBox(width: 7),
                    const Expanded(
                      child: Text(
                        'ÚLTIMA MEDICIÓN',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.label,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Text(
                        _shortDateEs(latest.measuredOn),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _measurementTile(
                        label: '% Grasa',
                        value: latest.bodyFatPct != null
                            ? '${latest.bodyFatPct!.toStringAsFixed(1)}%'
                            : '--',
                        delta: deltas?.bodyFatVsBaselinePct,
                        unit: '%',
                        lowerIsBetter: true,
                        accent: AppTheme.accent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _measurementTile(
                        label: 'Pecho',
                        value: latest.chestCm != null
                            ? '${latest.chestCm!.toStringAsFixed(1)} cm'
                            : '--',
                        delta: deltas?.chestVsBaselineCm,
                        unit: ' cm',
                        lowerIsBetter: false,
                        accent: brand.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _measurementTile(
                        label: 'Cintura',
                        value: latest.waistCm != null
                            ? '${latest.waistCm!.toStringAsFixed(1)} cm'
                            : '--',
                        delta: deltas?.waistVsBaselineCm,
                        unit: ' cm',
                        lowerIsBetter: true,
                        accent: AppTheme.warning,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _measurementTile(
                        label: 'Hombros',
                        value: latest.shouldersCm != null
                            ? '${latest.shouldersCm!.toStringAsFixed(1)} cm'
                            : '--',
                        delta: shouldersDelta,
                        unit: ' cm',
                        lowerIsBetter: false,
                        accent: brand.secondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _measurementTile(
                        label: 'Bíceps I/D',
                        value: _fmtPairCm(latest.leftBicepCm, latest.rightBicepCm),
                        delta: deltas?.armsAvgVsBaselineCm,
                        unit: ' cm',
                        lowerIsBetter: false,
                        accent: AppTheme.success,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _measurementTile(
                        label: 'Muslo I/D',
                        value: _fmtPairCm(latest.leftThighCm, latest.rightThighCm),
                        delta: deltas?.thighsAvgVsBaselineCm,
                        unit: ' cm',
                        lowerIsBetter: false,
                        accent: AppTheme.fire,
                      ),
                    ),
                  ],
                ),
                if (hasSymmetry) ...[
                  const SizedBox(height: 14),
                  const Text('SIMETRÍA IZQUIERDA / DERECHA', style: AppTheme.label),
                  const SizedBox(height: 8),
                  if (bicepSym != null)
                    _symmetryBar(
                      label: 'Bíceps I/D',
                      pct: bicepSym,
                      detail: latest.leftBicepCm != null && latest.rightBicepCm != null
                          ? 'I ${latest.leftBicepCm!.toStringAsFixed(1)} · D ${latest.rightBicepCm!.toStringAsFixed(1)} cm'
                          : null,
                    ),
                  if (thighSym != null) ...[
                    if (bicepSym != null) const SizedBox(height: 10),
                    _symmetryBar(
                      label: 'Muslos I/D',
                      pct: thighSym,
                      detail: latest.leftThighCm != null && latest.rightThighCm != null
                          ? 'I ${latest.leftThighCm!.toStringAsFixed(1)} · D ${latest.rightThighCm!.toStringAsFixed(1)} cm'
                          : null,
                    ),
                  ],
                  if (calfSym != null) ...[
                    const SizedBox(height: 10),
                    _symmetryBar(
                      label: 'Gemelos I/D',
                      pct: calfSym,
                      detail: latest.leftCalfCm != null && latest.rightCalfCm != null
                          ? 'I ${latest.leftCalfCm!.toStringAsFixed(1)} · D ${latest.rightCalfCm!.toStringAsFixed(1)} cm'
                          : null,
                    ),
                  ],
                ],
                const SizedBox(height: 14),
              ],
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('wellness_add_measurement_btn'),
                  onPressed: _saving
                      ? null
                      : () {
                          BodyMeasurement? forSelectedDate;
                          for (final m in overview.history) {
                            if (m.measuredOn == _selectedDateStr) {
                              forSelectedDate = m;
                              break;
                            }
                          }
                          _openBodyMeasurementSheet(forSelectedDate ?? latest);
                        },
                  icon: const Icon(Icons.straighten_rounded, size: 18),
                  label: const Text('+ Registrar medidas'),
                ),
              ),
              if (overview.history.isNotEmpty) ...[
                const SizedBox(height: 14),
                Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
                const SizedBox(height: 12),
                const Text('MEDICIONES RECIENTES', style: AppTheme.label),
                const SizedBox(height: 8),
                for (final m in visibleHistory)
                  Container(
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                    decoration: BoxDecoration(
                      color: AppTheme.surface.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: brand.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _shortDateEs(m.measuredOn),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: brand.secondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _historySummaryLine(m),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Eliminar medición',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 19,
                            color: AppTheme.textSecondary,
                          ),
                          onPressed: _saving
                              ? null
                              : () => _mutateMeasurement(
                                    () => ref
                                        .read(wellnessRepositoryProvider)
                                        .deleteMeasurement(m.id),
                                    toast: 'Medición eliminada',
                                  ),
                        ),
                      ],
                    ),
                  ),
                if (overview.history.length > 5)
                  Align(
                    alignment: Alignment.center,
                    child: TextButton.icon(
                      onPressed: () {
                        AppTheme.tap();
                        setState(() => _showAllMeasurements = !_showAllMeasurements);
                      },
                      icon: Icon(
                        _showAllMeasurements
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                      ),
                      label: Text(
                        _showAllMeasurements
                            ? 'Mostrar menos'
                            : 'Ver todas (${overview.history.length})',
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _measurementTile({
    required String label,
    required String value,
    required Color accent,
    double? delta,
    String unit = '',
    bool lowerIsBetter = false,
  }) {
    Color? deltaColor;
    String? deltaText;
    if (delta != null && delta.isFinite && delta.abs() >= 0.05) {
      final positive = delta > 0;
      final good = lowerIsBetter ? !positive : positive;
      deltaColor = good ? AppTheme.success : AppTheme.warning;
      deltaText = '${positive ? '+' : ''}${delta.toStringAsFixed(1)}$unit';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 3,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSecondary,
                ),
              ),
              if (deltaText != null && deltaColor != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: deltaColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: deltaColor.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    deltaText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: deltaColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: AppTheme.display(20, color: accent),
            ),
          ),
        ],
      ),
    );
  }

  Widget _symmetryBar({
    required String label,
    required double pct,
    String? detail,
  }) {
    final safePct = pct.isFinite ? pct.clamp(0.0, 100.0) : 0.0;
    final barColor = safePct >= 96.0
        ? AppTheme.success
        : (safePct >= 90.0 ? AppTheme.accent : AppTheme.warning);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(
              flex: 2,
              fit: FlexFit.tight,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
            if (detail != null) ...[
              const SizedBox(width: 6),
              Flexible(
                flex: 3,
                child: Text(
                  detail,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
            const SizedBox(width: 8),
            Text(
              '${safePct.toStringAsFixed(1)}%',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: barColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        AnimatedProgressBar(
          value: safePct / 100.0,
          color: barColor,
          height: 7,
        ),
      ],
    );
  }
}

class _WellnessTrendChart extends StatelessWidget {
  final List<DailyWellness> days;
  final _TrendMetric metric;

  const _WellnessTrendChart({required this.days, required this.metric});

  double? _extract(DailyWellness d) => switch (metric) {
        _TrendMetric.readiness => d.wellbeingCheckInLogged ? d.readinessScore.toDouble() : null,
        _TrendMetric.weight => d.bodyWeightKg,
        _TrendMetric.calories => d.caloriesConsumed > 0 ? d.caloriesConsumed.toDouble() : null,
        _TrendMetric.sleep => d.wellbeingCheckInLogged ? d.sleepHours : null,
      };

  String _formatValue(double v) {
    final safe = v.isFinite ? v : 0.0;
    return switch (metric) {
      _TrendMetric.readiness => '${safe.round()}/100',
      _TrendMetric.weight => '${safe.toStringAsFixed(1)} kg',
      _TrendMetric.calories => '${safe.round()} kcal',
      _TrendMetric.sleep => '${safe.toStringAsFixed(1)} h',
    };
  }

  @override
  Widget build(BuildContext context) {
    final points = <(DailyWellness day, double value)>[];
    for (final d in days) {
      final v = _extract(d);
      if (v != null && v.isFinite) points.add((d, v));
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
      final spread = (rawMax - rawMin).isFinite ? (rawMax - rawMin) : 0.0;
      final pad = spread < 1 ? (metric == _TrendMetric.calories ? 200.0 : 2.0) : spread * 0.2;
      minY = math.max(0.0, (rawMin - pad).floorToDouble());
      maxY = math.max(minY + 10.0, (rawMax + pad).ceilToDouble());
    }

    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final accent = metric.colorFor(brand);
    final secondary = metric == _TrendMetric.readiness ? brand.secondary : brand.primary;

    return SizedBox(
      height: 185,
      child: LineChart(
        LineChartData(
          minX: points.length == 1 ? -0.5 : 0.0,
          maxX: points.length == 1 ? 0.5 : (points.length - 1).toDouble(),
          minY: minY.isFinite ? minY : 0.0,
          maxY: maxY.isFinite && maxY > minY ? maxY : minY + 10.0,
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
                  if (!v.isFinite) return const SizedBox.shrink();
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
                  if (!v.isFinite || v == meta.min || v == meta.max) {
                    return const SizedBox.shrink();
                  }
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
                final idx = s.x.isFinite ? s.x.round() : -1;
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
        duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 220),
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
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TdeeCalculatorSheet extends ConsumerStatefulWidget {
  final double? initialWeightKg;
  final VoidCallback onApplied;

  const _TdeeCalculatorSheet({
    this.initialWeightKg,
    required this.onApplied,
  });

  @override
  ConsumerState<_TdeeCalculatorSheet> createState() => _TdeeCalculatorSheetState();
}

class _TdeeCalculatorSheetState extends ConsumerState<_TdeeCalculatorSheet> {
  String _sex = 'MALE';
  String _activity = 'MODERATE';
  String _goal = 'HYPERTROPHY';
  late final TextEditingController _ageCtrl;
  late final TextEditingController _heightCtrl;
  late final TextEditingController _weightCtrl;

  TdeeCalculation? _result;
  bool _calculating = false;
  bool _applying = false;
  String? _error;

  static const _sexOptions = [
    ('MALE', 'Hombre'),
    ('FEMALE', 'Mujer'),
    ('OTHER', 'Otro'),
  ];

  static const _activityOptions = [
    ('SEDENTARY', 'Sedentario'),
    ('LIGHT', 'Ligero (1-2d)'),
    ('MODERATE', 'Moderado (3-5d)'),
    ('ACTIVE', 'Activo (6-7d)'),
    ('VERY_ACTIVE', 'Atleta (2×/día)'),
  ];

  static const _goalOptions = [
    ('FAT_LOSS', 'Definición'),
    ('HYPERTROPHY', 'Hipertrofia'),
    ('STRENGTH', 'Fuerza'),
    ('ENDURANCE', 'Resistencia'),
    ('GENERAL', 'Mantenimiento'),
  ];

  @override
  void initState() {
    super.initState();
    _ageCtrl = TextEditingController(text: '28');
    _heightCtrl = TextEditingController(text: '176');
    final initW = widget.initialWeightKg;
    final validWeight = initW != null && initW.isFinite && initW >= 35.0 && initW <= 250.0;
    _weightCtrl = TextEditingController(
      text: validWeight ? initW.toStringAsFixed(1) : '75.0',
    );
  }

  @override
  void dispose() {
    _ageCtrl.dispose();
    _heightCtrl.dispose();
    _weightCtrl.dispose();
    super.dispose();
  }

  ({int? age, int? birthYear, double heightCm, double weightKg})? _validateInputs() {
    final rawAgeOrYear = int.tryParse(_ageCtrl.text.trim());
    final height = double.tryParse(_heightCtrl.text.trim().replaceAll(',', '.'));
    final weight = double.tryParse(_weightCtrl.text.trim().replaceAll(',', '.'));

    int? age;
    int? birthYear;
    if (rawAgeOrYear != null && rawAgeOrYear >= 1920 && rawAgeOrYear <= 2015) {
      birthYear = rawAgeOrYear;
    } else if (rawAgeOrYear != null && rawAgeOrYear >= 14 && rawAgeOrYear <= 100) {
      age = rawAgeOrYear;
    } else {
      setState(() => _error = 'Introduce una edad (14-100) o año de nacimiento (1920-2015).');
      return null;
    }
    if (height == null || !height.isFinite || height < 120 || height > 240) {
      setState(() => _error = 'Introduce una altura válida entre 120 y 240 cm.');
      return null;
    }
    if (weight == null || !weight.isFinite || weight < 35 || weight > 250) {
      setState(() => _error = 'Introduce un peso válido entre 35 y 250 kg.');
      return null;
    }
    return (age: age, birthYear: birthYear, heightCm: height, weightKg: weight);
  }

  Future<void> _calculate({bool applyToProfile = false}) async {
    if (_calculating || _applying) return;
    final parsed = _validateInputs();
    if (parsed == null) return;
    setState(() {
      _error = null;
      if (applyToProfile) {
        _applying = true;
      } else {
        _calculating = true;
      }
    });
    try {
      final res = await ref.read(wellnessRepositoryProvider).calculateTdee(
            biologicalSex: _sex,
            age: parsed.age,
            birthYear: parsed.birthYear,
            heightCm: parsed.heightCm,
            weightKg: parsed.weightKg,
            activityLevel: _activity,
            goal: _goal,
            applyToProfile: applyToProfile,
          );
      if (!mounted) return;
      setState(() {
        _result = res;
        _calculating = false;
        _applying = false;
      });
      if (applyToProfile) {
        widget.onApplied();
        Navigator.of(context, rootNavigator: true).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _calculating = false;
          _applying = false;
          _error = apiErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final res = _result;
    final totalMacroKcal = res == null
        ? 0.0
        : math.max(1.0, res.proteinG * 4.0 + res.carbsG * 4.0 + res.fatG * 9.0);

    return PopScope(
      canPop: !_calculating && !_applying,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(Icons.calculate_rounded, size: 38, gradient: brand.brandGradient),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Calculadora TDEE', style: AppTheme.display(26)),
                    const Text(
                      'Fórmula Mifflin-St Jeor + reparto automático de macros',
                      style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text('SEXO BIOLÓGICO', style: AppTheme.label),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (code, label) in _sexOptions)
                ChoiceChip(
                  label: Text(label),
                  selected: _sex == code,
                  onSelected: (_) => setState(() => _sex = code),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('tdee_age_field'),
                  controller: _ageCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Edad / Año',
                    hintText: '28 o 1998',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _heightCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Altura (cm)'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _weightCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Peso (kg)'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('ACTIVIDAD SEMANAL', style: AppTheme.label),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (code, label) in _activityOptions)
                ChoiceChip(
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  selected: _activity == code,
                  onSelected: (_) => setState(() => _activity = code),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('OBJETIVO', style: AppTheme.label),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (code, label) in _goalOptions)
                ChoiceChip(
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  selected: _goal == code,
                  onSelected: (_) => setState(() => _goal = code),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.error.withValues(alpha: 0.5)),
              ),
              child: Text(
                _error!,
                style: const TextStyle(
                  color: AppTheme.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          OutlinedButton.icon(
            key: const Key('tdee_calculate_btn'),
            onPressed: (_calculating || _applying) ? null : () => _calculate(applyToProfile: false),
            icon: _calculating
                ? const AppSpinner(size: 16, strokeWidth: 2)
                : const Icon(Icons.auto_graph_rounded, size: 18),
            label: Text(_calculating ? 'Calculando...' : 'Calcular TDEE y macros'),
          ),
          if (res != null) ...[
            const SizedBox(height: 14),
            Container(
              key: const Key('tdee_result_card'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.surface.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: brand.primary.withValues(alpha: 0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 92,
                        height: 92,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            PieChart(
                              PieChartData(
                                sectionsSpace: 2,
                                centerSpaceRadius: 30,
                                startDegreeOffset: -90,
                                sections: [
                                  PieChartSectionData(
                                    value: math.max(1.0, res.proteinG * 4.0),
                                    color: AppTheme.success,
                                    radius: 12,
                                    showTitle: false,
                                  ),
                                  PieChartSectionData(
                                    value: math.max(1.0, res.carbsG * 4.0),
                                    color: AppTheme.accent,
                                    radius: 12,
                                    showTitle: false,
                                  ),
                                  PieChartSectionData(
                                    value: math.max(1.0, res.fatG * 9.0),
                                    color: AppTheme.warning,
                                    radius: 12,
                                    showTitle: false,
                                  ),
                                ],
                              ),
                              swapAnimationDuration: Duration.zero,
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${res.targetCalories}',
                                  style: AppTheme.display(18, color: brand.secondary),
                                ),
                                Text('KCAL', style: AppTheme.label.copyWith(fontSize: 8)),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'BMR ${res.bmr} kcal · TDEE ${res.tdee} kcal',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            _macroLegendRow(
                              'Proteína',
                              '${res.proteinG} g (${((res.proteinG * 4 / totalMacroKcal) * 100).round()}%)',
                              AppTheme.success,
                            ),
                            const SizedBox(height: 4),
                            _macroLegendRow(
                              'Carbohidratos',
                              '${res.carbsG} g (${((res.carbsG * 4 / totalMacroKcal) * 100).round()}%)',
                              AppTheme.accent,
                            ),
                            const SizedBox(height: 4),
                            _macroLegendRow(
                              'Grasas',
                              '${res.fatG} g (${((res.fatG * 9 / totalMacroKcal) * 100).round()}%)',
                              AppTheme.warning,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Agua recomendada: ${res.waterMl} ml/día',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  GradientButton(
                    key: const Key('tdee_apply_btn'),
                    label: 'Aplicar objetivos',
                    icon: Icons.check_circle_outline_rounded,
                    loading: _applying,
                    onPressed: (_calculating || _applying)
                        ? null
                        : () => _calculate(applyToProfile: true),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      ),
    );
  }

  Widget _macroLegendRow(String label, String value, Color color) => Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 11.5)),
          ),
          Text(
            value,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      );
}

class _AddMealSheet extends StatefulWidget {
  final Future<void> Function({
    required String mealType,
    required String name,
    required int calories,
    required int proteinG,
    required int carbsG,
    required int fatG,
    required bool saveAsPreset,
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
  bool _saveAsPreset = false;
  bool _submitting = false;
  String? _nameError;
  String? _kcalError;
  String? _formError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _kcalCtrl.dispose();
    _protCtrl.dispose();
    _carbCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final name = _nameCtrl.text.trim();
    final rawKcal = int.tryParse(_kcalCtrl.text.trim());
    final String? nameErr = name.isEmpty
        ? 'Introduce el nombre de la comida'
        : (name.length > 120
            ? 'Máximo 120 caracteres'
            : (_saveAsPreset && name.length < 2
                ? 'Mínimo 2 caracteres para guardar favorito'
                : null));
    final String? kcalErr = (rawKcal == null || rawKcal < 0)
        ? 'Kcal inválidas'
        : (_saveAsPreset && rawKcal < 1
            ? 'Mínimo 1 kcal para guardar favorito'
            : null);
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

    setState(() {
      _submitting = true;
      _formError = null;
    });
    try {
      await widget.onSave(
        mealType: _mealType,
        name: name,
        calories: clampedKcal,
        proteinG: clampedProt,
        carbsG: clampedCarb,
        fatG: clampedFat,
        saveAsPreset: _saveAsPreset,
      );
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _formError = apiErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_submitting,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Añadir comida',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _mealLabels.entries
                .map(
                  (e) => ChoiceChip(
                    label: Text(e.value),
                    selected: _mealType == e.key,
                    onSelected: _submitting ? null : (_) => setState(() => _mealType = e.key),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameCtrl,
            enabled: !_submitting,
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
                  enabled: !_submitting,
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
                  enabled: !_submitting,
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
                  enabled: !_submitting,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Carbs (g)'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _fatCtrl,
                  enabled: !_submitting,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Grasa (g)'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            key: const Key('add_meal_save_favorite_switch'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text(
              'Guardar como favorito',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Disponible en 1 toque en tus plantillas rápidas',
              style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
            ),
            value: _saveAsPreset,
            onChanged: _submitting
                ? null
                : (v) => setState(() {
                      _saveAsPreset = v;
                      if (!v) {
                        _nameError = null;
                        _kcalError = null;
                      }
                    }),
          ),
          if (_formError != null) ...[
            const SizedBox(height: 6),
            Text(
              _formError!,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          GradientButton(
            label: 'Guardar comida',
            icon: Icons.check_rounded,
            loading: _submitting,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
      ),
    );
  }
}

class _BiometricsSheet extends StatefulWidget {
  final DailyWellness initial;
  final Future<void> Function({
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
  String? _formError;
  bool _submitting = false;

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

  Future<void> _submit() async {
    if (_submitting) return;
    final rawWeight = _weightCtrl.text.trim().replaceAll(',', '.');
    final parsedWeight = rawWeight.isEmpty ? null : double.tryParse(rawWeight);
    final String? weightErr = rawWeight.isNotEmpty &&
            (parsedWeight == null ||
                !parsedWeight.isFinite ||
                parsedWeight < 25.0 ||
                parsedWeight > 350.0)
        ? 'Entre 25 y 350 kg'
        : null;

    final rawSteps = _stepsCtrl.text.trim();
    final parsedStepsRaw = rawSteps.isEmpty ? null : int.tryParse(rawSteps);
    final String? stepsErr = rawSteps.isNotEmpty &&
            (parsedStepsRaw == null || parsedStepsRaw < 0 || parsedStepsRaw > 100000)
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
    final hadInitialNotes =
        widget.initial.notes != null && widget.initial.notes!.trim().isNotEmpty;
    final String? notesPayload = trimmedNotes.isNotEmpty
        ? trimmedNotes
        : (hadInitialNotes ? '' : null);

    setState(() {
      _submitting = true;
      _formError = null;
    });
    try {
      await widget.onSave(
        sleepHours: _sleepTouched ? _sleep : null,
        energyLevel: _energy,
        stressLevel: _stress,
        sorenessLevel: _soreness,
        bodyWeightKg: parsedWeight,
        steps: parsedStepsRaw?.clamp(0, 100000),
        notes: notesPayload,
      );
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _formError = apiErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_submitting,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Sueño, Energía y Biometría',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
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
            onChangeStart: _submitting
                ? null
                : (_) {
                    if (!_sleepTouched) setState(() => _sleepTouched = true);
                  },
            onChanged: _submitting
                ? null
                : (v) => setState(() {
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
            onChanged: _submitting ? null : (v) => setState(() => _energy = v.round()),
          ),
          Row(
            children: [
              const Expanded(
                child: Text('Nivel de estrés', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 8),
              Text(
                '$_stress / 5',
                style: AppTheme.display(20, color: _stressTierColor(_stress)),
              ),
            ],
          ),
          Slider(
            value: _stress.toDouble(),
            min: 1,
            max: 5,
            divisions: 4,
            onChanged: _submitting ? null : (v) => setState(() => _stress = v.round()),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Agujetas / fatiga muscular',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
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
                  onSelected: _submitting
                      ? null
                      : (selected) => setState(() => _soreness = selected ? lvl : null),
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
                  enabled: !_submitting,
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
                  enabled: !_submitting,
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
            enabled: !_submitting,
            maxLines: 2,
            maxLength: 400,
            decoration: const InputDecoration(
              labelText: 'Notas del día (opcional)',
              hintText: 'Ej: Molestia leve en hombro, dormí del tirón...',
            ),
          ),
          if (_formError != null) ...[
            const SizedBox(height: 6),
            Text(
              _formError!,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          GradientButton(
            label: 'Actualizar estado diario',
            icon: Icons.favorite_rounded,
            loading: _submitting,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
      ),
    );
  }
}

class _BodyMeasurementSheet extends StatefulWidget {
  final BodyMeasurement? initial;
  final Future<void> Function({
    double? weightKg,
    double? bodyFatPct,
    double? neckCm,
    double? shouldersCm,
    double? chestCm,
    double? waistCm,
    double? hipsCm,
    double? leftBicepCm,
    double? rightBicepCm,
    double? leftThighCm,
    double? rightThighCm,
    double? leftCalfCm,
    double? rightCalfCm,
    String? notes,
  }) onSave;

  const _BodyMeasurementSheet({this.initial, required this.onSave});

  @override
  State<_BodyMeasurementSheet> createState() => _BodyMeasurementSheetState();
}

class _BodyMeasurementSheetState extends State<_BodyMeasurementSheet> {
  late final TextEditingController _weightCtrl;
  late final TextEditingController _bodyFatCtrl;
  late final TextEditingController _shouldersCtrl;
  late final TextEditingController _chestCtrl;
  late final TextEditingController _waistCtrl;
  late final TextEditingController _hipsCtrl;
  late final TextEditingController _leftBicepCtrl;
  late final TextEditingController _rightBicepCtrl;
  late final TextEditingController _leftThighCtrl;
  late final TextEditingController _rightThighCtrl;
  late final TextEditingController _neckCtrl;
  late final TextEditingController _leftCalfCtrl;
  late final TextEditingController _rightCalfCtrl;
  late final TextEditingController _notesCtrl;

  final Map<String, String> _errors = {};
  String? _formError;
  bool _submitting = false;

  static String _initNum(double? v) => v != null ? v.toStringAsFixed(1) : '';

  @override
  void initState() {
    super.initState();
    final m = widget.initial;
    _weightCtrl = TextEditingController(text: _initNum(m?.weightKg));
    _bodyFatCtrl = TextEditingController(text: _initNum(m?.bodyFatPct));
    _shouldersCtrl = TextEditingController(text: _initNum(m?.shouldersCm));
    _chestCtrl = TextEditingController(text: _initNum(m?.chestCm));
    _waistCtrl = TextEditingController(text: _initNum(m?.waistCm));
    _hipsCtrl = TextEditingController(text: _initNum(m?.hipsCm));
    _leftBicepCtrl = TextEditingController(text: _initNum(m?.leftBicepCm));
    _rightBicepCtrl = TextEditingController(text: _initNum(m?.rightBicepCm));
    _leftThighCtrl = TextEditingController(text: _initNum(m?.leftThighCm));
    _rightThighCtrl = TextEditingController(text: _initNum(m?.rightThighCm));
    _neckCtrl = TextEditingController(text: _initNum(m?.neckCm));
    _leftCalfCtrl = TextEditingController(text: _initNum(m?.leftCalfCm));
    _rightCalfCtrl = TextEditingController(text: _initNum(m?.rightCalfCm));
    _notesCtrl = TextEditingController(text: m?.notes ?? '');
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _bodyFatCtrl.dispose();
    _shouldersCtrl.dispose();
    _chestCtrl.dispose();
    _waistCtrl.dispose();
    _hipsCtrl.dispose();
    _leftBicepCtrl.dispose();
    _rightBicepCtrl.dispose();
    _leftThighCtrl.dispose();
    _rightThighCtrl.dispose();
    _neckCtrl.dispose();
    _leftCalfCtrl.dispose();
    _rightCalfCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  double? _parseField(
    String key,
    TextEditingController ctrl, {
    required double min,
    required double max,
    required String unit,
    required Map<String, String> nextErrors,
  }) {
    final raw = ctrl.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return null;
    final val = double.tryParse(raw);
    if (val == null || !val.isFinite || val < min || val > max) {
      nextErrors[key] = 'Entre ${min.toStringAsFixed(0)} y ${max.toStringAsFixed(0)} $unit';
      return null;
    }
    return val;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final nextErrors = <String, String>{};
    final weight = _parseField('weight', _weightCtrl, min: 25, max: 350, unit: 'kg', nextErrors: nextErrors);
    final bodyFat = _parseField('bodyFat', _bodyFatCtrl, min: 2, max: 70, unit: '%', nextErrors: nextErrors);
    final shoulders = _parseField('shoulders', _shouldersCtrl, min: 60, max: 200, unit: 'cm', nextErrors: nextErrors);
    final chest = _parseField('chest', _chestCtrl, min: 50, max: 200, unit: 'cm', nextErrors: nextErrors);
    final waist = _parseField('waist', _waistCtrl, min: 40, max: 200, unit: 'cm', nextErrors: nextErrors);
    final hips = _parseField('hips', _hipsCtrl, min: 50, max: 200, unit: 'cm', nextErrors: nextErrors);
    final leftBicep = _parseField('leftBicep', _leftBicepCtrl, min: 15, max: 80, unit: 'cm', nextErrors: nextErrors);
    final rightBicep = _parseField('rightBicep', _rightBicepCtrl, min: 15, max: 80, unit: 'cm', nextErrors: nextErrors);
    final leftThigh = _parseField('leftThigh', _leftThighCtrl, min: 30, max: 120, unit: 'cm', nextErrors: nextErrors);
    final rightThigh = _parseField('rightThigh', _rightThighCtrl, min: 30, max: 120, unit: 'cm', nextErrors: nextErrors);
    final neck = _parseField('neck', _neckCtrl, min: 20, max: 80, unit: 'cm', nextErrors: nextErrors);
    final leftCalf = _parseField('leftCalf', _leftCalfCtrl, min: 20, max: 80, unit: 'cm', nextErrors: nextErrors);
    final rightCalf = _parseField('rightCalf', _rightCalfCtrl, min: 20, max: 80, unit: 'cm', nextErrors: nextErrors);

    final hasAny = [
      weight,
      bodyFat,
      shoulders,
      chest,
      waist,
      hips,
      leftBicep,
      rightBicep,
      leftThigh,
      rightThigh,
      neck,
      leftCalf,
      rightCalf,
    ].any((v) => v != null);

    if (nextErrors.isNotEmpty || !hasAny) {
      setState(() {
        _errors
          ..clear()
          ..addAll(nextErrors);
        _formError = !hasAny && nextErrors.isEmpty
            ? 'Introduce al menos una medida corporal.'
            : 'Revisa los campos marcados en rojo.';
      });
      return;
    }

    final notes = _notesCtrl.text.trim();
    final hadInitialNotes =
        widget.initial?.notes != null && widget.initial!.notes!.trim().isNotEmpty;
    final String? notesPayload = notes.isNotEmpty
        ? notes
        : (hadInitialNotes ? '' : null);
    setState(() {
      _submitting = true;
      _formError = null;
    });
    try {
      await widget.onSave(
        weightKg: weight,
        bodyFatPct: bodyFat,
        neckCm: neck,
        shouldersCm: shoulders,
        chestCm: chest,
        waistCm: waist,
        hipsCm: hips,
        leftBicepCm: leftBicep,
        rightBicepCm: rightBicep,
        leftThighCm: leftThigh,
        rightThighCm: rightThigh,
        leftCalfCm: leftCalf,
        rightCalfCm: rightCalf,
        notes: notesPayload,
      );
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _formError = apiErrorMessage(e);
        });
      }
    }
  }

  Widget _numField(String key, String label, TextEditingController ctrl) {
    return Expanded(
      child: TextField(
        controller: ctrl,
        enabled: !_submitting,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) {
          if (_errors.containsKey(key) || _formError != null) {
            setState(() {
              _errors.remove(key);
              _formError = null;
            });
          }
        },
        decoration: InputDecoration(
          labelText: label,
          errorText: _errors[key],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_submitting,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Registrar medidas corporales',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'Acepta decimales con coma o punto (ej. 14,5). Rellena los campos que quieras seguir.',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _numField('weight', 'Peso (kg)', _weightCtrl),
                      const SizedBox(width: 10),
                      _numField('bodyFat', '% Grasa', _bodyFatCtrl),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _numField('shoulders', 'Hombros (cm)', _shouldersCtrl),
                      const SizedBox(width: 10),
                      _numField('chest', 'Pecho (cm)', _chestCtrl),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _numField('waist', 'Cintura (cm)', _waistCtrl),
                      const SizedBox(width: 10),
                      _numField('hips', 'Cadera (cm)', _hipsCtrl),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _numField('leftBicep', 'Bíceps Izq. (cm)', _leftBicepCtrl),
                      const SizedBox(width: 10),
                      _numField('rightBicep', 'Bíceps Der. (cm)', _rightBicepCtrl),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _numField('leftThigh', 'Muslo Izq. (cm)', _leftThighCtrl),
                      const SizedBox(width: 10),
                      _numField('rightThigh', 'Muslo Der. (cm)', _rightThighCtrl),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _numField('leftCalf', 'Gemelo Izq. (cm)', _leftCalfCtrl),
                      const SizedBox(width: 10),
                      _numField('rightCalf', 'Gemelo Der. (cm)', _rightCalfCtrl),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _numField('neck', 'Cuello (cm)', _neckCtrl),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _notesCtrl,
                    enabled: !_submitting,
                    maxLines: 2,
                    maxLength: 300,
                    decoration: const InputDecoration(
                      labelText: 'Notas (opcional)',
                      hintText: 'Ej: En ayunas por la mañana',
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_formError != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.error.withValues(alpha: 0.6)),
              ),
              child: Text(
                _formError!,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          GradientButton(
            key: const Key('save_body_measurement_btn'),
            label: 'Guardar medidas',
            icon: Icons.check_rounded,
            loading: _submitting,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
      ),
    );
  }
}
