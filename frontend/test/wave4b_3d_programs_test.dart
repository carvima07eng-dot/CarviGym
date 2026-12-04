import 'dart:async';
import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/anatomy3d/anatomy3d.dart';
import 'package:carvigym/models/exercise.dart';
import 'package:carvigym/models/program.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/program_provider.dart';
import 'package:carvigym/providers/progress_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/repositories/program_repository.dart';
import 'package:carvigym/screens/anatomy/anatomy_studio_screen.dart';
import 'package:carvigym/screens/form_coach/form_scanner_screen.dart';
import 'package:carvigym/screens/program/mesocycle_planner_screen.dart';
import 'package:carvigym/widgets/body_map.dart';
import 'package:carvigym/widgets/exercise_photo.dart';
import 'package:carvigym/widgets/exercise_picker.dart';
import 'package:carvigym/widgets/muscle_rank_sheet.dart';
import 'package:carvigym/widgets/recovery_widgets.dart';
import 'package:carvigym/widgets/symmetry_radar.dart';
import 'package:carvigym/widgets/technique_sheet.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:carvigym/widgets/workout/warmup_calculator_sheet.dart';

class _FailingAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) =>
      Future<ByteData>.error(FlutterError('Missing test asset: $key'));
}

class _FakeProgramRepository extends ProgramRepository {
  TrainingProgram? activeProgram;
  List<TrainingProgram> programs;
  final List<(int programId, int dayId)> completedCalls = [];
  final List<int> deletedIds = [];
  Map<String, dynamic>? lastGenerateCall;
  Object? nextError;
  Completer<TrainingProgram>? completeCompleter;
  int? nextCompleteXp;
  bool nextCompleteFinishesProgram = false;

  _FakeProgramRepository({
    this.activeProgram,
    List<TrainingProgram>? programs,
  })  : programs = List<TrainingProgram>.from(programs ?? const []),
        super(Dio());

  @override
  Future<TrainingProgram?> getActiveProgram() async => activeProgram;

  @override
  Future<List<TrainingProgram>> getPrograms() async => programs;

  @override
  Future<TrainingProgram> completeDay(
    int programId,
    int dayId, {
    int? workoutId,
  }) async {
    if (nextError != null) throw nextError!;
    completedCalls.add((programId, dayId));
    if (completeCompleter != null) {
      return completeCompleter!.future;
    }
    final current = activeProgram;
    if (current != null) {
      final finish = nextCompleteFinishesProgram;
      final updated = TrainingProgram(
        id: current.id,
        name: current.name,
        description: current.description,
        goal: current.goal,
        durationWeeks: current.durationWeeks,
        daysPerWeek: current.daysPerWeek,
        currentWeek: current.currentWeek,
        deloadWeek: current.deloadWeek,
        active: true,
        completedAt: finish ? DateTime(2026, 12, 4) : null,
        completedDays: finish ? current.totalDays : current.completedDays + 1,
        totalDays: current.totalDays,
        nextDay: finish
            ? null
            : (current.weeks.isNotEmpty && current.weeks.first.days.length > 1
                ? current.weeks.first.days[1]
                : null),
        weeks: current.weeks,
        xpAwarded: nextCompleteXp ?? (finish ? 230 : 30),
      );
      activeProgram = updated;
      return updated;
    }
    return TrainingProgram(
      id: programId,
      name: 'Programa',
      xpAwarded: nextCompleteXp ?? 30,
    );
  }

  @override
  Future<TrainingProgram> generateProgram({
    required String goal,
    String? name,
    String? description,
    int durationWeeks = 6,
    int daysPerWeek = 4,
    String? experienceLevel,
    bool includeDeloadWeek = true,
    String? coachNote,
  }) async {
    if (nextError != null) throw nextError!;
    lastGenerateCall = {
      'goal': goal,
      'name': name,
      'durationWeeks': durationWeeks,
      'daysPerWeek': daysPerWeek,
      'experienceLevel': experienceLevel,
      'includeDeloadWeek': includeDeloadWeek,
    };
    final created = TrainingProgram(
      id: 99,
      name: name ?? 'Mesociclo IA Generado',
      goal: goal,
      durationWeeks: durationWeeks,
      daysPerWeek: daysPerWeek,
      currentWeek: 1,
      deloadWeek: includeDeloadWeek ? durationWeeks : null,
      active: true,
      completedDays: 0,
      totalDays: durationWeeks * daysPerWeek,
      weeks: [
        ProgramWeek(
          weekNumber: 1,
          intensityRpeTarget: 7.5,
          volumeMultiplier: 1.0,
          completedDays: 0,
          totalDays: daysPerWeek,
          days: const [
            ProgramDay(
              id: 991,
              weekNumber: 1,
              dayNumber: 1,
              title: 'Torso Fuerza',
              focusMuscles: 'CHEST,BACK',
              intensityRpeTarget: 7.5,
              volumeMultiplier: 1.0,
            ),
          ],
        ),
      ],
    );
    activeProgram = created;
    programs = [created, ...programs];
    return created;
  }

  @override
  Future<void> deleteProgram(int id) async {
    if (nextError != null) throw nextError!;
    deletedIds.add(id);
    programs.removeWhere((p) => p.id == id);
    if (activeProgram?.id == id) {
      activeProgram = null;
    }
  }
}

List<Exercise> _sampleExercises() => [
      Exercise(
        id: 1,
        name: 'Press Banca',
        muscleGroup: 'CHEST',
        category: 'COMPOUND',
        description: 'Empuje horizontal clásico con barra.',
      ),
      Exercise(
        id: 2,
        name: 'Sentadilla',
        muscleGroup: 'QUADRICEPS',
        category: 'COMPOUND',
        description: 'Flexión profunda de rodilla y cadera.',
      ),
      Exercise(
        id: 3,
        name: 'Curl con Barra',
        muscleGroup: 'BICEPS',
        category: 'ISOLATION',
        description: 'Aislamiento estricto de bíceps.',
      ),
      Exercise(
        id: 4,
        name: 'Dominadas',
        muscleGroup: 'LATS',
        category: 'COMPOUND',
        description: 'Tracción vertical de dorsales.',
      ),
      Exercise(
        id: 5,
        name: 'Extensiones de Cuádriceps',
        muscleGroup: 'QUADRICEPS',
        category: 'ISOLATION',
        description: 'Aislamiento guiado de cuádriceps.',
      ),
    ];

Recovery _sampleRecovery() => Recovery(
      overall: 74,
      muscles: [
        MuscleRecovery(
          muscleGroup: 'CHEST',
          recovery: 32,
          status: 'FATIGUED',
          hoursUntilFresh: 28,
          recentSets: 12,
          lastTrainedAt: DateTime(2026, 12, 3),
        ),
        MuscleRecovery(
          muscleGroup: 'QUADRICEPS',
          recovery: 68,
          status: 'RECOVERING',
          hoursUntilFresh: 10,
          recentSets: 8,
          lastTrainedAt: DateTime(2026, 12, 3),
        ),
        const MuscleRecovery(
          muscleGroup: 'BICEPS',
          recovery: 95,
          status: 'FRESH',
          hoursUntilFresh: 0,
          recentSets: 2,
        ),
      ],
    );

List<UserRank> _sampleRanks() => [
      UserRank(
        muscleGroup: 'CHEST',
        currentRank: 'GOLD_2',
        rankPoints: 1520,
        best1RM: 112.5,
        totalVolume: 18400,
      ),
      UserRank(
        muscleGroup: 'QUADRICEPS',
        currentRank: 'PLATINUM_1',
        rankPoints: 2250,
        best1RM: 150.0,
        totalVolume: 26100,
      ),
      UserRank(
        muscleGroup: 'BACK',
        currentRank: 'SILVER_3',
        rankPoints: 860,
        best1RM: 95.0,
        totalVolume: 14200,
      ),
    ];

TrainingProgram _sampleProgram() {
  const day1 = ProgramDay(
    id: 101,
    weekNumber: 1,
    dayNumber: 1,
    title: 'Torso Empuje',
    focusMuscles: 'CHEST,SHOULDERS,TRICEPS',
    intensityRpeTarget: 7.5,
    volumeMultiplier: 1.0,
    routineId: 42,
    routineName: 'Torso Empuje A',
    completed: false,
  );
  const day2 = ProgramDay(
    id: 102,
    weekNumber: 1,
    dayNumber: 2,
    title: 'Pierna Fuerza',
    focusMuscles: 'QUADRICEPS,GLUTES',
    intensityRpeTarget: 8.0,
    volumeMultiplier: 1.0,
    routineId: null,
    completed: false,
  );
  const dayDeload = ProgramDay(
    id: 401,
    weekNumber: 4,
    dayNumber: 1,
    title: 'Full Body Descarga',
    focusMuscles: 'CHEST,BACK,QUADRICEPS',
    isDeload: true,
    intensityRpeTarget: 6.0,
    volumeMultiplier: 0.65,
    completed: false,
  );
  return const TrainingProgram(
    id: 7,
    name: 'Hipertrofia Pro 4 Semanas',
    description: 'Bloque estructurado de volumen creciente con descarga.',
    goal: 'HYPERTROPHY',
    durationWeeks: 4,
    daysPerWeek: 4,
    currentWeek: 1,
    deloadWeek: 4,
    active: true,
    completedDays: 2,
    totalDays: 16,
    adherencePct: 12.5,
    nextDay: day1,
    weeks: [
      ProgramWeek(
        weekNumber: 1,
        intensityRpeTarget: 7.5,
        volumeMultiplier: 1.0,
        completedDays: 0,
        totalDays: 2,
        days: [day1, day2],
      ),
      ProgramWeek(
        weekNumber: 4,
        isDeload: true,
        intensityRpeTarget: 6.0,
        volumeMultiplier: 0.65,
        completedDays: 0,
        totalDays: 1,
        days: [dayDeload],
      ),
    ],
  );
}

/// Scrolls a vertical scrollable until [target] is vertically inside the viewport.
Future<void> _scrollIntoViewAndTap(
  WidgetTester tester,
  Finder target, {
  Finder? scrollable,
}) async {
  final scroller = scrollable ??
      find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ).last;
  await tester.scrollUntilVisible(
    target,
    180,
    scrollable: scroller,
    maxScrolls: 30,
  );
  await tester.pumpAndSettle();
  // Ensure center is comfortably inside viewport (not clipped by bottom edge)
  final viewH = tester.view.physicalSize.height / tester.view.devicePixelRatio;
  final rect = tester.getRect(target);
  if (rect.bottom > viewH - 20) {
    await tester.drag(scroller, const Offset(0, -140));
    await tester.pumpAndSettle();
  } else if (rect.top < 72) {
    await tester.drag(scroller, const Offset(0, 140));
    await tester.pumpAndSettle();
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Scrolls back to the top of a vertical scrollable without dragging a bottom sheet closed.
Future<void> _scrollToTop(WidgetTester tester, {Finder? scrollable}) async {
  final scroller = scrollable ??
      find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ).first;
  tester.state<ScrollableState>(scroller).position.jumpTo(0);
  await tester.pumpAndSettle();
}

Widget _wrapApp({
  Key? scopeKey,
  required Widget child,
  List<Override> overrides = const [],
  double textScale = 1.0,
  bool disableAnimations = true,
  ThemeData? theme,
}) {
  return ProviderScope(
    key: scopeKey,
    overrides: overrides,
    child: MaterialApp(
      theme: theme ?? AppTheme.darkTheme,
      builder: (ctx, c) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(
          disableAnimations: disableAnimations,
          textScaler: TextScaler.linear(textScale),
        ),
        child: c!,
      ),
      home: child,
    ),
  );
}

void main() {
  // ===========================================================================
  // 1. AnatomyStudioScreen (Tab 1 + Tab 2, 360x640 @ 1.25x & 1280x800)
  // ===========================================================================
  group('1. AnatomyStudioScreen', () {
    testWidgets(
      'Mobile 360x640 @ 1.25x: Tab 1 modes, 3D tap inspector update, top exercises -> TechniqueSheet & Tab 2 Biomecánica 3D',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        FormScannerArgs? pushedSpotterArgs;
        final router = GoRouter(
          initialLocation: '/anatomy',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) => const Scaffold(body: Text('HOME_FALLBACK')),
            ),
            GoRoute(
              path: '/anatomy',
              builder: (_, __) => const AnatomyStudioScreen(),
            ),
            GoRoute(
              path: '/form-scanner',
              builder: (_, state) {
                pushedSpotterArgs = state.extra as FormScannerArgs?;
                return const Scaffold(body: Text('SPOTTER_OPENED'));
              },
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserIdProvider.overrideWithValue(1),
              recoveryProvider.overrideWith((_) async => _sampleRecovery()),
              myRanksProvider.overrideWith((_) async => _sampleRanks()),
              allExercisesProvider.overrideWith((_) async => _sampleExercises()),
              progressionProvider.overrideWith((ref, id) async => const []),
              strengthStandardsProvider
                  .overrideWith((_) async => const StrengthStandards()),
            ],
            child: MaterialApp.router(
              theme: AppTheme.darkTheme,
              builder: (ctx, c) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(
                  disableAnimations: true,
                  textScaler: const TextScaler.linear(1.25),
                ),
                child: c!,
              ),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final mainScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).first;

        // Tab 1 initial render
        expect(find.byType(AnatomyViewer3D), findsOneWidget);
        expect(find.byKey(const Key('anatomy_mode_recovery')), findsOneWidget);
        expect(find.byKey(const Key('anatomy_mode_ranks')), findsOneWidget);
        expect(find.byKey(const Key('anatomy_mode_explore')), findsOneWidget);
        expect(find.byType(RecoveryLegend), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Tap directly on 3D AnatomyViewer3D torso/chest to hit-test a 3D muscle polygon
        final viewerRect = tester.getRect(find.byType(AnatomyViewer3D));
        await tester.tapAt(
          Offset(
            viewerRect.center.dx - 16,
            viewerRect.top + viewerRect.height * 0.34,
          ),
        );
        await tester.pumpAndSettle();
        final titleAfterTap = tester
            .widget<Text>(find.byKey(const Key('anatomy_inspector_title')))
            .data;
        expect(titleAfterTap, isNot('Inspector Anatómico'));

        // Switch to Rangos Musculares mode
        await tester.tap(find.byKey(const Key('anatomy_mode_ranks')));
        await tester.pumpAndSettle();
        expect(find.byType(RankEmblem), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'overflow after ranks mode');

        // Switch to Explorar Músculo mode & select CHEST chip
        await tester.tap(find.byKey(const Key('anatomy_mode_explore')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'overflow after explore mode');
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('anatomy_muscle_chip_CHEST')),
          scrollable: mainScroller,
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('anatomy_inspector_title')))
              .data,
          'Pecho',
        );
        expect(tester.takeException(), isNull, reason: 'overflow after chest chip');

        // Tap filtered Top Exercise ('Press Banca') -> opens TechniqueSheet with ExerciseDemo3D
        await _scrollIntoViewAndTap(
          tester,
          find.text('Press Banca').first,
          scrollable: mainScroller,
        );
        expect(find.byType(ExerciseDemo3D), findsOneWidget);
        expect(find.text('3D Animado'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'overflow in TechniqueSheet');

        // Close TechniqueSheet
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        // Scroll back to top and switch to Tab 2 (Biomecánica 3D)
        await _scrollToTop(tester, scrollable: mainScroller);
        await tester.tap(find.byKey(const Key('anatomy_tab_biomechanics')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'overflow in Tab 2 initial');

        expect(find.byType(ExerciseDemo3D), findsOneWidget);
        expect(find.byKey(const Key('bio_preset_squat')), findsOneWidget);

        // Search alias 'plancha' -> finds Crunch / Core preset
        await tester.enterText(
          find.byKey(const Key('biomechanics_search_field')),
          'plancha',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('bio_preset_corePlankCrunch')), findsOneWidget);
        await tester.tap(find.byKey(const Key('bio_preset_corePlankCrunch')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('biomechanics_active_title')))
              .data,
          'Crunch / Core',
        );
        expect(tester.takeException(), isNull, reason: 'overflow after core preset');

        // Tap Calcular Calentamiento -> opens WarmupCalculatorSheet
        await tester.scrollUntilVisible(
          find.byKey(const Key('biomechanics_warmup_cta')),
          180,
          scrollable: mainScroller,
        );
        await tester.pumpAndSettle();
        final preErr = tester.takeException();
        expect(preErr, isNull, reason: 'overflow BEFORE opening WarmupSheet: $preErr');
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('biomechanics_warmup_cta')),
          scrollable: mainScroller,
        );
        expect(find.byType(WarmupCalculatorSheet), findsOneWidget);
        final postErr = tester.takeException();
        expect(postErr, isNull, reason: 'overflow AFTER opening WarmupSheet: ${postErr is FlutterError ? postErr.toStringDeep() : postErr}');
        Navigator.of(tester.element(find.byType(WarmupCalculatorSheet))).pop();
        await tester.pumpAndSettle();

        // Tap Probar con Spotter IA -> pushes /form-scanner with FormScannerArgs
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('biomechanics_spotter_cta')),
          scrollable: mainScroller,
        );
        expect(find.text('SPOTTER_OPENED'), findsOneWidget);
        expect(pushedSpotterArgs?.exerciseName, 'Crunch / Core');
        expect(pushedSpotterArgs?.exerciseCues, isNotEmpty);

        // Pop back to /anatomy and verify fallback back button -> '/'
        router.pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Volver'));
        await tester.pumpAndSettle();
        expect(find.text('HOME_FALLBACK'), findsOneWidget);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Desktop 1280x800 renders 2-column side-by-side layout on both tabs & survives offline provider errors',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrapApp(
            overrides: [
              currentUserIdProvider.overrideWithValue(1),
              recoveryProvider.overrideWith((_) async => throw StateError('offline')),
              myRanksProvider.overrideWith((_) async => _sampleRanks()),
              allExercisesProvider.overrideWith((_) async => _sampleExercises()),
            ],
            child: const AnatomyStudioScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // Viewer and Inspector sit side-by-side (different X, height 480)
        final viewerRect = tester.getRect(find.byType(AnatomyViewer3D));
        final inspectorRect =
            tester.getRect(find.byKey(const Key('anatomy_inspector_panel')));
        expect(viewerRect.height, closeTo(480, 2));
        expect(inspectorRect.left, greaterThan(viewerRect.right - 2));
        // Offline retry button is rendered while 3D viewer remains interactive
        expect(find.text('Reintentar'), findsOneWidget);

        // Switch to Tab 2 -> side-by-side 440px ExerciseDemo3D
        await tester.tap(find.byKey(const Key('anatomy_tab_biomechanics')));
        await tester.pumpAndSettle();
        final demoRect = tester.getRect(find.byType(ExerciseDemo3D));
        final titleRect =
            tester.getRect(find.byKey(const Key('biomechanics_active_title')));
        expect(demoRect.height, closeTo(440, 2));
        expect(titleRect.left, greaterThan(demoRect.right - 2));
        expect(tester.takeException(), isNull);
      },
    );
  });

  // ===========================================================================
  // 2. MesocyclePlannerScreen (Hero, Timeline, Complete Day, Generator, History)
  // ===========================================================================
  group('2. MesocyclePlannerScreen', () {
    testWidgets(
      'Mobile 360x640 @ 1.25x: active hero, week switch, complete day mutation, start route & delete history',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fakeRepo = _FakeProgramRepository(
          activeProgram: _sampleProgram(),
          programs: [_sampleProgram()],
        );
        var progressReads = 0;

        final router = GoRouter(
          initialLocation: '/programs',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) => const Scaffold(body: Text('HOME_FALLBACK')),
            ),
            GoRoute(
              path: '/programs',
              builder: (_, __) => const MesocyclePlannerScreen(),
            ),
            GoRoute(
              path: '/routines/:id',
              builder: (_, state) => Scaffold(
                body: Text('ROUTINE_${state.pathParameters['id']}'),
              ),
            ),
            GoRoute(
              path: '/workout',
              builder: (_, __) => const Scaffold(body: Text('ACTIVE_WORKOUT')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserIdProvider.overrideWithValue(1),
              programRepositoryProvider.overrideWithValue(fakeRepo),
              progressProvider.overrideWith((_) async {
                progressReads++;
                return Progress.fromJson({
                  'weekXp': 120 + progressReads * 30,
                  'league': 'GOLD',
                  'leaguePosition': 3,
                  'leagueSize': 20,
                  'level': {'level': 2, 'totalXp': 320},
                });
              }),
            ],
            child: MaterialApp.router(
              theme: AppTheme.darkTheme,
              builder: (ctx, c) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(
                  disableAnimations: true,
                  textScaler: const TextScaler.linear(1.25),
                ),
                child: c!,
              ),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final mainScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).first;

        // Active Mesocycle Executive Hero assertions
        expect(find.text('Hipertrofia Pro 4 Semanas'), findsWidgets);
        expect(find.text('Semana 1 de 4'), findsOneWidget);
        expect(find.textContaining('Semana de descarga programada'), findsOneWidget);
        expect(find.text('Siguiente sesión: Torso Empuje'), findsOneWidget);
        expect(find.byType(ProgressRing), findsOneWidget);

        // Complete next day mutation -> calls completeDay(7, 101) & refreshes
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('mesocycle_complete_next_btn')),
          scrollable: mainScroller,
        );
        expect(fakeRepo.completedCalls, [(7, 101)]);
        expect(find.textContaining('+30 XP'), findsWidgets);

        // Switch timeline to Week 4 (Deload)
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('mesocycle_week_chip_4')),
          scrollable: mainScroller,
        );
        expect(find.text('Full Body Descarga'), findsOneWidget);
        expect(find.text('65% Descarga'), findsWidgets);

        // Scroll back up to Next Session card (now day2 has routineId == null -> /workout)
        await _scrollToTop(tester, scrollable: mainScroller);
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('mesocycle_start_next_btn')),
          scrollable: mainScroller,
        );
        expect(find.text('ACTIVE_WORKOUT'), findsOneWidget);

        // Return to /programs and delete program from history
        router.go('/programs');
        await tester.pumpAndSettle();
        final scrollerAfterReturn = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).first;
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('mesocycle_delete_7')),
          scrollable: scrollerAfterReturn,
        );
        expect(find.text('Eliminar mesociclo'), findsOneWidget);
        await tester.tap(find.text('Eliminar'));
        await tester.pumpAndSettle();
        expect(fakeRepo.deletedIds, [7]);

        // Now empty state is visible
        expect(find.text('Planificador de Mesociclos IA'), findsOneWidget);

        // Fallback back button -> '/'
        await tester.tap(find.byTooltip('Volver'));
        await tester.pumpAndSettle();
        expect(find.text('HOME_FALLBACK'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AI Mesocycle Generator Sheet validates inline & submits exact options; desktop 1280x800 2-column layout',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fakeRepo = _FakeProgramRepository(activeProgram: null);
        await tester.pumpWidget(
          _wrapApp(
            overrides: [
              currentUserIdProvider.overrideWithValue(1),
              programRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MesocyclePlannerScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // Open Generator Sheet from Empty Hero CTA
        await tester.tap(find.byKey(const Key('mesocycle_create_cta')));
        await tester.pumpAndSettle();

        final sheetScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).last;

        // Inline validation: 2-character name rejected
        await tester.enterText(
          find.byKey(const Key('mesocycle_gen_name_input')),
          'ab',
        );
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('mesocycle_gen_submit_btn')),
          scrollable: sheetScroller,
        );
        await _scrollToTop(tester, scrollable: sheetScroller);
        expect(find.textContaining('al menos 3 caracteres'), findsOneWidget);
        expect(fakeRepo.lastGenerateCall, isNull);

        // Valid input + selections
        await tester.enterText(
          find.byKey(const Key('mesocycle_gen_name_input')),
          'Bloque Fuerza Primavera',
        );
        await tester.tap(find.byKey(const Key('mesocycle_goal_STRENGTH')));
        await tester.tap(find.byKey(const Key('mesocycle_duration_8')));
        await tester.tap(find.byKey(const Key('mesocycle_freq_5')));
        await tester.tap(find.byKey(const Key('mesocycle_exp_ADVANCED')));
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('mesocycle_deload_switch')),
          scrollable: sheetScroller,
        );
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('mesocycle_gen_submit_btn')),
          scrollable: sheetScroller,
        );

        expect(fakeRepo.lastGenerateCall, {
          'goal': 'STRENGTH',
          'name': 'Bloque Fuerza Primavera',
          'durationWeeks': 8,
          'daysPerWeek': 5,
          'experienceLevel': 'ADVANCED',
          'includeDeloadWeek': false,
        });
        expect(find.text('Bloque Fuerza Primavera'), findsWidgets);

        // Verify 2-column desktop layout (hero left, timeline right)
        final heroRect = tester.getRect(find.byType(ProgressRing));
        final weekChipRect =
            tester.getRect(find.byKey(const Key('mesocycle_week_chip_1')));
        expect(weekChipRect.left, greaterThan(heroRect.right));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Loading state renders ListCardsSkeleton & Error state renders ErrorState with retry',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final completer = Completer<TrainingProgram?>();
        await tester.pumpWidget(
          _wrapApp(
            scopeKey: const ValueKey('loading_scope'),
            overrides: [
              activeProgramProvider.overrideWith((_) => completer.future),
              programsProvider.overrideWith((_) async => const []),
            ],
            child: const MesocyclePlannerScreen(),
          ),
        );
        await tester.pump();
        expect(find.byType(ListCardsSkeleton), findsOneWidget);

        // Error state + retry (fresh ProviderScope key so FutureProvider evaluates cleanly)
        var attempts = 0;
        await tester.pumpWidget(
          _wrapApp(
            scopeKey: const ValueKey('error_scope'),
            overrides: [
              activeProgramProvider.overrideWith((_) async {
                attempts++;
                if (attempts == 1) throw StateError('network down');
                return null;
              }),
              programsProvider.overrideWith((_) async => const []),
            ],
            child: const MesocyclePlannerScreen(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ErrorState), findsOneWidget);
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();
        expect(attempts, 2);
        expect(find.text('Planificador de Mesociclos IA'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  // ===========================================================================
  // 3. Shared 3D-Upgraded Widgets & Audit Fixes
  // ===========================================================================
  group('3. Upgraded Shared Widgets (360x640 @ 1.25x & Desktop)', () {
    testWidgets(
      'showTechniqueSheet: [3D Animado | Fotos | Músculos], Strength Standards, Warmup pre-seed & progression error retry at 360x640 @ 1.25x',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var progCalls = 0;
        await tester.pumpWidget(
          _wrapApp(
            textScale: 1.25,
            overrides: [
              progressionProvider.overrideWith((ref, id) async {
                progCalls++;
                if (id == 999) throw StateError('fail prog');
                return [
                  ProgressionData(
                    date: '2026-12-01',
                    weight: 100.0,
                    reps: 5,
                    estimated1RM: 116.7,
                  ),
                ];
              }),
              strengthStandardsProvider.overrideWith(
                (_) async => const StrengthStandards(
                  bodyWeightKg: 80,
                  overallScore: 76,
                  overallTier: 'INTERMEDIATE',
                  lifts: [
                    LiftStandard(
                      liftKey: 'BENCH_PRESS',
                      liftName: 'Press Banca',
                      muscleGroup: 'CHEST',
                      best1RmKg: 116.7,
                      bodyWeightRatio: 1.46,
                      tier: 'ADVANCED',
                      tierProgressPct: 62,
                      nextTierName: 'ELITE',
                      kgToNextTier: 13.3,
                      verified: true,
                    ),
                  ],
                ),
              ),
            ],
            child: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    ElevatedButton(
                      onPressed: () => showTechniqueSheet(
                        context,
                        exerciseId: 1,
                        name: 'Press Banca',
                        muscleGroup: 'CHEST',
                        category: 'COMPOUND',
                        description: 'Empuje horizontal con barra olímpica.',
                      ),
                      child: const Text('OPEN_OK'),
                    ),
                    ElevatedButton(
                      onPressed: () => showTechniqueSheet(
                        context,
                        exerciseId: 999,
                        name: 'Extensión Mancuerna sobre Cabeza',
                        muscleGroup: 'TRICEPS',
                        category: 'ISOLATION',
                      ),
                      child: const Text('OPEN_ERR'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN_OK'));
        await tester.pumpAndSettle();

        final sheetScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).last;

        // Default tab is 3D Animado (ExerciseDemo3D)
        expect(find.byType(ExerciseDemo3D), findsOneWidget);
        expect(
          find.byKey(const Key('technique_strength_standard_strip')),
          findsOneWidget,
        );
        expect(find.textContaining('Avanzado'), findsOneWidget);

        // Switch to Fotos tab
        await tester.tap(find.text('Fotos'));
        await tester.pumpAndSettle();
        expect(find.byType(ExercisePhoto), findsOneWidget);

        // Switch to Músculos tab
        await tester.tap(find.text('Músculos'));
        await tester.pumpAndSettle();
        expect(find.byType(AnatomyViewer3D), findsOneWidget);

        // Scroll to & tap Warm-up button pre-seeded with 100 kg × 5
        expect(find.textContaining('100 kg × 5'), findsOneWidget);
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('technique_warmup_button')),
          scrollable: sheetScroller,
        );
        expect(find.byType(WarmupCalculatorSheet), findsOneWidget);
        expect(find.text('100 kg'), findsOneWidget);

        // Dismiss both sheets
        Navigator.of(tester.element(find.byType(WarmupCalculatorSheet))).pop();
        await tester.pumpAndSettle();
        await _scrollToTop(tester, scrollable: sheetScroller);
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        // Verify progression error -> ErrorState + retry
        await tester.tap(find.text('OPEN_ERR'));
        await tester.pumpAndSettle();
        final errScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).last;
        final before = progCalls;
        await _scrollIntoViewAndTap(
          tester,
          find.text('Reintentar'),
          scrollable: errScroller,
        );
        expect(find.byType(ErrorState), findsOneWidget);
        expect(progCalls, greaterThan(before));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'showTechniqueSheet renders 2-column layout on Desktop 1280x800 and ChartSkeleton while loading',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final progCompleter = Completer<List<ProgressionData>>();
        await tester.pumpWidget(
          _wrapApp(
            overrides: [
              progressionProvider.overrideWith((ref, id) => progCompleter.future),
              strengthStandardsProvider
                  .overrideWith((_) async => const StrengthStandards()),
            ],
            child: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showTechniqueSheet(
                    context,
                    exerciseId: 1,
                    name: 'Press Banca',
                    muscleGroup: 'CHEST',
                    category: 'COMPOUND',
                  ),
                  child: const Text('OPEN_DESKTOP'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN_DESKTOP'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(ExerciseDemo3D), findsOneWidget);
        expect(find.byType(ChartSkeleton), findsOneWidget);
        final demoRect = tester.getRect(find.byType(ExerciseDemo3D));
        final skelRect = tester.getRect(find.byType(ChartSkeleton));
        expect(skelRect.left, greaterThan(demoRect.right - 2));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'showMuscleRankSheet & showMuscleRecoverySheet render 3D target with ZERO overflow at 360x640 @ 1.25x',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var exercisesTapped = false;

        // Verify unified 4-tier recoveryColor palette matches AnatomyViewer3D.recoveryColorFor
        expect(recoveryColor(25), AnatomyViewer3D.recoveryColorFor(25));
        expect(recoveryColor(25), AppTheme.error);
        expect(recoveryColor(50), AnatomyViewer3D.recoveryColorFor(50));
        expect(recoveryColor(50), AppTheme.warning);
        expect(recoveryColor(70), AnatomyViewer3D.recoveryColorFor(70));
        expect(recoveryColor(70), AppTheme.accent);
        expect(recoveryColor(90), AnatomyViewer3D.recoveryColorFor(90));
        expect(recoveryColor(90), AppTheme.success);

        await tester.pumpWidget(
          _wrapApp(
            textScale: 1.25,
            child: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    ElevatedButton(
                      onPressed: () => showMuscleRankSheet(
                        context,
                        'QUADRICEPS',
                        UserRank(
                          muscleGroup: 'QUADRICEPS',
                          currentRank: 'PLATINUM_2',
                          rankPoints: 2640,
                          best1RM: 165.5,
                          totalVolume: 34200,
                        ),
                        onViewExercises: () => exercisesTapped = true,
                      ),
                      child: const Text('OPEN_RANK'),
                    ),
                    ElevatedButton(
                      onPressed: () => showMuscleRecoverySheet(
                        context,
                        'HAMSTRINGS',
                        MuscleRecovery(
                          muscleGroup: 'HAMSTRINGS',
                          recovery: 68,
                          status: 'RECOVERING',
                          hoursUntilFresh: 14,
                          recentSets: 9,
                          lastTrainedAt: DateTime(2026, 12, 3),
                        ),
                      ),
                      child: const Text('OPEN_RECOVERY'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // MuscleRankSheet
        await tester.tap(find.text('OPEN_RANK'));
        await tester.pumpAndSettle();
        expect(find.byType(AnatomyViewer3D), findsOneWidget);
        expect(find.text('Cuádriceps'), findsOneWidget);
        expect(find.text('Ver ejercicios de Cuádriceps'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _scrollIntoViewAndTap(
          tester,
          find.text('Ver ejercicios de Cuádriceps'),
        );
        expect(exercisesTapped, isTrue);

        // MuscleRecoverySheet
        await tester.tap(find.text('OPEN_RECOVERY'));
        await tester.pumpAndSettle();
        expect(find.byType(AnatomyViewer3D), findsOneWidget);
        expect(find.byType(ProgressRing), findsOneWidget);
        expect(find.byType(RecoveryLegend), findsOneWidget);
        expect(find.text('Fatigado'), findsOneWidget);
        expect(find.text('Recuperando'), findsOneWidget);
        expect(find.text('Casi listo'), findsOneWidget);
        expect(find.text('Listo'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ExercisePhoto fallback gradient gets dark shade scrim & brand.onBrandGradient contrast',
      (tester) async {
        final brightWhiteBrand = BrandTheme.fromColors(
          primary: Colors.white,
          secondary: Colors.white,
          isWhiteLabeled: true,
          clubName: 'White Club',
        );
        await tester.pumpWidget(
          _wrapApp(
            theme: AppTheme.buildDarkTheme(brand: brightWhiteBrand),
            child: const Scaffold(
              body: Center(
                child: ExercisePhoto(
                  'Ejercicio Sin Fotos XYZ',
                  width: 240,
                  height: 180,
                  shade: true,
                  animate: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Dark scrim layer exists EVEN on fallback gradient
        expect(
          find.byKey(const Key('exercise_photo_shade_scrim')),
          findsOneWidget,
        );
        // Fallback icon uses brand.onBrandGradient (dark background color on bright white brand!)
        final icon =
            tester.widget<Icon>(find.byIcon(Icons.fitness_center_rounded));
        expect(icon.color, brightWhiteBrand.onBrandGradient);
        expect(
          contrastRatio(icon.color!, Colors.white),
          greaterThanOrEqualTo(4.5),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'showExercisePicker: 52px chip bar, Spanish muscle/category search, clear button, 3D map toggle & ListCardsSkeleton loading',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        Exercise? picked;
        await tester.pumpWidget(
          _wrapApp(
            textScale: 1.25,
            overrides: [
              allExercisesProvider.overrideWith((_) async => _sampleExercises()),
            ],
            child: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    picked = await showExercisePicker(context);
                  },
                  child: const Text('OPEN_PICKER'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN_PICKER'));
        await tester.pumpAndSettle();

        // Search by Spanish category ('aislamiento') -> matches Curl con Barra & Extensiones de Cuádriceps
        await tester.enterText(find.byType(TextField), 'aislamiento');
        await tester.pumpAndSettle();
        expect(find.text('Curl con Barra'), findsOneWidget);
        expect(find.text('Extensiones de Cuádriceps'), findsOneWidget);
        expect(find.text('Press Banca'), findsNothing);

        // Clear button resets query
        await tester.tap(find.byTooltip('Limpiar búsqueda'));
        await tester.pumpAndSettle();
        expect(find.text('Press Banca'), findsOneWidget);

        // Search by accent-free Spanish muscle name ('cuadriceps')
        await tester.enterText(find.byType(TextField), 'cuadriceps');
        await tester.pumpAndSettle();
        expect(find.text('Sentadilla'), findsOneWidget);
        expect(find.text('Press Banca'), findsNothing);
        await tester.tap(find.byTooltip('Limpiar búsqueda'));
        await tester.pumpAndSettle();

        // Toggle 3D Map on -> renders compact AnatomyViewer3D & tap chest filters to Pecho
        await tester.tap(find.byKey(const Key('exercise_picker_3d_toggle')));
        await tester.pumpAndSettle();
        expect(find.byType(AnatomyViewer3D), findsOneWidget);
        final mapRect = tester.getRect(find.byType(AnatomyViewer3D));
        await tester.tapAt(
          Offset(mapRect.center.dx - 10, mapRect.top + mapRect.height * 0.34),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Filtro 3D:'), findsOneWidget);

        // Clear 3D filter and select Press Banca
        await tester.tap(find.text('Limpiar'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Press Banca'));
        await tester.pumpAndSettle();
        expect(picked?.id, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'SymmetryRadar dual compare overlay, weakestZone all-0 fix & BodyMap MouseRegion + Semantics',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // weakestZone handles empty & all-zero ranks cleanly
        expect(weakestZone(const []), 'Sin datos');
        expect(
          weakestZone([
            UserRank(
              muscleGroup: 'CHEST',
              currentRank: 'BRONZE_1',
              rankPoints: 0,
              best1RM: 0,
              totalVolume: 0,
            ),
          ]),
          'Sin datos',
        );
        expect(weakestZone(_sampleRanks()), isNot('Sin datos'));

        final opponent = [
          UserRank(
            muscleGroup: 'CHEST',
            currentRank: 'DIAMOND',
            rankPoints: 4100,
            best1RM: 140,
            totalVolume: 28000,
          ),
          UserRank(
            muscleGroup: 'BICEPS',
            currentRank: 'GOLD_1',
            rankPoints: 1200,
            best1RM: 55,
            totalVolume: 9000,
          ),
        ];

        await tester.pumpWidget(
          _wrapApp(
            textScale: 1.25,
            child: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    SymmetryRadar(
                      ranks: _sampleRanks(),
                      compareRanks: opponent,
                      primaryLabel: 'Tú',
                      compareLabel: 'Alex',
                    ),
                    BodyMap(
                      ranks: const {'CHEST': 'GOLD_2', 'BACK': 'SILVER_1'},
                      onMuscleTap: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Dual polygon RadarChart has 3 datasets (100% scale + opponent AppTheme.hot + primary)
        final radar = tester.widget<RadarChart>(find.byType(RadarChart));
        expect(radar.data.dataSets.length, 3);
        expect(radar.data.dataSets[1].borderColor, AppTheme.hot);
        expect(find.text('Tú'), findsOneWidget);
        expect(find.text('Alex'), findsOneWidget);

        // BodyMap has click cursor MouseRegions & semantic labels
        final mouseRegions = tester
            .widgetList<MouseRegion>(find.descendant(
              of: find.byType(BodyMap),
              matching: find.byType(MouseRegion),
            ))
            .where((mr) => mr.cursor == SystemMouseCursors.click);
        expect(mouseRegions.length, 2);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Edge cases: routineId nav, errorSnackBar on completeDay fail, inline API error in generator, flat days fallback, null rank/recovery sheets, picker ListCardsSkeleton & exclude, Tab 2 catalog search',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // 1. MesocyclePlannerScreen: routineId != null -> /routines/42 + completeDay errorSnackBar + flat days fallback
        const flatDay = ProgramDay(
          id: 501,
          weekNumber: 2,
          dayNumber: 1,
          title: 'Empuje Pesado',
          focusMuscles: 'CHEST,TRICEPS',
          intensityRpeTarget: 8.5,
          volumeMultiplier: 1.1,
          routineId: 42,
        );
        const flatProgram = TrainingProgram(
          id: 88,
          name: 'Bloque Sin Weeks Anidadas',
          goal: 'STRENGTH',
          durationWeeks: 4,
          daysPerWeek: 3,
          currentWeek: 2,
          deloadWeek: 4,
          active: true,
          completedDays: 0,
          totalDays: 12,
          nextDay: flatDay,
          weeks: [],
          days: [flatDay],
        );
        final failingRepo = _FakeProgramRepository(
          activeProgram: flatProgram,
          programs: [flatProgram],
        )..nextError = StateError('boom server');

        final router = GoRouter(
          initialLocation: '/programs',
          routes: [
            GoRoute(
              path: '/programs',
              builder: (_, __) => const MesocyclePlannerScreen(),
            ),
            GoRoute(
              path: '/routines/:id',
              builder: (_, state) => Scaffold(
                body: Text('ROUTINE_ROUTE_${state.pathParameters['id']}'),
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserIdProvider.overrideWithValue(1),
              programRepositoryProvider.overrideWithValue(failingRepo),
            ],
            child: MaterialApp.router(
              theme: AppTheme.darkTheme,
              builder: (ctx, c) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(
                  disableAnimations: true,
                  textScaler: const TextScaler.linear(1.25),
                ),
                child: c!,
              ),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final mainScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).first;

        // Synthesized week 2 chip from flat program.days (scroll into view on 360x640)
        await tester.scrollUntilVisible(
          find.byKey(const Key('mesocycle_week_chip_2')),
          180,
          scrollable: mainScroller,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('mesocycle_week_chip_2')), findsOneWidget);
        await _scrollToTop(tester, scrollable: mainScroller);

        // Complete day failure -> shows errorSnackBar (AppTheme.error bg)
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('mesocycle_complete_next_btn')),
          scrollable: mainScroller,
        );
        final snack = tester.widget<SnackBar>(find.byType(SnackBar));
        expect(snack.backgroundColor, AppTheme.error);

        // Generator sheet API failure -> displays inline error & keeps sheet open
        await _scrollToTop(tester, scrollable: mainScroller);
        await tester.tap(find.byKey(const Key('mesocycle_appbar_new_btn')));
        await tester.pumpAndSettle();
        final sheetScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).last;
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('mesocycle_gen_submit_btn')),
          scrollable: sheetScroller,
        );
        expect(find.byKey(const Key('mesocycle_gen_submit_btn')), findsOneWidget);
        Navigator.of(tester.element(find.byKey(const Key('mesocycle_gen_submit_btn')))).pop();
        await tester.pumpAndSettle();

        // Start next day with routineId = 42 -> pushes /routines/42
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('mesocycle_start_next_btn')),
          scrollable: mainScroller,
        );
        expect(find.text('ROUTINE_ROUTE_42'), findsOneWidget);

        // 2. Null rank & null recovery sheets at 360x640 @ 1.25x (zero overflow)
        await tester.pumpWidget(
          _wrapApp(
            scopeKey: const ValueKey('null_sheets_scope'),
            textScale: 1.25,
            child: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    ElevatedButton(
                      onPressed: () =>
                          showMuscleRankSheet(context, 'FOREARMS', null),
                      child: const Text('NULL_RANK'),
                    ),
                    ElevatedButton(
                      onPressed: () =>
                          showMuscleRecoverySheet(context, 'CALVES', null),
                      child: const Text('NULL_REC'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('NULL_RANK'));
        await tester.pumpAndSettle();
        expect(find.text('Antebrazos'), findsOneWidget);
        expect(find.text('Ver ejercicios de Antebrazos'), findsOneWidget);
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.text('Antebrazos'))).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('NULL_REC'));
        await tester.pumpAndSettle();
        expect(find.text('Gemelos'), findsOneWidget);
        expect(find.text('100%'), findsOneWidget);
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.text('Gemelos'))).pop();
        await tester.pumpAndSettle();

        // 3. ExercisePicker loading (ListCardsSkeleton) & exclude filter
        final pickerCompleter = Completer<List<Exercise>>();
        await tester.pumpWidget(
          _wrapApp(
            scopeKey: const ValueKey('picker_loading_scope'),
            overrides: [
              allExercisesProvider.overrideWith((_) => pickerCompleter.future),
            ],
            child: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showExercisePicker(context, exclude: const {1}),
                  child: const Text('PICKER_LOAD'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('PICKER_LOAD'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(ListCardsSkeleton), findsOneWidget);

        pickerCompleter.complete(_sampleExercises());
        await tester.pumpAndSettle();
        // Exercise id 1 ('Press Banca') excluded
        expect(find.text('Press Banca'), findsNothing);
        expect(find.text('Sentadilla'), findsOneWidget);
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.text('Sentadilla'))).pop();
        await tester.pumpAndSettle();

        // 4. AnatomyStudioScreen Tab 2 catalog search loads catalog exercise in ExerciseDemo3D
        await tester.pumpWidget(
          _wrapApp(
            scopeKey: const ValueKey('studio_catalog_scope'),
            textScale: 1.25,
            overrides: [
              currentUserIdProvider.overrideWithValue(1),
              recoveryProvider.overrideWith((_) async => _sampleRecovery()),
              myRanksProvider.overrideWith((_) async => _sampleRanks()),
              allExercisesProvider.overrideWith((_) async => _sampleExercises()),
            ],
            child: const AnatomyStudioScreen(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('anatomy_tab_biomechanics')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('biomechanics_search_field')),
          'Extensiones de Cuádriceps',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('bio_catalog_5')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('biomechanics_active_title')))
              .data,
          'Extensiones de Cuádriceps',
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  // ===========================================================================
  // 4. Skeptical Hardening & Edge-Case Regression Suite
  // ===========================================================================
  group('4. Hardening Regressions (Overflow, WCAG, Matching, Concurrency)', () {
    testWidgets(
      'ExercisePicker with Mapa 3D open + keyboard viewInsets(240) + multi-token & isquiotibiales search has ZERO overflow at 360x640 @ 1.25x',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final exercises = [
          ..._sampleExercises(),
          Exercise(
            id: 6,
            name: 'Curl Femoral Tumbado',
            muscleGroup: 'HAMSTRINGS',
            category: 'ISOLATION',
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              allExercisesProvider.overrideWith((_) async => exercises),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              builder: (ctx, c) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(
                  disableAnimations: true,
                  textScaler: const TextScaler.linear(1.25),
                  viewInsets: const EdgeInsets.only(bottom: 240),
                ),
                child: c!,
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => showExercisePicker(context),
                    child: const Text('OPEN_KB_PICKER'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN_KB_PICKER'));
        await tester.pumpAndSettle();

        // Toggle Mapa 3D ON while keyboard insets are 240px -> ZERO overflow!
        await tester.tap(find.byKey(const Key('exercise_picker_3d_toggle')));
        await tester.pumpAndSettle();
        expect(find.byType(AnatomyViewer3D), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Multi-token search 'pecho compuesto' matches Press Banca
        await tester.enterText(find.byType(TextField), 'pecho compuesto');
        await tester.pumpAndSettle();
        final listScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).last;
        await tester.scrollUntilVisible(
          find.text('Press Banca'),
          140,
          scrollable: listScroller,
        );
        expect(find.text('Press Banca'), findsOneWidget);
        expect(find.text('Sentadilla'), findsNothing);

        // Full Spanish anatomical name 'isquiotibiales' matches HAMSTRINGS
        await tester.enterText(find.byType(TextField), 'isquiotibiales');
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Curl Femoral Tumbado'),
          140,
          scrollable: listScroller,
        );
        expect(find.text('Curl Femoral Tumbado'), findsOneWidget);

        // EmptyState under Mapa 3D + keyboard insets -> ZERO overflow!
        await tester.enterText(find.byType(TextField), 'noexiste_xyz');
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Sin resultados'),
          140,
          scrollable: listScroller,
        );
        expect(find.text('Sin resultados'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'showTechniqueSheet: Big-6 variant exclusion, PULL_UP match, NaN/0-1RM safety, fractional 82.5kg warmup, bodyweight 0kg warmup & fuzzy cues',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const standards = StrengthStandards(
          bodyWeightKg: 80,
          overallScore: 60,
          overallTier: 'INTERMEDIATE',
          lifts: [
            LiftStandard(
              liftKey: 'BENCH',
              liftName: 'Press Banca',
              muscleGroup: 'CHEST',
              best1RmKg: 110,
              bodyWeightRatio: 1.38,
              tier: 'INTERMEDIATE',
              tierProgressPct: 50,
              nextTierName: 'ADVANCED',
              kgToNextTier: 10,
            ),
            LiftStandard(
              liftKey: 'SQUAT',
              liftName: 'Sentadilla',
              muscleGroup: 'QUADRICEPS',
              best1RmKg: 140,
              bodyWeightRatio: 1.75,
              tier: 'INTERMEDIATE',
              tierProgressPct: 50,
            ),
            LiftStandard(
              liftKey: 'DEADLIFT',
              liftName: 'Peso Muerto',
              muscleGroup: 'HAMSTRINGS',
              best1RmKg: 170,
              bodyWeightRatio: 2.12,
              tier: 'INTERMEDIATE',
              tierProgressPct: 75,
            ),
            LiftStandard(
              liftKey: 'PULL_UP',
              liftName: 'Dominadas',
              muscleGroup: 'BACK',
              best1RmKg: 0.0,
              bodyWeightRatio: 0.0,
              tier: 'NOVICE',
              tierProgressPct: double.nan,
              nextTierName: 'BEGINNER',
              kgToNextTier: 68.0,
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapApp(
            textScale: 1.25,
            overrides: [
              strengthStandardsProvider.overrideWith((_) async => standards),
              progressionProvider.overrideWith((ref, id) async {
                if (id == 10) {
                  return [
                    ProgressionData(
                      date: '2026-12-01',
                      weight: 82.5,
                      reps: 6,
                      estimated1RM: 99.0,
                    ),
                  ];
                }
                return const [];
              }),
            ],
            child: Builder(
              builder: (context) => Scaffold(
                body: Wrap(
                  children: [
                    ElevatedButton(
                      onPressed: () => showTechniqueSheet(
                        context,
                        exerciseId: 10,
                        name: 'Press Banca Mancuernas',
                        muscleGroup: 'CHEST',
                      ),
                      child: const Text('DB_BENCH'),
                    ),
                    ElevatedButton(
                      onPressed: () => showTechniqueSheet(
                        context,
                        exerciseId: 11,
                        name: 'Sentadilla Búlgara',
                        muscleGroup: 'QUADS',
                      ),
                      child: const Text('BULGARIAN'),
                    ),
                    ElevatedButton(
                      onPressed: () => showTechniqueSheet(
                        context,
                        exerciseId: 12,
                        name: 'Peso Muerto Rumano',
                        muscleGroup: 'HAMSTRINGS',
                      ),
                      child: const Text('RDL'),
                    ),
                    ElevatedButton(
                      onPressed: () => showTechniqueSheet(
                        context,
                        exerciseId: 13,
                        name: 'Dominadas',
                        muscleGroup: 'LATS',
                      ),
                      child: const Text('PULLUPS'),
                    ),
                    ElevatedButton(
                      onPressed: () => showTechniqueSheet(
                        context,
                        exerciseId: 14,
                        name: 'press banca',
                        muscleGroup: 'CHEST',
                      ),
                      child: const Text('LOWER_BENCH'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // 1. Dumbbell bench does NOT falsely match barbell BENCH standard, preserves 82.5 kg formatting
        await tester.tap(find.text('DB_BENCH'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('technique_strength_standard_strip')), findsNothing);
        expect(find.textContaining('82.5 kg × 6'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        // 2. Bulgarian squat does NOT falsely match SQUAT standard & translates QUADS -> Cuádriceps
        await tester.tap(find.text('BULGARIAN'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('technique_strength_standard_strip')), findsNothing);
        expect(find.text('Cuádriceps'), findsWidgets);
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        // 3. Romanian Deadlift does NOT falsely match DEADLIFT standard
        await tester.tap(find.text('RDL'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('technique_strength_standard_strip')), findsNothing);
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        // 4. Dominadas matches PULL_UP, survives NaN tierProgressPct & 0 1RM, opens bodyweight 0 kg warmup
        await tester.tap(find.text('PULLUPS'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('technique_strength_standard_strip')), findsOneWidget);
        expect(find.text('Sin 1RM registrado'), findsOneWidget);
        final sheetScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).last;
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('technique_warmup_button')),
          scrollable: sheetScroller,
        );
        expect(find.byType(WarmupCalculatorSheet), findsOneWidget);
        expect(find.text('0 kg'), findsOneWidget);
        Navigator.of(tester.element(find.byType(WarmupCalculatorSheet))).pop();
        await tester.pumpAndSettle();
        await _scrollToTop(tester, scrollable: sheetScroller);
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        // 5. Lowercase 'press banca' resolves fuzzy cues & matches BENCH standard
        await tester.tap(find.text('LOWER_BENCH'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('technique_strength_standard_strip')), findsOneWidget);
        final lowerScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).last;
        await tester.scrollUntilVisible(
          find.text('Claves de técnica'),
          160,
          scrollable: lowerScroller,
        );
        expect(find.text('Claves de técnica'), findsOneWidget);
        expect(
          find.text('Escápulas juntas y pies firmes en el suelo'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'RecoverySheet avoids duplicate Fatigado label & translates 3D QUADS; MuscleRankSheet translates QUADS & navigates cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final router = GoRouter(
          initialLocation: '/host',
          routes: [
            GoRoute(
              path: '/host',
              builder: (context, _) => Scaffold(
                body: Column(
                  children: [
                    ElevatedButton(
                      onPressed: () => showMuscleRecoverySheet(
                        context,
                        'QUADS',
                        MuscleRecovery(
                          muscleGroup: 'QUADRICEPS',
                          recovery: 30,
                          status: 'FATIGUED',
                          hoursUntilFresh: 32,
                          recentSets: 14,
                          lastTrainedAt: DateTime(2026, 12, 4),
                        ),
                      ),
                      child: const Text('REC_QUADS'),
                    ),
                    ElevatedButton(
                      onPressed: () => showMuscleRankSheet(
                        context,
                        'QUADS',
                        UserRank(
                          muscleGroup: 'QUADRICEPS',
                          currentRank: 'GOLD_1',
                          rankPoints: 1200,
                          best1RM: 140,
                          totalVolume: 20000,
                        ),
                      ),
                      child: const Text('RANK_QUADS'),
                    ),
                  ],
                ),
              ),
            ),
            GoRoute(
              path: '/exercises',
              builder: (_, __) => const Scaffold(body: Text('EXERCISES_PAGE')),
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp.router(
            theme: AppTheme.darkTheme,
            builder: (ctx, c) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                disableAnimations: true,
                textScaler: const TextScaler.linear(1.25),
              ),
              child: c!,
            ),
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();

        // Recovery sheet with QUADS + 30% FATIGUED -> Cuádriceps & non-duplicate label
        await tester.tap(find.text('REC_QUADS'));
        await tester.pumpAndSettle();
        expect(find.text('Cuádriceps'), findsOneWidget);
        expect(find.text('QUADS'), findsNothing);
        expect(find.text('Fatigado · Fatigado'), findsNothing);
        expect(find.text('Fatigado · Descanso recomendado'), findsOneWidget);
        Navigator.of(tester.element(find.text('Cuádriceps'))).pop();
        await tester.pumpAndSettle();

        // MuscleRankSheet with QUADS -> Cuádriceps CTA & clean GoRouter nav
        await tester.tap(find.text('RANK_QUADS'));
        await tester.pumpAndSettle();
        expect(find.text('Ver ejercicios de Cuádriceps'), findsOneWidget);
        await _scrollIntoViewAndTap(
          tester,
          find.text('Ver ejercicios de Cuádriceps'),
        );
        expect(find.text('EXERCISES_PAGE'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AnatomyStudioScreen: Ranks mode shows RankEmblem+RankLegend without tap, LOWER_BACK inherits BACK, Tab 2 multi-token search & preserves demo state + DB bar=0',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final exercises = [
          ..._sampleExercises(),
          Exercise(
            id: 7,
            name: 'Press Banca Mancuernas',
            muscleGroup: 'CHEST',
            category: 'COMPOUND',
          ),
        ];

        await tester.pumpWidget(
          _wrapApp(
            textScale: 1.25,
            overrides: [
              currentUserIdProvider.overrideWithValue(1),
              recoveryProvider.overrideWith(
                (_) async => Recovery(
                  overall: 80,
                  muscles: [
                    MuscleRecovery(
                      muscleGroup: 'BACK',
                      recovery: 30,
                      status: 'FATIGUED',
                      hoursUntilFresh: 24,
                      recentSets: 10,
                      lastTrainedAt: DateTime(2026, 12, 4),
                    ),
                  ],
                ),
              ),
              myRanksProvider.overrideWith((_) async => _sampleRanks()),
              allExercisesProvider.overrideWith((_) async => exercises),
            ],
            child: const AnatomyStudioScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // LOWER_BACK inherits BACK recovery color on 3D viewer
        final viewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
        expect(viewer.muscleColors['LOWER_BACK'], AppTheme.error);

        // Switch to Rangos Musculares BEFORE tapping any muscle -> shows RankEmblem + RankLegend!
        await tester.tap(find.byKey(const Key('anatomy_mode_ranks')));
        await tester.pumpAndSettle();
        expect(find.byType(RankEmblem), findsOneWidget);
        expect(find.byKey(const Key('anatomy_rank_legend')), findsOneWidget);
        expect(find.byType(RecoveryLegend), findsNothing);
        expect(find.textContaining('3 grupos con rango'), findsOneWidget);

        // Switch to Tab 2 -> multi-token searches 'curl biceps' & 'extension cuadriceps' & 'abs'
        await tester.tap(find.byKey(const Key('anatomy_tab_biomechanics')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('biomechanics_search_field')),
          'curl biceps',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('bio_preset_bicepCurl')), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('biomechanics_search_field')),
          'extension cuadriceps',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('bio_preset_legExtension')), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('biomechanics_search_field')),
          'abs',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('bio_preset_corePlankCrunch')), findsOneWidget);

        // Cycle speed on ExerciseDemo3D to 1.5×, then switch preset -> speed 1.5× persists!
        await tester.tap(find.text('1×'));
        await tester.pumpAndSettle();
        expect(find.text('1.5×'), findsOneWidget);
        await tester.tap(find.byKey(const Key('bio_preset_corePlankCrunch')));
        await tester.pumpAndSettle();
        expect(find.text('1.5×'), findsOneWidget);

        // Select dumbbell catalog exercise 'Press Banca Mancuernas' -> warmup uses 0 kg bar!
        await tester.enterText(
          find.byKey(const Key('biomechanics_search_field')),
          'press mancuernas',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('bio_catalog_7')));
        await tester.pumpAndSettle();
        final mainScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).first;
        await _scrollIntoViewAndTap(
          tester,
          find.byKey(const Key('biomechanics_warmup_cta')),
          scrollable: mainScroller,
        );
        final noBarChip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, 'Sin barra (0 kg)'),
        );
        expect(noBarChip.selected, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MesocyclePlannerScreen: completed mesocycle hero+card, bright white-label selected week chip WCAG contrast, +230 XP completion & concurrent mutation lock',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // 1. Completed mesocycle with bright white-label brand (testing selected deload/completed chip contrast!)
        const completedProgram = TrainingProgram(
          id: 55,
          name: 'Bloque Completado 4 Sem',
          goal: 'POWERBUILDING',
          durationWeeks: 4,
          daysPerWeek: 4,
          currentWeek: 4,
          deloadWeek: 4,
          active: true,
          completedDays: 16,
          totalDays: 16,
          adherencePct: 100.0,
          nextDay: null,
          weeks: [
            ProgramWeek(
              weekNumber: 4,
              isDeload: true,
              intensityRpeTarget: 6.5,
              volumeMultiplier: 0.65,
              completedDays: 1,
              totalDays: 1,
              completed: true,
              days: [
                ProgramDay(
                  id: 551,
                  weekNumber: 4,
                  dayNumber: 1,
                  title: 'Full Body Descarga',
                  focusMuscles: 'quads, lower_back',
                  isDeload: true,
                  intensityRpeTarget: 6.5,
                  volumeMultiplier: 0.65,
                  completed: true,
                ),
              ],
            ),
          ],
        );
        final completedRepo = _FakeProgramRepository(
          activeProgram: completedProgram,
          programs: [completedProgram],
        );
        final whiteBrand = BrandTheme.fromColors(
          primary: Colors.white,
          secondary: AppTheme.accent,
          isWhiteLabeled: true,
          clubName: 'Bright Gym',
        );

        await tester.pumpWidget(
          _wrapApp(
            scopeKey: const ValueKey('completed_meso_scope'),
            textScale: 1.25,
            theme: AppTheme.buildDarkTheme(brand: whiteBrand),
            overrides: [
              currentUserIdProvider.overrideWithValue(1),
              programRepositoryProvider.overrideWithValue(completedRepo),
            ],
            child: const MesocyclePlannerScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('mesocycle_completed_card')), findsOneWidget);
        expect(find.text('Completado'), findsWidgets);

        final mainScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('mesocycle_week_chip_4')),
          180,
          scrollable: mainScroller,
        );
        await tester.pumpAndSettle();

        // Selected completed week chip icon uses brand.onPrimary (dark on bright white -> >= 4.5:1!)
        final chip = tester.widget<ChoiceChip>(
          find.byKey(const Key('mesocycle_week_chip_4')),
        );
        expect(chip.selected, isTrue);
        final avatarIcon = chip.avatar as Icon;
        expect(avatarIcon.color, whiteBrand.onPrimary);
        expect(
          contrastRatio(avatarIcon.color!, whiteBrand.primary),
          greaterThanOrEqualTo(4.5),
        );
        // Normalized alias focus muscles render clean Spanish labels
        expect(find.text('Cuádriceps'), findsOneWidget);
        expect(find.text('Lumbar'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. Concurrent mutation lock: while completeDay is in-flight, delete cannot fire
        final inFlightCompleter = Completer<TrainingProgram>();
        final raceRepo = _FakeProgramRepository(
          activeProgram: _sampleProgram(),
          programs: [_sampleProgram()],
        )..completeCompleter = inFlightCompleter;

        await tester.pumpWidget(
          _wrapApp(
            scopeKey: const ValueKey('race_meso_scope'),
            overrides: [
              currentUserIdProvider.overrideWithValue(1),
              programRepositoryProvider.overrideWithValue(raceRepo),
              progressProvider.overrideWith(
                (_) async => Progress.fromJson({
                  'weekXp': 100,
                  'league': 'GOLD',
                  'leaguePosition': 1,
                  'leagueSize': 10,
                  'level': {'level': 1, 'totalXp': 100},
                }),
              ),
            ],
            child: const MesocyclePlannerScreen(),
          ),
        );
        await tester.pumpAndSettle();

        final raceScroller = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ).first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('mesocycle_complete_next_btn')),
          180,
          scrollable: raceScroller,
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('mesocycle_complete_next_btn')));
        await tester.pump();

        // Attempt delete while completeDay is still pending -> ignored, dialog does NOT open!
        await tester.scrollUntilVisible(
          find.byKey(const Key('mesocycle_delete_7')),
          220,
          scrollable: raceScroller,
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('mesocycle_delete_7')));
        await tester.pump();
        expect(find.text('Eliminar mesociclo'), findsNothing);

        // Finish completeDay with +230 XP completion bonus
        inFlightCompleter.complete(
          const TrainingProgram(
            id: 7,
            name: 'Hipertrofia Pro 4 Semanas',
            completedDays: 16,
            totalDays: 16,
            xpAwarded: 230,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('¡Mesociclo completado! +230 XP ganados'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ExercisePhoto errorBuilder with failing AssetBundle + SymmetryRadar 3D aliases + BodyMap deep-equality shouldRepaint',
      (tester) async {
        // 1. Failing AssetBundle triggers errorBuilder icon + dark shade scrim
        await tester.pumpWidget(
          DefaultAssetBundle(
            bundle: _FailingAssetBundle(),
            child: _wrapApp(
              disableAnimations: false,
              child: const Scaffold(
                body: Center(
                  child: ExercisePhoto(
                    'Press Banca',
                    width: 220,
                    height: 160,
                    animate: true,
                    shade: true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byIcon(Icons.fitness_center_rounded), findsOneWidget);
        expect(
          find.byKey(const Key('exercise_photo_shade_scrim')),
          findsOneWidget,
        );

        // Switching disableAnimations -> true cleanly cancels periodic timer
        await tester.pumpWidget(
          DefaultAssetBundle(
            bundle: _FailingAssetBundle(),
            child: _wrapApp(
              disableAnimations: true,
              child: const Scaffold(
                body: Center(
                  child: ExercisePhoto(
                    'Press Banca',
                    width: 220,
                    height: 160,
                    animate: true,
                    shade: true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 2. SymmetryRadar normalizes 3D aliases ('QUADS', 'LOWER_BACK') & clamps negative points
        final aliasRanks = [
          UserRank(
            muscleGroup: 'QUADS',
            currentRank: 'GOLD_2',
            rankPoints: 1500,
            best1RM: 140,
            totalVolume: 20000,
          ),
          UserRank(
            muscleGroup: 'LOWER_BACK',
            currentRank: 'SILVER_2',
            rankPoints: 600,
            best1RM: 90,
            totalVolume: 10000,
          ),
          UserRank(
            muscleGroup: 'CHEST',
            currentRank: 'BRONZE_1',
            rankPoints: -50,
            best1RM: 0,
            totalVolume: 0,
          ),
        ];
        expect(symmetryScore(aliasRanks), greaterThan(0));
        expect(weakestZone(aliasRanks), 'Pecho');

        // 3. BodyMap CustomPainter shouldRepaint deep equality check
        await tester.pumpWidget(
          _wrapApp(
            child: Scaffold(
              body: BodyMap(
                ranks: Map<String, String>.from(const {'CHEST': 'GOLD_2'}),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final painter1 = tester
            .widgetList<CustomPaint>(find.descendant(
              of: find.byType(BodyMap),
              matching: find.byType(CustomPaint),
            ))
            .first
            .painter!;

        await tester.pumpWidget(
          _wrapApp(
            child: Scaffold(
              body: BodyMap(
                ranks: Map<String, String>.from(const {'CHEST': 'GOLD_2'}),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final painter2 = tester
            .widgetList<CustomPaint>(find.descendant(
              of: find.byType(BodyMap),
              matching: find.byType(CustomPaint),
            ))
            .first
            .painter!;
        expect(painter2.shouldRepaint(painter1), isFalse);

        await tester.pumpWidget(
          _wrapApp(
            child: Scaffold(
              body: BodyMap(
                ranks: Map<String, String>.from(const {'CHEST': 'DIAMOND'}),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final painter3 = tester
            .widgetList<CustomPaint>(find.descendant(
              of: find.byType(BodyMap),
              matching: find.byType(CustomPaint),
            ))
            .first
            .painter!;
        expect(painter3.shouldRepaint(painter2), isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
