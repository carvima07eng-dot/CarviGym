import 'dart:async';
import 'dart:io';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/anatomy3d/anatomy3d.dart';
import 'package:carvigym/models/body_measurement.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/program.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/models/wellness.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/models/workout_set.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/boss_provider.dart';
import 'package:carvigym/providers/gamification_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/program_provider.dart';
import 'package:carvigym/providers/progress_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/user_provider.dart';
import 'package:carvigym/providers/wellness_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:carvigym/repositories/wellness_repository.dart';
import 'package:carvigym/repositories/workout_repository.dart';
import 'package:carvigym/screens/form_coach/form_scanner_screen.dart';
import 'package:carvigym/screens/home/dashboard_screen.dart';
import 'package:carvigym/screens/stats/stats_screen.dart';
import 'package:carvigym/screens/wellness/wellness_screen.dart';
import 'package:carvigym/screens/workout/active_workout_screen.dart';
import 'package:carvigym/screens/workout/workout_history_screen.dart';
import 'package:carvigym/services/workout_sound_service.dart';
import 'package:carvigym/widgets/body_map.dart';
import 'package:carvigym/widgets/charts/muscle_distribution_chart.dart';
import 'package:carvigym/widgets/charts/strength_standards_card.dart';
import 'package:carvigym/widgets/charts/volume_chart.dart';
import 'package:carvigym/widgets/charts/workout_heatmap.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:carvigym/widgets/workout/warmup_calculator_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide Badge;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/memory_secure_storage.dart';

Future<void> _loadFonts() async {
  final families = {
    'Poppins': ['Regular', 'Medium', 'SemiBold', 'Bold'],
    'BarlowCondensed': ['SemiBold', 'Bold', 'ExtraBold'],
  };
  for (final entry in families.entries) {
    final loader = FontLoader(entry.key);
    for (final weight in entry.value) {
      final bytes = File('assets/fonts/${entry.key}-$weight.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

Future<void> _pumpViewport(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(360, 640),
  double textScale = 1.25,
  List<Override> overrides = const [],
  BrandTheme? brand,
  bool disableAnimations = false,
}) async {
  tester.view.physicalSize = Size(size.width * 2, size.height * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.buildDarkTheme(brand: brand),
        builder: (context, widget) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: widget!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 950));
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 4));
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
}

Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
}

// ---------------------------------------------------------------------------
// Test Doubles

class _SpySoundService extends WorkoutSoundService {
  int setLoggedCalls = 0;
  int prCalls = 0;
  int restFinishedCalls = 0;
  bool _localEnabled = true;

  _SpySoundService()
      : super(
          hapticDispatcher: (_) async {},
          soundDispatcher: (_) async {},
        );

  @override
  bool get enabled => _localEnabled;

  @override
  bool get isLoaded => true;

  @override
  Future<bool> load() async => _localEnabled;

  @override
  Future<void> setEnabled(bool value) async {
    _localEnabled = value;
  }

  @override
  Future<bool> toggle() async {
    _localEnabled = !_localEnabled;
    return _localEnabled;
  }

  @override
  Future<void> playSetLogged() async {
    if (_localEnabled) setLoggedCalls++;
  }

  @override
  Future<void> playPrCelebration() async {
    if (_localEnabled) prCalls++;
  }

  @override
  Future<void> playRestFinished() async {
    if (_localEnabled) restFinishedCalls++;
  }
}

class _FixedSessionNotifier extends ActiveWorkoutNotifier {
  _FixedSessionNotifier(super.ref, WorkoutSession session) : super(loggedIn: false) {
    state = AsyncValue.data(session);
  }
}

class _SpyWorkoutRepository extends WorkoutRepository {
  _SpyWorkoutRepository({
    this.pages = const {},
    this.detailCompleter,
    this.failAddSetAtCall,
    this.failFinish = false,
  }) : super(Dio());

  final Map<int, PagedResponse<WorkoutSummary>> pages;
  Completer<Workout>? detailCompleter;
  int? failAddSetAtCall;
  bool failFinish;
  final List<WorkoutSetRequest> loggedSets = [];
  int _nextSetId = 500;
  int _addSetAttempts = 0;
  int historyCalls = 0;

  @override
  Future<WorkoutSet> addSet(int workoutId, WorkoutSetRequest request) async {
    _addSetAttempts++;
    if (failAddSetAtCall != null && _addSetAttempts == failAddSetAtCall) {
      throw DioException(
        requestOptions: RequestOptions(path: '/workouts/$workoutId/sets'),
        message: 'timeout',
      );
    }
    loggedSets.add(request);
    final id = _nextSetId++;
    return WorkoutSet(
      id: id,
      exerciseId: request.exerciseId,
      exerciseName: 'Press Banca',
      muscleGroup: 'CHEST',
      setNumber: loggedSets.length,
      weight: request.weight,
      reps: request.reps,
      rpe: request.rpe,
      estimated1RM: request.weight * (1 + request.reps / 30.0),
      formScore: request.formScore,
      verified: (request.formScore ?? 0) >= 85,
    );
  }

  @override
  Future<(Workout, XpAward?, BossHit?)> finishWorkout(int id, {String? notes}) async {
    if (failFinish) {
      throw DioException(
        requestOptions: RequestOptions(path: '/workouts/$id/finish'),
        message: 'offline',
      );
    }
    return super.finishWorkout(id, notes: notes);
  }

  @override
  Future<PagedResponse<WorkoutSummary>> getHistory({int page = 0, int size = 20}) async {
    historyCalls++;
    return pages[page] ??
        PagedResponse<WorkoutSummary>(
          content: const [],
          page: page,
          size: size,
          totalElements: 0,
          totalPages: 1,
          last: true,
        );
  }

  @override
  Future<Workout> getWorkout(int id) async {
    if (detailCompleter != null) return detailCompleter!.future;
    return Workout(
      id: id,
      userId: 1,
      routineName: 'Empuje Fuerza',
      durationMinutes: 54,
      totalVolume: 6400,
      sets: [
        WorkoutSet(
          id: 1,
          exerciseId: 10,
          exerciseName: 'Press Banca',
          muscleGroup: 'CHEST',
          setNumber: 1,
          weight: 100,
          reps: 6,
          rpe: 8,
          estimated1RM: 120,
          formScore: 94,
          verified: true,
        ),
      ],
    );
  }
}

class _SpyWellnessRepository extends WellnessRepository {
  _SpyWellnessRepository(this.defaultOverview, this.defaultMeasurements) : super(Dio());

  final WellnessOverview defaultOverview;
  BodyMeasurementOverview defaultMeasurements;
  bool failNextUpsert = false;
  int upsertCalls = 0;
  int deleteCalls = 0;
  int? lastDeletedId;
  double? lastBodyFat;
  double? lastLeftBicep;
  double? lastRightBicep;
  double? lastChest;

  @override
  Future<WellnessOverview> getToday({String? date}) async => defaultOverview;

  @override
  Future<BodyMeasurementOverview> getMeasurements() async => defaultMeasurements;

  @override
  Future<BodyMeasurementOverview> upsertMeasurement({
    String? measuredOn,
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
    upsertCalls++;
    if (failNextUpsert) {
      failNextUpsert = false;
      throw DioException(
        requestOptions: RequestOptions(path: '/wellness/measurements'),
        message: 'sin conexión',
      );
    }
    lastBodyFat = bodyFatPct;
    lastLeftBicep = leftBicepCm;
    lastRightBicep = rightBicepCm;
    lastChest = chestCm;
    return defaultMeasurements;
  }

  @override
  Future<BodyMeasurementOverview> deleteMeasurement(int id) async {
    deleteCalls++;
    lastDeletedId = id;
    return defaultMeasurements;
  }
}

class _OfflineCoachRepo extends CoachRepository {
  _OfflineCoachRepo() : super(Dio());

  @override
  Future<({String reply, String source, String? suggestedAction})> spotterChat({
    required String question,
    required String exerciseName,
    required String profile,
    int? reps,
    int? formScore,
    double? primaryAngle,
    double? secondaryAngle,
    double? minAngleReached,
    double? currentVelocity,
    double? avgVelocity,
    double? velocityLossPct,
    int? estimatedRir,
    List<String> recentIssues = const [],
    List<String> recentExchanges = const [],
    CancelToken? cancelToken,
    Duration receiveTimeout = const Duration(milliseconds: 4500),
  }) async {
    throw DioException(requestOptions: RequestOptions(path: '/coach/spotter-chat'));
  }
}

// ---------------------------------------------------------------------------
// Fixtures

UserProfile _user() => UserProfile(
      id: 1,
      username: 'carlos',
      displayName: 'Carlos Rivera',
      createdAt: '2026-01-01',
      totalWorkouts: 42,
      fitnessGoal: 'HYPERTROPHY',
      weeklyGoal: 4,
      onboardingCompleted: true,
    );

TrainingProgram _activeProgram() => const TrainingProgram(
      id: 7,
      userId: 1,
      name: 'Hipertrofia Push/Pull 6 Semanas',
      goal: 'HYPERTROPHY',
      durationWeeks: 6,
      daysPerWeek: 4,
      currentWeek: 3,
      completedDays: 10,
      totalDays: 24,
      adherencePct: 86.0,
      nextDay: ProgramDay(
        id: 11,
        weekNumber: 3,
        dayNumber: 3,
        title: 'Torso Empuje A',
        focusMuscles: 'CHEST,SHOULDERS,TRICEPS',
      ),
    );

TrainingHeatmap _heatmap() => const TrainingHeatmap(
      weeks: 16,
      startDate: '2026-08-17',
      endDate: '2026-12-04',
      totalWorkouts: 38,
      totalVolumeKg: 142500,
      activeDays: 36,
      longestStreakInWindow: 9,
      bestDayVolumeKg: 9800,
      days: [
        HeatmapDay(
          date: '2026-12-03',
          workouts: 1,
          sets: 18,
          volumeKg: 8200,
          intensityLevel: 4,
        ),
        HeatmapDay(
          date: '2026-12-01',
          workouts: 1,
          sets: 15,
          volumeKg: 6400,
          intensityLevel: 3,
        ),
      ],
    );

StrengthStandards _standards() => const StrengthStandards(
      bodyWeightKg: 78.0,
      overallScore: 76,
      overallTier: 'ADVANCED',
      powerTotalKg: 435.0,
      dotsScore: 302.4,
      lifts: [
        LiftStandard(
          liftKey: 'BENCH',
          liftName: 'Press Banca',
          muscleGroup: 'CHEST',
          best1RmKg: 115.0,
          bodyWeightRatio: 1.47,
          tier: 'ADVANCED',
          tierProgressPct: 68.0,
          nextTierName: 'ELITE',
          kgToNextTier: 12.5,
          verified: true,
        ),
        LiftStandard(
          liftKey: 'SQUAT',
          liftName: 'Sentadilla',
          muscleGroup: 'QUADRICEPS',
          best1RmKg: 145.0,
          bodyWeightRatio: 1.86,
          tier: 'INTERMEDIATE',
          tierProgressPct: 80.0,
          nextTierName: 'ADVANCED',
          kgToNextTier: 10.0,
          verified: false,
        ),
        LiftStandard(
          liftKey: 'DEADLIFT',
          liftName: 'Peso Muerto',
          muscleGroup: 'BACK',
          best1RmKg: 175.0,
          bodyWeightRatio: 2.24,
          tier: 'ADVANCED',
          tierProgressPct: 55.0,
          nextTierName: 'ELITE',
          kgToNextTier: 20.0,
          verified: true,
        ),
      ],
    );

List<PersonalRecord> _twelvePrs() => [
      for (var i = 1; i <= 12; i++)
        PersonalRecord(
          exerciseId: 100 + i,
          exerciseName: i == 1 ? 'Press Banca Inclinado con Mancuernas' : 'Ejercicio PR #$i',
          muscleGroup: i.isEven ? 'BACK' : 'CHEST',
          best1RM: 140.0 - i * 3.5,
          maxWeight: 110.0 - i * 2.5,
          maxReps: 8,
          verified: i <= 2,
          // PR #1 verified WITH score, PR #2 verified WITHOUT score -> must display 'VERIF.' (not 'OK')
          bestFormScore: i == 1 ? 94 : null,
        ),
    ];

BodyMeasurementOverview _measurementOverview() {
  const latest = BodyMeasurement(
    id: 21,
    measuredOn: '2026-12-04',
    weightKg: 78.2,
    bodyFatPct: 14.2,
    shouldersCm: 121.5,
    chestCm: 104.0,
    waistCm: 80.5,
    hipsCm: 96.0,
    leftBicepCm: 39.5,
    rightBicepCm: 40.0,
    leftThighCm: 58.5,
    rightThighCm: 60.0,
    notes: 'En ayunas',
  );
  const older = BodyMeasurement(
    id: 20,
    measuredOn: '2026-11-10',
    weightKg: 79.4,
    bodyFatPct: 15.8,
    shouldersCm: 120.0,
    chestCm: 102.5,
    waistCm: 83.0,
    leftBicepCm: 38.8,
    rightBicepCm: 39.2,
    leftThighCm: 57.5,
    rightThighCm: 59.0,
  );
  return const BodyMeasurementOverview(
    latest: latest,
    baseline: older,
    deltas: BodyMeasurementDeltas(
      weightVsBaselineKg: -1.2,
      bodyFatVsBaselinePct: -1.6,
      chestVsBaselineCm: 1.5,
      waistVsBaselineCm: -2.5,
      armsAvgVsBaselineCm: 0.8,
      thighsAvgVsBaselineCm: 1.0,
    ),
    bicepSymmetryPct: 98.75,
    thighSymmetryPct: 97.5,
    history: [older, latest],
  );
}

WellnessOverview _wellnessOverview() => WellnessOverview(
      today: const DailyWellness(
        date: '2026-12-04',
        caloriesConsumed: 1850,
        caloriesTarget: 2500,
        proteinG: 140,
        proteinTargetG: 170,
        carbsG: 190,
        carbsTargetG: 260,
        fatG: 52,
        fatTargetG: 70,
        waterMl: 1800,
        waterTargetMl: 2800,
        sleepHours: 7.5,
        energyLevel: 4,
        stressLevel: 2,
        bodyWeightKg: 78.2,
        steps: 8500,
        readinessScore: 85,
        readinessLabel: 'Listo para progresar',
      ),
      meals: const [],
      recentDays: const [],
      coachInsight: 'Gran consistencia semanal.',
    );

List<Override> _dashboardOverrides({TrainingProgram? activeProgram}) => [
      currentUserIdProvider.overrideWithValue(1),
      myProfileProvider.overrideWith((ref) async => _user()),
      weeklySummaryProvider.overrideWith(
        (ref) async => WeeklySummary(
          totalWorkouts: 3,
          totalVolume: 18400,
          newPRs: const ['Press Banca'],
          volumeChangePercent: 14.0,
          currentStreak: 6,
        ),
      ),
      streakProvider.overrideWith(
        (ref) async => Streak(currentStreak: 6, longestStreak: 14, multiplier: 1.2),
      ),
      progressProvider.overrideWith(
        (ref) async => Progress.fromJson({
          'level': {'level': 10, 'totalXp': 7200, 'levelXp': 500, 'levelXpNeeded': 900},
          'weekXp': 820,
          'league': 'GOLD',
          'leaguePosition': 2,
          'leagueSize': 12,
        }),
      ),
      myRanksProvider.overrideWith(
        (ref) async => [
          UserRank(
            muscleGroup: 'CHEST',
            currentRank: 'GOLD_2',
            rankPoints: 1480,
            best1RM: 112.5,
            totalVolume: 16000,
          ),
          UserRank(
            muscleGroup: 'QUADRICEPS',
            currentRank: 'PLATINUM_1',
            rankPoints: 1720,
            best1RM: 145,
            totalVolume: 21000,
          ),
        ],
      ),
      personalRecordsProvider.overrideWith((ref) async => const []),
      recoveryProvider.overrideWith(
        (ref) async => const Recovery(
          overall: 82,
          muscles: [
            MuscleRecovery(
              muscleGroup: 'CHEST',
              recovery: 86,
              status: 'FRESH',
              hoursUntilFresh: 0,
              recentSets: 10,
            ),
            MuscleRecovery(
              muscleGroup: 'QUADRICEPS',
              recovery: 35,
              status: 'FATIGUED',
              hoursUntilFresh: 36,
              recentSets: 14,
            ),
          ],
        ),
      ),
      currentBossProvider.overrideWith(
        (ref) async => const BossFight(
          id: 1,
          weekStart: '2026-11-30',
          name: 'Coloso de Acero',
          title: 'Guardián del Hierro',
          theme: 'FIRE',
          maxHp: 50000,
          currentHp: 21400,
          hpPercent: 42.8,
          defeated: false,
          rewardXp: 350,
          totalContributors: 8,
          myDamage: 4800,
        ),
      ),
      challengesProvider.overrideWith((ref) async => const []),
      myOrganizationsProvider.overrideWith((ref) async => const []),
      wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
      activeProgramProvider.overrideWith((ref) async => activeProgram),
      activeWorkoutProvider.overrideWith((ref) => ActiveWorkoutNotifier(ref, loggedIn: false)),
    ];

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  group('1. DashboardScreen: 3D Anatomy Hero, AI Mesocycle Card, Ctrl+K Search & Shimmer', () {
    testWidgets('shows DashboardSkeleton while profile is loading', (tester) async {
      final completer = Completer<UserProfile>();
      await _pumpViewport(
        tester,
        const DashboardScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          ..._dashboardOverrides(),
          myProfileProvider.overrideWith((ref) => completer.future),
        ],
      );

      expect(find.byType(DashboardSkeleton), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('renders 3D Anatomy Hero toggle (3D|2D), active Mesocycle card, Estudio 3D & Ctrl+K search at 360x640 @ 1.25x', (tester) async {
      final pushed = <String>[];
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(path: '/', builder: (_, __) => const DashboardScreen()),
          GoRoute(
            path: '/anatomy',
            builder: (ctx, __) {
              pushed.add('/anatomy');
              return Scaffold(body: TextButton(onPressed: () => ctx.pop(), child: const Text('AnatomyView')));
            },
          ),
          GoRoute(
            path: '/programs',
            builder: (ctx, __) {
              pushed.add('/programs');
              return Scaffold(body: TextButton(onPressed: () => ctx.pop(), child: const Text('ProgramsView')));
            },
          ),
        ],
      );

      tester.view.physicalSize = const Size(360 * 2, 640 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: _dashboardOverrides(activeProgram: _activeProgram()),
          child: MaterialApp.router(
            theme: AppTheme.darkTheme,
            builder: (context, widget) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.25)),
              child: widget!,
            ),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 950));

      // Header quick command palette search opens CommandPaletteDialog
      expect(find.byKey(const Key('dashboard_command_search_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('dashboard_command_search_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CommandPaletteDialog), findsOneWidget);
      Navigator.of(tester.element(find.byType(CommandPaletteDialog))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Active AI Mesocycle card visible and navigates to /programs
      await _scrollTo(tester, find.byKey(const Key('dashboard_active_mesocycle_card')));
      expect(find.text('Hipertrofia Push/Pull 6 Semanas'), findsOneWidget);
      expect(find.textContaining('Semana 3/6 · 86% adherencia · Siguiente: Torso Empuje A'), findsOneWidget);
      await _scrollAndTap(tester, find.byKey(const Key('dashboard_active_mesocycle_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(pushed, ['/programs']);
      await tester.tap(find.text('ProgramsView'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Scroll to Body Section -> default 3D AnatomyViewer3D, toggle to 2D BodyMap, back to 3D, tap Estudio 3D -> /anatomy
      await _scrollTo(tester, find.byKey(const Key('body_toggle_2d')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      expect(find.byType(BodyMap), findsNothing);

      await _scrollAndTap(tester, find.byKey(const Key('body_toggle_2d')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(BodyMap), findsOneWidget);

      await _scrollAndTap(tester, find.byKey(const Key('body_toggle_3d')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AnatomyViewer3D), findsOneWidget);

      // Switch to Recuperación while in 3D mode -> AnatomyViewer3D.recovery + legend visible
      await _scrollAndTap(tester, find.text('Recuperación'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      expect(find.text('Recuperación global: 82%'), findsOneWidget);

      await _scrollAndTap(tester, find.byKey(const Key('dashboard_anatomy_studio_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(pushed, ['/programs', '/anatomy']);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('renders cleanly at Desktop 1440x900 with fallback programs shortcut when no active program', (tester) async {
      await _pumpViewport(
        tester,
        const DashboardScreen(),
        size: const Size(1440, 900),
        textScale: 1.0,
        overrides: _dashboardOverrides(activeProgram: null),
      );

      expect(find.byKey(const Key('dashboard_programs_shortcut')), findsOneWidget);
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      expect(find.byType(AnimatedCounter), findsWidgets);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });

  group('2. StatsScreen: Heatmap, Strength Standards, 3D Muscle Toggle, All PRs & Responsive 2-Col', () {
    List<Override> statsOverrides({
      Completer<TrainingHeatmap>? holdHeatmap,
      Completer<StrengthStandards>? holdStandards,
    }) =>
        [
          currentUserIdProvider.overrideWithValue(1),
          weeklySummaryProvider.overrideWith(
            (ref) async => WeeklySummary(
              totalWorkouts: 4,
              totalVolume: 24500,
              newPRs: const ['Press Banca'],
              volumeChangePercent: 14.0,
              currentStreak: 5,
            ),
          ),
          weeklyVolumeProvider.overrideWith(
            (ref) async => [
              VolumeData(weekLabel: 'S1', totalVolume: 18000),
              VolumeData(weekLabel: 'S2', totalVolume: 21500),
              VolumeData(weekLabel: 'S3', totalVolume: 24500),
            ],
          ),
          muscleDistributionProvider.overrideWith(
            (ref) async => [
              MuscleDistribution(muscleGroup: 'CHEST', volume: 9000, percentage: 40),
              MuscleDistribution(muscleGroup: 'BACK', volume: 7800, percentage: 35),
              MuscleDistribution(muscleGroup: 'QUADRICEPS', volume: 5600, percentage: 25),
            ],
          ),
          trainingHeatmapProvider.overrideWith(
            (ref) => holdHeatmap != null ? holdHeatmap.future : Future.value(_heatmap()),
          ),
          strengthStandardsProvider.overrideWith(
            (ref) => holdStandards != null ? holdStandards.future : Future.value(_standards()),
          ),
          personalRecordsProvider.overrideWith((ref) async => _twelvePrs()),
          progressionProvider.overrideWith((ref, id) async => const []),
        ];

    testWidgets('shows ChartSkeleton while loading heatmap & standards without overflow', (tester) async {
      await _pumpViewport(
        tester,
        const StatsScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: statsOverrides(
          holdHeatmap: Completer<TrainingHeatmap>(),
          holdStandards: Completer<StrengthStandards>(),
        ),
      );

      expect(find.byType(ChartSkeleton), findsWidgets);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('renders Heatmap, 3D Muscle Distribution toggle, Strength Standards, VERIF. badge, positive + delta & Ver todos PRs at 360x640 @ 1.25x', (tester) async {
      await _pumpViewport(
        tester,
        const StatsScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        overrides: statsOverrides(),
      );

      // Positive '+' prefix on delta tile & Heatmap right below KPI tiles
      expect(find.text('+14%'), findsOneWidget);
      expect(find.byType(WorkoutHeatmapCard), findsOneWidget);

      // Scroll to Muscle Distribution and toggle Gráfico <-> 3D
      await _scrollTo(tester, find.byKey(const Key('stats_dist_3d_btn')));
      expect(find.byType(MuscleDistributionChart), findsOneWidget);

      await _scrollAndTap(tester, find.byKey(const Key('stats_dist_3d_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(AnatomyViewer3D), findsOneWidget);

      await _scrollAndTap(tester, find.byKey(const Key('stats_dist_chart_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(MuscleDistributionChart), findsOneWidget);

      // Scroll to Big-6 Strength Standards Card
      await _scrollTo(tester, find.byType(StrengthStandardsCard));
      expect(find.text('DOTS 302.4'), findsOneWidget);

      // Scroll to PRs -> check VERIF. (never OK), Ver todos (12) toggle, and tappable Technique Sheet
      await _scrollTo(tester, find.text('VERIF.'));
      expect(find.text('VERIF.'), findsOneWidget);
      expect(find.text('OK'), findsNothing);
      expect(find.text('Ejercicio PR #12'), findsNothing);

      await _scrollTo(tester, find.byKey(const Key('stats_toggle_all_prs_btn')));
      expect(find.text('Ver todos (12)'), findsOneWidget);
      await _scrollAndTap(tester, find.byKey(const Key('stats_toggle_all_prs_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Ejercicio PR #12'), findsOneWidget);

      // Tap a PR row -> opens Technique Sheet
      await _scrollAndTap(tester, find.text('Ejercicio PR #12'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('TÉCNICA'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('uses 2-column Desktop layout for VolumeChart + MuscleDistributionChart at 1440x900', (tester) async {
      await _pumpViewport(
        tester,
        const StatsScreen(),
        size: const Size(1440, 900),
        textScale: 1.0,
        overrides: statsOverrides(),
      );

      expect(find.byType(ResponsiveContainer), findsWidgets);
      await tester.scrollUntilVisible(
        find.byType(VolumeChart),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final volLeft = tester.getTopLeft(find.byType(VolumeChart)).dx;
      final distLeft = tester.getTopLeft(find.byType(MuscleDistributionChart)).dx;
      expect(distLeft, greaterThan(volLeft + 300));

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });

  group('3. WellnessScreen: Body Measurements, L/R Symmetry & Upsert/Delete Sheet', () {
    testWidgets('displays measurements, baseline deltas, L/R symmetry bars, validates & submits comma decimals and invalidates providers at 360x640 @ 1.25x', (tester) async {
      final spyRepo = _SpyWellnessRepository(_wellnessOverview(), _measurementOverview());
      var measurementReads = 0;
      var wellnessReads = 0;
      var standardsReads = 0;

      await _pumpViewport(
        tester,
        Consumer(
          builder: (context, ref, _) {
            // Watch strengthStandardsProvider so invalidation triggers re-fetch
            ref.watch(strengthStandardsProvider);
            return const WellnessScreen();
          },
        ),
        size: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          wellnessRepositoryProvider.overrideWithValue(spyRepo),
          myOrganizationsProvider.overrideWith((ref) async => const []),
          wellnessOverviewProvider.overrideWith((ref) async {
            wellnessReads++;
            return _wellnessOverview();
          }),
          bodyMeasurementsProvider.overrideWith((ref) async {
            measurementReads++;
            return _measurementOverview();
          }),
          strengthStandardsProvider.overrideWith((ref) async {
            standardsReads++;
            return _standards();
          }),
        ],
      );

      expect(measurementReads, 1);
      expect(wellnessReads, 1);
      expect(standardsReads, 1);

      // Scroll to Body Measurements & Symmetry section
      await _scrollTo(tester, find.text('Medidas Corporales y Simetría'));
      expect(find.text('14.2%'), findsOneWidget);
      expect(find.text('-1.6%'), findsOneWidget);
      expect(find.text('104.0 cm'), findsOneWidget);
      // Both Pecho (+1.5 cm) and Hombros (121.5 - 120.0 = +1.5 cm) display baseline delta pills
      expect(find.text('+1.5 cm'), findsNWidgets(2));
      expect(find.text('80.5 cm'), findsOneWidget);
      expect(find.text('-2.5 cm'), findsOneWidget);
      expect(find.text('121.5 cm'), findsOneWidget);

      // Symmetry % bars
      await _scrollTo(tester, find.text('98.8%'));
      expect(find.text('98.8%'), findsOneWidget);
      expect(find.text('97.5%'), findsOneWidget);

      // Open + Registrar medidas sheet
      await _scrollAndTap(tester, find.byKey(const Key('wellness_add_measurement_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Registrar medidas corporales'), findsOneWidget);

      // Enter invalid body fat -> inline error blocks submission
      await tester.enterText(find.widgetWithText(TextField, '% Grasa'), '95');
      await tester.tap(find.byKey(const Key('save_body_measurement_btn')));
      await tester.pump();
      expect(find.text('Entre 2 y 70 %'), findsOneWidget);
      expect(spyRepo.upsertCalls, 0);

      // Enter valid comma decimals & submit -> calls upsert + invalidates all 3 providers!
      await tester.enterText(find.widgetWithText(TextField, '% Grasa'), '13,8');
      await tester.enterText(find.widgetWithText(TextField, 'Pecho (cm)'), '105,5');
      await tester.enterText(find.widgetWithText(TextField, 'Bíceps Izq. (cm)'), '40,2');
      await tester.enterText(find.widgetWithText(TextField, 'Bíceps Der. (cm)'), '40,5');
      await tester.tap(find.byKey(const Key('save_body_measurement_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(spyRepo.upsertCalls, 1);
      expect(spyRepo.lastBodyFat, closeTo(13.8, 0.01));
      expect(spyRepo.lastChest, closeTo(105.5, 0.01));
      expect(spyRepo.lastLeftBicep, closeTo(40.2, 0.01));
      expect(spyRepo.lastRightBicep, closeTo(40.5, 0.01));
      expect(measurementReads, greaterThanOrEqualTo(2));
      expect(wellnessReads, greaterThanOrEqualTo(2));
      expect(standardsReads, greaterThanOrEqualTo(2));

      // Delete measurement from timeline (newest-first ordering puts latest id 21 first)
      await _scrollAndTap(tester, find.byTooltip('Eliminar medición').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(spyRepo.deleteCalls, 1);
      expect(spyRepo.lastDeletedId, 21);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('stays gracefully silent if bodyMeasurementsProvider errors and blocks empty measurement form submission', (tester) async {
      await _pumpViewport(
        tester,
        const WellnessScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          myOrganizationsProvider.overrideWith((ref) async => const []),
          wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
          bodyMeasurementsProvider.overrideWith(
            (ref) => Future<BodyMeasurementOverview>.error('offline'),
          ),
        ],
      );

      expect(find.text('Nutrición & Bienestar'), findsOneWidget);
      expect(find.text('Medidas Corporales y Simetría'), findsNothing);
      expect(tester.takeException(), isNull);
      await _finish(tester);

      // Empty measurements overview shows CTA and blocks empty form submit inline
      final spyRepo = _SpyWellnessRepository(_wellnessOverview(), const BodyMeasurementOverview());
      await _pumpViewport(
        tester,
        const WellnessScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          wellnessRepositoryProvider.overrideWithValue(spyRepo),
          myOrganizationsProvider.overrideWith((ref) async => const []),
          wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
          bodyMeasurementsProvider.overrideWith((ref) async => const BodyMeasurementOverview()),
        ],
      );

      await _scrollAndTap(tester, find.byKey(const Key('wellness_add_measurement_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.byKey(const Key('save_body_measurement_btn')));
      await tester.pump();
      expect(find.text('Introduce al menos una medida corporal.'), findsOneWidget);
      expect(spyRepo.upsertCalls, 0);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });

  group('4. ActiveWorkoutScreen: Pyramid Warm-Up Generator & Workout Audio/Haptics', () {
    testWidgets('opens WarmupCalculatorSheet, logs warm-up sets, toggles sounds & triggers PR/set/rest audio at 360x640 @ 1.25x', (tester) async {
      final spyWorkout = _SpyWorkoutRepository();
      final spySound = _SpySoundService();

      final session = WorkoutSession(
        workout: Workout(
          id: 10,
          userId: 1,
          startedAt: DateTime.now().subtract(const Duration(minutes: 6)).toIso8601String(),
          isLive: true,
          totalVolume: 0,
          sets: const [],
        ),
        plan: const [
          PlannedExercise(
            exerciseId: 1,
            name: 'Press Banca',
            muscleGroup: 'CHEST',
            targetSets: 4,
            targetReps: '5',
            targetWeight: 100.0,
            restSeconds: 1,
          ),
        ],
        history: {
          // Baseline 1RM = 100 kg so logging 100x5 (e1RM ~116.7) triggers PR celebration!
          1: [ProgressionData(date: '2026-11-20', weight: 80, reps: 5, estimated1RM: 93.3)],
        },
        ranksBefore: const [],
        badgesBefore: const {},
      );

      late ProviderContainer container;
      await _pumpViewport(
        tester,
        Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const ActiveWorkoutScreen();
          },
        ),
        size: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          workoutRepositoryProvider.overrideWithValue(spyWorkout),
          workoutSoundServiceProvider.overrideWithValue(spySound),
          activeWorkoutProvider.overrideWith((ref) => _FixedSessionNotifier(ref, session)),
          secureStorageProvider.overrideWithValue(memorySafeStorage()),
        ],
      );

      // Sound toggle button works cleanly
      expect(find.byKey(const Key('workout_sound_toggle_btn')), findsOneWidget);
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
      await tester.tap(find.byKey(const Key('workout_sound_toggle_btn')));
      await tester.pump();
      expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
      expect(spySound.enabled, isFalse);

      // Re-enable sound
      await tester.tap(find.byKey(const Key('workout_sound_toggle_btn')));
      await tester.pump();
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
      expect(spySound.enabled, isTrue);

      // Open Warm-Up Calculator via flame chip beside Plate Calculator
      expect(find.byKey(const Key('warmup_chip_1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('warmup_chip_1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(WarmupCalculatorSheet), findsOneWidget);
      expect(find.text('Añadir al entreno'), findsOneWidget);

      await tester.ensureVisible(find.text('Añadir al entreno'));
      await tester.pump();
      await tester.tap(find.text('Añadir al entreno'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Pyramid warm-up sets for 100kg x 5 logged cleanly + set logged sound fired
      expect(spyWorkout.loggedSets.length, greaterThanOrEqualTo(3));
      expect(spySound.setLoggedCalls, greaterThanOrEqualTo(1));

      // Log working PR set -> triggers playPrCelebration & starts rest timer
      await _scrollAndTap(tester, find.textContaining('Registrar serie'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(spySound.prCalls, 1);

      // Wait for 1-second wall-clock rest timer to finish naturally -> triggers playRestFinished!
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1150)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(spySound.restFinishedCalls, greaterThanOrEqualTo(1));

      // Manual skip does NOT trigger playRestFinished and stops active rest timer
      final finishedBeforeSkip = spySound.restFinishedCalls;
      container.read(restTimerProvider.notifier).start(45);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(container.read(restTimerProvider).active, isTrue);
      await tester.tap(find.byTooltip('Saltar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(container.read(restTimerProvider).active, isFalse);
      expect(spySound.restFinishedCalls, finishedBeforeSkip);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });

  group('5. WorkoutHistoryScreen: Pagination, Heatmap Date Filter, Detail Shimmer & WCAG Date Tile', () {
    testWidgets('supports Cargar más pagination, Heatmap date filtering, detail shimmer + RPE/Verified + technique tap, and zero overflow at 360x640 @ 1.25x', (tester) async {
      final detailCompleter = Completer<Workout>();
      final spyRepo = _SpyWorkoutRepository(
        detailCompleter: detailCompleter,
        pages: {
          0: PagedResponse<WorkoutSummary>(
            content: [
              WorkoutSummary(
                id: 1,
                startedAt: '2026-12-03T18:30:00',
                durationMinutes: 55,
                totalVolume: 8200,
                totalSets: 18,
                exerciseCount: 5,
                routineName: 'Torso Empuje Pro',
              ),
              WorkoutSummary(
                id: 2,
                startedAt: '2026-12-01T17:15:00',
                durationMinutes: 48,
                totalVolume: 6400,
                totalSets: 15,
                exerciseCount: 4,
                routineName: 'Pierna Fuerza',
              ),
            ],
            page: 0,
            size: 20,
            totalElements: 3,
            totalPages: 2,
            last: false,
          ),
          1: PagedResponse<WorkoutSummary>(
            content: [
              WorkoutSummary(
                id: 3,
                startedAt: '2026-11-28T10:00:00',
                durationMinutes: 42,
                totalVolume: 5100,
                totalSets: 12,
                exerciseCount: 4,
                routineName: 'Tirón Hipertrofia',
              ),
            ],
            page: 1,
            size: 20,
            totalElements: 3,
            totalPages: 2,
            last: true,
          ),
        },
      );

      // Light-tinted brand theme tests WCAG brand.onBrandGradient contrast inside 58x64 date tile
      final lightBrand = BrandTheme.fromColors(
        primary: const Color(0xFF00E5FF),
        secondary: const Color(0xFF22D39B),
        isWhiteLabeled: true,
        clubName: 'Bright Gym',
      );

      await _pumpViewport(
        tester,
        const WorkoutHistoryScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        brand: lightBrand,
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          workoutRepositoryProvider.overrideWithValue(spyRepo),
          trainingHeatmapProvider.overrideWith((ref) async => _heatmap()),
          progressionProvider.overrideWith((ref, id) async => const []),
        ],
      );

      // Heatmap pinned at top & routineName displayed on workout cards
      expect(find.byType(WorkoutHeatmapCard), findsOneWidget);
      expect(find.text('Torso Empuje Pro'), findsOneWidget);
      expect(find.text('Pierna Fuerza'), findsOneWidget);

      // Verify 58x64 date tile text uses high-contrast brand.onBrandGradient
      final dayText = tester.widget<Text>(find.text('3').first);
      expect(dayText.style?.color, lightBrand.onBrandGradient);

      // Tap heatmap cell for 2026-12-03 -> filters list & shows clearable chip
      final dec3Cell = find.byKey(const Key('heatmap_cell_2026-12-03'));
      await tester.ensureVisible(dec3Cell);
      await tester.pump();
      await tester.tap(dec3Cell);
      await tester.pump();
      expect(find.byKey(const Key('history_date_filter_chip')), findsOneWidget);
      expect(find.text('Torso Empuje Pro'), findsOneWidget);
      expect(find.text('Pierna Fuerza'), findsNothing);

      // Clear date filter -> restores both workouts
      await tester.tap(find.byTooltip('Quitar filtro de fecha'));
      await tester.pump();
      expect(find.text('Pierna Fuerza'), findsOneWidget);

      // Tap 'Cargar más' -> loads page 1 and appends 'Tirón Hipertrofia', hides button
      await _scrollTo(tester, find.byKey(const Key('history_load_more_btn')));
      expect(find.text('Cargar más'), findsOneWidget);
      await _scrollAndTap(tester, find.byKey(const Key('history_load_more_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tirón Hipertrofia'), findsOneWidget);
      expect(find.byKey(const Key('history_load_more_btn')), findsNothing);

      // Open detail sheet -> shows Obsidian ShimmerBox skeleton (NO CircularProgressIndicator)
      await _scrollAndTap(tester, find.text('Tirón Hipertrofia'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('workout_detail_shimmer')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Resolve detail future -> shows routineName, RPE, Verified formScore & tappable exercise card
      detailCompleter.complete(
        Workout(
          id: 3,
          userId: 1,
          routineName: 'Tirón Hipertrofia',
          durationMinutes: 42,
          totalVolume: 5100,
          sets: [
            WorkoutSet(
              id: 301,
              exerciseId: 42,
              exerciseName: 'Remo con Barra',
              muscleGroup: 'BACK',
              setNumber: 1,
              weight: 85,
              reps: 10,
              rpe: 9,
              estimated1RM: 113.3,
              formScore: 91,
              verified: true,
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Remo con Barra'), findsOneWidget);
      expect(find.text('Verificada 91%'), findsOneWidget);
      expect(find.text('RPE 9'), findsOneWidget);

      // Tap exercise card -> opens Technique Sheet
      await tester.tap(find.text('Remo con Barra'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('TÉCNICA'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });

  group('6. FormScannerScreen: Collapsible Draggable PiP 3D Guide', () {
    testWidgets('defaults OFF and toggles floating 140x170 mobile PiP ExerciseDemo3D cleanly at 360x640 @ 1.25x', (tester) async {
      await _pumpViewport(
        tester,
        const FormScannerScreen(
          args: FormScannerArgs(
            exerciseName: 'Sentadilla con barra',
            muscleGroup: 'QUADRICEPS',
            startInSimulator: true,
          ),
        ),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [coachRepositoryProvider.overrideWithValue(_OfflineCoachRepo())],
      );

      // Default OFF -> lightweight, no ExerciseDemo3D mounted
      expect(find.byType(ExerciseDemo3D), findsNothing);
      expect(find.byKey(const Key('spotter_guide_3d_toggle')), findsOneWidget);

      // Toggle ON -> renders 140x170 floating glass PiP card running ExerciseDemo3D
      await tester.tap(find.byKey(const Key('spotter_guide_3d_toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byKey(const Key('spotter_guide_3d_pip')), findsOneWidget);
      expect(find.byType(ExerciseDemo3D), findsOneWidget);
      final pipSize = tester.getSize(find.byKey(const Key('spotter_guide_3d_pip')));
      expect(pipSize.width, 140.0);
      expect(pipSize.height, 170.0);

      // Drag PiP card -> moves smoothly without overflow
      final posBefore = tester.getTopLeft(find.byKey(const Key('spotter_guide_3d_pip')));
      await tester.drag(find.byKey(const Key('spotter_guide_3d_pip')), const Offset(-60, 40));
      await tester.pump();
      final posAfter = tester.getTopLeft(find.byKey(const Key('spotter_guide_3d_pip')));
      expect(posAfter.dx, lessThan(posBefore.dx));

      // Collapse via PiP close button
      await tester.tap(find.byKey(const Key('spotter_guide_3d_close_btn')));
      await tester.pump();
      expect(find.byType(ExerciseDemo3D), findsNothing);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('renders 220x260 desktop PiP ExerciseDemo3D cleanly at 1440x900', (tester) async {
      await _pumpViewport(
        tester,
        const FormScannerScreen(
          args: FormScannerArgs(
            exerciseName: 'Press Banca',
            startInSimulator: true,
          ),
        ),
        size: const Size(1440, 900),
        textScale: 1.0,
        disableAnimations: true,
        overrides: [coachRepositoryProvider.overrideWithValue(_OfflineCoachRepo())],
      );

      await tester.tap(find.byKey(const Key('spotter_guide_3d_toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(ExerciseDemo3D), findsOneWidget);
      final pipSize = tester.getSize(find.byKey(const Key('spotter_guide_3d_pip')));
      expect(pipSize.width, 220.0);
      expect(pipSize.height, 260.0);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });

  group('7. Deep Review Edge-Case & Regression Guards', () {
    testWidgets('DashboardScreen 3D polygon hit-testing opens rank & recovery sheets for QUADS -> QUADRICEPS and colors LOWER_BACK from BACK', (tester) async {
      const longGoalProgram = TrainingProgram(
        id: 8,
        userId: 1,
        name: 'Bloque Atlético Explosivo',
        goal: 'ATHLETIC',
        durationWeeks: 8,
        daysPerWeek: 4,
        currentWeek: 2,
        completedDays: 6,
        totalDays: 32,
        adherencePct: 92.0,
        nextDay: ProgramDay(id: 99, weekNumber: 2, dayNumber: 3, title: '   '),
      );

      await _pumpViewport(
        tester,
        const DashboardScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          ..._dashboardOverrides(activeProgram: longGoalProgram),
          myRanksProvider.overrideWith(
            (ref) async => [
              UserRank(
                muscleGroup: 'QUADRICEPS',
                currentRank: 'PLATINUM_1',
                rankPoints: 2150,
                best1RM: 150,
                totalVolume: 21000,
              ),
              UserRank(
                muscleGroup: 'BACK',
                currentRank: 'GOLD_2',
                rankPoints: 1450,
                best1RM: 130,
                totalVolume: 18000,
              ),
            ],
          ),
          recoveryProvider.overrideWith(
            (ref) async => const Recovery(
              overall: 74,
              muscles: [
                MuscleRecovery(
                  muscleGroup: 'QUADRICEPS',
                  recovery: 35,
                  status: 'FATIGUED',
                  hoursUntilFresh: 36,
                  recentSets: 14,
                ),
                MuscleRecovery(
                  muscleGroup: 'BACK',
                  recovery: 55,
                  status: 'RECOVERING',
                  hoursUntilFresh: 18,
                  recentSets: 10,
                ),
              ],
            ),
          ),
        ],
      );

      // Long goal ('Rendimiento Atlético') & blank nextDay.title render cleanly without trailing 'Siguiente:'
      await _scrollTo(tester, find.byKey(const Key('dashboard_active_mesocycle_card')));
      expect(find.text('Rendimiento Atlético'), findsOneWidget);
      expect(find.textContaining('Siguiente:'), findsNothing);

      // Scroll to AnatomyViewer3D and verify BACK -> LOWER_BACK propagation
      await _scrollTo(tester, find.byType(AnatomyViewer3D));
      await tester.pump();
      final rankViewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
      expect(rankViewer.muscleColors['LOWER_BACK'], isNotNull);
      expect(rankViewer.muscleColors['LOWER_BACK'], rankViewer.muscleColors['BACK']);

      // Compute exact projected screen point for QUADS on AnatomyViewer3D and tap it!
      final viewerFinder = find.byType(AnatomyViewer3D);
      final viewerRect = tester.getRect(viewerFinder);
      final frontCam = Camera3D(yaw: 0.0, pitch: 0.08, distance: 4.25);
      final quadsLocal = frontCam.project(const Vec3(0.12, -0.31, 0.154), viewerRect.size)!.screen;

      await tester.tapAt(viewerRect.topLeft + quadsLocal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Must map QUADS -> QUADRICEPS and open showMuscleRankSheet with Platinum I!
      expect(find.text('Cuádriceps'), findsOneWidget);
      expect(find.text('Platino I'), findsOneWidget);
      Navigator.of(tester.element(find.text('Platino I'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Switch to Recuperación mode, verify LOWER_BACK inherits BACK recovery color, and tap QUADS again!
      await _scrollAndTap(tester, find.text('Recuperación'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final recViewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
      expect(recViewer.muscleColors['LOWER_BACK'], recViewer.muscleColors['BACK']);

      final recRect = tester.getRect(find.byType(AnatomyViewer3D));
      final recQuadsLocal = frontCam.project(const Vec3(0.12, -0.31, 0.154), recRect.size)!.screen;
      await tester.tapAt(recRect.topLeft + recQuadsLocal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Must open showMuscleRecoverySheet showing 35% recovery for Cuádriceps!
      expect(find.text('35%'), findsOneWidget);
      expect(find.text('Cuádriceps'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('StatsScreen 3D polygon hit-testing shows trained & untrained muscles, propagates LOWER_BACK, hides orphan standards header on error & avoids +0% delta', (tester) async {
      await _pumpViewport(
        tester,
        const StatsScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          weeklySummaryProvider.overrideWith(
            (ref) async => WeeklySummary(
              totalWorkouts: 2,
              totalVolume: 9000,
              newPRs: const [],
              volumeChangePercent: 0.3,
              currentStreak: 2,
            ),
          ),
          weeklyVolumeProvider.overrideWith((ref) async => const []),
          muscleDistributionProvider.overrideWith(
            (ref) async => [
              MuscleDistribution(muscleGroup: 'CHEST', volume: 9000, percentage: 40),
              MuscleDistribution(muscleGroup: 'BACK', volume: 7800, percentage: 35),
              MuscleDistribution(muscleGroup: 'QUADRICEPS', volume: 5600, percentage: 25),
            ],
          ),
          trainingHeatmapProvider.overrideWith((ref) async => _heatmap()),
          strengthStandardsProvider.overrideWith(
            (ref) => Future<StrengthStandards>.error('offline'),
          ),
          personalRecordsProvider.overrideWith((ref) async => const []),
        ],
      );

      // 0.3% rounded to 0 must display '0%', NEVER '+0%'
      expect(find.text('+0%'), findsNothing);
      expect(find.text('0%'), findsOneWidget);
      // Erroring strengthStandardsProvider must NOT leave an orphan 'Estándares de Fuerza' header
      expect(find.text('Estándares de Fuerza'), findsNothing);

      // Toggle Distribución muscular to 3D
      await _scrollAndTap(tester, find.byKey(const Key('stats_dist_3d_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final viewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
      expect(viewer.muscleColors['LOWER_BACK'], viewer.muscleColors['BACK']);

      // Tap projected QUADS polygon -> shows Cuádriceps · 25.0% · 5.6 t
      await _scrollTo(tester, find.byType(AnatomyViewer3D));
      final viewerRect = tester.getRect(find.byType(AnatomyViewer3D));
      final frontCam = Camera3D(yaw: 0.0, pitch: 0.08, distance: 4.25);
      final quadsLocal = frontCam.project(const Vec3(0.12, -0.31, 0.154), viewerRect.size)!.screen;

      await tester.tapAt(viewerRect.topLeft + quadsLocal);
      await tester.pump();
      final detailBar = find.byKey(const Key('stats_3d_selected_muscle_bar'));
      expect(detailBar, findsOneWidget);
      expect(find.descendant(of: detailBar, matching: find.text('Cuádriceps')), findsOneWidget);
      expect(find.descendant(of: detailBar, matching: find.text('25.0% · 5.6 t')), findsOneWidget);

      // Tap projected untrained ABS polygon -> shows Abdomen · 0.0% · Sin volumen
      final absLocal = frontCam.project(const Vec3(0.05, 0.14, 0.168), viewerRect.size)!.screen;
      await tester.tapAt(viewerRect.topLeft + absLocal);
      await tester.pump();
      expect(find.descendant(of: detailBar, matching: find.text('Abdomen')), findsOneWidget);
      expect(find.descendant(of: detailBar, matching: find.text('0.0% · Sin volumen')), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('WellnessScreen shows Hombros delta, uses single icon on + Registrar medidas, and preserves user input on API failure', (tester) async {
      final spyRepo = _SpyWellnessRepository(_wellnessOverview(), _measurementOverview())
        ..failNextUpsert = true;

      await _pumpViewport(
        tester,
        const WellnessScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          wellnessRepositoryProvider.overrideWithValue(spyRepo),
          myOrganizationsProvider.overrideWith((ref) async => const []),
          wellnessOverviewProvider.overrideWith((ref) async => _wellnessOverview()),
          bodyMeasurementsProvider.overrideWith((ref) async => _measurementOverview()),
        ],
      );

      await _scrollTo(tester, find.text('Hombros'));
      // Both Chest (+1.5 cm from deltas) and Hombros (+1.5 cm computed from baseline) render delta pills!
      expect(find.text('+1.5 cm'), findsNWidgets(2));
      // Button uses ruler icon rather than duplicate '+' icon beside '+ Registrar medidas'
      final addBtn = find.byKey(const Key('wellness_add_measurement_btn'));
      expect(find.descendant(of: addBtn, matching: find.byIcon(Icons.straighten_rounded)), findsOneWidget);
      expect(find.descendant(of: addBtn, matching: find.byIcon(Icons.add_rounded)), findsNothing);

      // Open sheet, edit bodyFat, submit when API fails -> sheet stays open with inline error & typed value intact!
      await _scrollAndTap(tester, addBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.enterText(find.widgetWithText(TextField, '% Grasa'), '13,4');
      await tester.tap(find.byKey(const Key('save_body_measurement_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(spyRepo.upsertCalls, 1);
      // Sheet stays open so user does NOT lose their entered numbers!
      expect(find.text('Registrar medidas corporales'), findsOneWidget);
      expect(find.text('13,4'), findsOneWidget);

      // Retry succeeds and closes sheet cleanly
      await tester.tap(find.byKey(const Key('save_body_measurement_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(spyRepo.upsertCalls, 2);
      expect(find.text('Registrar medidas corporales'), findsNothing);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('ActiveWorkoutScreen infers 0kg bar for dumbbells, reports partial warmup failures, and does not stick _manualRestStop on failed finish', (tester) async {
      final spyWorkout = _SpyWorkoutRepository(failAddSetAtCall: 2, failFinish: true);
      final spySound = _SpySoundService();

      final session = WorkoutSession(
        workout: Workout(
          id: 22,
          userId: 1,
          startedAt: DateTime.now().subtract(const Duration(minutes: 4)).toIso8601String(),
          isLive: true,
          totalVolume: 0,
          sets: const [],
        ),
        plan: const [
          PlannedExercise(
            exerciseId: 9,
            name: 'Curl con Mancuernas',
            muscleGroup: 'BICEPS',
            targetSets: 3,
            targetReps: '10',
            targetWeight: 16.0,
            restSeconds: 1,
          ),
        ],
        history: const {},
        ranksBefore: const [],
        badgesBefore: const {},
      );

      late ProviderContainer container;
      await _pumpViewport(
        tester,
        Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const ActiveWorkoutScreen();
          },
        ),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          workoutRepositoryProvider.overrideWithValue(spyWorkout),
          workoutSoundServiceProvider.overrideWithValue(spySound),
          activeWorkoutProvider.overrideWith((ref) => _FixedSessionNotifier(ref, session)),
          secureStorageProvider.overrideWithValue(memorySafeStorage()),
        ],
      );

      // 1. Open warm-up calculator for dumbbell exercise (16 kg) -> selects 'Sin barra (0 kg)' & multi-step pyramid!
      await tester.tap(find.byKey(const Key('warmup_chip_9')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final sheet = tester.widget<WarmupCalculatorSheet>(find.byType(WarmupCalculatorSheet));
      expect(sheet.initialBarWeightKg, 0.0);
      expect(find.text('Activación'), findsOneWidget);
      expect(find.text('Aproximación'), findsOneWidget);

      // 2. Tap 'Añadir al entreno' when set #2 fails -> logs set #1 and surfaces partial progress message!
      await tester.ensureVisible(find.text('Añadir al entreno'));
      await tester.pump();
      await tester.tap(find.text('Añadir al entreno'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(spyWorkout.loggedSets.length, 1);
      expect(find.textContaining('Se añadieron 1/'), findsOneWidget);

      // 3. Re-pump with GoRouter so _finish() can attempt finish while rest timer is inactive, fail,
      // and verify the NEXT natural rest timer still fires playRestFinished() (not swallowed by stale _manualRestStop)!
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const ActiveWorkoutScreen();
              },
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutRepositoryProvider.overrideWithValue(spyWorkout),
            workoutSoundServiceProvider.overrideWithValue(spySound),
            activeWorkoutProvider.overrideWith(
              (ref) => _FixedSessionNotifier(
                ref,
                session.copyWith(
                  workout: Workout(
                    id: 22,
                    userId: 1,
                    startedAt: session.workout.startedAt,
                    isLive: true,
                    totalVolume: 160,
                    sets: [
                      WorkoutSet(
                        id: 1,
                        exerciseId: 9,
                        exerciseName: 'Curl con Mancuernas',
                        muscleGroup: 'BICEPS',
                        setNumber: 1,
                        weight: 16,
                        reps: 10,
                        estimated1RM: 21.3,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            secureStorageProvider.overrideWithValue(memorySafeStorage()),
          ],
          child: MaterialApp.router(
            theme: AppTheme.darkTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Tap Terminar -> confirm while rest timer is INACTIVE -> finishWorkout throws error
      await tester.tap(find.text('Terminar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('Terminar').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // Now start a 1s rest timer and let it finish naturally -> MUST trigger playRestFinished()!
      final restCallsBefore = spySound.restFinishedCalls;
      container.read(restTimerProvider.notifier).start(1);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1150)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(spySound.restFinishedCalls, greaterThan(restCallsBefore));

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('WorkoutHistoryScreen keeps Heatmap selection synced after chip clear and matches UTC/finishedAt local calendar dates', (tester) async {
      // Construct a UTC timestamp whose local calendar date is 2026-12-03 regardless of host timezone!
      final localDec3 = DateTime(2026, 12, 3, 18, 30);
      final utcDec3Iso = localDec3.toUtc().toIso8601String();
      // Midnight-crossing workout: started Dec 2 23:40 local, finished Dec 3 00:25 local -> heatmap buckets on Dec 3!
      final localCrossStart = DateTime(2026, 12, 2, 23, 40).toUtc().toIso8601String();
      final localCrossFinish = DateTime(2026, 12, 3, 0, 25).toUtc().toIso8601String();

      final spyRepo = _SpyWorkoutRepository(
        pages: {
          0: PagedResponse<WorkoutSummary>(
            content: [
              WorkoutSummary(
                id: 1,
                startedAt: utcDec3Iso,
                finishedAt: utcDec3Iso,
                durationMinutes: 50,
                totalVolume: 7200,
                totalSets: 16,
                exerciseCount: 4,
                routineName: 'Entreno UTC Local',
              ),
              WorkoutSummary(
                id: 2,
                startedAt: localCrossStart,
                finishedAt: localCrossFinish,
                durationMinutes: 45,
                totalVolume: 5400,
                totalSets: 14,
                exerciseCount: 4,
                routineName: 'Entreno Medianoche',
              ),
            ],
            page: 0,
            size: 20,
            totalElements: 3,
            totalPages: 2,
            last: false,
          ),
        },
      );

      await _pumpViewport(
        tester,
        const WorkoutHistoryScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          workoutRepositoryProvider.overrideWithValue(spyRepo),
          trainingHeatmapProvider.overrideWith((ref) async => _heatmap()),
        ],
      );

      // 1. Tap 2026-12-03 -> matches BOTH UTC-localized workout AND midnight-crossing finishedAt workout!
      final dec3Cell = find.byKey(const Key('heatmap_cell_2026-12-03'));
      await tester.ensureVisible(dec3Cell);
      await tester.pump();
      await tester.tap(dec3Cell);
      await tester.pump();
      expect(find.byKey(const Key('history_date_filter_chip')), findsOneWidget);
      expect(find.text('Entreno UTC Local'), findsOneWidget);
      expect(find.text('Entreno Medianoche'), findsOneWidget);

      // 2. Clear via chip -> resets heatmap internal highlight cleanly so tapping 2026-12-03 AGAIN re-selects!
      await tester.tap(find.byTooltip('Quitar filtro de fecha'));
      await tester.pump();
      expect(find.byKey(const Key('history_date_filter_chip')), findsNothing);
      expect(find.byKey(const Key('heatmap_detail_pill')), findsNothing);

      final dec3CellAgain = find.byKey(const Key('heatmap_cell_2026-12-03'));
      await tester.ensureVisible(dec3CellAgain);
      await tester.pump();
      await tester.tap(dec3CellAgain);
      await tester.pump();
      expect(find.byKey(const Key('history_date_filter_chip')), findsOneWidget);
      expect(find.byKey(const Key('heatmap_detail_pill')), findsOneWidget);

      // 3. Tap 2026-12-01 (0 matches on page 0 while hasMore == true) -> shows 'Cargar más' search hint
      final dec1Cell = find.byKey(const Key('heatmap_cell_2026-12-01'));
      await tester.ensureVisible(dec1Cell);
      await tester.pump();
      await tester.tap(dec1Cell);
      await tester.pump();
      expect(find.textContaining('Cargar más'), findsWidgets);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('FormScannerScreen PiP 3D Guide handles 1.8x font scale + notch padding with live animation & updates on profile switch', (tester) async {
      tester.view.physicalSize = const Size(360 * 2, 640 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [coachRepositoryProvider.overrideWithValue(_OfflineCoachRepo())],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (context, widget) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.8),
                padding: const EdgeInsets.only(top: 48, bottom: 24),
                disableAnimations: false,
              ),
              child: widget!,
            ),
            home: const FormScannerScreen(
              args: FormScannerArgs(
                exerciseName: 'Sentadilla con barra',
                muscleGroup: 'QUADRICEPS',
                startInSimulator: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Open PiP 3D Guide with live animations running at 1.8x textScale + 48px notch padding
      await tester.tap(find.byKey(const Key('spotter_guide_3d_toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));

      expect(find.byKey(const Key('spotter_guide_3d_pip')), findsOneWidget);
      var demo = tester.widget<ExerciseDemo3D>(find.byType(ExerciseDemo3D));
      expect(demo.exerciseName, 'Sentadilla con barra');
      expect(demo.muscleGroup, 'QUADRICEPS');

      // PiP must stay below top notch + HUD safe bound
      final pipTop = tester.getTopLeft(find.byKey(const Key('spotter_guide_3d_pip'))).dy;
      expect(pipTop, greaterThanOrEqualTo(48 + 96.0));

      // Switch biomechanical profile to Peso Muerto -> ExerciseDemo3D updates dynamically!
      await tester.tap(find.text('Sentadilla con barra'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _scrollAndTap(tester, find.text('Peso Muerto / Bisagra'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      demo = tester.widget<ExerciseDemo3D>(find.byType(ExerciseDemo3D));
      expect(demo.exerciseName, 'Peso Muerto / Bisagra');
      expect(demo.muscleGroup, 'HAMSTRINGS');

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });
}
