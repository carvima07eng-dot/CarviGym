import 'dart:async';
import 'dart:io';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/form_coach/pose_analyzer.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/models/wellness.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/models/workout_set.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/boss_provider.dart';
import 'package:carvigym/providers/gamification_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/progress_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/user_provider.dart';
import 'package:carvigym/providers/wellness_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/gamification_repository.dart';
import 'package:carvigym/repositories/ranking_repository.dart';
import 'package:carvigym/repositories/stats_repository.dart';
import 'package:carvigym/repositories/wellness_repository.dart';
import 'package:carvigym/repositories/workout_repository.dart';
import 'package:carvigym/screens/form_coach/form_scanner_screen.dart';
import 'package:carvigym/screens/home/dashboard_screen.dart';
import 'package:carvigym/screens/routine/routine_detail_screen.dart';
import 'package:carvigym/screens/routine/routines_screen.dart';
import 'package:carvigym/screens/wellness/wellness_screen.dart';
import 'package:carvigym/screens/workout/active_workout_screen.dart';
import 'package:carvigym/screens/workout/workout_summary_screen.dart';
import 'package:carvigym/widgets/charts/muscle_distribution_chart.dart';
import 'package:carvigym/widgets/charts/progression_chart.dart';
import 'package:carvigym/widgets/charts/volume_chart.dart';
import 'package:carvigym/widgets/workout/plate_calculator_sheet.dart';
import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Badge;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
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
  Size size = const Size(390, 844),
  double textScale = 1.0,
  List<Override> overrides = const [],
  BrandTheme? brand,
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
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: widget!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 4));
}

// ---------------------------------------------------------------------------
// Fakes

class _SpyWellnessRepository extends WellnessRepository {
  _SpyWellnessRepository(this.defaultOverview) : super(Dio());

  final WellnessOverview defaultOverview;
  Completer<WellnessOverview>? holdNextMutation;
  bool failNextUpdateMetrics = false;
  bool failNextAddMeal = false;

  int updateMetricsCalls = 0;
  int addMealCalls = 0;
  int getTodayCalls = 0;
  String? lastRequestedDate;
  int? lastAddWaterMl;
  double? lastSleepHours;
  int? lastSorenessLevel;
  String? lastNotes;
  int? lastMealCalories;
  int? lastMealProtein;
  String? lastMealType;

  @override
  Future<WellnessOverview> getToday({String? date}) async {
    getTodayCalls++;
    lastRequestedDate = date;
    return defaultOverview;
  }

  @override
  Future<WellnessOverview> updateMetrics({
    String? date,
    int? waterMl,
    int? addWaterMl,
    int? waterTargetMl,
    int? caloriesTarget,
    int? proteinTargetG,
    int? carbsTargetG,
    int? fatTargetG,
    double? sleepHours,
    int? energyLevel,
    int? stressLevel,
    int? sorenessLevel,
    double? bodyWeightKg,
    int? steps,
    String? notes,
  }) async {
    updateMetricsCalls++;
    lastRequestedDate = date;
    lastAddWaterMl = addWaterMl;
    lastSleepHours = sleepHours;
    lastSorenessLevel = sorenessLevel;
    lastNotes = notes;
    if (failNextUpdateMetrics) {
      failNextUpdateMetrics = false;
      throw DioException(requestOptions: RequestOptions(path: '/wellness/metrics'));
    }
    if (holdNextMutation != null) {
      final c = holdNextMutation!;
      holdNextMutation = null;
      return c.future;
    }
    return defaultOverview;
  }

  @override
  Future<WellnessOverview> addMeal({
    String? date,
    required String mealType,
    required String name,
    required int calories,
    int proteinG = 0,
    int carbsG = 0,
    int fatG = 0,
  }) async {
    addMealCalls++;
    lastRequestedDate = date;
    lastMealType = mealType;
    lastMealCalories = calories;
    lastMealProtein = proteinG;
    if (failNextAddMeal) {
      failNextAddMeal = false;
      throw DioException(requestOptions: RequestOptions(path: '/wellness/meals'));
    }
    if (holdNextMutation != null) {
      final c = holdNextMutation!;
      holdNextMutation = null;
      return c.future;
    }
    return defaultOverview;
  }
}

class _SpyWorkoutRepository extends WorkoutRepository {
  _SpyWorkoutRepository() : super(Dio());
  int? startedRoutineId;
  final List<WorkoutSetRequest> loggedSets = [];
  int _nextSetId = 200;

  @override
  Future<Workout?> getActiveWorkout() async => null;

  @override
  Future<Workout> startWorkout({String? notes, bool isLive = true, int? routineId}) async {
    startedRoutineId = routineId;
    return Workout(
      id: 77,
      userId: 1,
      startedAt: DateTime.now().toIso8601String(),
      isLive: isLive,
      routineId: routineId,
      sets: const [],
    );
  }

  @override
  Future<WorkoutSet> addSet(int workoutId, WorkoutSetRequest request) async {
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
      avgVelocity: request.avgVelocity,
      formFeedback: request.formFeedback,
    );
  }
}

class _StubRankingRepository extends RankingRepository {
  _StubRankingRepository() : super(Dio());
  @override
  Future<List<UserRank>> getMyRanks() async => const [];
}

class _StubGamificationRepository extends GamificationRepository {
  _StubGamificationRepository() : super(Dio());
  @override
  Future<List<Badge>> getBadges() async => const [];
}

class _StubStatsRepository extends StatsRepository {
  _StubStatsRepository() : super(Dio());
  int activateDeloadCalls = 0;
  @override
  Future<List<ProgressionData>> getProgression(int exerciseId) async => const [];
  @override
  Future<BiomechanicsReport> activateDeloadShield() async {
    activateDeloadCalls++;
    return const BiomechanicsReport(
      pushSets: 14,
      pullSets: 12,
      pushPullRatio: 1.16,
      upperSets: 26,
      lowerSets: 18,
      upperLowerRatio: 1.44,
      setsLast7Days: 44,
      balanceScore: 86,
      deloadShieldActive: true,
      deloadShieldUntil: '2026-12-11',
    );
  }
}

class _StubAuthRepository extends AuthRepository {
  _StubAuthRepository() : super(Dio(), const FlutterSecureStorage());
  @override
  Future<String?> getToken() async => 'tok';
  @override
  Future<int?> getUserId() async => 1;
  @override
  Future<String?> getUsername() async => 'carlos';
  @override
  Future<String?> getRefreshToken() async => 'ref';
}

class _FixedSessionNotifier extends ActiveWorkoutNotifier {
  _FixedSessionNotifier(super.ref, WorkoutSession session) : super(loggedIn: false) {
    state = AsyncValue.data(session);
  }
}

// ---------------------------------------------------------------------------
// Fixtures

UserProfile _sampleUser() => UserProfile(
      id: 1,
      username: 'carlos',
      displayName: 'Carlos Rivera',
      createdAt: '2026-01-01',
      totalWorkouts: 36,
      fitnessGoal: 'HYPERTROPHY',
      weeklyGoal: 4,
      onboardingCompleted: true,
    );

DailyWellness _daily({
  String date = '2026-12-04',
  int readiness = 84,
  int calories = 1650,
  int caloriesTarget = 2500,
  int waterMl = 1500,
  double sleepHours = 7.5,
  int energy = 4,
  int stress = 2,
  int? soreness,
  double? weight = 78.2,
  int steps = 8400,
  String? notes,
}) =>
    DailyWellness(
      date: date,
      caloriesConsumed: calories,
      caloriesTarget: caloriesTarget,
      proteinG: 120,
      proteinTargetG: 165,
      carbsG: 180,
      carbsTargetG: 260,
      fatG: 48,
      fatTargetG: 70,
      waterMl: waterMl,
      waterTargetMl: 2800,
      sleepHours: sleepHours,
      energyLevel: energy,
      stressLevel: stress,
      sorenessLevel: soreness,
      bodyWeightKg: weight,
      steps: steps,
      notes: notes,
      readinessScore: readiness,
      readinessLabel: readiness < 45 ? 'Descanso prioritario hoy' : 'Listo para progresar',
      wellnessXpEarnedToday: 35,
    );

WellnessOverview _sampleOverview({
  DailyWellness? today,
  List<DailyWellness>? recentDays,
}) =>
    WellnessOverview(
      today: today ?? _daily(),
      meals: const [
        NutritionEntry(
          id: 10,
          logDate: '2026-12-04',
          mealType: 'LUNCH',
          name: 'Pollo con Arroz Basmati',
          calories: 620,
          proteinG: 50,
          carbsG: 72,
          fatG: 12,
        ),
      ],
      recentDays: recentDays ??
          [
            _daily(date: '2026-11-30', readiness: 65, weight: 78.8, calories: 2300, sleepHours: 6.5),
            _daily(date: '2026-12-01', readiness: 72, weight: 78.6, calories: 2450, sleepHours: 7.0),
            _daily(date: '2026-12-02', readiness: 78, weight: 78.4, calories: 2520, sleepHours: 7.5),
            _daily(date: '2026-12-03', readiness: 81, weight: 78.3, calories: 2480, sleepHours: 8.0),
            _daily(date: '2026-12-04', readiness: 84, weight: 78.2, calories: 1650, sleepHours: 7.5),
          ],
      coachInsight: 'Buena hidratación y sueño constante esta semana.',
    );

List<Override> _dashboardOverrides({
  int readiness = 84,
  List<OrganizationSummary> orgs = const [],
  OrganizationSummary? activeOrg,
  bool frozenStreak = false,
  String? deloadUntil = '2026-12-10',
  bool deloadActive = true,
  Challenge? challenge,
}) {
  final today = DateTime.now();
  final tomorrowIso =
      '${today.add(const Duration(days: 1)).year}-${today.add(const Duration(days: 1)).month.toString().padLeft(2, '0')}-${today.add(const Duration(days: 1)).day.toString().padLeft(2, '0')}';

  return [
    currentUserIdProvider.overrideWithValue(1),
    myProfileProvider.overrideWith((ref) async => _sampleUser()),
    weeklySummaryProvider.overrideWith(
      (ref) async => WeeklySummary(
        totalWorkouts: 3,
        totalVolume: 18400,
        newPRs: const ['Press Banca'],
        volumeChangePercent: 12.5,
        currentStreak: 6,
      ),
    ),
    streakProvider.overrideWith(
      (ref) async => Streak(
        currentStreak: 6,
        longestStreak: 14,
        multiplier: 1.2,
        frozenByWellness: frozenStreak,
      ),
    ),
    progressProvider.overrideWith(
      (ref) async => Progress.fromJson({
        'level': {'level': 9, 'totalXp': 6400, 'levelXp': 450, 'levelXpNeeded': 900},
        'weekXp': 780,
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
          rankPoints: 1450,
          best1RM: 105,
          totalVolume: 14200,
        ),
        UserRank(
          muscleGroup: 'BACK',
          currentRank: 'GOLD_1',
          rankPoints: 1320,
          best1RM: 115,
          totalVolume: 15800,
        ),
      ],
    ),
    personalRecordsProvider.overrideWith((ref) async => const []),
    recoveryProvider.overrideWith(
      (ref) async => Recovery(
        overall: 78,
        muscles: const [
          MuscleRecovery(muscleGroup: 'CHEST', recovery: 88, status: 'FRESH', hoursUntilFresh: 0, recentSets: 10),
        ],
        suggestion: const WorkoutSuggestion(
          type: 'PUSH',
          title: 'Empuje',
          reason: 'Pecho y tríceps listos para progresar.',
          readiness: 86,
          muscles: ['CHEST', 'TRICEPS'],
          exercises: [
            SuggestedExercise(
              exerciseId: 1,
              name: 'Press Banca',
              muscleGroup: 'CHEST',
              category: 'COMPOUND',
              sets: 4,
              reps: 8,
              restSeconds: 120,
            ),
          ],
        ),
        biomechanics: BiomechanicsReport(
          pushSets: 14,
          pullSets: 12,
          pushPullRatio: 1.16,
          upperSets: 26,
          lowerSets: 18,
          upperLowerRatio: 1.44,
          setsLast7Days: 44,
          balanceScore: 86,
          deloadShieldActive: deloadActive,
          deloadShieldUntil: deloadUntil,
        ),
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
    challengesProvider.overrideWith(
      (ref) async => [
        challenge ??
            Challenge(
              id: 1,
              title: 'Reto Interdepartamentos',
              description: 'Suma sesiones activas con tu equipo',
              type: 'WEEKLY',
              scope: 'ORGANIZATION',
              organizationId: 2,
              organizationName: 'Acme Corp',
              teamMode: 'DEPARTMENT',
              endDate: tomorrowIso,
              participantCount: 24,
              joined: true,
              myProgress: 12,
            ),
      ],
    ),
    myOrganizationsProvider.overrideWith((ref) async => orgs),
    if (activeOrg != null) activeOrganizationProvider.overrideWithValue(activeOrg),
    wellnessOverviewProvider.overrideWith(
      (ref) async => _sampleOverview(today: _daily(readiness: readiness)),
    ),
    activeWorkoutProvider.overrideWith((ref) => ActiveWorkoutNotifier(ref, loggedIn: false)),
  ];
}

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  group('Unified Readiness tier & date helpers', () {
    test('readinessTierColor maps all 4 dynamic tiers cleanly without ever showing green at 15', () {
      expect(readinessTierColor(95), AppTheme.success);
      expect(readinessTierColor(80), AppTheme.success);
      expect(readinessTierColor(79), AppTheme.accent);
      expect(readinessTierColor(60), AppTheme.accent);
      expect(readinessTierColor(59), AppTheme.warning);
      expect(readinessTierColor(45), AppTheme.warning);
      expect(readinessTierColor(44), AppTheme.error);
      expect(readinessTierColor(15), AppTheme.error);
    });

    test('formatDateEs converts ISO strings to dd/MM/yyyy and challengeCalendarDaysRemaining avoids double 1 DÍA', () {
      expect(formatDateEs('2026-12-10'), '10/12/2026');
      expect(formatDateEs('2026-01-05T14:30:00Z'), '05/01/2026');

      final now = DateTime(2026, 12, 4, 15, 30);
      expect(challengeCalendarDaysRemaining('2026-12-05', now: now), 1); // endDate - 1 -> 1 DÍA
      expect(challengeCalendarDaysRemaining('2026-12-04', now: now), 0); // endDate (today) -> HOY, NOT 1 DÍA!
      expect(challengeCalendarDaysRemaining('2026-12-03', now: now), -1); // past -> FIN
    });
  });

  group('DashboardScreen flagship Bento, Readiness colors, BrandTheme & responsive layouts', () {
    testWidgets('shows red Readiness at 15/100, activeOrganizationProvider club, frozen streak, Spanish deload date & org challenge', (tester) async {
      final gymA = OrganizationSummary.fromJson({
        'id': 1,
        'name': 'Primer Gym Ignorado',
        'slug': 'primer-gym',
        'orgType': 'GYM',
        'inviteCode': 'GYM-1',
        'currentOccupancy': 5,
        'maxCapacity': 50,
      });
      final corpB = OrganizationSummary.fromJson({
        'id': 2,
        'name': 'Acme Wellness HQ',
        'slug': 'acme-hq',
        'orgType': 'CORPORATE',
        'inviteCode': 'CORP-ACME',
        'tagline': 'Energía para tu equipo',
        'brandColor': '#FF4D8D',
        'currentOccupancy': 18,
        'maxCapacity': 80,
      });
      final brand = BrandTheme.fromColors(
        primary: const Color(0xFFFF4D8D),
        secondary: const Color(0xFF00D9FF),
        isWhiteLabeled: true,
        clubName: corpB.name,
        clubTagline: corpB.tagline,
        orgId: corpB.id,
      );

      await _pumpViewport(
        tester,
        const DashboardScreen(),
        size: const Size(390, 844),
        brand: brand,
        overrides: _dashboardOverrides(
          readiness: 15,
          orgs: [gymA, corpB],
          activeOrg: corpB,
          frozenStreak: true,
          deloadUntil: '2026-12-10',
          deloadActive: true,
        ),
      );

      // Readiness 15 must be rendered in red (AppTheme.error), NEVER green
      final scoreFinder = find.text('15');
      expect(scoreFinder, findsOneWidget);
      final scoreText = tester.widget<Text>(scoreFinder);
      expect(scoreText.style?.color, AppTheme.error);

      // Localized RECUPERACIÓN (no READINESS), Spotter pill, active club (corpB, NOT gymA!)
      expect(find.text('RECUPERACIÓN'), findsOneWidget);
      expect(find.textContaining('READINESS'), findsNothing);
      expect(find.text('Cámara + Voz manos libres'), findsOneWidget);
      expect(find.text('Acme Wellness HQ'), findsWidgets);
      expect(find.text('CORPORATIVO'), findsOneWidget);
      expect(find.text('18/80'), findsOneWidget);
      expect(find.text('Energía para tu equipo'), findsOneWidget);
      expect(find.text('Primer Gym Ignorado'), findsNothing);

      // Frozen streak badge
      expect(find.text('Racha protegida por Bienestar'), findsOneWidget);

      // Scroll down to verify Spanish dd/MM/yyyy deload date & org challenge badge
      await tester.drag(find.byType(ListView).first, const Offset(0, -900));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('10/12/2026'), findsWidgets);
      expect(find.textContaining('2026-12-10'), findsNothing);

      await tester.drag(find.byType(ListView).first, const Offset(0, -1400));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Departamentos · Acme Corp'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('renders 2-column executive layout at Desktop 1440x900 with zero overflow', (tester) async {
      await _pumpViewport(
        tester,
        const DashboardScreen(),
        size: const Size(1440, 900),
        overrides: _dashboardOverrides(readiness: 84, orgs: const []),
      );

      // Localized B2C fallback copy (no 'portal corporate')
      expect(find.text('Tu gimnasio o portal corporativo'), findsOneWidget);
      expect(find.textContaining('portal corporate'), findsNothing);

      // Verify 2-column executive split: Bento/Hero on left, Biomechanics/Boss on right
      final heroLeft = tester.getTopLeft(find.text('OBJETIVO SEMANAL')).dx;
      final bioLeft = tester.getTopLeft(find.text('Gemelo biomecánico (14 días)')).dx;
      expect(heroLeft, lessThan(600));
      expect(bioLeft, greaterThan(650));

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('renders cleanly at narrow Mobile 360x640 with 1.25x textScale without RenderFlex overflow', (tester) async {
      final gym = OrganizationSummary.fromJson({
        'id': 3,
        'name': 'Titan Performance Club Madrid',
        'slug': 'titan-madrid',
        'orgType': 'STUDIO',
        'inviteCode': 'STD-TITAN',
        'tagline': 'Entrenamiento funcional y fuerza',
        'currentOccupancy': 24,
        'maxCapacity': 40,
      });
      await _pumpViewport(
        tester,
        const DashboardScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        overrides: _dashboardOverrides(readiness: 52, orgs: [gym], activeOrg: gym, frozenStreak: true),
      );

      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -450));
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('activating Deload Shield invalidates both leagueProvider and progressProvider', (tester) async {
      final spyStats = _StubStatsRepository();
      var progressFetches = 0;
      var leagueFetches = 0;

      final baseOverrides = _dashboardOverrides(deloadActive: false)
          .where((o) => true)
          .toList();

      await _pumpViewport(
        tester,
        Consumer(
          builder: (context, ref, _) {
            // Keep leagueProvider watched so invalidation triggers a re-fetch
            ref.watch(leagueProvider);
            return const DashboardScreen();
          },
        ),
        size: const Size(1440, 900),
        overrides: [
          ...baseOverrides,
          statsRepositoryProvider.overrideWithValue(spyStats),
          progressProvider.overrideWith((ref) async {
            progressFetches++;
            return Progress.fromJson({
              'level': {'level': 9, 'totalXp': 6400, 'levelXp': 450, 'levelXpNeeded': 900},
              'weekXp': 780,
              'league': 'GOLD',
              'leaguePosition': 2,
              'leagueSize': 12,
            });
          }),
          leagueProvider.overrideWith((ref) async {
            leagueFetches++;
            return LeagueTable.fromJson({
              'league': 'GOLD',
              'weekEndsAt': DateTime.now().add(const Duration(days: 3)).toIso8601String(),
              'promoteCount': 2,
              'demoteCount': 1,
              'standings': const [],
            });
          }),
        ],
      );

      expect(progressFetches, 1);
      expect(leagueFetches, 1);

      await tester.ensureVisible(find.text('Activar Escudo de Descarga (7 días)'));
      await tester.pump();
      await tester.tap(find.text('Activar Escudo de Descarga (7 días)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Activar 7 días'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(spyStats.activateDeloadCalls, 1);
      expect(progressFetches, greaterThanOrEqualTo(2));
      expect(leagueFetches, greaterThanOrEqualTo(2));
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('handles extreme 320px @ 1.35x textScale with long CORPORATE club, full occupancy, null deload date & distinct Card/Boss Bento taps', (tester) async {
      final pushed = <String>[];
      final longCorp = OrganizationSummary.fromJson({
        'id': 9,
        'name': 'Corporación Internacional de Bienestar y Rendimiento S.A.',
        'slug': 'corp-larga',
        'orgType': 'CORPORATE',
        'inviteCode': 'CORP-999',
        'tagline': 'Salud corporativa avanzada para equipos híbridos globales',
        'currentOccupancy': 120,
        'maxCapacity': 120,
      });

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(path: '/', builder: (_, __) => const DashboardScreen()),
          GoRoute(
            path: '/card',
            builder: (ctx, __) {
              pushed.add('/card');
              return Scaffold(body: TextButton(onPressed: () => ctx.pop(), child: const Text('Card View')));
            },
          ),
          GoRoute(
            path: '/boss',
            builder: (ctx, __) {
              pushed.add('/boss');
              return Scaffold(body: TextButton(onPressed: () => ctx.pop(), child: const Text('Boss View')));
            },
          ),
        ],
      );

      tester.view.physicalSize = const Size(320 * 2, 568 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: _dashboardOverrides(
            readiness: 48,
            orgs: [longCorp],
            activeOrg: longCorp,
            frozenStreak: true,
            deloadActive: true,
            deloadUntil: null,
          ),
          child: MaterialApp.router(
            theme: AppTheme.darkTheme,
            builder: (context, widget) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.35)),
              child: widget!,
            ),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      // Verify zero overflow on extreme 320px @ 1.35x viewport + distinct Card vs Boss Bento navigation
      await tester.scrollUntilVisible(
        find.text('Carta 3D & Boss'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(find.text('CORPORATIVO'), findsOneWidget);
      expect(find.text('120/120'), findsOneWidget);

      // Tap outer Card tile -> /card
      await tester.ensureVisible(find.text('Carta 3D & Boss'));
      await tester.pump();
      await tester.tap(find.text('Carta 3D & Boss'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(pushed, ['/card']);
      await tester.tap(find.text('Card View'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      // Tap inner Boss HP pill -> /boss
      await tester.ensureVisible(find.textContaining('Boss 21400 HP'));
      await tester.pump();
      await tester.tap(find.textContaining('Boss 21400 HP'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(pushed, ['/card', '/boss']);
      await tester.tap(find.text('Boss View'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      // Scroll to Biomechanics card -> null deloadShieldUntil must NOT render trailing "hasta "
      await tester.scrollUntilVisible(
        find.text('Gemelo biomecánico (14 días)'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(find.textContaining('hasta '), findsNothing);
      expect(find.text('Escudo de Descarga activo'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });

  group('WellnessScreen 7-day chart, double-tap guard, telemetry, sheets & surplus warning', () {
    testWidgets('renders 7-day fl_chart with metric switchers, steps, stress, surplus warning & corporate privacy', (tester) async {
      final surplusDay = _daily(
        readiness: 15,
        calories: 3100,
        caloriesTarget: 2500,
        energy: 3,
        stress: 4,
        soreness: 3,
        steps: 8400,
        notes: 'Dormí poco por viaje',
      );
      final overview = _sampleOverview(today: surplusDay);
      final corp = OrganizationSummary.fromJson({
        'id': 5,
        'name': 'NovaTech Global',
        'slug': 'novatech',
        'orgType': 'CORPORATE',
        'inviteCode': 'CORP-NOVA',
        'myShareWellnessAggregate': true,
      });

      await _pumpViewport(
        tester,
        const WellnessScreen(),
        size: const Size(1440, 900),
        overrides: [
          wellnessOverviewProvider.overrideWith((ref) async => overview),
          myOrganizationsProvider.overrideWith((ref) async => [corp]),
        ],
      );

      // Readiness 15 is red + Spanish ÍNDICE (not READY)
      final scoreText = tester.widget<Text>(find.text('15'));
      expect(scoreText.style?.color, AppTheme.error);
      expect(find.text('ÍNDICE'), findsOneWidget);
      expect(find.text('READY'), findsNothing);

      // Steps, stress, soreness, notes, concise CTA
      expect(find.text('8400 / 10000'), findsOneWidget);
      expect(find.text('4/5'), findsOneWidget);
      expect(find.text('Agujetas 3/5'), findsOneWidget);
      expect(find.text('Dormí poco por viaje'), findsOneWidget);
      expect(find.text('Actualizar biometría y sueño'), findsOneWidget);

      // Surplus warning instead of false "Objetivo calórico cubierto"
      expect(find.text('+600 kcal sobre objetivo'), findsOneWidget);
      expect(find.text('Objetivo calórico cubierto'), findsNothing);

      // 7-day fl_chart LineChart & metric switchers
      expect(find.byType(LineChart), findsOneWidget);
      await tester.tap(find.text('Peso (kg)'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('Calorías'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('Sueño (h)'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(LineChart), findsOneWidget);

      // Corporate privacy footer shown for CORPORATE org
      expect(find.text('Privacidad Corporativa'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('blocks duplicate taps while _saving is true, supports -250 ml undo & day switcher, and validates biometrics without fabricating 7.5h sleep', (tester) async {
      final unloggedSleepDay = _daily(sleepHours: 0.0, waterMl: 1000);
      final overview = _sampleOverview(today: unloggedSleepDay);
      final spyRepo = _SpyWellnessRepository(overview);

      await _pumpViewport(
        tester,
        const WellnessScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          wellnessOverviewProvider.overrideWith((ref) async => overview),
          wellnessRepositoryProvider.overrideWithValue(spyRepo),
          myOrganizationsProvider.overrideWith((ref) async => const []),
        ],
      );

      // Ensure Corporate Privacy is NOT shown for non-corporate users
      expect(find.text('Privacidad Corporativa'), findsNothing);

      // Scroll to Hydration buttons and trigger held mutation to test double-tap lock
      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('+500 ml'));
      await tester.pumpAndSettle();
      final gate = Completer<WellnessOverview>();
      spyRepo.holdNextMutation = gate;

      await tester.tap(find.text('+500 ml'));
      await tester.pump();
      // Rapid second tap while in-flight must be ignored!
      await tester.tap(find.text('+500 ml'));
      await tester.pump();
      await tester.tap(find.text('-250 ml'));
      await tester.pump();
      expect(spyRepo.updateMetricsCalls, 1);

      // Complete first mutation, then test -250 ml water undo
      gate.complete(overview);
      await tester.pumpAndSettle();
      await tester.tap(find.text('-250 ml'));
      await tester.pumpAndSettle();
      expect(spyRepo.updateMetricsCalls, 2);
      expect(spyRepo.lastAddWaterMl, -250);

      // Scroll back to top: test biometrics sheet inline error + unlogged sleep not fabricated
      await tester.drag(find.byType(ListView).first, const Offset(0, 600));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Actualizar biometría y sueño'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Actualizar biometría y sueño'));
      await tester.pumpAndSettle();

      expect(find.text('Sin registrar'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Peso corporal (kg)'), '12');
      await tester.ensureVisible(find.text('Actualizar estado diario'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Actualizar estado diario'));
      await tester.pumpAndSettle();
      // Inline error appears and sheet stays open
      expect(find.text('Entre 25 y 350 kg'), findsOneWidget);
      expect(spyRepo.updateMetricsCalls, 2);

      // Fix weight, pick soreness 4, enter notes, submit without touching sleep slider
      await tester.enterText(find.widgetWithText(TextField, 'Peso corporal (kg)'), '78.0');
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '4'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '4'));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, 'Notas del día (opcional)'), 'Piernas cargadas');
      await tester.ensureVisible(find.text('Actualizar estado diario'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Actualizar estado diario'));
      await tester.pumpAndSettle();

      expect(spyRepo.updateMetricsCalls, 3);
      expect(spyRepo.lastSleepHours, isNull);
      expect(spyRepo.lastSorenessLevel, 4);
      expect(spyRepo.lastNotes, 'Piernas cargadas');

      // Test Day Switcher (← Ayer)
      await tester.ensureVisible(find.byTooltip('Día anterior'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Día anterior'));
      await tester.pumpAndSettle();
      expect(spyRepo.getTodayCalls, 1);
      expect(spyRepo.lastRequestedDate, isNotNull);
      expect(find.textContaining('Ayer'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('hides FAB during error state and clamps meal kcal in toast', (tester) async {
      await _pumpViewport(
        tester,
        const WellnessScreen(),
        overrides: [
          wellnessOverviewProvider.overrideWith((ref) => Future<WellnessOverview>.error('offline')),
        ],
      );
      expect(find.byType(FloatingActionButton), findsNothing);
      await _finish(tester);

      final overview = _sampleOverview();
      final spyRepo = _SpyWellnessRepository(overview);
      await _pumpViewport(
        tester,
        const WellnessScreen(),
        overrides: [
          wellnessOverviewProvider.overrideWith((ref) async => overview),
          wellnessRepositoryProvider.overrideWithValue(spyRepo),
        ],
      );
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Nombre de la comida'), 'Mega Bowl');
      await tester.enterText(find.widgetWithText(TextField, 'Kcal'), '9999');
      await tester.tap(find.text('Guardar comida'));
      await tester.pumpAndSettle();

      expect(spyRepo.lastMealCalories, 5000);
      expect(find.text('Comida registrada (+5000 kcal)'), findsOneWidget);
      await _finish(tester);
    });

    testWidgets('recovers cleanly from past-day mutation error, clears existing notes & clamps -250 ml toast', (tester) async {
      final lowWaterWithNote = _daily(waterMl: 100, notes: 'Nota anterior');
      final overview = _sampleOverview(today: lowWaterWithNote);
      final spyRepo = _SpyWellnessRepository(overview);

      await _pumpViewport(
        tester,
        const WellnessScreen(),
        size: const Size(390, 844),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          wellnessOverviewProvider.overrideWith((ref) async => overview),
          wellnessRepositoryProvider.overrideWithValue(spyRepo),
          myOrganizationsProvider.overrideWith((ref) async => const []),
        ],
      );

      // -250 ml when waterMl == 100 must toast clamped -100 ml
      await tester.ensureVisible(find.text('-250 ml'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('-250 ml'));
      await tester.pumpAndSettle();
      expect(find.text('-100 ml de agua'), findsOneWidget);

      // Clearing a previously saved note sends '' (not null) so backend clears it
      await tester.ensureVisible(find.text('Actualizar biometría y sueño'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Actualizar biometría y sueño'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Notas del día (opcional)'), '');
      await tester.ensureVisible(find.text('Actualizar estado diario'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Actualizar estado diario'));
      await tester.pumpAndSettle();
      expect(spyRepo.lastNotes, '');

      // Switch to Yesterday (-1), fail next updateMetrics, confirm _saving unlocks and retry succeeds
      await tester.ensureVisible(find.byTooltip('Día anterior'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Día anterior'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ayer'), findsOneWidget);

      spyRepo.failNextUpdateMetrics = true;
      await tester.ensureVisible(find.text('+500 ml'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+500 ml'));
      await tester.pumpAndSettle();
      final callsAfterFail = spyRepo.updateMetricsCalls;

      // Retry must work because _saving unlocked in finally
      await tester.tap(find.text('+500 ml'));
      await tester.pumpAndSettle();
      expect(spyRepo.updateMetricsCalls, callsAfterFail + 1);
      expect(spyRepo.lastRequestedDate, isNotNull);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });

  group('Coach-Assigned Routines & RoutineDetailScreen', () {
    final ownRoutine = Routine(
      id: 1,
      creatorId: 1,
      creatorUsername: 'carlos',
      name: 'Rutina Propia Empuje',
      exercises: [
        RoutineExercise(
          exerciseId: 1,
          exerciseName: 'Press Banca',
          muscleGroup: 'CHEST',
          orderIndex: 0,
          targetSets: 4,
          targetReps: '8',
        ),
      ],
    );
    final coachRoutine = Routine(
      id: 2,
      creatorId: 1,
      creatorUsername: 'carlos',
      name: 'Fuerza Base Fase 1',
      assignedByUserId: 99,
      assignedByName: 'Coach Marta',
      assignedByOrgId: 10,
      assignedByOrgName: 'Titan Club',
      coachNote: 'Controla 3 segundos la bajada en sentadilla.',
      targetDaysPerWeek: 4,
      exercises: [
        RoutineExercise(
          exerciseId: 13,
          exerciseName: 'Sentadilla con barra',
          muscleGroup: 'QUADRICEPS',
          orderIndex: 0,
          targetSets: 4,
          targetReps: '6',
          targetWeight: 90,
        ),
      ],
    );

    testWidgets('RoutinesScreen pins coach-assigned routine at top with badge, days/week & note', (tester) async {
      await _pumpViewport(
        tester,
        const RoutinesScreen(),
        overrides: [
          myRoutinesProvider.overrideWith((ref) async => [ownRoutine, coachRoutine]),
          activeWorkoutProvider.overrideWith((ref) => ActiveWorkoutNotifier(ref, loggedIn: false)),
        ],
      );

      expect(find.textContaining('Asignada por tu entrenador'), findsOneWidget);
      expect(find.text('4 días/semana'), findsOneWidget);
      expect(find.text('Controla 3 segundos la bajada en sentadilla.'), findsOneWidget);

      final coachY = tester.getTopLeft(find.text('Fuerza Base Fase 1')).dy;
      final ownY = tester.getTopLeft(find.text('Rutina Propia Empuje')).dy;
      expect(coachY, lessThan(ownY));
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('RoutineDetailScreen renders branded Coach Assignment Card and navigates to coach chat', (tester) async {
      String? pushedChatRoute;
      final router = GoRouter(
        initialLocation: '/routines/2',
        routes: [
          GoRoute(path: '/routines/2', builder: (_, __) => const RoutineDetailScreen(routineId: 2)),
          GoRoute(
            path: '/chat/:userId',
            builder: (_, state) {
              pushedChatRoute = '/chat/${state.pathParameters['userId']}';
              return const Scaffold(body: Text('Chat Entrenador'));
            },
          ),
        ],
      );

      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_StubAuthRepository()),
            routineDetailProvider.overrideWith((ref, id) async => coachRoutine),
            activeWorkoutProvider.overrideWith((ref) => ActiveWorkoutNotifier(ref, loggedIn: false)),
          ],
          child: MaterialApp.router(theme: AppTheme.darkTheme, routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Asignada por tu entrenador · Coach Marta (Titan Club)'), findsOneWidget);
      expect(find.text('4 días/semana'), findsOneWidget);
      expect(find.text('Controla 3 segundos la bajada en sentadilla.'), findsOneWidget);
      expect(find.text('Chatear con Coach Marta'), findsOneWidget);
      expect(find.textContaining('Creada por @carlos'), findsNothing);

      await tester.tap(find.text('Chatear con Coach Marta'));
      await tester.pumpAndSettle();
      expect(pushedChatRoute, '/chat/99');
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('RoutineDetailScreen formats anonymous coach attribution & singular 1 día/semana cleanly', (tester) async {
      final anonCoachRoutine = Routine(
        id: 3,
        creatorId: 1,
        creatorUsername: 'carlos',
        name: 'Movilidad Express',
        assignedByUserId: 88,
        assignedByOrgName: 'Titan Club',
        targetDaysPerWeek: 1,
        exercises: coachRoutine.exercises,
      );

      await _pumpViewport(
        tester,
        const RoutineDetailScreen(routineId: 3),
        size: const Size(320, 568),
        textScale: 1.25,
        overrides: [
          authRepositoryProvider.overrideWithValue(_StubAuthRepository()),
          routineDetailProvider.overrideWith((ref, id) async => anonCoachRoutine),
          activeWorkoutProvider.overrideWith((ref) => ActiveWorkoutNotifier(ref, loggedIn: false)),
        ],
      );

      expect(find.text('Asignada por tu entrenador (Titan Club)'), findsOneWidget);
      expect(find.text('1 día/semana'), findsOneWidget);
      expect(find.text('Chatear con tu entrenador'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });

  group('ActiveWorkoutScreen ergonomics, auto-regulation pill & routineId flow', () {
    testWidgets('IdleView shows coach-assigned badge and forwards routineId to startWorkout', (tester) async {
      final spyWorkout = _SpyWorkoutRepository();
      final coachRoutine = Routine(
        id: 42,
        creatorId: 1,
        creatorUsername: 'carlos',
        name: 'Hipertrofia Coach',
        assignedByUserId: 99,
        assignedByName: 'Coach Marta',
        targetDaysPerWeek: 3,
        exercises: [
          RoutineExercise(
            exerciseId: 1,
            exerciseName: 'Press Banca',
            muscleGroup: 'CHEST',
            orderIndex: 0,
            targetSets: 4,
            targetReps: '8',
          ),
        ],
      );

      await _pumpViewport(
        tester,
        const ActiveWorkoutScreen(),
        overrides: [
          currentUserIdProvider.overrideWithValue(null),
          myRoutinesProvider.overrideWith((ref) async => [coachRoutine]),
          workoutRepositoryProvider.overrideWithValue(spyWorkout),
          rankingRepositoryProvider.overrideWithValue(_StubRankingRepository()),
          gamificationRepositoryProvider.overrideWithValue(_StubGamificationRepository()),
          statsRepositoryProvider.overrideWithValue(_StubStatsRepository()),
        ],
      );

      expect(find.text('Asignada por tu entrenador'), findsOneWidget);
      await tester.tap(find.text('Hipertrofia Coach'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(spyWorkout.startedRoutineId, 42);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('ActiveView renders auto-regulation pill, wide >=38px steppers, WCAG Terminar contrast & clean SetRow at 360x640 @ 1.25x', (tester) async {
      final session = WorkoutSession(
        workout: Workout(
          id: 10,
          userId: 1,
          startedAt: DateTime.now().subtract(const Duration(minutes: 12)).toIso8601String(),
          isLive: true,
          totalVolume: 1230,
          sets: [
            WorkoutSet(
              id: 101,
              exerciseId: 1,
              exerciseName: 'Press Banca',
              muscleGroup: 'CHEST',
              setNumber: 1,
              weight: 102.5,
              reps: 12,
              rpe: 8,
              estimated1RM: 143.5,
              formScore: 94,
              verified: true,
            ),
          ],
        ),
        plan: const [
          PlannedExercise(
            exerciseId: 1,
            name: 'Press Banca',
            muscleGroup: 'CHEST',
            targetSets: 4,
            targetReps: '8',
          ),
          PlannedExercise(
            exerciseId: 13,
            name: 'Sentadilla con barra',
            muscleGroup: 'QUADRICEPS',
            targetSets: 4,
            targetReps: '8',
          ),
        ],
        history: {
          1: [ProgressionData(date: '2026-11-28', weight: 95, reps: 10, estimated1RM: 126.7)],
          13: [ProgressionData(date: '2026-11-28', weight: 100, reps: 8, estimated1RM: 126.7)],
        },
        ranksBefore: const [],
        badgesBefore: const {},
        readinessScore: 35,
        deloadShieldActive: true,
      );

      await _pumpViewport(
        tester,
        const ActiveWorkoutScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          activeWorkoutProvider.overrideWith((ref) => _FixedSessionNotifier(ref, session)),
        ],
      );

      // WCAG AAA contrast on neon green 'Terminar' button
      final finishBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Terminar'),
      );
      expect(finishBtn.style?.foregroundColor?.resolve({}), AppTheme.background);

      // SetRow displays '102.5 kg × 12' + PR + Verificada + RPE cleanly without overflow
      expect(find.text('102.5 kg × 12'), findsOneWidget);
      expect(find.text('PR'), findsOneWidget);
      expect(find.text('Verificada 94%'), findsOneWidget);
      expect(find.text('RPE 8'), findsOneWidget);

      // Stepper +/- hit targets must be >= 38px wide
      final minusSize = tester.getSize(find.byTooltip('Restar KG').first);
      final plusSize = tester.getSize(find.byTooltip('Sumar KG').first);
      expect(minusSize.width, greaterThanOrEqualTo(38.0));
      expect(plusSize.width, greaterThanOrEqualTo(38.0));

      // Scroll to second exercise (0 sets logged yet) -> auto-regulation pill shown with -15% deload (85 kg)
      await tester.scrollUntilVisible(
        find.text('Ajustado por recuperación / descarga'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Ajustado por recuperación / descarga'), findsOneWidget);
      expect(find.text('Sugerido: 85 kg × 8'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('Spotter IA round-trip derives clamped RPE (0 -> 10, 12 -> 1), sends returnResultOnFinish & renders cleanly at 320px @ 1.25x', (tester) async {
      final spyWorkout = _SpyWorkoutRepository();
      final capturedArgs = <FormScannerArgs>[];
      final queuedResults = <FormScanResult>[
        const FormScanResult(
          reps: 8,
          formScore: 93,
          avgVelocity: 0.62,
          velocityLossPct: 14,
          estimatedRir: 0,
          verified: true,
          feedback: 'Profundidad óptima',
          profile: FormProfile.press,
        ),
        const FormScanResult(
          reps: 6,
          formScore: 88,
          avgVelocity: 0.75,
          velocityLossPct: 5,
          estimatedRir: 12,
          verified: true,
          feedback: 'Velocidad sobrada',
          profile: FormProfile.press,
        ),
      ];

      final session = WorkoutSession(
        workout: Workout(
          id: 10,
          userId: 1,
          startedAt: DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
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
            targetReps: '8',
            targetWeight: 102.5,
          ),
        ],
        history: const {},
        ranksBefore: const [],
        badgesBefore: const {},
      );

      await _pumpViewport(
        tester,
        const ActiveWorkoutScreen(),
        size: const Size(320, 568),
        textScale: 1.25,
        overrides: [
          workoutRepositoryProvider.overrideWithValue(spyWorkout),
          activeWorkoutProvider.overrideWith((ref) => _FixedSessionNotifier(ref, session)),
          secureStorageProvider.overrideWithValue(memorySafeStorage()),
          formScanLauncherProvider.overrideWithValue((context, args) async {
            capturedArgs.add(args);
            return queuedResults.removeAt(0);
          }),
        ],
      );

      // 1. First Spotter IA scan: estimatedRir == 0 -> RPE clamped to 10
      await tester.tap(find.text('Spotter IA'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(capturedArgs.length, 1);
      expect(capturedArgs.first.returnResultOnFinish, isTrue);
      expect(capturedArgs.first.exerciseName, 'Press Banca');
      expect(capturedArgs.first.muscleGroup, 'CHEST');
      expect(capturedArgs.first.weight, 102.5);
      expect(find.textContaining('Spotter IA: 93% VERIFICADA · 0.62 m/s · RPE 10'), findsOneWidget);

      await tester.ensureVisible(find.text('Registrar serie 1'));
      await tester.pump();
      await tester.tap(find.text('Registrar serie 1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(spyWorkout.loggedSets.length, 1);
      expect(spyWorkout.loggedSets.first.rpe, 10);
      expect(spyWorkout.loggedSets.first.reps, 8);
      expect(spyWorkout.loggedSets.first.formScore, 93);

      // 2. Second Spotter IA scan: estimatedRir == 12 -> RPE clamped to 1
      await tester.ensureVisible(find.text('Spotter IA'));
      await tester.pump();
      await tester.tap(find.text('Spotter IA'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Spotter IA: 88% VERIFICADA · 0.75 m/s · RPE 1'), findsOneWidget);

      await tester.ensureVisible(find.text('Registrar serie 2'));
      await tester.pump();
      await tester.tap(find.text('Registrar serie 2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(spyWorkout.loggedSets.length, 2);
      expect(spyWorkout.loggedSets.last.rpe, 1);
      expect(spyWorkout.loggedSets.last.reps, 6);

      // Stepper hit targets stay >= 38px even at 320px width
      final minusSize = tester.getSize(find.byTooltip('Restar KG').first);
      expect(minusSize.width, greaterThanOrEqualTo(38.0));

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });

  group('WorkoutSummaryScreen Refuel Card, real rewardXp & Boss push navigation', () {
    testWidgets('shows real bossHit.rewardXp, pushes /boss preserving summary, and logs 1-tap Refuel to wellness', (tester) async {
      final spyWellness = _SpyWellnessRepository(_sampleOverview());
      var wellnessReads = 0;

      final result = WorkoutResult(
        workout: Workout(
          id: 55,
          userId: 1,
          durationMinutes: 48,
          totalVolume: 8400,
          sets: [
            WorkoutSet(
              id: 1,
              exerciseId: 1,
              exerciseName: 'Press Banca',
              muscleGroup: 'CHEST',
              setNumber: 1,
              weight: 100,
              reps: 8,
              estimated1RM: 126.7,
            ),
          ],
        ),
        records: const [],
        rankChanges: const [],
        newBadges: const [],
        streak: 5,
        bossHit: const BossHit(
          id: 9,
          bossId: 1,
          bossName: 'Coloso de Acero',
          bossCurrentHp: 0,
          bossMaxHp: 50000,
          bossDefeated: true,
          justDefeated: true,
          userId: 1,
          username: 'carlos',
          damage: 4200,
          critical: true,
          verifiedBonus: true,
          rewardXp: 420,
          headline: '¡Golpe final de Carlos!',
        ),
      );

      final router = GoRouter(
        initialLocation: '/summary',
        routes: [
          GoRoute(
            path: '/summary',
            builder: (_, __) => Consumer(
              builder: (context, ref, _) {
                // Keep wellnessOverviewProvider watched so invalidation triggers a genuine re-fetch
                ref.watch(wellnessOverviewProvider);
                return WorkoutSummaryScreen(result: result);
              },
            ),
          ),
          GoRoute(
            path: '/boss',
            builder: (ctx, __) => Scaffold(
              body: ElevatedButton(
                onPressed: () => ctx.pop(),
                child: const Text('Volver desde Boss'),
              ),
            ),
          ),
        ],
      );

      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            wellnessRepositoryProvider.overrideWithValue(spyWellness),
            wellnessOverviewProvider.overrideWith((ref) async {
              wellnessReads++;
              return _sampleOverview();
            }),
          ],
          child: MaterialApp.router(theme: AppTheme.darkTheme, routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      // Real rewardXp (+420 XP), NOT hardcoded +250 XP
      expect(find.text('¡BOSS DERROTADO! (+420 XP)'), findsOneWidget);
      expect(find.textContaining('+250 XP'), findsNothing);

      // Tap Boss card -> pushes /boss, and popping returns to preserved summary!
      await tester.tap(find.text('¡BOSS DERROTADO! (+420 XP)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Volver desde Boss'), findsOneWidget);

      await tester.tap(find.text('Volver desde Boss'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('¡BOSS DERROTADO! (+420 XP)'), findsOneWidget);

      // Trigger 1-tap Post-Workout Refuel Card
      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.ensureVisible(find.text('Registrar recarga ahora'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('+500 ml agua · Batido Proteína (+28g P)'), findsOneWidget);
      await tester.tap(find.text('Registrar recarga ahora'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(spyWellness.updateMetricsCalls, 1);
      expect(spyWellness.lastAddWaterMl, 500);
      expect(spyWellness.addMealCalls, 1);
      expect(spyWellness.lastMealType, 'POST_WORKOUT');
      expect(spyWellness.lastMealProtein, 28);
      expect(find.text('Recarga registrada en Bienestar'), findsOneWidget);
      expect(wellnessReads, greaterThanOrEqualTo(2));

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('Refuel Card retries meal idempotently without double-logging water if addMeal fails', (tester) async {
      final spyWellness = _SpyWellnessRepository(_sampleOverview())..failNextAddMeal = true;
      var wellnessReads = 0;

      final result = WorkoutResult(
        workout: Workout(
          id: 56,
          userId: 1,
          durationMinutes: 40,
          totalVolume: 6000,
          sets: const [],
        ),
        records: const [],
        rankChanges: const [],
        newBadges: const [],
        streak: 2,
      );

      await _pumpViewport(
        tester,
        Consumer(
          builder: (context, ref, _) {
            ref.watch(wellnessOverviewProvider);
            return WorkoutSummaryScreen(result: result);
          },
        ),
        overrides: [
          wellnessRepositoryProvider.overrideWithValue(spyWellness),
          wellnessOverviewProvider.overrideWith((ref) async {
            wellnessReads++;
            return _sampleOverview();
          }),
        ],
      );

      expect(wellnessReads, 1);
      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.ensureVisible(find.text('Registrar recarga ahora'));
      await tester.pump(const Duration(milliseconds: 200));

      // First tap: water succeeds, meal fails -> still invalidates wellness for persisted water!
      await tester.tap(find.text('Registrar recarga ahora'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(spyWellness.updateMetricsCalls, 1);
      expect(spyWellness.addMealCalls, 1);
      expect(wellnessReads, greaterThanOrEqualTo(2));
      expect(find.text('Registrar recarga ahora'), findsOneWidget);

      // Second tap (retry): MUST NOT call updateMetrics again (no +1000 ml duplicate water!)
      await tester.tap(find.text('Registrar recarga ahora'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(spyWellness.updateMetricsCalls, 1);
      expect(spyWellness.addMealCalls, 2);
      expect(find.text('Recarga registrada en Bienestar'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });

  group('PlateCalculatorSheet & polished fl_chart widgets', () {
    testWidgets('PlateCalculatorSheet renders 400 kg with +N extra-plates badge at 320px width without overflow', (tester) async {
      await _pumpViewport(
        tester,
        const Scaffold(body: PlateCalculatorSheet(initialWeight: 400)),
        size: const Size(320, 568),
        textScale: 1.25,
      );

      expect(find.text('400 kg'), findsOneWidget);
      // 400 kg on 20 kg bar = 190 kg/side = 7x25 + 1x15 = 8 plates/side -> 6 drawn + '+2' badge!
      expect(find.text('+2'), findsWidgets);
      expect(find.text('7× 25 kg / lado'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('fl_chart widgets render cyber-neon palette, interactive touch highlight & empty states cleanly', (tester) async {
      final dist = [
        MuscleDistribution(muscleGroup: 'CHEST', volume: 5000, percentage: 40),
        MuscleDistribution(muscleGroup: 'BACK', volume: 4000, percentage: 32),
        MuscleDistribution(muscleGroup: 'QUADRICEPS', volume: 3500, percentage: 28),
      ];
      final vol = [
        VolumeData(weekLabel: '10 Nov - 16 Nov', totalVolume: 12000),
        VolumeData(weekLabel: '17 Nov - 23 Nov', totalVolume: 14500),
        VolumeData(weekLabel: '24 Nov - 30 Nov', totalVolume: 16200),
      ];
      final prog = [
        ProgressionData(date: '2026-11-10', weight: 90, reps: 8, estimated1RM: 114.0),
        ProgressionData(date: '2026-11-20', weight: 95, reps: 8, estimated1RM: 120.3),
        ProgressionData(date: '2026-12-01', weight: 100, reps: 8, estimated1RM: 126.7),
      ];

      await _pumpViewport(
        tester,
        Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SizedBox(height: 200, child: MuscleDistributionChart(data: dist)),
              const SizedBox(height: 16),
              SizedBox(height: 200, child: VolumeChart(data: vol)),
              const SizedBox(height: 16),
              SizedBox(height: 200, child: ProgressionChart(data: prog)),
              const SizedBox(height: 16),
              const SizedBox(height: 120, child: MuscleDistributionChart(data: [])),
              const SizedBox(height: 120, child: VolumeChart(data: [])),
              const SizedBox(height: 120, child: ProgressionChart(data: [])),
            ],
          ),
        ),
        size: const Size(360, 640),
        textScale: 1.25,
      );

      // Tap legend item to highlight slice in MuscleDistributionChart
      await tester.tap(find.text('Pecho'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(PieChart), findsOneWidget);
      expect(find.byType(BarChart), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _finish(tester);
    });

    testWidgets('fl_chart widgets handle all-zero muscle percentages, single-point progression & 12-week volume at 320px @ 1.25x cleanly', (tester) async {
      final zeroDist = [
        MuscleDistribution(muscleGroup: 'CHEST', volume: 0, percentage: 0),
      ];
      final twelveWeeks = [
        for (var i = 1; i <= 12; i++) VolumeData(weekLabel: 'S$i - S${i + 1}', totalVolume: 8000.0 + i * 500),
      ];
      final singlePoint = [
        ProgressionData(date: '2026-12-01', weight: 100, reps: 8, estimated1RM: 126.7),
      ];

      await _pumpViewport(
        tester,
        Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SizedBox(height: 180, child: MuscleDistributionChart(data: zeroDist)),
              const SizedBox(height: 12),
              SizedBox(height: 180, child: VolumeChart(data: twelveWeeks)),
              const SizedBox(height: 12),
              SizedBox(height: 180, child: ProgressionChart(data: singlePoint)),
            ],
          ),
        ),
        size: const Size(320, 568),
        textScale: 1.25,
      );

      // All-zero percentage falls back to styled empty state instead of NaN PieChart
      expect(find.text('Completa entrenos para ver tu distribución muscular.'), findsOneWidget);
      expect(find.byType(BarChart), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  });
}
