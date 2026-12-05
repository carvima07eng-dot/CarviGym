import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/exercise_cues.dart';
import '../../config/ranks.dart';
import '../../config/theme.dart';
import '../../features/anatomy3d/anatomy3d.dart';
import '../../models/exercise.dart';
import '../../models/ranking.dart';
import '../../models/recovery.dart';
import '../../providers/avatar_morphology_provider.dart';
import '../../providers/exercise_provider.dart';
import '../../providers/ranking_provider.dart';
import '../../providers/stats_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/exercise_photo.dart';
import '../../widgets/recovery_widgets.dart';
import '../../widgets/technique_sheet.dart';
import '../../widgets/ui/ui.dart';
import '../../widgets/workout/warmup_calculator_sheet.dart';
import '../form_coach/form_scanner_screen.dart';

enum _StudioTab { body3d, biomechanics3d }

enum _AnatomyLayerMode { recovery, ranks, explore }

class AnatomyStudioScreen extends ConsumerStatefulWidget {
  const AnatomyStudioScreen({super.key});

  @override
  ConsumerState<AnatomyStudioScreen> createState() =>
      _AnatomyStudioScreenState();
}

class _AnatomyStudioScreenState extends ConsumerState<AnatomyStudioScreen> {
  _StudioTab _activeTab = _StudioTab.body3d;
  _AnatomyLayerMode _mode = _AnatomyLayerMode.recovery;
  String? _selectedMuscle;

  // Tab 2 (Biomecánica 3D) state
  final TextEditingController _bioSearchCtrl = TextEditingController();
  String _bioQuery = '';
  ExerciseAnimationType _selectedAnimation = ExerciseAnimationType.squat;
  Exercise? _selectedCatalogExercise;

  @override
  void dispose() {
    _bioSearchCtrl.dispose();
    super.dispose();
  }

  static String _norm(String raw) {
    final lower = raw.toLowerCase().trim();
    const map = {
      'á': 'a',
      'é': 'e',
      'í': 'i',
      'ó': 'o',
      'ú': 'u',
      'ü': 'u',
      'ñ': 'n',
    };
    final out = StringBuffer();
    for (var i = 0; i < lower.length; i++) {
      out.write(map[lower[i]] ?? lower[i]);
    }
    return out.toString();
  }

  static String _equipmentLabel(ExerciseEquipment eq) => switch (eq) {
        ExerciseEquipment.barbell => 'Barra olímpica',
        ExerciseEquipment.dumbbells => 'Mancuernas',
        ExerciseEquipment.benchBarbell => 'Banco + Barra',
        ExerciseEquipment.pullUpRig => 'Barra fija',
        ExerciseEquipment.bench => 'Banco / Máquina',
        ExerciseEquipment.bodyweight => 'Peso corporal',
        ExerciseEquipment.inclineBenchDumbbells => 'Banco Inclinado + Mancuernas',
        ExerciseEquipment.benchDumbbells => 'Banco + Mancuernas',
        ExerciseEquipment.cableMachine => 'Polea / Cable',
        ExerciseEquipment.dipStation => 'Paralelas',
      };

  static List<String> _cuesForExercise(
    String name,
    ExerciseAnimationType fallbackType,
  ) {
    final direct = exerciseCues[name];
    if (direct != null && direct.isNotEmpty) return direct;

    // Fuzzy case/accent match in exerciseCues
    final normName = _norm(name);
    for (final entry in exerciseCues.entries) {
      if (_norm(entry.key) == normName) return entry.value;
    }

    // Canonical seeded cues for all 27 3D exercise animations
    return switch (fallbackType) {
      ExerciseAnimationType.squat => exerciseCues['Sentadilla']!,
      ExerciseAnimationType.benchPress => exerciseCues['Press Banca']!,
      ExerciseAnimationType.deadlift =>
        exerciseCues['Peso Muerto Convencional']!,
      ExerciseAnimationType.overheadPress => exerciseCues['Press Militar']!,
      ExerciseAnimationType.pullUp => exerciseCues['Dominadas']!,
      ExerciseAnimationType.barbellRow => exerciseCues['Remo con Barra']!,
      ExerciseAnimationType.bicepCurl => exerciseCues['Curl con Barra']!,
      ExerciseAnimationType.tricepExtension => exerciseCues['Press Francés']!,
      ExerciseAnimationType.pushUp => const [
          'Manos ligeramente más anchas que los hombros y core firme',
          'Baja el pecho controlado manteniendo los codos a 45°',
          'Empuja el suelo sin hundir la cadera ni abrir los codos',
        ],
      ExerciseAnimationType.lunge => exerciseCues['Zancadas']!,
      ExerciseAnimationType.lateralRaise =>
        exerciseCues['Elevaciones Laterales']!,
      ExerciseAnimationType.legCurl => exerciseCues['Curl Femoral Tumbado']!,
      ExerciseAnimationType.legExtension =>
        exerciseCues['Extensiones de Cuádriceps']!,
      ExerciseAnimationType.corePlankCrunch => exerciseCues['Plancha']!,
      ExerciseAnimationType.calfRaise =>
        exerciseCues['Elevación de Gemelos de Pie']!,
      ExerciseAnimationType.inclineBenchPress =>
        exerciseCues['Press Inclinado Mancuernas']!,
      ExerciseAnimationType.romanianDeadlift =>
        exerciseCues['Peso Muerto Rumano']!,
      ExerciseAnimationType.hipThrust => exerciseCues['Hip Thrust']!,
      ExerciseAnimationType.bulgarianSplitSquat =>
        exerciseCues['Sentadilla Búlgara']!,
      ExerciseAnimationType.latPulldown => exerciseCues['Jalón al Pecho']!,
      ExerciseAnimationType.seatedCableRow => exerciseCues['Remo en Máquina']!,
      ExerciseAnimationType.cableChestFly => exerciseCues['Cruces en Polea']!,
      ExerciseAnimationType.cableTricepPushdown =>
        exerciseCues['Extensiones en Polea']!,
      ExerciseAnimationType.facePull => exerciseCues['Face Pull']!,
      ExerciseAnimationType.parallelBarDips =>
        exerciseCues['Fondos en Paralelas']!,
      ExerciseAnimationType.hangingLegRaise =>
        exerciseCues['Elevación de Piernas']!,
      ExerciseAnimationType.shrugs =>
        exerciseCues['Encogimientos con Mancuernas']!,
    };
  }

  static ({double weight, int reps, double bar}) _warmupPresetFor(
    ExerciseAnimationType type,
    String activeName,
  ) {
    final n = _norm(activeName);
    final isBodyweight = !n.contains('mancuerna') &&
        !n.contains('barra') &&
        !n.contains('polea') &&
        !n.contains('maquina') &&
        !n.contains('cable') &&
        (type == ExerciseAnimationType.pullUp ||
            type == ExerciseAnimationType.pushUp ||
            type == ExerciseAnimationType.corePlankCrunch ||
            type == ExerciseAnimationType.parallelBarDips ||
            type == ExerciseAnimationType.hangingLegRaise ||
            n.contains('flexion') ||
            n.contains('dominada') ||
            n.contains('plancha') ||
            n.contains('crunch') ||
            n.contains('fondos') ||
            n.contains('ab wheel'));
    if (isBodyweight) {
      return (weight: 0.0, reps: 8, bar: 0.0);
    }

    final noBarbell = n.contains('mancuerna') ||
        n.contains('polea') ||
        n.contains('maquina') ||
        n.contains('prensa') ||
        n.contains('hack') ||
        n.contains('cable');

    final base = switch (type) {
      ExerciseAnimationType.squat => (weight: 100.0, reps: 5, bar: 20.0),
      ExerciseAnimationType.benchPress => (weight: 80.0, reps: 6, bar: 20.0),
      ExerciseAnimationType.deadlift => (weight: 120.0, reps: 5, bar: 20.0),
      ExerciseAnimationType.romanianDeadlift => (weight: 90.0, reps: 8, bar: 20.0),
      ExerciseAnimationType.hipThrust => (weight: 100.0, reps: 8, bar: 20.0),
      ExerciseAnimationType.overheadPress => (weight: 50.0, reps: 6, bar: 20.0),
      ExerciseAnimationType.barbellRow => (weight: 70.0, reps: 8, bar: 20.0),
      ExerciseAnimationType.inclineBenchPress => (weight: 30.0, reps: 8, bar: 0.0),
      ExerciseAnimationType.bulgarianSplitSquat => (weight: 24.0, reps: 8, bar: 0.0),
      ExerciseAnimationType.latPulldown => (weight: 55.0, reps: 10, bar: 0.0),
      ExerciseAnimationType.seatedCableRow => (weight: 55.0, reps: 10, bar: 0.0),
      ExerciseAnimationType.cableChestFly => (weight: 20.0, reps: 12, bar: 0.0),
      ExerciseAnimationType.cableTricepPushdown => (weight: 25.0, reps: 12, bar: 0.0),
      ExerciseAnimationType.facePull => (weight: 20.0, reps: 12, bar: 0.0),
      ExerciseAnimationType.shrugs => (weight: 36.0, reps: 12, bar: 0.0),
      _ => (weight: 30.0, reps: 10, bar: 0.0),
    };
    return noBarbell
        ? (weight: base.weight, reps: base.reps, bar: 0.0)
        : base;
  }

  static String _presetSearchHaystack(ExerciseAnimationType anim) {
    final extra = switch (anim) {
      ExerciseAnimationType.corePlankCrunch =>
        'plancha plank abs abdomen core dead bug pallof bird dog hollow',
      ExerciseAnimationType.deadlift => 'convencional bisagra peso muerto',
      ExerciseAnimationType.romanianDeadlift => 'rdl rumano femoral isquios bisagra',
      ExerciseAnimationType.hipThrust => 'hip thrust puente gluteo cadera',
      ExerciseAnimationType.bulgarianSplitSquat => 'bulgara split squat pierna cuadriceps',
      ExerciseAnimationType.inclineBenchPress => 'inclinado pecho superior mancuernas',
      ExerciseAnimationType.latPulldown => 'jalon pulldown dorsales polea pullover',
      ExerciseAnimationType.seatedCableRow => 'remo sentado polea baja gironda espalda',
      ExerciseAnimationType.cableChestFly => 'cruces aperturas polea pecho crossover fly',
      ExerciseAnimationType.cableTricepPushdown => 'extension polea pushdown cuerda triceps',
      ExerciseAnimationType.facePull => 'face pull hombro posterior deltoides trapecio',
      ExerciseAnimationType.parallelBarDips => 'fondos paralelas dips pecho triceps',
      ExerciseAnimationType.hangingLegRaise => 'elevacion piernas colgado abdomen barra',
      ExerciseAnimationType.shrugs => 'encogimientos shrugs trapecio hombros',
      ExerciseAnimationType.bicepCurl => 'curl biceps brazo',
      ExerciseAnimationType.tricepExtension => 'triceps extension frances',
      ExerciseAnimationType.legExtension => 'extension cuadriceps pierna',
      ExerciseAnimationType.calfRaise => 'gemelos pantorrilla soleo',
      ExerciseAnimationType.pullUp => 'dominadas espalda dorsales barra fija',
      _ => '',
    };
    final muscles = [
      AnatomyMuscleGroups.label(anim.primaryMuscle),
      anim.primaryMuscle,
      for (final s in anim.secondaryMuscles) AnatomyMuscleGroups.label(s),
    ].join(' ');
    return _norm(
      '${anim.displayName} $muscles ${_equipmentLabel(anim.equipment)} $extra',
    );
  }

  void _openBiomechanicsForAnimation(ExerciseAnimationType type) {
    setState(() {
      _selectedAnimation = type;
      _selectedCatalogExercise = null;
      _activeTab = _StudioTab.biomechanics3d;
    });
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Volver',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            } else {
              GoRouter.maybeOf(context)?.go('/');
            }
          },
        ),
        title: const Text(
          'Estudio Anatómico 3D',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: ResponsiveContainer.dashboard(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
          children: [
            _TopStudioTabBar(
              activeTab: _activeTab,
              brand: brand,
              onSelect: (tab) {
                AppTheme.tap();
                setState(() => _activeTab = tab);
              },
            ),
            const SizedBox(height: 16),
            AnimatedSwitcher(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (currentChild, previousChildren) => Stack(
                alignment: Alignment.topCenter,
                children: [
                  ...previousChildren,
                  if (currentChild != null) currentChild,
                ],
              ),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: child,
              ),
              child: KeyedSubtree(
                key: ValueKey(_activeTab),
                child: _activeTab == _StudioTab.body3d
                    ? _buildBody3dTab(context, brand, isDesktop, disableAnimations)
                    : _buildBiomechanicsTab(context, brand, isDesktop),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 1 — Cuerpo 3D Interactivo

  Widget _buildBody3dTab(
    BuildContext context,
    BrandTheme brand,
    bool isDesktop,
    bool disableAnimations,
  ) {
    final recoveryAsync = ref.watch(recoveryProvider);
    final ranksAsync = ref.watch(myRanksProvider);
    final exercisesAsync = ref.watch(allExercisesProvider);
    final morphology = ref.watch(avatarMorphologyProvider);

    final recoveryObj = recoveryAsync.valueOrNull;
    final recoveryByNorm = <String, MuscleRecovery>{
      for (final m in recoveryObj?.muscles ?? const <MuscleRecovery>[])
        AnatomyMuscleGroups.fromBackendCode(m.muscleGroup): m,
    };
    final recoveryMap = <String, double>{
      for (final entry in recoveryByNorm.entries)
        entry.key: entry.value.recovery.toDouble(),
    };
    if (recoveryMap.containsKey('BACK') &&
        !recoveryMap.containsKey('LOWER_BACK')) {
      recoveryMap['LOWER_BACK'] = recoveryMap['BACK']!;
    }

    final ranksList = ranksAsync.valueOrNull ?? const <UserRank>[];
    final ranksByNorm = <String, UserRank>{
      for (final r in ranksList)
        AnatomyMuscleGroups.fromBackendCode(r.muscleGroup): r,
    };
    final ranksTierMap = <String, String>{
      for (final entry in ranksByNorm.entries)
        entry.key: entry.value.currentRank,
    };
    if (ranksTierMap.containsKey('BACK') &&
        !ranksTierMap.containsKey('LOWER_BACK')) {
      ranksTierMap['LOWER_BACK'] = ranksTierMap['BACK']!;
    }

    final selectedNorm = _selectedMuscle == null
        ? null
        : AnatomyMuscleGroups.fromBackendCode(_selectedMuscle!);

    final viewerHeight = isDesktop ? 480.0 : 390.0;
    final targetYaw =
        (selectedNorm != null && AnatomyMuscleGroups.posterior.contains(selectedNorm))
            ? math.pi
            : 0.0;

    final Widget viewer = switch (_mode) {
      _AnatomyLayerMode.recovery => AnatomyViewer3D.recovery(
          recoveryMap,
          selectedMuscle: selectedNorm,
          height: viewerHeight,
          accentColor: brand.primary,
          initialYaw: targetYaw,
          morphology: morphology,
          showCallouts: true,
          enableAmbientPulse: true,
          onMuscleTap: (muscle) => setState(() => _selectedMuscle = muscle),
        ),
      _AnatomyLayerMode.ranks => AnatomyViewer3D.ranks(
          ranksTierMap,
          selectedMuscle: selectedNorm,
          height: viewerHeight,
          accentColor: brand.primary,
          initialYaw: targetYaw,
          morphology: morphology,
          showCallouts: true,
          enableAmbientPulse: true,
          onMuscleTap: (muscle) => setState(() => _selectedMuscle = muscle),
        ),
      _AnatomyLayerMode.explore => selectedNorm != null
          ? AnatomyViewer3D.target(
              primaryMuscle: selectedNorm,
              primaryColor: brand.primary,
              secondaryColor: brand.secondary,
              selectedMuscle: selectedNorm,
              height: viewerHeight,
              accentColor: brand.primary,
              initialYaw: targetYaw,
              morphology: morphology,
              showCallouts: true,
              enableAmbientPulse: true,
              onMuscleTap: (muscle) => setState(() => _selectedMuscle = muscle),
            )
          : AnatomyViewer3D(
              selectedMuscle: null,
              height: viewerHeight,
              accentColor: brand.primary,
              initialYaw: targetYaw,
              morphology: morphology,
              showCallouts: true,
              enableAmbientPulse: true,
              onMuscleTap: (muscle) => setState(() => _selectedMuscle = muscle),
            ),
    };

    final viewerColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: const Key('anatomy_mode_recovery'),
              label: const Text('Recuperación'),
              selected: _mode == _AnatomyLayerMode.recovery,
              onSelected: (_) {
                AppTheme.tap();
                setState(() => _mode = _AnatomyLayerMode.recovery);
              },
            ),
            ChoiceChip(
              key: const Key('anatomy_mode_ranks'),
              label: const Text('Rangos Musculares'),
              selected: _mode == _AnatomyLayerMode.ranks,
              onSelected: (_) {
                AppTheme.tap();
                setState(() => _mode = _AnatomyLayerMode.ranks);
              },
            ),
            ChoiceChip(
              key: const Key('anatomy_mode_explore'),
              label: const Text('Explorar Músculo'),
              selected: _mode == _AnatomyLayerMode.explore,
              onSelected: (_) {
                AppTheme.tap();
                setState(() {
                  _mode = _AnatomyLayerMode.explore;
                  _selectedMuscle ??= 'CHEST';
                });
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        _MorphologySelectorBar(
          selected: morphology,
          brand: brand,
          onSelect: (m) {
            AppTheme.tap();
            ref.read(avatarMorphologyProvider.notifier).setMorphology(m);
          },
        ),
        const SizedBox(height: 12),
        // Preserve user 3D orbit & X-Ray state seamlessly across Recovery / Ranks / Explore modes!
        viewer,
        if (_mode != _AnatomyLayerMode.explore) ...[
          const SizedBox(height: 10),
          AppCard(
            variant: AppCardVariant.subtle,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            margin: EdgeInsets.zero,
            child: AnimatedSwitcher(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              child: _mode == _AnatomyLayerMode.ranks
                  ? const _RankTierLegend(key: ValueKey('rank-legend'))
                  : const RecoveryLegend(key: ValueKey('recovery-legend')),
            ),
          ),
        ],
      ],
    );

    final inspectorPanel = _buildMuscleInspectorPanel(
      context: context,
      brand: brand,
      selectedNorm: selectedNorm,
      recoveryAsync: recoveryAsync,
      ranksAsync: ranksAsync,
      exercisesAsync: exercisesAsync,
      recoveryObj: recoveryObj,
      recoveryByNorm: recoveryByNorm,
      ranksByNorm: ranksByNorm,
    );

    if (isDesktop) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 6, child: viewerColumn),
          const SizedBox(width: 20),
          Expanded(flex: 5, child: inspectorPanel),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        viewerColumn,
        const SizedBox(height: 14),
        inspectorPanel,
      ],
    );
  }

  Widget _buildMuscleInspectorPanel({
    required BuildContext context,
    required BrandTheme brand,
    required String? selectedNorm,
    required AsyncValue<Recovery> recoveryAsync,
    required AsyncValue<List<UserRank>> ranksAsync,
    required AsyncValue<List<Exercise>> exercisesAsync,
    required Recovery? recoveryObj,
    required Map<String, MuscleRecovery> recoveryByNorm,
    required Map<String, UserRank> ranksByNorm,
  }) {
    final targetNorm = selectedNorm;
    final targetBackend = targetNorm == null
        ? null
        : AnatomyMuscleGroups.toBackendCode(targetNorm);
    final rec = targetNorm == null
        ? null
        : (recoveryByNorm[targetNorm] ??
            (targetBackend != null
                ? recoveryByNorm[AnatomyMuscleGroups.fromBackendCode(targetBackend)]
                : null));
    final rank = targetNorm == null
        ? null
        : (ranksByNorm[targetNorm] ??
            (targetBackend != null
                ? ranksByNorm[AnatomyMuscleGroups.fromBackendCode(targetBackend)]
                : null));

    final recPct = rec?.recovery ?? (recoveryObj?.overall ?? 100);
    final recColor = recoveryColor(recPct);
    final rankInfo = rank != null ? RankInfo.of(rank.currentRank) : null;
    final topRank = ranksByNorm.values.isEmpty
        ? null
        : ranksByNorm.values.reduce(
            (a, b) => a.rankPoints >= b.rankPoints ? a : b,
          );
    final topRankInfo =
        topRank != null ? RankInfo.of(topRank.currentRank) : null;
    final displayRank = targetNorm != null ? rank : topRank;
    final displayRankInfo = targetNorm != null ? rankInfo : topRankInfo;

    final catalogExercises = exercisesAsync.valueOrNull ?? const <Exercise>[];
    final matchingExercises = targetBackend == null
        ? catalogExercises.take(4).toList()
        : _filterTopExercisesForMuscle(catalogExercises, targetNorm!, targetBackend);
    final matchingAnimations = targetNorm == null
        ? ExerciseAnimationType.values.take(4).toList()
        : ExerciseAnimationType.values
            .where(
              (a) =>
                  a.primaryMuscle == targetNorm ||
                  a.secondaryMuscles.contains(targetNorm),
            )
            .take(4)
            .toList();

    return Column(
      key: const Key('anatomy_inspector_panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (recoveryAsync.hasError && _mode == _AnatomyLayerMode.recovery)
          AppCard(
            variant: AppCardVariant.subtle,
            borderColor: AppTheme.error,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 18,
                  color: AppTheme.error,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    apiErrorMessage(recoveryAsync.error!),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => ref.invalidate(recoveryProvider),
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),
        if (ranksAsync.hasError && _mode == _AnatomyLayerMode.ranks)
          AppCard(
            variant: AppCardVariant.subtle,
            borderColor: AppTheme.error,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 18,
                  color: AppTheme.error,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    apiErrorMessage(ranksAsync.error!),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => ref.invalidate(myRanksProvider),
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),

        // Main Inspector Summary Card
        AppCard(
          variant: AppCardVariant.glass,
          glow: _mode == _AnatomyLayerMode.ranks
              ? (displayRankInfo?.style.main ?? brand.primary)
              : (targetNorm != null ? recColor : brand.primary),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (_mode == _AnatomyLayerMode.ranks)
                    displayRank == null
                        ? const RankEmblem('BRONZE_1', size: 62, locked: true)
                        : RankEmblem(displayRank.currentRank, size: 62)
                  else
                    ProgressRing(
                      value: (recPct.clamp(0, 100)) / 100.0,
                      size: 68,
                      stroke: 7,
                      gradient: LinearGradient(
                        colors: [
                          recColor,
                          Color.lerp(recColor, Colors.white, 0.28)!,
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '$recPct%',
                            style: AppTheme.display(22),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          targetNorm == null
                              ? 'Inspector Anatómico'
                              : AnatomyMuscleGroups.label(targetNorm),
                          key: const Key('anatomy_inspector_title'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (_mode != _AnatomyLayerMode.ranks)
                              _StatusBadge(
                                label: targetNorm == null
                                    ? 'Preparación general · ${recoveryTierLabel(recPct)}'
                                    : recoveryTierLabel(recPct),
                                color: recColor,
                              ),
                            if (_mode == _AnatomyLayerMode.ranks &&
                                targetNorm == null &&
                                topRank != null &&
                                topRankInfo != null) ...[
                              _StatusBadge(
                                label:
                                    'Mejor: ${topRankInfo.label} · ${topRank.rankPoints} pts',
                                color: topRankInfo.style.main,
                              ),
                              _StatusBadge(
                                label: '${ranksByNorm.length} grupos con rango',
                                color: brand.secondary,
                              ),
                            ],
                            if (_mode == _AnatomyLayerMode.ranks &&
                                targetNorm == null &&
                                topRank == null)
                              const _StatusBadge(
                                label: 'Sin rangos aún',
                                color: AppTheme.textSecondary,
                              ),
                            if (rankInfo != null &&
                                targetNorm != null &&
                                (_mode == _AnatomyLayerMode.ranks ||
                                    _mode == _AnatomyLayerMode.explore))
                              _StatusBadge(
                                label:
                                    '${rankInfo.label} · ${rank!.rankPoints} pts',
                                color: rankInfo.style.main,
                              ),
                            if (rank == null &&
                                _mode == _AnatomyLayerMode.ranks &&
                                targetNorm != null)
                              const _StatusBadge(
                                label: 'Sin rango aún',
                                color: AppTheme.textSecondary,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _inspectorDescription(
                  targetNorm: targetNorm,
                  rec: rec,
                  rank: rank,
                  recoveryObj: recoveryObj,
                ),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                  height: 1.4,
                ),
              ),
              if (displayRank != null && _mode == _AnatomyLayerMode.ranks) ...[
                const SizedBox(height: 12),
                RankProgressBar(
                  rankCode: displayRank.currentRank,
                  points: displayRank.rankPoints,
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final code in AnatomyMuscleGroups.all)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: Key('anatomy_muscle_chip_$code'),
                          label: Text(AnatomyMuscleGroups.label(code)),
                          selected: targetNorm == code,
                          onSelected: (_) {
                            AppTheme.tap();
                            setState(() => _selectedMuscle = code);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Top Exercises for Selected Muscle
        SectionHeader(
          targetNorm == null
              ? 'Ejercicios destacados'
              : 'Top ejercicios · ${AnatomyMuscleGroups.label(targetNorm)}',
          subtitle: 'Toca un ejercicio para ver técnica y 3D',
        ),
        if (exercisesAsync.hasError)
          AppCard(
            variant: AppCardVariant.subtle,
            borderColor: AppTheme.error,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 16,
                  color: AppTheme.error,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Catálogo sin conexión · mostrando animaciones 3D locales',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => ref.invalidate(allExercisesProvider),
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),
        if (exercisesAsync.isLoading && !exercisesAsync.hasValue)
          const ListCardsSkeleton(
            count: 3,
            height: 70,
            padding: EdgeInsets.zero,
          )
        else if (matchingExercises.isNotEmpty)
          for (final ex in matchingExercises)
            AppCard(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              onTap: () => showTechniqueSheet(
                context,
                exerciseId: ex.id,
                name: ex.name,
                muscleGroup: ex.muscleGroup,
                category: ex.category,
                description: ex.description,
              ),
              child: Row(
                children: [
                  ExercisePhoto(
                    ex.name,
                    width: 52,
                    height: 52,
                    radius: 12,
                    shade: false,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ex.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${muscleName(ex.muscleGroup)} · ${categoryName(ex.category)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.view_in_ar_rounded,
                    size: 20,
                    color: brand.primary,
                  ),
                ],
              ),
            )
        else
          for (final anim in matchingAnimations)
            AppCard(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              onTap: () => _openBiomechanicsForAnimation(anim),
              child: Row(
                children: [
                  IconBadge(
                    Icons.view_in_ar_rounded,
                    gradient: brand.brandGradient,
                    size: 44,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          anim.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${AnatomyMuscleGroups.label(anim.primaryMuscle)} · ${_equipmentLabel(anim.equipment)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppTheme.textSecondary,
                  ),
                ],
              ),
            ),
      ],
    );
  }

  List<Exercise> _filterTopExercisesForMuscle(
    List<Exercise> all,
    String canonical,
    String backendCode,
  ) {
    final matched = all.where((e) {
      final exNorm = AnatomyMuscleGroups.fromBackendCode(e.muscleGroup);
      if (exNorm == canonical || e.muscleGroup == backendCode) return true;
      if (canonical == 'LOWER_BACK' && e.muscleGroup == 'BACK') return true;
      return false;
    }).toList();
    // Prioritize compound movements first
    matched.sort((a, b) {
      final ac = a.category == 'COMPOUND' ? 0 : 1;
      final bc = b.category == 'COMPOUND' ? 0 : 1;
      if (ac != bc) return ac.compareTo(bc);
      return a.name.compareTo(b.name);
    });
    return matched.take(5).toList();
  }

  String _inspectorDescription({
    required String? targetNorm,
    required MuscleRecovery? rec,
    required UserRank? rank,
    required Recovery? recoveryObj,
  }) {
    if (targetNorm == null) {
      return switch (_mode) {
        _AnatomyLayerMode.recovery => recoveryObj == null
            ? 'Toca cualquier músculo del modelo 3D para analizar su recuperación y ejercicios.'
            : 'Toca un músculo en 360° para inspeccionar su fatiga, tiempo de recuperación y top ejercicios.',
        _AnatomyLayerMode.ranks =>
          'Toca un músculo en 360° para ver tu rango competitivo, puntos y mejor 1RM.',
        _AnatomyLayerMode.explore =>
          'Selecciona un grupo muscular en el modelo 3D o en las etiquetas para explorar su biomecánica.',
      };
    }

    if (_mode == _AnatomyLayerMode.ranks) {
      if (rank == null) {
        return 'Aún no has registrado series para ${AnatomyMuscleGroups.label(targetNorm)}. Completa un entrenamiento para desbloquear su rango.';
      }
      return 'Mejor 1RM: ${rank.best1RM.toStringAsFixed(1)} kg · Volumen acumulado: ${(rank.totalVolume / 1000).toStringAsFixed(1)} t.';
    }

    if (rec == null || rec.lastTrainedAt == null) {
      return '${AnatomyMuscleGroups.label(targetNorm)} está fresco y listo para entrenar sin fatiga acumulada.';
    }
    return '${freshInLabel(rec.hoursUntilFresh)} · ${rec.recentSets} series registradas en las últimas 72 h.';
  }

  // ---------------------------------------------------------------------------
  // Tab 2 — Biomecánica 3D de Ejercicios

  Widget _buildBiomechanicsTab(
    BuildContext context,
    BrandTheme brand,
    bool isDesktop,
  ) {
    final allExercises = ref.watch(allExercisesProvider).valueOrNull ?? const [];
    final morphology = ref.watch(avatarMorphologyProvider);
    final normQuery = _norm(_bioQuery);
    final tokens = normQuery
        .split(RegExp(r'[\s/]+'))
        .where((t) => t.isNotEmpty)
        .toList();

    final filteredPresets = ExerciseAnimationType.values.where((anim) {
      if (tokens.isEmpty) return true;
      final haystack = _presetSearchHaystack(anim);
      return tokens.every(haystack.contains);
    }).toList();

    final filteredCatalog = tokens.isEmpty
        ? const <Exercise>[]
        : allExercises.where((e) {
            final haystack = _norm(
              '${e.name} ${muscleName(e.muscleGroup)} ${e.muscleGroup} '
              '${AnatomyMuscleGroups.label(e.muscleGroup)} '
              '${categoryName(e.category)} ${e.category}',
            );
            return tokens.every(haystack.contains);
          }).take(8).toList();

    final activeCatalog = _selectedCatalogExercise;
    final activeType = activeCatalog != null
        ? ExerciseAnimationType.detect(
            activeCatalog.name,
            muscleGroup: activeCatalog.muscleGroup,
          )
        : _selectedAnimation;
    final activeName = activeCatalog?.name ?? activeType.displayName;
    final activeMuscleBackend = activeCatalog?.muscleGroup ??
        AnatomyMuscleGroups.toBackendCode(activeType.primaryMuscle);
    final cues = _cuesForExercise(activeName, activeType);
    final warmupPreset = _warmupPresetFor(activeType, activeName);

    final demoHeight = isDesktop ? 440.0 : 360.0;

    final selectorHeader = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('biomechanics_search_field'),
          controller: _bioSearchCtrl,
          decoration: InputDecoration(
            hintText: 'Buscar ejercicio 3D o del catálogo...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _bioQuery.isNotEmpty
                ? IconButton(
                    tooltip: 'Limpiar búsqueda',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _bioSearchCtrl.clear();
                      setState(() => _bioQuery = '');
                    },
                  )
                : null,
          ),
          onChanged: (v) => setState(() => _bioQuery = v.trim()),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 52,
          child: filteredPresets.isEmpty
              ? const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Sin presets 3D directos; revisa los resultados del catálogo abajo.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                )
              : ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  children: [
                    for (final anim in filteredPresets)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: Key('bio_preset_${anim.name}'),
                          label: Text(anim.displayName),
                          selected: activeCatalog == null &&
                              _selectedAnimation == anim,
                          onSelected: (_) {
                            AppTheme.tap();
                            setState(() {
                              _selectedAnimation = anim;
                              _selectedCatalogExercise = null;
                            });
                          },
                        ),
                      ),
                  ],
                ),
        ),
        if (filteredCatalog.isNotEmpty) ...[
          const SizedBox(height: 6),
          SizedBox(
            height: 50,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 4),
              children: [
                for (final ex in filteredCatalog)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: Key('bio_catalog_${ex.id}'),
                      avatar: Icon(
                        Icons.fitness_center_rounded,
                        size: 15,
                        color: activeCatalog?.id == ex.id
                            ? brand.onPrimary
                            : AppTheme.textSecondary,
                      ),
                      label: Text(ex.name),
                      selected: activeCatalog?.id == ex.id,
                      onSelected: (_) {
                        AppTheme.tap();
                        setState(() {
                          _selectedCatalogExercise = ex;
                          _selectedAnimation = ExerciseAnimationType.detect(
                            ex.name,
                            muscleGroup: ex.muscleGroup,
                          );
                        });
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );

    final demoViewport = ExerciseDemo3D(
      key: const Key('biomechanics_demo_3d'),
      exerciseName: activeName,
      muscleGroup: activeMuscleBackend,
      animationType: activeCatalog == null ? activeType : null,
      height: demoHeight,
      accentColor: brand.primary,
      morphology: morphology,
    );

    final coachingCard = AppCard(
      variant: AppCardVariant.glass,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            activeName,
            key: const Key('biomechanics_active_title'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.display(28).copyWith(height: 1.08),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _StatusBadge(
                label: AnatomyMuscleGroups.label(activeType.primaryMuscle),
                color: brand.primary,
              ),
              _StatusBadge(
                label: _equipmentLabel(activeType.equipment),
                color: brand.secondary,
              ),
              for (final sec in activeType.secondaryMuscles.take(2))
                _StatusBadge(
                  label: AnatomyMuscleGroups.label(sec),
                  color: AppTheme.textSecondary,
                ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'CLAVES DE BIOMECÁNICA',
            style: AppTheme.label,
          ),
          const SizedBox(height: 10),
          for (final (i, cue) in cues.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    padding: const EdgeInsets.all(4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: brand.brandGradient,
                      shape: BoxShape.circle,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: brand.onBrandGradient,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        cue,
                        style: const TextStyle(
                          fontSize: 13.5,
                          height: 1.38,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          GradientButton(
            key: const Key('biomechanics_spotter_cta'),
            label: 'Probar con Spotter IA',
            icon: Icons.videocam_rounded,
            height: 50,
            onPressed: () {
              GoRouter.maybeOf(context)?.push(
                '/form-scanner',
                extra: FormScannerArgs(
                  exerciseName: activeName,
                  muscleGroup: activeMuscleBackend,
                  exerciseCues: cues,
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('biomechanics_warmup_cta'),
              onPressed: () {
                AppTheme.tap();
                showWarmupCalculatorSheet(
                  context,
                  initialWeightKg: warmupPreset.weight,
                  workingReps: warmupPreset.reps,
                  initialBarWeightKg: warmupPreset.bar,
                  exerciseName: activeName,
                );
              },
              icon: const Icon(
                Icons.local_fire_department_rounded,
                color: AppTheme.fire,
              ),
              label: const Text(
                'Calcular Calentamiento',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );

    if (isDesktop) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          selectorHeader,
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: demoViewport),
              const SizedBox(width: 20),
              Expanded(flex: 5, child: coachingCard),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        selectorHeader,
        const SizedBox(height: 12),
        demoViewport,
        const SizedBox(height: 14),
        coachingCard,
      ],
    );
  }
}

class _TopStudioTabBar extends StatelessWidget {
  final _StudioTab activeTab;
  final BrandTheme brand;
  final ValueChanged<_StudioTab> onSelect;

  const _TopStudioTabBar({
    required this.activeTab,
    required this.brand,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: _TabPill(
              key: const Key('anatomy_tab_body3d'),
              label: 'Cuerpo 3D Interactivo',
              icon: Icons.accessibility_new_rounded,
              active: activeTab == _StudioTab.body3d,
              brand: brand,
              onTap: () => onSelect(_StudioTab.body3d),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _TabPill(
              key: const Key('anatomy_tab_biomechanics'),
              label: 'Biomecánica 3D',
              icon: Icons.view_in_ar_rounded,
              active: activeTab == _StudioTab.biomechanics3d,
              brand: brand,
              onTap: () => onSelect(_StudioTab.biomechanics3d),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final BrandTheme brand;
  final VoidCallback onTap;

  const _TabPill({
    super.key,
    required this.label,
    required this.icon,
    required this.active,
    required this.brand,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = active ? brand.onBrandGradient : AppTheme.textSecondary;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          decoration: BoxDecoration(
            gradient: active ? brand.brandGradient : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final Color color;

  const _StatusBadge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    final safeText = ensureDarkSurfaceLegibility(
      color,
      surface: AppTheme.card,
      minContrast: 4.6,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: safeText,
        ),
      ),
    );
  }
}

class _RankTierLegend extends StatelessWidget {
  const _RankTierLegend({super.key});

  static const _tiers = [
    ('Bronce', 'BRONZE_1'),
    ('Plata', 'SILVER_1'),
    ('Oro', 'GOLD_1'),
    ('Platino', 'PLATINUM_1'),
    ('Diamante', 'DIAMOND'),
    ('Élite', 'ELITE'),
  ];

  @override
  Widget build(BuildContext context) => Wrap(
        key: const Key('anatomy_rank_legend'),
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 6,
        children: [
          for (final t in _tiers)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: AnatomyViewer3D.rankColorFor(t.$2),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  t.$1,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
        ],
      );
}

class _MorphologySelectorBar extends StatelessWidget {
  final AvatarMorphology selected;
  final BrandTheme brand;
  final ValueChanged<AvatarMorphology> onSelect;

  const _MorphologySelectorBar({
    required this.selected,
    required this.brand,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          for (final morph in AvatarMorphology.values)
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: Key('anatomy_morph_${morph.name}'),
                  onTap: () => onSelect(morph),
                  borderRadius: BorderRadius.circular(9),
                  child: AnimatedContainer(
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                    decoration: BoxDecoration(
                      color: selected == morph
                          ? brand.primary.withValues(alpha: 0.20)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: selected == morph
                            ? brand.primary.withValues(alpha: 0.72)
                            : Colors.transparent,
                      ),
                    ),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          morph.label,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: selected == morph
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: selected == morph
                                ? AppTheme.textPrimary
                                : AppTheme.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
