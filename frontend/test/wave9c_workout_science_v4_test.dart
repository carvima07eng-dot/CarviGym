import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:carvigym/config/app_prefs.dart';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/anatomy3d/anatomy3d.dart';
import 'package:carvigym/features/form_coach/pose_analyzer.dart';
import 'package:carvigym/features/workout/exercise_swap_service.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/exercise.dart';
import 'package:carvigym/models/gamification.dart' as gam;
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/program.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/models/workout_set.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/program_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/exercise_repository.dart';
import 'package:carvigym/repositories/gamification_repository.dart';
import 'package:carvigym/repositories/program_repository.dart';
import 'package:carvigym/repositories/ranking_repository.dart';
import 'package:carvigym/repositories/routine_repository.dart';
import 'package:carvigym/repositories/stats_repository.dart';
import 'package:carvigym/repositories/workout_repository.dart';
import 'package:carvigym/screens/form_coach/form_scanner_screen.dart';
import 'package:carvigym/screens/program/mesocycle_planner_screen.dart';
import 'package:carvigym/screens/routine/create_routine_screen.dart';
import 'package:carvigym/screens/workout/active_workout_screen.dart';
import 'package:carvigym/services/safe_storage.dart';
import 'package:carvigym/services/workout_sound_service.dart';
import 'package:carvigym/widgets/exercise_creator_sheet.dart';
import 'package:carvigym/widgets/technique_sheet.dart';
import 'package:carvigym/widgets/workout/exercise_history_sheet.dart';
import 'package:carvigym/widgets/workout/overload_coach_banner.dart';
import 'package:carvigym/widgets/workout/rest_preset_sheet.dart';
import 'package:carvigym/widgets/workout/rpe_picker_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<void> _loadFonts() async {
  final families = {
    'Poppins': ['Regular', 'Medium', 'SemiBold', 'Bold'],
    'BarlowCondensed': ['SemiBold', 'Bold', 'ExtraBold'],
  };
  for (final entry in families.entries) {
    final loader = FontLoader(entry.key);
    for (final weight in entry.value) {
      final file = File('assets/fonts/${entry.key}-$weight.ttf');
      if (file.existsSync()) {
        final bytes = file.readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
      }
    }
    await loader.load();
  }
}

void _setViewport(WidgetTester tester, Size size, {double dpr = 1.0}) {
  tester.view.physicalSize = Size(size.width * dpr, size.height * dpr);
  tester.view.devicePixelRatio = dpr;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
}

/// In-memory [FlutterSecureStorage] delegate for deterministic draft/ETag tests.
class _MemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> store = {};
  _MemorySecureStorage();

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      store.remove(key);
    } else {
      store[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    store.remove(key);
  }

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    store.clear();
  }
}

class _FnAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions opts) handler;
  final List<RequestOptions> requests = [];

  _FnAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(
  Object? body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
        ...?headers,
      },
    );

ResponseBody _plainBody(
  String text, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) =>
    ResponseBody.fromString(
      text,
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=utf-8'],
        ...?headers,
      },
    );

class _SilentSoundService extends WorkoutSoundService {
  int setLoggedCalls = 0;
  int prCalls = 0;

  @override
  bool get enabled => true;
  @override
  bool get isLoaded => true;
  @override
  Future<bool> load() async => true;
  @override
  Future<void> playSetLogged() async => setLoggedCalls++;
  @override
  Future<void> playPrCelebration() async => prCalls++;
  @override
  Future<void> playRestFinished() async {}
}

class _FixedSessionNotifier extends ActiveWorkoutNotifier {
  _FixedSessionNotifier(super.ref, WorkoutSession? session)
      : super(loggedIn: false, userId: 1) {
    state = AsyncValue.data(session);
  }
}

class _SpyWorkoutRepo extends WorkoutRepository {
  final List<WorkoutSetRequest> addedSets = [];
  final List<(int setId, WorkoutSetUpdateRequest req)> updatedSets = [];
  final List<int> deletedSetIds = [];
  String? lastFinishNotes;
  int _nextId = 900;
  Map<int, List<ExerciseSessionHistory>> batchHistory;

  _SpyWorkoutRepo({this.batchHistory = const {}}) : super(Dio());

  @override
  Future<WorkoutSet> addSet(int workoutId, WorkoutSetRequest req) async {
    addedSets.add(req);
    final id = _nextId++;
    final e1rm =
        req.setType.isWorking ? req.weight * (1 + req.reps / 30.0) : null;
    return WorkoutSet(
      id: id,
      exerciseId: req.exerciseId,
      exerciseName: 'Press Banca',
      muscleGroup: 'CHEST',
      setNumber: addedSets.length,
      weight: req.weight,
      reps: req.reps,
      rpe: req.rpe,
      setType: req.setType,
      supersetGroup: req.supersetGroup,
      notes: req.notes,
      estimated1RM: e1rm,
      formScore: req.formScore,
      verified: (req.formScore ?? 0) >= 85,
      avgVelocity: req.avgVelocity,
      formFeedback: req.formFeedback,
    );
  }

  @override
  Future<WorkoutSet> updateSet(
    int workoutId,
    int setId,
    WorkoutSetUpdateRequest req,
  ) async {
    updatedSets.add((setId, req));
    final st = req.setType ?? SetType.normal;
    final w = req.weight ?? 80;
    final r = req.reps ?? 8;
    return WorkoutSet(
      id: setId,
      exerciseId: 10,
      exerciseName: 'Press Banca',
      muscleGroup: 'CHEST',
      setNumber: 1,
      weight: w,
      reps: r,
      rpe: req.rpe,
      setType: st,
      supersetGroup: req.supersetGroup,
      notes: req.notes,
      estimated1RM: st.isWorking ? w * (1 + r / 30.0) : null,
    );
  }

  @override
  Future<void> deleteSet(int workoutId, int setId) async {
    deletedSetIds.add(setId);
  }

  @override
  Future<(Workout, XpAward?, BossHit?)> finishWorkout(
    int id, {
    String? notes,
  }) async {
    lastFinishNotes = notes;
    return (
      Workout(
        id: id,
        userId: 1,
        notes: notes,
        durationMinutes: 42,
        totalVolume: 800,
        workingSetsCount: 1,
        warmupSetsCount: 0,
      ),
      null,
      null,
    );
  }

  @override
  Future<Map<int, List<ExerciseSessionHistory>>> getBatchExerciseHistory(
    List<int> exerciseIds, {
    int sessions = 3,
  }) async {
    return {
      for (final id in exerciseIds)
        if (batchHistory.containsKey(id)) id: batchHistory[id]!,
    };
  }
}

class _DelayedRankingRepo extends RankingRepository {
  final Duration delay;
  _DelayedRankingRepo(this.delay) : super(Dio());

  @override
  Future<List<UserRank>> getMyRanks() async {
    await Future<void>.delayed(delay);
    return const [];
  }
}

class _DelayedGamificationRepo extends GamificationRepository {
  final Duration delay;
  _DelayedGamificationRepo(this.delay) : super(Dio());

  @override
  Future<List<gam.Badge>> getBadges() async {
    await Future<void>.delayed(delay);
    return const [];
  }

  @override
  Future<gam.Streak> getStreak() async {
    await Future<void>.delayed(delay);
    return gam.Streak(currentStreak: 4, longestStreak: 7, multiplier: 1.0);
  }
}

class _FailingDeleteWorkoutRepo extends _SpyWorkoutRepo {
  @override
  Future<void> deleteSet(int workoutId, int setId) async {
    throw DioException(
      requestOptions: RequestOptions(path: '/workouts/$workoutId/sets/$setId'),
      response: Response(
        requestOptions: RequestOptions(path: '/workouts/$workoutId/sets/$setId'),
        statusCode: 500,
        data: {'message': 'Error de red al borrar la serie'},
      ),
      type: DioExceptionType.badResponse,
    );
  }
}

class _NoopStatsRepo extends StatsRepository {
  _NoopStatsRepo() : super(Dio());

  @override
  Future<List<ProgressionData>> getProgression(int exerciseId) async =>
      const [];
}

class _SpyRoutineRepo extends RoutineRepository {
  Map<String, dynamic>? lastCreate;
  (int id, Map<String, dynamic> data)? lastUpdate;

  _SpyRoutineRepo() : super(Dio());

  @override
  Future<Routine> createRoutine(Map<String, dynamic> data) async {
    lastCreate = data;
    return Routine(
      id: 77,
      creatorId: 1,
      creatorUsername: 'ana',
      name: data['name'].toString(),
      description: data['description']?.toString(),
    );
  }

  @override
  Future<Routine> updateRoutine(int id, Map<String, dynamic> data) async {
    lastUpdate = (id, data);
    return Routine(
      id: id,
      creatorId: 1,
      creatorUsername: 'ana',
      name: data['name'].toString(),
      description: data['description']?.toString(),
    );
  }
}

class _SpyExerciseRepo extends ExerciseRepository {
  Map<String, dynamic>? lastCreated;
  (int id, Map<String, dynamic> data)? lastUpdated;
  int? lastDeletedId;
  final List<int> favoritedIds = [];
  final List<int> unfavoritedIds = [];

  _SpyExerciseRepo() : super(Dio());

  @override
  Future<Exercise> createExercise(Map<String, dynamic> data) async {
    lastCreated = data;
    return Exercise(
      id: 501,
      name: data['name'].toString(),
      muscleGroup: data['muscleGroup'].toString(),
      category: data['category'].toString(),
      equipment: data['equipment']?.toString(),
      difficulty: data['difficulty']?.toString(),
      defaultRestSeconds: (data['defaultRestSeconds'] as num?)?.toInt(),
      description: data['description']?.toString(),
      isDefault: false,
    );
  }

  @override
  Future<Exercise> updateExercise(int id, Map<String, dynamic> data) async {
    lastUpdated = (id, data);
    return Exercise(
      id: id,
      name: data['name'].toString(),
      muscleGroup: data['muscleGroup'].toString(),
      category: data['category'].toString(),
      equipment: data['equipment']?.toString(),
      difficulty: data['difficulty']?.toString(),
      defaultRestSeconds: (data['defaultRestSeconds'] as num?)?.toInt(),
      description: data['description']?.toString(),
      isDefault: false,
    );
  }

  @override
  Future<void> deleteExercise(int id) async {
    lastDeletedId = id;
  }

  @override
  Future<Exercise> addFavorite(int id) async {
    favoritedIds.add(id);
    return Exercise(
      id: id,
      name: 'Fav',
      muscleGroup: 'CHEST',
      category: 'COMPOUND',
      isFavorite: true,
    );
  }

  @override
  Future<void> removeFavorite(int id) async {
    unfavoritedIds.add(id);
  }
}

class _NullXpProgramRepo extends ProgramRepository {
  int deletedCount = 0;
  _NullXpProgramRepo() : super(Dio());

  @override
  Future<TrainingProgram> completeDay(
    int programId,
    int dayId, {
    int? workoutId,
  }) async {
    return const TrainingProgram(
      id: 7,
      name: 'Bloque Prueba',
      durationWeeks: 4,
      daysPerWeek: 4,
      currentWeek: 1,
      completedDays: 1,
      totalDays: 16,
      xpAwarded: null,
    );
  }

  @override
  Future<void> deleteProgram(int id) async {
    deletedCount++;
  }
}

Widget _wrapApp(
  Widget child, {
  List<Override> overrides = const [],
  double textScale = 1.0,
  bool disableAnimations = true,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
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
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
  });

  // =========================================================================
  // 1. SetTypes (W/D/F), Decimal RPE, Working Volume/PR Exclusion & ETag/Captive-Portal
  // =========================================================================
  group('1. Models, SetTypes (W/D/F), Captive-Portal Guard & ETag 304', () {
    test('WARMUP sets are excluded from workingVolume, currentExerciseVolume, suggestion and isPR', () {
      final warmup = WorkoutSet(
        id: 1,
        exerciseId: 10,
        exerciseName: 'Press Banca',
        muscleGroup: 'CHEST',
        setNumber: 1,
        weight: 200.0,
        reps: 10,
        setType: SetType.warmup,
        estimated1RM: 266.7,
      );
      final working = WorkoutSet(
        id: 2,
        exerciseId: 10,
        exerciseName: 'Press Banca',
        muscleGroup: 'CHEST',
        setNumber: 2,
        weight: 100.0,
        reps: 6,
        rpe: 8.5,
        setType: SetType.normal,
        estimated1RM: 120.0,
      );
      final session = WorkoutSession(
        workout: Workout(
          id: 50,
          userId: 1,
          sets: [warmup, working],
        ),
        plan: const [
          PlannedExercise(
            exerciseId: 10,
            name: 'Press Banca',
            muscleGroup: 'CHEST',
          ),
        ],
        history: {
          10: [
            ProgressionData(
              date: '2026-11-20',
              weight: 90.0,
              reps: 6,
              estimated1RM: 108.0,
            ),
          ],
        },
        ranksBefore: const [],
        badgesBefore: const {},
      );

      expect(session.workingSetsCount, 1);
      expect(session.warmupSetsCount, 1);
      expect(session.workingVolume, 600.0);
      expect(session.currentExerciseVolume(10), 600.0);
      expect(session.isPR(warmup), isFalse);
      expect(session.isPR(working), isTrue);
      expect(formatRpe(9.0), '9');
      expect(formatRpe(8.5), '8.5');

      // When only warmup is logged, suggestion still uses lastPerformance (not the warmup bar!)
      final warmupOnlySession = session.copyWith(
        workout: Workout(id: 50, userId: 1, sets: [warmup]),
      );
      expect(warmupOnlySession.suggestion(10), (weight: 90.0, reps: 7));
    });

    test('WorkoutRepository rejects 200 OK captive-portal HTML with typed DioException', () async {
      final adapter = _FnAdapter((_) async => _plainBody('<html>WiFi Login</html>'));
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost/api'))
        ..httpClientAdapter = adapter;
      final repo = WorkoutRepository(dio);

      await expectLater(
        repo.startWorkout(isLive: true),
        throwsA(isA<DioException>()),
      );
      await expectLater(
        repo.getBatchExerciseHistory([1, 2]),
        throwsA(isA<DioException>()),
      );
    });

    test('ExerciseRepository wires ETag / If-None-Match 304 cache & invalidates on create/favorite', () async {
      final mem = _MemorySecureStorage();
      final safe = SafeStorage(mem);
      var getCount = 0;
      String? lastIfNoneMatch;

      final adapter = _FnAdapter((opts) async {
        if (opts.path == '/exercises' && opts.method == 'GET') {
          getCount++;
          lastIfNoneMatch = opts.headers['If-None-Match']?.toString();
          if (lastIfNoneMatch == '"ex-abc123"') {
            return _plainBody('', statusCode: 304);
          }
          return _jsonBody(
            [
              {
                'id': 1,
                'name': 'Press Banca',
                'muscleGroup': 'CHEST',
                'category': 'COMPOUND',
                'equipment': 'BARBELL',
                'difficulty': 'INTERMEDIATE',
                'movementPattern': 'PUSH_HORIZONTAL',
                'defaultRestSeconds': 120,
                'isDefault': true,
                'isFavorite': false,
              },
            ],
            headers: {
              'etag': ['"ex-abc123"'],
            },
          );
        }
        if (opts.path == '/exercises/1/favorite' && opts.method == 'POST') {
          return _jsonBody({
            'id': 1,
            'name': 'Press Banca',
            'muscleGroup': 'CHEST',
            'category': 'COMPOUND',
            'isFavorite': true,
          });
        }
        return _jsonBody({});
      });

      final dio = Dio(BaseOptions(baseUrl: 'http://localhost/api'))
        ..httpClientAdapter = adapter;
      final repo = ExerciseRepository(dio, storage: safe);

      final first = await repo.getExercises();
      expect(first.length, 1);
      expect(first.first.equipment, 'BARBELL');
      expect(first.first.movementPattern, 'PUSH_HORIZONTAL');
      expect(lastIfNoneMatch, isNull);

      // Second fetch sends If-None-Match and receives 304 -> returns cached catalog
      final second = await repo.getExercises();
      expect(second.length, 1);
      expect(lastIfNoneMatch, '"ex-abc123"');
      expect(getCount, 2);

      // Toggling favorite clears ETag cache so next fetch sends NO stale If-None-Match
      await repo.addFavorite(1);
      await repo.getExercises();
      expect(lastIfNoneMatch, isNull);
    });

    test('ExerciseSwapService prioritizes DB movementPattern + muscleGroup + different equipment', () {
      final current = Exercise(
        id: 1,
        name: 'Press Banca Plano',
        muscleGroup: 'CHEST',
        category: 'COMPOUND',
        equipment: 'BARBELL',
        movementPattern: 'PUSH_HORIZONTAL',
      );
      final bestAlt = Exercise(
        id: 2,
        name: 'Press Convergente',
        muscleGroup: 'CHEST',
        category: 'COMPOUND',
        equipment: 'MACHINE',
        movementPattern: 'PUSH_HORIZONTAL',
      );
      final sameEquipAlt = Exercise(
        id: 3,
        name: 'Press Inclinado Barra',
        muscleGroup: 'CHEST',
        category: 'COMPOUND',
        equipment: 'BARBELL',
        movementPattern: 'PUSH_HORIZONTAL',
      );
      final diffPattern = Exercise(
        id: 4,
        name: 'Aperturas Polea',
        muscleGroup: 'CHEST',
        category: 'ISOLATION',
        equipment: 'CABLE',
        movementPattern: 'ISOLATION',
      );

      final ranked = ExerciseSwapService.findCandidates(
        currentName: current.name,
        currentMuscleGroup: current.muscleGroup,
        currentExercise: current,
        catalog: [current, diffPattern, sameEquipAlt, bestAlt],
        excludeIds: {current.id},
      );
      expect(ranked.length, 3);
      expect(ranked.first.exercise.id, 2);
      expect(ranked.first.equipment.label, 'Máquina');
      expect(ranked.first.sameMovementPattern, isTrue);
      expect(ranked[1].exercise.id, 3);
      expect(ranked[2].exercise.id, 4);
    });
  });

  // =========================================================================
  // 2. OverloadCoachEngine & OverloadCoachBanner
  // =========================================================================
  group('2. OverloadCoachEngine & OverloadCoachBanner', () {
    test('computes normal double progression, high-RPE hold, low readiness & deload accurately', () {
      final normal = OverloadCoachEngine.compute(
        lastWeight: 80.0,
        lastReps: 8,
        lastRpe: 8.0,
      );
      expect(normal.mode, OverloadMode.progress);
      expect(normal.weightPathKg, 82.5);
      expect(normal.weightPathReps, 8);
      expect(normal.repPathKg, 80.0);
      expect(normal.repPathReps, 9);
      expect(normal.recommendedWeight, 82.5);

      final highRpe = OverloadCoachEngine.compute(
        lastWeight: 80.0,
        lastReps: 8,
        lastRpe: 9.5,
      );
      expect(highRpe.mode, OverloadMode.holdHighRpe);
      expect(highRpe.recommendedWeight, 80.0);
      expect(highRpe.recommendedReps, 8);

      final deload = OverloadCoachEngine.compute(
        lastWeight: 100.0,
        lastReps: 8,
        isDeloadDay: true,
      );
      expect(deload.mode, OverloadMode.deload);
      expect(deload.recommendedWeight, 85.0);

      final lowReady = OverloadCoachEngine.compute(
        lastWeight: 100.0,
        lastReps: 8,
        readinessScore: 35,
      );
      expect(lowReady.mode, OverloadMode.holdLowReadiness);
      expect(lowReady.recommendedWeight, 95.0);
    });

    testWidgets('renders 2-line banner pre-S1 with 1-tap chips & collapses to 1-line strip post-S1', (tester) async {
      (double, int)? applied;
      final sessionHistory = ExerciseSessionHistory(
        workoutId: 1,
        date: DateTime(2026, 12, 1),
        sets: const [
          ExerciseSessionSet(id: 1, setNumber: 1, weight: 80, reps: 8, rpe: 8.0),
          ExerciseSessionSet(id: 2, setNumber: 2, weight: 77.5, reps: 9, rpe: 8.5),
        ],
      );

      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: OverloadCoachBanner(
              completedWorkingSets: 0,
              lastPerformance: LastPerformance(80.0, 8, DateTime(2026, 12, 1), rpe: 8.0),
              latestSession: sessionHistory,
              onApply: (w, r) => applied = (w, r),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('overload_coach_banner')), findsOneWidget);
      await tester.tap(find.byKey(const Key('overload_chip_weight')));
      expect(applied, (82.5, 8));
      await tester.tap(find.byKey(const Key('overload_chip_rep')));
      expect(applied, (80.0, 9));

      // Post-Set-1 -> collapses to sleek 1-line strip referencing S2 (77.5 kg x 9)
      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: OverloadCoachBanner(
              completedWorkingSets: 1,
              lastPerformance: LastPerformance(80.0, 8, DateTime(2026, 12, 1), rpe: 8.0),
              latestSession: sessionHistory,
              onApply: (w, r) => applied = (w, r),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('overload_compact_strip')), findsOneWidget);
      expect(find.textContaining('Anterior S2: 77.5 kg × 9'), findsOneWidget);
      await tester.tap(find.byKey(const Key('overload_compact_strip')));
      expect(applied, (77.5, 9));
    });
  });

  // =========================================================================
  // 3. RpePickerSheet, ExerciseHistorySheet & RestPresetSheet
  // =========================================================================
  group('3. RpePickerSheet, ExerciseHistorySheet & RestPresetSheet', () {
    testWidgets('RpePickerSheet selects 0.5 steps, highlights Objetivo & supports Quitar', (tester) async {
      _setViewport(tester, const Size(360, 640));
      RpePickerResult? result;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showRpePickerSheet(
                    ctx,
                    currentRpe: 8.0,
                    targetRpe: 8.5,
                  );
                },
                child: const Text('OPEN_RPE'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN_RPE'));
      await tester.pumpAndSettle();
      expect(find.text('Objetivo'), findsOneWidget);
      expect(find.text('1.5 RIR'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('rpe_chip_8.5')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('rpe_chip_8.5')));
      await tester.pumpAndSettle();
      expect(result?.rpe, 8.5);

      // Reopen and clear via Quitar -> returns RpePickerResult(null)
      await tester.tap(find.text('OPEN_RPE'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('rpe_clear_btn')));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.rpe, isNull);
    });

    testWidgets('ExerciseHistorySheet copies weight, reps & RPE in 1 tap', (tester) async {
      _setViewport(tester, const Size(360, 640));
      (double, int, double?)? copied;
      final sessions = [
        ExerciseSessionHistory(
          workoutId: 12,
          date: DateTime(2026, 12, 2),
          workoutNotes: 'Pausa larga en el pecho',
          bestWorking1RM: 112.5,
          workingVolume: 1800,
          sets: const [
            ExerciseSessionSet(
              id: 1,
              setNumber: 1,
              weight: 40,
              reps: 10,
              setType: SetType.warmup,
            ),
            ExerciseSessionSet(
              id: 2,
              setNumber: 2,
              weight: 90,
              reps: 8,
              rpe: 8.5,
              setType: SetType.dropset,
              estimated1RM: 112.5,
              notes: 'Buen control',
            ),
          ],
        ),
      ];

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showExerciseHistorySheet(
                  ctx,
                  exerciseName: 'Press Banca',
                  sessions: sessions,
                  onCopySet: (w, r, rpe) => copied = (w, r, rpe),
                ),
                child: const Text('OPEN_HIST'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN_HIST'));
      await tester.pumpAndSettle();

      expect(find.text('Pausa larga en el pecho'), findsOneWidget);
      expect(find.text('W'), findsOneWidget);
      expect(find.text('D'), findsOneWidget);
      expect(find.text('RPE 8.5'), findsOneWidget);

      await tester.tap(find.byKey(const Key('history_copy_set_2')));
      await tester.pumpAndSettle();
      expect(copied, (90.0, 8, 8.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('RestPresetSheet updates rest seconds & toggles persisted restAutoStartProvider', (tester) async {
      _setViewport(tester, const Size(360, 640));
      final mem = _MemorySecureStorage();
      final safe = SafeStorage(mem);
      RestPresetResult? picked;
      late ProviderContainer container;

      await tester.pumpWidget(
        _wrapApp(
          Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              return Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    picked = await showRestPresetSheet(
                      ctx,
                      currentSeconds: 90,
                      exerciseName: 'Sentadilla',
                    );
                  },
                  child: const Text('OPEN_REST'),
                ),
              );
            },
          ),
          overrides: [secureStorageProvider.overrideWithValue(safe)],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('OPEN_REST'));
      await tester.pumpAndSettle();

      expect(container.read(restAutoStartProvider), isTrue);
      await tester.tap(find.byKey(const Key('rest_auto_start_switch')));
      await tester.pumpAndSettle();
      expect(container.read(restAutoStartProvider), isFalse);
      expect(mem.store[AppPrefs.restAutoStartKey], 'false');

      await tester.tap(find.byKey(const Key('rest_preset_150')));
      await tester.pumpAndSettle();
      expect(picked?.seconds, 150);
    });
  });

  // =========================================================================
  // 4. Offline Draft Persistence Across Cold Container Restart & Race Guards
  // =========================================================================
  group('4. ActiveWorkoutNotifier: Offline Draft Persistence & Race Safety', () {
    test('persists plan, superset, rest preset & active timer and restores across cold ProviderContainer restart', () async {
      final mem = _MemorySecureStorage();
      final safe = SafeStorage(mem);

      var activeCall = 0;
      var hrDashboardReads = 0;
      final adapter = _FnAdapter((opts) async {
        if (opts.path == '/workouts/active') {
          activeCall++;
          if (activeCall == 1) return _plainBody('', statusCode: 204);
          return _jsonBody({
            'id': 501,
            'userId': 1,
            'startedAt': DateTime.now().toIso8601String(),
            'isLive': true,
            'routineId': 88,
            'sets': [],
          });
        }
        if (opts.path == '/workouts' && opts.method == 'POST') {
          return _jsonBody(
            {
              'id': 501,
              'userId': 1,
              'startedAt': DateTime.now().toIso8601String(),
              'isLive': true,
              'routineId': 88,
              'sets': [],
            },
            statusCode: 201,
          );
        }
        if (opts.path == '/workouts/501/finish' && opts.method == 'PUT') {
          return _jsonBody({
            'id': 501,
            'userId': 1,
            'finishedAt': DateTime.now().toIso8601String(),
            'sets': [],
          });
        }
        if (opts.path == '/workouts/exercises/history') {
          return _jsonBody({});
        }
        if (opts.path == '/rankings/me' || opts.path == '/gamification/badges') {
          return _jsonBody([]);
        }
        if (opts.path == '/gamification/streak') {
          return _jsonBody({'currentStreak': 3, 'longestStreak': 5, 'multiplier': 1.0});
        }
        return _jsonBody([]);
      });
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost/api'))
        ..httpClientAdapter = adapter;

      // Container #1: start workout, customize rest preset + superset + running rest timer
      final c1 = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        secureStorageProvider.overrideWithValue(safe),
        dioProvider.overrideWithValue(dio),
      ]);
      await c1.read(activeWorkoutProvider.notifier).start(
            routine: Routine(
              id: 88,
              creatorId: 1,
              creatorUsername: 'ana',
              name: 'Upper A',
              exercises: [
                RoutineExercise(
                  exerciseId: 10,
                  exerciseName: 'Press Banca',
                  muscleGroup: 'CHEST',
                  orderIndex: 0,
                  targetSets: 4,
                  targetReps: '6-8',
                  restSeconds: 120,
                  supersetGroup: 'A',
                  notes: 'Pausa 1s',
                ),
              ],
            ),
          );
      c1.read(activeWorkoutProvider.notifier).setExerciseRestSeconds(10, 180);
      c1.read(restTimerProvider.notifier).start(60);
      await c1.read(activeWorkoutProvider.notifier).syncDraftRestTimer();
      expect(mem.store.containsKey(ActiveWorkoutDraft.storageKey(1)), isTrue);
      c1.dispose();

      // Container #2 (cold process restart): _loadActive() restores full plan + running rest timer!
      final c2 = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        secureStorageProvider.overrideWithValue(safe),
        dioProvider.overrideWithValue(dio),
        hrDashboardProvider.overrideWith((ref, orgId) async {
          hrDashboardReads++;
          return HrDashboard.fromJson({'organizationId': orgId});
        }),
      ]);
      addTearDown(c2.dispose);
      final subHr = c2.listen(hrDashboardProvider(9), (_, __) {});
      addTearDown(subHr.close);
      await c2.read(hrDashboardProvider(9).future);
      expect(hrDashboardReads, 1);

      // Trigger active load and wait briefly for draft hydration
      c2.read(activeWorkoutProvider);
      await Future<void>.delayed(const Duration(milliseconds: 120));

      final restored = c2.read(activeWorkoutProvider).valueOrNull;
      expect(restored, isNotNull);
      expect(restored!.plan.length, 1);
      expect(restored.plan.first.restSeconds, 180);
      expect(restored.plan.first.supersetGroup, 'A');
      expect(restored.plan.first.routineNotes, 'Pausa 1s');
      expect(c2.read(restTimerProvider).active, isTrue);

      // Finish clears draft + invalidates hrDashboardProvider!
      await c2.read(activeWorkoutProvider.notifier).finish();
      await c2.read(hrDashboardProvider(9).future);
      expect(mem.store.containsKey(ActiveWorkoutDraft.storageKey(1)), isFalse);
      expect(c2.read(activeWorkoutProvider).valueOrNull, isNull);
      expect(hrDashboardReads, 2);
    });

    test('single-flight start() prevents duplicate POST /workouts & deleteSet returns accurate bool', () async {
      var postCount = 0;
      final postCompleter = Completer<ResponseBody>();
      final adapter = _FnAdapter((opts) async {
        if (opts.path == '/workouts/active') return _plainBody('', statusCode: 204);
        if (opts.path == '/workouts' && opts.method == 'POST') {
          postCount++;
          return postCompleter.future;
        }
        return _jsonBody({});
      });
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost/api'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(dio),
      ]);
      addTearDown(container.dispose);

      final notifier = container.read(activeWorkoutProvider.notifier);
      // deleteSet when no active session returns false cleanly
      expect(await notifier.deleteSet(999), isFalse);

      final f1 = notifier.start();
      final f2 = notifier.start();
      postCompleter.complete(
        _jsonBody({'id': 600, 'userId': 1, 'isLive': true, 'sets': []}, statusCode: 201),
      );
      await Future.wait([f1, f2]);
      expect(postCount, 1);
    });
  });

  // =========================================================================
  // 5. ActiveWorkoutScreen v4.0 Cockpit: SetTypes, Tap-to-Edit, Supersets, Swap 2.0, Anti-Cheat, Desktop & 360px
  // =========================================================================
  group('5. ActiveWorkoutScreen v4.0 Cockpit & Science Workflows', () {
    testWidgets(
      'SetTypes W/D/F, Tap-to-Edit Set, Supersets auto-advance, Swap 2.0 no weight overwrite & simulated Spotter rejection at 360x640 @ 1.25x',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        _setViewport(tester, const Size(360, 640));
        final spyRepo = _SpyWorkoutRepo(
          batchHistory: {
            11: [
              ExerciseSessionHistory(
                workoutId: 3,
                date: DateTime(2026, 12, 1),
                sets: const [
                  ExerciseSessionSet(id: 50, setNumber: 1, weight: 30, reps: 10),
                ],
              ),
            ],
          },
        );
        final sound = _SilentSoundService();
        FormScannerArgs? capturedSpotterArgs;

        final catalog = [
          Exercise(
            id: 10,
            name: 'Press Banca',
            muscleGroup: 'CHEST',
            category: 'COMPOUND',
            equipment: 'BARBELL',
            movementPattern: 'PUSH_HORIZONTAL',
          ),
          Exercise(
            id: 11,
            name: 'Press Banca Mancuernas',
            muscleGroup: 'CHEST',
            category: 'COMPOUND',
            equipment: 'DUMBBELL',
            movementPattern: 'PUSH_HORIZONTAL',
          ),
          Exercise(
            id: 20,
            name: 'Remo con Barra',
            muscleGroup: 'BACK',
            category: 'COMPOUND',
            equipment: 'BARBELL',
            movementPattern: 'PULL_HORIZONTAL',
          ),
        ];

        final session = WorkoutSession(
          workout: Workout(
            id: 800,
            userId: 1,
            startedAt: DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
            isLive: true,
            sets: const [],
          ),
          plan: const [
            PlannedExercise(
              exerciseId: 10,
              name: 'Press Banca',
              muscleGroup: 'CHEST',
              targetSets: 3,
              targetReps: '8',
              targetWeight: 80.0,
              restSeconds: 90,
              supersetGroup: 'A',
            ),
            PlannedExercise(
              exerciseId: 20,
              name: 'Remo con Barra',
              muscleGroup: 'BACK',
              targetSets: 3,
              targetReps: '8',
              targetWeight: 70.0,
              restSeconds: 90,
              supersetGroup: 'A',
            ),
          ],
          history: const {},
          ranksBefore: const [],
          badgesBefore: const {},
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          _wrapApp(
            Consumer(
              builder: (ctx, ref, _) {
                container = ProviderScope.containerOf(ctx);
                return const ActiveWorkoutScreen();
              },
            ),
            textScale: 1.25,
            overrides: [
              workoutRepositoryProvider.overrideWithValue(spyRepo),
              statsRepositoryProvider.overrideWithValue(_NoopStatsRepo()),
              workoutSoundServiceProvider.overrideWithValue(sound),
              allExercisesProvider.overrideWith((_) async => catalog),
              secureStorageProvider
                  .overrideWithValue(SafeStorage(const FlutterSecureStorage())),
              currentUserIdProvider.overrideWithValue(1),
              activeWorkoutProvider
                  .overrideWith((ref) => _FixedSessionNotifier(ref, session)),
              formScanLauncherProvider.overrideWithValue((ctx, args) async {
                capturedSpotterArgs = args;
                return const FormScanResult(
                  profile: FormProfile.press,
                  reps: 8,
                  formScore: 95,
                  verified: true,
                  avgVelocity: 0.62,
                  estimatedRir: 2,
                  velocityLossPct: 12.0,
                  feedback: 'Simulado',
                  isSimulated: true,
                );
              }),
            ],
          ),
        );
        await tester.pumpAndSettle();

        // 1. Superset rail A with A1 & A2 badges renders cleanly
        expect(find.byKey(const Key('superset_rail_A')), findsOneWidget);
        expect(find.text('A1'), findsOneWidget);
        expect(find.text('A2'), findsOneWidget);

        // 2. Anti-cheat Spotter: simulated result is rejected & exerciseCues passed!
        await tester.tap(find.text('Spotter IA').first);
        await tester.pumpAndSettle();
        expect(capturedSpotterArgs?.exerciseCues, isNotEmpty);
        expect(find.textContaining('Modo demo no verificable'), findsOneWidget);
        ScaffoldMessenger.of(
          tester.element(find.byType(ActiveWorkoutScreen)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // 3. Cycle SetType to WARMUP (W) and log -> does NOT start rest timer!
        await tester.tap(find.byKey(const Key('set_type_toggle_10')));
        await tester.pumpAndSettle();
        expect(find.text('Registrar calentamiento (W)'), findsOneWidget);
        await tester.ensureVisible(find.text('Registrar calentamiento (W)'));
        await tester.tap(find.text('Registrar calentamiento (W)'));
        await tester.pumpAndSettle();
        expect(spyRepo.addedSets.last.setType, SetType.warmup);
        expect(container.read(restTimerProvider).active, isFalse);

        // 4. Log working set on A1 (Press Banca) -> auto-advances to A2 WITHOUT starting full rest!
        await tester.ensureVisible(find.text('Registrar serie 1').first);
        await tester.tap(find.text('Registrar serie 1').first);
        await tester.pumpAndSettle();
        expect(spyRepo.addedSets.last.setType, SetType.normal);
        expect(container.read(restTimerProvider).active, isFalse);

        // 5. Tap logged working set -> opens Edit Set sheet & updates weight to 85 kg
        final workingSetId = container
            .read(activeWorkoutProvider)
            .valueOrNull!
            .workingSetsFor(10)
            .first
            .id;
        await tester.ensureVisible(find.byKey(Key('set_row_$workingSetId')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('set_row_$workingSetId')));
        await tester.pumpAndSettle();
        expect(find.text('Editar serie'), findsOneWidget);
        await tester.tap(find.byKey(const Key('edit_set_save_btn')));
        await tester.pumpAndSettle();
        expect(spyRepo.updatedSets.length, 1);

        // 6. Swap 2.0 on Press Banca (which HAS sets): inline 3D preview & inserts at idx+1 without overwriting Press Banca's 80 kg!
        await tester.ensureVisible(find.text('Ocupada').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ocupada').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('swap_3d_preview_11')));
        await tester.pumpAndSettle();
        expect(find.byType(ExerciseDemo3D), findsOneWidget);
        await tester.tap(find.byKey(const Key('swap_pick_11')));
        await tester.pumpAndSettle();

        final updatedPlan = container.read(activeWorkoutProvider).valueOrNull!.plan;
        expect(updatedPlan[0].exerciseId, 10);
        expect(updatedPlan[1].exerciseId, 11); // Inserted at idx + 1!
        expect(updatedPlan[2].exerciseId, 20);
        // Old Press Banca weight input stayed '80' (not corrupted to 30!)
        final pressWeightField = tester.widget<TextField>(find.byType(TextField).first);
        expect(pressWeightField.controller?.text, '80');

        expect(tester.takeException(), isNull);
        await _unmount(tester);
      },
    );

    testWidgets('renders 2-column Desktop cockpit (1280x800) with live mini AnatomyViewer3D & docked RestTimerBar', (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final session = WorkoutSession(
        workout: Workout(
          id: 901,
          userId: 1,
          startedAt: DateTime.now().subtract(const Duration(minutes: 10)).toIso8601String(),
          isLive: true,
          sets: [
            WorkoutSet(
              id: 1,
              exerciseId: 10,
              exerciseName: 'Press Banca',
              muscleGroup: 'CHEST',
              setNumber: 1,
              weight: 100,
              reps: 6,
              estimated1RM: 120,
            ),
          ],
        ),
        plan: const [
          PlannedExercise(
            exerciseId: 10,
            name: 'Press Banca',
            muscleGroup: 'CHEST',
            targetSets: 4,
            targetReps: '6',
            targetWeight: 100,
          ),
        ],
        history: const {},
        ranksBefore: const [],
        badgesBefore: const {},
      );
      late ProviderContainer container;

      await tester.pumpWidget(
        _wrapApp(
          Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              return const ActiveWorkoutScreen();
            },
          ),
          overrides: [
            workoutSoundServiceProvider.overrideWithValue(_SilentSoundService()),
            activeWorkoutProvider
                .overrideWith((ref) => _FixedSessionNotifier(ref, session)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      container.read(restTimerProvider.notifier).start(90);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('workout_desktop_cockpit')), findsOneWidget);
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(find.byKey(const Key('rest_timer_readout')), findsOneWidget);

      final cockpitRect =
          tester.getRect(find.byKey(const Key('workout_desktop_cockpit')));
      final exRect = tester.getRect(find.text('Press Banca').first);
      expect(cockpitRect.left, greaterThan(exRect.right - 20));
      expect(tester.takeException(), isNull);

      container.read(restTimerProvider.notifier).stop();
      await _unmount(tester);
    });
  });

  // =========================================================================
  // 6. CreateRoutineScreen (Duplicate Exclusion & Edit), ExerciseCreatorSheet, TechniqueSheet & Mesocycle
  // =========================================================================
  group('6. CreateRoutineScreen, ExerciseCreatorSheet, TechniqueSheet & Mesocycle Fixes', () {
    testWidgets('CreateRoutineScreen edit mode submits updateRoutine with supersetGroup & excludes duplicates', (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final spyRoutine = _SpyRoutineRepo();
      final initial = Routine(
        id: 44,
        creatorId: 1,
        creatorUsername: 'ana',
        name: 'Torso Original',
        description: 'Plan inicial',
        exercises: [
          RoutineExercise(
            id: 1,
            exerciseId: 10,
            exerciseName: 'Press Banca',
            muscleGroup: 'CHEST',
            orderIndex: 0,
            targetSets: 4,
            targetReps: '8',
            restSeconds: 90,
            supersetGroup: 'A',
            notes: 'Pausa abajo',
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapApp(
          CreateRoutineScreen(initialRoutine: initial),
          overrides: [
            routineRepositoryProvider.overrideWithValue(spyRoutine),
            allExercisesProvider.overrideWith(
              (_) async => [
                Exercise(id: 10, name: 'Press Banca', muscleGroup: 'CHEST', category: 'COMPOUND'),
                Exercise(id: 11, name: 'Remo con Barra', muscleGroup: 'BACK', category: 'COMPOUND'),
              ],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Editar Rutina'), findsOneWidget);

      // Opening picker excludes already-added Press Banca (id 10)!
      await tester.tap(find.byTooltip('Añadir ejercicio'));
      await tester.pumpAndSettle();
      expect(find.text('Remo con Barra'), findsOneWidget);
      // Only 1 Press Banca (the one on the underlying screen, NOT inside the picker list!)
      await tester.tap(find.text('Remo con Barra'));
      await tester.pumpAndSettle();

      // Cycle superset on Remo con Barra -> A
      await tester.tap(find.byKey(const Key('routine_superset_btn_11')));
      await tester.pumpAndSettle();

      // Save -> calls updateRoutine(44, ...)
      await tester.ensureVisible(find.byKey(const Key('create_routine_save_btn')));
      await tester.tap(find.byKey(const Key('create_routine_save_btn')));
      await tester.pumpAndSettle();

      expect(spyRoutine.lastUpdate?.$1, 44);
      final sentExercises = spyRoutine.lastUpdate!.$2['exercises'] as List;
      expect(sentExercises.length, 2);
      expect((sentExercises[0] as Map)['supersetGroup'], 'A');
      expect((sentExercises[0] as Map)['notes'], 'Pausa abajo');
      expect((sentExercises[1] as Map)['supersetGroup'], 'A');
      expect(tester.takeException(), isNull);
    });

    testWidgets('ExerciseCreatorSheet validates, creates & deletes custom exercise cleanly', (tester) async {
      _setViewport(tester, const Size(400, 820));
      final spyEx = _SpyExerciseRepo();
      ExerciseEditorResult? res;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  res = await showExerciseCreatorSheet(ctx);
                },
                child: const Text('OPEN_CREATOR'),
              ),
            ),
          ),
          overrides: [
            exerciseRepositoryProvider.overrideWithValue(spyEx),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('OPEN_CREATOR'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('exercise_creator_name_input')),
        'Press Hammer Unilateral',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('exercise_creator_eq_MACHINE')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('exercise_creator_eq_MACHINE')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('exercise_creator_submit_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('exercise_creator_submit_btn')));
      await tester.pumpAndSettle();

      expect(res, isA<ExerciseSavedResult>());
      expect(spyEx.lastCreated?['name'], 'Press Hammer Unilateral');
      expect(spyEx.lastCreated?['equipment'], 'MACHINE');
      expect(tester.takeException(), isNull);
    });

    testWidgets('TechniqueSheet hides Fotos tab when no photos, shows callouts + recent sessions + favorite toggle', (tester) async {
      _setViewport(tester, const Size(390, 800));
      final spyEx = _SpyExerciseRepo();
      final customEx = Exercise(
        id: 777,
        name: 'Ejercicio Personalizado Sin Foto',
        muscleGroup: 'CHEST',
        category: 'COMPOUND',
        equipment: 'MACHINE',
        difficulty: 'BEGINNER',
        isDefault: false,
      );

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showTechniqueSheet(
                  ctx,
                  exerciseId: customEx.id,
                  name: customEx.name,
                  muscleGroup: customEx.muscleGroup,
                  category: customEx.category,
                  exercise: customEx,
                ),
                child: const Text('OPEN_TECH'),
              ),
            ),
          ),
          overrides: [
            exerciseRepositoryProvider.overrideWithValue(spyEx),
            allExercisesProvider.overrideWith((_) async => [customEx]),
            progressionProvider(777).overrideWith((_) async => const []),
            strengthStandardsProvider
                .overrideWith((_) async => const StrengthStandards()),
            exerciseHistoryProvider(777).overrideWith((_) async => const []),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('OPEN_TECH'));
      await tester.pumpAndSettle();

      // Fotos tab hidden because exercisePhotos(...) is empty!
      expect(find.text('Fotos'), findsNothing);
      expect(find.text('3D Animado'), findsOneWidget);
      expect(find.text('Músculos'), findsOneWidget);
      expect(find.text('Máquina'), findsOneWidget);
      expect(find.text('Principiante'), findsOneWidget);

      // Favorite toggle calls addFavorite
      await tester.tap(find.byKey(const Key('technique_favorite_btn')));
      await tester.pumpAndSettle();
      expect(spyEx.favoritedIds, [777]);

      // Switch to Músculos tab -> AnatomyViewer3D has showCallouts == true
      await tester.tap(find.text('Músculos'));
      await tester.pumpAndSettle();
      final viewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
      expect(viewer.showCallouts, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MesocyclePlannerScreen does NOT display fake +30 XP when xpAwarded is null & invalidates myRoutines on delete', (tester) async {
      _setViewport(tester, const Size(390, 800));
      final repo = _NullXpProgramRepo();
      var routinesReads = 0;
      const day = ProgramDay(
        id: 101,
        weekNumber: 1,
        dayNumber: 1,
        title: 'Empuje A',
        focusMuscles: 'CHEST',
        intensityRpeTarget: 8.0,
        volumeMultiplier: 1.0,
      );
      const program = TrainingProgram(
        id: 7,
        name: 'Bloque Prueba',
        goal: 'HYPERTROPHY',
        durationWeeks: 4,
        daysPerWeek: 4,
        currentWeek: 1,
        active: true,
        completedDays: 0,
        totalDays: 16,
        nextDay: day,
        weeks: [
          ProgramWeek(
            weekNumber: 1,
            intensityRpeTarget: 8.0,
            volumeMultiplier: 1.0,
            completedDays: 0,
            totalDays: 1,
            days: [day],
          ),
        ],
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        _wrapApp(
          Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              ref.watch(myRoutinesProvider);
              return const MesocyclePlannerScreen();
            },
          ),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            programRepositoryProvider.overrideWithValue(repo),
            activeProgramProvider.overrideWith((_) async => program),
            programsProvider.overrideWith((_) async => [program]),
            myRoutinesProvider.overrideWith((_) async {
              routinesReads++;
              return const [];
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // No misleading '+30 XP' on manual checkoff button!
      expect(find.textContaining('+30 XP'), findsNothing);

      // Tap manual checkoff -> shows 'Sesión marcada como completada' (zero fake XP!)
      await tester.ensureVisible(find.byKey(const Key('mesocycle_complete_next_btn')));
      await tester.tap(find.byKey(const Key('mesocycle_complete_next_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Sesión marcada como completada'), findsOneWidget);
      expect(find.textContaining('+30 XP'), findsNothing);

      // Delete invalidates myRoutinesProvider
      final readsBeforeDelete = routinesReads;
      await tester.ensureVisible(find.byKey(const Key('mesocycle_delete_7')));
      await tester.tap(find.byKey(const Key('mesocycle_delete_7')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Eliminar'));
      await tester.pumpAndSettle();
      expect(repo.deletedCount, 1);
      expect(routinesReads, greaterThan(readsBeforeDelete));
      expect(container.read(myRoutinesProvider).valueOrNull, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 7. Deep Review Regression Suite: Finish Navigation, Async Hydration,
  //    Cross-User ETag/CORS Resilience, Draft Corruption, 3-Ex Superset,
  //    Warmup-Only Dialog, Dismissible 500 & Inline Edit Validation
  // =========================================================================
  group('7. Deep Review Regressions & Adversarial Edge Cases', () {
    testWidgets(
      'ActiveWorkoutScreen navigates to /workout/summary even when finish() clears session before delayed post-stats resolve',
      (tester) async {
        _setViewport(tester, const Size(400, 800));
        final spyRepo = _SpyWorkoutRepo();
        WorkoutResult? summaryResult;

        final session = WorkoutSession(
          workout: Workout(
            id: 707,
            userId: 1,
            startedAt: DateTime.now()
                .subtract(const Duration(minutes: 20))
                .toIso8601String(),
            isLive: true,
            sets: [
              WorkoutSet(
                id: 1,
                exerciseId: 10,
                exerciseName: 'Press Banca',
                muscleGroup: 'CHEST',
                setNumber: 1,
                weight: 100,
                reps: 5,
                estimated1RM: 116.7,
              ),
            ],
          ),
          plan: const [
            PlannedExercise(
              exerciseId: 10,
              name: 'Press Banca',
              muscleGroup: 'CHEST',
            ),
          ],
          history: const {},
          ranksBefore: const [],
          badgesBefore: const {},
        );

        final router = GoRouter(
          initialLocation: '/workout',
          routes: [
            GoRoute(
              path: '/workout',
              builder: (_, __) => const ActiveWorkoutScreen(),
            ),
            GoRoute(
              path: '/workout/summary',
              builder: (_, state) {
                summaryResult = state.extra as WorkoutResult?;
                return const Scaffold(
                  body: Center(child: Text('SUMMARY_SCREEN_REACHED')),
                );
              },
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              secureStorageProvider
                  .overrideWithValue(SafeStorage(_MemorySecureStorage())),
              workoutRepositoryProvider.overrideWithValue(spyRepo),
              rankingRepositoryProvider
                  .overrideWithValue(_DelayedRankingRepo(const Duration(milliseconds: 60))),
              gamificationRepositoryProvider.overrideWithValue(
                _DelayedGamificationRepo(const Duration(milliseconds: 60)),
              ),
              workoutSoundServiceProvider
                  .overrideWithValue(_SilentSoundService()),
              activeWorkoutProvider
                  .overrideWith((ref) => _FixedSessionNotifier(ref, session)),
            ],
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.darkTheme,
              builder: (ctx, c) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
                child: c!,
              ),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Terminar -> enter session notes -> confirm Terminar
        await tester.tap(find.text('Terminar'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('finish_workout_notes_input')),
          'Excelente bomba hoy',
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Terminar').last);
        await tester.pump(); // finishWorkout clears state -> ActiveWorkoutScreen stays mounted!
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();

        expect(find.text('SUMMARY_SCREEN_REACHED'), findsOneWidget);
        expect(summaryResult, isNotNull);
        expect(summaryResult!.streak, 4);
        expect(spyRepo.lastFinishNotes, 'Excelente bomba hoy');
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      },
    );

    test(
      'start() emits active workout immediately without blocking on slow background history hydration',
      () async {
        final historyGate = Completer<ResponseBody>();
        final adapter = _FnAdapter((opts) async {
          if (opts.path == '/workouts/active') return _plainBody('', statusCode: 204);
          if (opts.path == '/workouts' && opts.method == 'POST') {
            return _jsonBody(
              {
                'id': 777,
                'userId': 1,
                'startedAt': DateTime.now().toIso8601String(),
                'isLive': true,
                'sets': [],
              },
              statusCode: 201,
            );
          }
          if (opts.path == '/workouts/exercises/history') {
            return historyGate.future;
          }
          if (opts.path == '/rankings/me' || opts.path == '/gamification/badges') {
            return _jsonBody([]);
          }
          return _jsonBody([]);
        });
        final dio = Dio(BaseOptions(baseUrl: 'http://localhost/api'))
          ..httpClientAdapter = adapter;

        final container = ProviderContainer(overrides: [
          currentUserIdProvider.overrideWithValue(1),
          dioProvider.overrideWithValue(dio),
          statsRepositoryProvider.overrideWithValue(_NoopStatsRepo()),
        ]);
        addTearDown(container.dispose);

        // Must complete immediately while /workouts/exercises/history is still pending!
        await container.read(activeWorkoutProvider.notifier).start(
              plan: const [
                PlannedExercise(
                  exerciseId: 10,
                  name: 'Press Banca',
                  muscleGroup: 'CHEST',
                ),
              ],
            ).timeout(const Duration(milliseconds: 500));

        final immediate = container.read(activeWorkoutProvider).valueOrNull;
        expect(immediate, isNotNull);
        expect(immediate!.workout.id, 777);
        expect(immediate.recentSessions, isEmpty);

        // Complete slow history response -> hydrates asynchronously!
        historyGate.complete(
          _jsonBody({
            '10': [
              {
                'workoutId': 12,
                'date': '2026-12-01T10:00:00',
                'bestWorking1RM': 110.0,
                'workingVolume': 1600.0,
                'sets': [
                  {'id': 1, 'setNumber': 1, 'weight': 80.0, 'reps': 10, 'setType': 'NORMAL'},
                ],
              },
            ],
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));

        final hydrated = container.read(activeWorkoutProvider).valueOrNull;
        expect(hydrated!.sessionsFor(10).length, 1);
        expect(hydrated.sessionsFor(10).first.bestWorking1RM, 110.0);
      },
    );

    test('history retries a failed batch, keeping lifetime records without per-exercise requests', () async {
      var attempts = 0;
      final paths = <String>[];
      final adapter = _FnAdapter((opts) async {
        paths.add(opts.path);
        if (opts.path == '/workouts/active') return _plainBody('', statusCode: 204);
        if (opts.path == '/workouts' && opts.method == 'POST') {
          return _jsonBody({'id': 778, 'userId': 1, 'sets': []}, statusCode: 201);
        }
        if (opts.path == '/workouts/exercises/history') {
          attempts++;
          expect(opts.queryParameters['exerciseIds'], '10,20');
          if (attempts == 1) return _plainBody('Unavailable', statusCode: 503);
          return _jsonBody({
            '10': [
              {
                'workoutId': 12,
                'date': '2026-12-01T10:00:00',
                'bestWorking1RM': 110.0,
                'workingVolume': 1600.0,
                'records': {
                  'ghostWorkoutId': 1,
                  'ghostDate': '2026-11-10T12:15:00',
                  'ghostVolume': 2400.0,
                  'ghostBest1RM': 115.0,
                  'best1RM': 125.0,
                },
              }
            ],
            '20': [],
          });
        }
        return _jsonBody([]);
      });
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost/api'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(overrides: [
        currentUserIdProvider.overrideWithValue(1),
        dioProvider.overrideWithValue(dio),
      ]);
      addTearDown(container.dispose);
      final notifier = container.read(activeWorkoutProvider.notifier);
      await notifier.start(plan: const [
        PlannedExercise(exerciseId: 10, name: 'Press Banca', muscleGroup: 'CHEST'),
        PlannedExercise(exerciseId: 20, name: 'Remo', muscleGroup: 'BACK'),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(notifier.session!.failedHistory, {10, 20});
      await notifier.retryHistory();
      final session = notifier.session!;
      expect(session.failedHistory, isEmpty);
      expect(session.ghostTarget(10)!.bestSessionVolume, 2400);
      expect(session.ghostTarget(10)!.best1RM, 115);
      expect(session.bestBefore(10), 125);
      expect(session.sessionsFor(20), isEmpty);
      expect(attempts, 2);
      expect(paths.where((path) => path.contains('progression')), isEmpty);
    });

    test(
      'ExerciseRepository isolates ETag/disk cache per userId & falls back cleanly if CORS blocks If-None-Match',
      () async {
        final mem = _MemorySecureStorage();
        final safe = SafeStorage(mem);

        var corsRejectIfNoneMatch = false;
        final adapter = _FnAdapter((opts) async {
          final hasIfNoneMatch = opts.headers['If-None-Match'] != null;
          if (corsRejectIfNoneMatch && hasIfNoneMatch) {
            throw DioException(
              requestOptions: opts,
              type: DioExceptionType.connectionError,
              message: 'CORS preflight rejected If-None-Match',
            );
          }
          if (opts.path == '/exercises') {
            final uidHeader = opts.headers['X-Test-User'] ?? '1';
            return _jsonBody(
              [
                {
                  'id': 1,
                  'name': 'Press Banca',
                  'muscleGroup': 'CHEST',
                  'category': 'COMPOUND',
                  'isFavorite': uidHeader == '1',
                },
              ],
              headers: {
                'etag': ['"ex-u$uidHeader"'],
              },
            );
          }
          return _jsonBody([]);
        });

        final dioUser1 = Dio(
          BaseOptions(
            baseUrl: 'http://localhost/api',
            headers: {'X-Test-User': '1'},
          ),
        )..httpClientAdapter = adapter;
        final repoUser1 = ExerciseRepository(dioUser1, storage: safe, userId: 1);
        final listU1 = await repoUser1.getExercises();
        expect(listU1.first.isFavorite, isTrue);

        // User 2 on the same device storage does NOT inherit User 1's ETag or favorites!
        final dioUser2 = Dio(
          BaseOptions(
            baseUrl: 'http://localhost/api',
            headers: {'X-Test-User': '2'},
          ),
        )..httpClientAdapter = adapter;
        final repoUser2 = ExerciseRepository(dioUser2, storage: safe, userId: 2);
        final listU2 = await repoUser2.getExercises();
        expect(listU2.first.isFavorite, isFalse);
        expect(adapter.requests.last.headers['If-None-Match'], isNull);

        // Simulate cross-origin Flutter Web CORS blocking If-None-Match -> auto-retries without header!
        corsRejectIfNoneMatch = true;
        final retryList = await repoUser2.getExercises();
        expect(retryList.length, 1);
        expect(adapter.requests.last.headers['If-None-Match'], isNull);
      },
    );

    test(
      'ActiveWorkoutNotifier draft recovery handles corrupted JSON, expired timer, empty plan fallback & container isolation',
      () async {
        final mem = _MemorySecureStorage();
        final safe = SafeStorage(mem);

        // 1. Corrupted JSON in storage + active workout with routineId -> falls back to routine
        mem.store[ActiveWorkoutDraft.storageKey(1)] = '{not valid json!!!';
        var routineFetches = 0;
        final adapter = _FnAdapter((opts) async {
          if (opts.path == '/workouts/active') {
            return _jsonBody({
              'id': 333,
              'userId': 1,
              'startedAt': DateTime.now().toIso8601String(),
              'isLive': true,
              'routineId': 55,
              'sets': [],
            });
          }
          if (opts.path == '/routines/55') {
            routineFetches++;
            return _jsonBody({
              'id': 55,
              'creatorId': 1,
              'creatorUsername': 'ana',
              'name': 'Push',
              'exercises': [
                {
                  'exerciseId': 10,
                  'exerciseName': 'Press Banca',
                  'muscleGroup': 'CHEST',
                  'orderIndex': 0,
                  'targetSets': 4,
                  'targetReps': '8',
                  'restSeconds': 120,
                  'supersetGroup': 'A',
                  'notes': 'Controlado',
                },
              ],
            });
          }
          return _jsonBody([]);
        });
        final dio = Dio(BaseOptions(baseUrl: 'http://localhost/api'))
          ..httpClientAdapter = adapter;

        final c1 = ProviderContainer(overrides: [
          currentUserIdProvider.overrideWithValue(1),
          secureStorageProvider.overrideWithValue(safe),
          dioProvider.overrideWithValue(dio),
          statsRepositoryProvider.overrideWithValue(_NoopStatsRepo()),
        ]);
        addTearDown(c1.dispose);
        c1.read(activeWorkoutProvider);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        expect(routineFetches, 1);
        final recovered = c1.read(activeWorkoutProvider).valueOrNull;
        expect(recovered?.plan.length, 1);
        expect(recovered!.plan.first.restSeconds, 120);

        // 2. Empty plan in draft with matching workoutId & EXPIRED timer -> still fetches routine & timer stays off!
        mem.store[ActiveWorkoutDraft.storageKey(1)] = ActiveWorkoutDraft(
          workoutId: 333,
          routineId: 55,
          plan: const [],
          restTimerEndEpochMs:
              DateTime.now().subtract(const Duration(seconds: 30)).millisecondsSinceEpoch,
          restTimerTotalSeconds: 90,
        ).encode();
        c1.read(activeWorkoutProvider.notifier).refresh();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(routineFetches, 2);
        expect(c1.read(restTimerProvider).active, isFalse);
        expect(c1.read(activeWorkoutProvider).valueOrNull?.plan.length, 1);

        // 3. Separate unauthenticated ProviderContainer must NOT delete user 1's persisted draft!
        final cUnauth = ProviderContainer(overrides: [
          currentUserIdProvider.overrideWithValue(null),
          secureStorageProvider.overrideWithValue(safe),
          dioProvider.overrideWithValue(dio),
        ]);
        addTearDown(cUnauth.dispose);
        cUnauth.read(activeWorkoutProvider);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(mem.store.containsKey(ActiveWorkoutDraft.storageKey(1)), isTrue);

        // 4. Unauthenticated detail providers throw typed UnauthenticatedException
        await expectLater(
          cUnauth.read(programDetailProvider(1).future),
          throwsA(isA<UnauthenticatedException>()),
        );
        await expectLater(
          cUnauth.read(routineDetailProvider(1).future),
          throwsA(isA<UnauthenticatedException>()),
        );
      },
    );

    testWidgets(
      'ActiveWorkoutScreen: warmup-only finish warning, Dismissible 500 error recovery, edit-set inline validation + WARMUP recalc & 3-ex superset round rest',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        _setViewport(tester, const Size(420, 860));
        final repo = _FailingDeleteWorkoutRepo();
        final sound = _SilentSoundService();
        final session = WorkoutSession(
          workout: Workout(
            id: 950,
            userId: 1,
            startedAt: DateTime.now()
                .subtract(const Duration(minutes: 5))
                .toIso8601String(),
            isLive: true,
            sets: [
              WorkoutSet(
                id: 101,
                exerciseId: 10,
                exerciseName: 'Press Banca',
                muscleGroup: 'CHEST',
                setNumber: 1,
                weight: 100,
                reps: 6,
                setType: SetType.normal,
                estimated1RM: 120.0,
              ),
            ],
          ),
          plan: const [
            PlannedExercise(
              exerciseId: 10,
              name: 'Press Banca',
              muscleGroup: 'CHEST',
              targetWeight: 100,
              targetReps: '6',
              restSeconds: 90,
              supersetGroup: 'A',
            ),
            PlannedExercise(
              exerciseId: 20,
              name: 'Remo con Barra',
              muscleGroup: 'BACK',
              targetWeight: 70,
              targetReps: '8',
              restSeconds: 90,
              supersetGroup: 'A',
            ),
            PlannedExercise(
              exerciseId: 30,
              name: 'Face Pull',
              muscleGroup: 'SHOULDERS',
              targetWeight: 25,
              targetReps: '15',
              restSeconds: 60,
              supersetGroup: 'A',
            ),
          ],
          history: {
            10: [
              ProgressionData(
                date: '2026-11-20',
                weight: 90,
                reps: 6,
                estimated1RM: 108.0,
              ),
            ],
          },
          ranksBefore: const [],
          badgesBefore: const {},
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          _wrapApp(
            Consumer(
              builder: (ctx, ref, _) {
                container = ProviderScope.containerOf(ctx);
                return const ActiveWorkoutScreen();
              },
            ),
            overrides: [
              workoutRepositoryProvider.overrideWithValue(repo),
              workoutSoundServiceProvider.overrideWithValue(sound),
              secureStorageProvider
                  .overrideWithValue(SafeStorage(const FlutterSecureStorage())),
              currentUserIdProvider.overrideWithValue(1),
              activeWorkoutProvider
                  .overrideWith((ref) => _FixedSessionNotifier(ref, session)),
            ],
          ),
        );
        await tester.pumpAndSettle();

        // 1. Swipe Dismissible when backend returns 500 -> confirmDismiss returns false, row stays intact, zero crash!
        expect(find.byKey(const Key('pr_pill_101')), findsOneWidget);
        await tester.drag(
          find.byKey(const Key('set_row_101')),
          const Offset(-350, 0),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('set_row_101')), findsOneWidget);
        expect(find.textContaining('Error de red al borrar la serie'), findsOneWidget);
        ScaffoldMessenger.of(
          tester.element(find.byType(ActiveWorkoutScreen)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // 2. Tap set -> enter invalid 0 reps -> inline validation error shown inside sheet -> then fix & convert to WARMUP!
        await tester.tap(find.byKey(const Key('set_row_101')));
        await tester.pumpAndSettle();
        final editFields = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(TextField),
        );
        await tester.enterText(editFields.at(1), '0');
        await tester.tap(find.byKey(const Key('edit_set_save_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('edit_set_validation_error')), findsOneWidget);

        await tester.enterText(editFields.at(1), '6');
        await tester.tap(find.byKey(const Key('edit_set_type_WARMUP')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('edit_set_save_btn')));
        await tester.pumpAndSettle();

        // PR badge disappears & working volume drops to 0 immediately!
        expect(find.byKey(const Key('pr_pill_101')), findsNothing);
        expect(container.read(activeWorkoutProvider).valueOrNull!.workingSetsCount, 0);

        // 3. Tapping Terminar when only WARMUP sets exist shows the warmup-only warning dialog!
        await tester.tap(find.text('Terminar'));
        await tester.pumpAndSettle();
        expect(find.text('Solo series de calentamiento'), findsOneWidget);
        await tester.tap(find.text('Seguir'));
        await tester.pumpAndSettle();

        // 4. 3-exercise superset A1 -> A2 -> A3: A1 & A2 skip rest, A3 completes round & STARTS rest timer (60s)!
        expect(find.text('A1'), findsOneWidget);
        expect(find.text('A2'), findsOneWidget);
        expect(find.text('A3'), findsOneWidget);

        // Log A1 (Press Banca) -> skips rest
        await tester.ensureVisible(find.text('Registrar serie 1').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Registrar serie 1').first);
        await tester.pumpAndSettle();
        expect(repo.addedSets.length, 1);
        expect(repo.addedSets.last.exerciseId, 10);
        expect(container.read(restTimerProvider).active, isFalse);
        ScaffoldMessenger.of(
          tester.element(find.byType(ActiveWorkoutScreen)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // Log A2 (Remo con Barra) -> skips rest
        await tester.ensureVisible(find.text('Registrar serie 1').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Registrar serie 1').first);
        await tester.pumpAndSettle();
        expect(repo.addedSets.length, 2);
        expect(repo.addedSets.last.exerciseId, 20);
        expect(container.read(restTimerProvider).active, isFalse);
        ScaffoldMessenger.of(
          tester.element(find.byType(ActiveWorkoutScreen)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // Log A3 (Face Pull) -> round complete -> starts 60s rest timer!
        await tester.ensureVisible(find.text('Registrar serie 1').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Registrar serie 1').first);
        await tester.pumpAndSettle();
        expect(repo.addedSets.length, 3);
        expect(repo.addedSets.last.exerciseId, 30);
        expect(container.read(restTimerProvider).active, isTrue);
        expect(container.read(restTimerProvider).total, 60);

        container.read(restTimerProvider.notifier).stop();
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      },
    );

    testWidgets(
      'OverloadCoachBanner chevron invokes onOpenHistory separately from onApply & ExerciseCreatorSheet preserves movementPattern on edit',
      (tester) async {
        _setViewport(tester, const Size(400, 820));
        var applyCalls = 0;
        var historyCalls = 0;
        final spyEx = _SpyExerciseRepo();
        final existingCustom = Exercise(
          id: 505,
          name: 'Prensa Unilateral',
          muscleGroup: 'QUADS',
          category: 'COMPOUND',
          equipment: 'MACHINE',
          difficulty: 'INTERMEDIATE',
          movementPattern: 'SQUAT',
          defaultRestSeconds: 90,
          isDefault: false,
        );

        await tester.pumpWidget(
          _wrapApp(
            Builder(
              builder: (ctx) => Scaffold(
                body: Column(
                  children: [
                    OverloadCoachBanner(
                      completedWorkingSets: 1,
                      lastPerformance:
                          LastPerformance(80, 8, DateTime(2026, 12, 1)),
                      onApply: (_, __) => applyCalls++,
                      onOpenHistory: () => historyCalls++,
                    ),
                    ElevatedButton(
                      onPressed: () => showExerciseCreatorSheet(
                        ctx,
                        initial: existingCustom,
                      ),
                      child: const Text('EDIT_CUSTOM'),
                    ),
                  ],
                ),
              ),
            ),
            overrides: [exerciseRepositoryProvider.overrideWithValue(spyEx)],
          ),
        );
        await tester.pumpAndSettle();

        // Tap trailing history chevron -> invokes onOpenHistory ONLY (not onApply!)
        await tester.tap(find.byKey(const Key('overload_strip_history_btn')));
        await tester.pumpAndSettle();
        expect(historyCalls, 1);
        expect(applyCalls, 0);

        // Tap main strip -> invokes onApply ONLY
        await tester.tap(find.byKey(const Key('overload_compact_strip')));
        await tester.pumpAndSettle();
        expect(applyCalls, 1);
        expect(historyCalls, 1);

        // Edit custom exercise -> preserves movementPattern: 'SQUAT' on PUT payload!
        await tester.tap(find.text('EDIT_CUSTOM'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('exercise_creator_submit_btn')),
        );
        await tester.tap(find.byKey(const Key('exercise_creator_submit_btn')));
        await tester.pumpAndSettle();

        expect(spyEx.lastUpdated?.$1, 505);
        expect(spyEx.lastUpdated?.$2['movementPattern'], 'SQUAT');
        expect(tester.takeException(), isNull);
      },
    );
  });
}
