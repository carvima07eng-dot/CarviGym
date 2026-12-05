import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';

import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/anatomy3d/anatomy_viewer_3d.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/workout_repository.dart';
import 'package:carvigym/screens/club/gym_wallboard_screen.dart';
import 'package:carvigym/screens/onboarding/welcome_screen.dart';
import 'package:carvigym/screens/workout/active_workout_screen.dart';
import 'package:carvigym/screens/workout/workout_history_screen.dart';
import 'package:carvigym/services/websocket_service.dart';
import 'package:carvigym/services/workout_sound_service.dart';
import 'package:carvigym/widgets/body_map.dart';
import 'package:carvigym/widgets/charts/workout_heatmap.dart';
import 'package:carvigym/widgets/workout/warmup_calculator_sheet.dart';

class _SpySoundService extends WorkoutSoundService {
  bool _localEnabled;
  int restFinishedCalls = 0;

  _SpySoundService({bool initiallyEnabled = true})
      : _localEnabled = initiallyEnabled;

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
  Future<void> playRestFinished() async {
    if (_localEnabled) restFinishedCalls++;
  }
}

class _FixedSessionNotifier extends ActiveWorkoutNotifier {
  _FixedSessionNotifier(super.ref, WorkoutSession session) : super(loggedIn: false) {
    state = AsyncValue.data(session);
  }
}

class _FakeHistoryRepository extends WorkoutRepository {
  final List<WorkoutSummary> items;
  _FakeHistoryRepository(this.items) : super(Dio());

  @override
  Future<PagedResponse<WorkoutSummary>> getHistory({int page = 0, int size = 20}) async =>
      PagedResponse<WorkoutSummary>(
        content: page == 0 ? items : const [],
        page: page,
        size: size,
        totalElements: items.length,
        totalPages: 1,
        last: true,
      );
}

class _TestWsHarness {
  _FakeWebSocketService? _service;

  WebSocketService attach(Ref ref) {
    _service = _FakeWebSocketService(ref);
    ref.onDispose(_service!.dispose);
    return _service!;
  }

  void setState(WebSocketConnectionState next) => _service?.pushState(next);
  void emit(String destination, String body) => _service?.emitFrame(destination, body);
}

class _FakeWebSocketService extends WebSocketService {
  final Map<String, List<TopicMessageCallback>> _callbacks = {};
  final StreamController<WebSocketConnectionState> _fakeState =
      StreamController<WebSocketConnectionState>.broadcast();
  final StreamController<void> _fakeReconnect = StreamController<void>.broadcast();
  WebSocketConnectionState _current = WebSocketConnectionState.disconnected;

  _FakeWebSocketService(super.ref) : super(isTestEnv: true);

  @override
  WebSocketConnectionState get state => _current;

  @override
  Stream<WebSocketConnectionState> get stateStream => _fakeState.stream;

  @override
  Stream<void> get onReconnect => _fakeReconnect.stream;

  @override
  VoidCallback subscribe(
    String destination,
    TopicMessageCallback callback, {
    Map<String, String>? headers,
  }) {
    _callbacks.putIfAbsent(destination, () => []).add(callback);
    return () => _callbacks[destination]?.remove(callback);
  }

  void pushState(WebSocketConnectionState next) {
    _current = next;
    if (!_fakeState.isClosed) _fakeState.add(next);
  }

  void emitFrame(String destination, String body) {
    final list = _callbacks[destination];
    if (list == null) return;
    final frame = StompFrame(command: 'MESSAGE', headers: const {}, body: body);
    for (final cb in List<TopicMessageCallback>.from(list)) {
      cb(frame);
    }
  }

  @override
  void dispose() {
    _callbacks.clear();
    if (!_fakeState.isClosed) _fakeState.close();
    if (!_fakeReconnect.isClosed) _fakeReconnect.close();
    super.dispose();
  }
}

TrainingHeatmap _sampleHeatmap() => const TrainingHeatmap(
      weeks: 16,
      startDate: '2026-08-17',
      endDate: '2026-12-04',
      totalWorkouts: 24,
      totalVolumeKg: 98400,
      activeDays: 22,
      longestStreakInWindow: 7,
      bestDayVolumeKg: 8200,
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

WallboardData _wallboardSnapshot({
  required int liveOccupancy,
  required int occupancyPercent,
  required double bossCurrentHp,
  required double bossHpPercent,
  bool bossDefeated = false,
}) =>
    WallboardData(
      organizationId: 2,
      name: 'Titan Arena',
      tagline: 'Fuerza · Comunidad · IA',
      brandColor: '#7C5CFF',
      secondaryColor: '#00D9FF',
      joinQrPayload: 'CGJOIN:GYM-TITAN',
      liveOccupancy: liveOccupancy,
      maxCapacity: 80,
      occupancyPercent: occupancyPercent,
      checkInsToday: 42,
      bossFight: BossWallboardData(
        bossId: 44,
        name: 'Coloso de Acero',
        title: 'Jefe Semanal',
        theme: 'FIRE',
        currentHp: bossCurrentHp,
        maxHp: 50000,
        hpPercent: bossHpPercent,
        defeated: bossDefeated,
        clubTotalDamage: 50000 - bossCurrentHp,
      ),
    );

Future<void> _pumpViewport(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(360, 640),
  double textScale = 1.25,
  bool disableAnimations = false,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = Size(size.width * 2, size.height * 2);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.darkTheme,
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
  await tester.pump(const Duration(milliseconds: 250));
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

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

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
    Intl.defaultLocale = 'es_ES';
    await initializeDateFormatting('es_ES');
  });

  group('1. WarmupCalculatorSheet: zero overflow for 0 kg x 12 & extreme loads', () {
    testWidgets('renders 0 kg x 12 bodyweight steps at 360x640 @ 1.25x with zero overflow',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      await _pumpViewport(
        tester,
        const Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: WarmupCalculatorSheet(
              initialWeightKg: 0.0,
              workingReps: 12,
              initialBarWeightKg: 0.0,
              exerciseName: 'Dominadas pronas',
            ),
          ),
        ),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
      );

      expect(find.text('Activación articular'), findsOneWidget);
      expect(find.text('Técnica controlada'), findsOneWidget);
      expect(find.text('Corporal × 12'), findsOneWidget);
      expect(find.text('Corporal × 7'), findsOneWidget);
      expect(errors, isEmpty, reason: 'Expected zero RenderFlex overflow errors');
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('renders heavy 597.5 kg x 30 steps at 360x640 @ 1.5x with zero overflow',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      await _pumpViewport(
        tester,
        const Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: WarmupCalculatorSheet(
              initialWeightKg: 597.5,
              workingReps: 30,
              initialBarWeightKg: 20.0,
              exerciseName: 'Prensa inclinada pesada',
            ),
          ),
        ),
        size: const Size(360, 640),
        textScale: 1.5,
        disableAnimations: true,
      );

      expect(find.text('597.5×30'), findsOneWidget);
      expect(find.text('Barra vacía'), findsOneWidget);
      expect(errors, isEmpty, reason: 'Expected zero RenderFlex overflow errors');
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('renders inside real showModalBottomSheet with 0 kg x 30, 1.5x scale & keyboard viewInsets without overflow',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      tester.view.physicalSize = const Size(360 * 2, 640 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (context, widget) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.5),
                viewInsets: const EdgeInsets.only(bottom: 240),
                disableAnimations: true,
              ),
              child: widget!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () => showWarmupCalculatorSheet(
                      ctx,
                      initialWeightKg: 0.0,
                      workingReps: 30,
                      initialBarWeightKg: 0.0,
                      exerciseName: 'Fondos en paralelas corporales',
                    ),
                    child: const Text('Abrir calentamiento'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Abrir calentamiento'));
      await tester.pumpAndSettle();

      expect(find.byType(WarmupCalculatorSheet), findsOneWidget);
      expect(find.text('Corporal × 12'), findsOneWidget);
      expect(find.text('Corporal × 8'), findsOneWidget);
      expect(errors, isEmpty, reason: 'Expected zero overflow inside modal bottom sheet with keyboard open');
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('renders 0 kg x 12 at ultra-narrow 320x568 @ 1.5x with zero overflow',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      await _pumpViewport(
        tester,
        const Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: WarmupCalculatorSheet(
              initialWeightKg: 0.0,
              workingReps: 12,
              initialBarWeightKg: 0.0,
              exerciseName: 'Dominadas pronas estrictas',
            ),
          ),
        ),
        size: const Size(320, 568),
        textScale: 1.5,
        disableAnimations: true,
      );

      expect(find.text('Corporal × 12'), findsOneWidget);
      expect(errors, isEmpty, reason: 'Expected zero RenderFlex overflow at 320px @ 1.5x');
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('2. RestTimerNotifier: mute suppression & no double-trigger with ActiveWorkoutScreen', () {
    test('stays completely silent (zero audio/haptics) when workoutSoundsEnabledProvider is muted',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final platformCalls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        platformCalls.add(call.method);
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final spySound = _SpySoundService(initiallyEnabled: true);
      final container = ProviderContainer(
        overrides: [
          workoutSoundServiceProvider.overrideWithValue(spySound),
        ],
      );
      addTearDown(container.dispose);

      // Mute workout sounds
      await container.read(workoutSoundsEnabledProvider.notifier).setEnabled(false);
      expect(container.read(workoutSoundsEnabledProvider), isFalse);

      container.read(restTimerProvider.notifier).start(1);
      expect(container.read(restTimerProvider).active, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 1600));
      expect(container.read(restTimerProvider).active, isFalse);
      expect(spySound.restFinishedCalls, 0);
      expect(
        platformCalls.where((m) => m.contains('Haptic') || m.contains('SystemSound')),
        isEmpty,
      );
    });

    test('routes rest completion through WorkoutSoundService once when unmuted (background/Spotter)',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final spySound = _SpySoundService(initiallyEnabled: true);
      final container = ProviderContainer(
        overrides: [
          workoutSoundServiceProvider.overrideWithValue(spySound),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(workoutSoundsEnabledProvider), isTrue);
      container.read(restTimerProvider.notifier).start(1);
      await Future<void>.delayed(const Duration(milliseconds: 1600));

      expect(container.read(restTimerProvider).active, isFalse);
      expect(spySound.restFinishedCalls, 1);
    });

    test('zero-arg RestTimerNotifier() respects WorkoutSoundService.instance.enabled', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final platformCalls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        platformCalls.add(call.method);
        return null;
      });
      final previousEnabled = WorkoutSoundService.instance.enabled;
      await WorkoutSoundService.instance.setEnabled(false);
      addTearDown(() async {
        await WorkoutSoundService.instance.setEnabled(previousEnabled);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final timer = RestTimerNotifier();
      addTearDown(timer.dispose);
      timer.start(1);
      await Future<void>.delayed(const Duration(milliseconds: 1600));

      expect(timer.state.active, isFalse);
      expect(
        platformCalls.where((m) => m.contains('Haptic') || m.contains('SystemSound')),
        isEmpty,
      );
    });

    testWidgets('does not double-trigger alongside ActiveWorkoutScreen and stays silent when muted',
        (tester) async {
      final platformCalls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        platformCalls.add(call.method);
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final spySound = _SpySoundService(initiallyEnabled: true);
      final session = WorkoutSession(
        workout: Workout(
          id: 77,
          userId: 1,
          startedAt: DateTime.now().subtract(const Duration(minutes: 4)).toIso8601String(),
          isLive: true,
          totalVolume: 0,
          sets: const [],
        ),
        plan: const [
          PlannedExercise(
            exerciseId: 1,
            name: 'Press Banca',
            muscleGroup: 'CHEST',
            targetSets: 3,
            targetReps: '8',
            targetWeight: 80.0,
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
        disableAnimations: true,
        overrides: [
          workoutSoundServiceProvider.overrideWithValue(spySound),
          activeWorkoutProvider.overrideWith((ref) => _FixedSessionNotifier(ref, session)),
        ],
      );

      // 1. Unmuted: natural completion triggers playRestFinished() EXACTLY ONCE (zero double-trigger!)
      container.read(restTimerProvider.notifier).start(1);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(container.read(restTimerProvider).active, isFalse);
      expect(spySound.restFinishedCalls, 1);

      // 2. Muted via toolbar toggle: natural completion triggers ZERO audio & ZERO platform haptics
      await tester.tap(find.byKey(const Key('workout_sound_toggle_btn')));
      await tester.pump();
      expect(container.read(workoutSoundsEnabledProvider), isFalse);
      platformCalls.clear();

      container.read(restTimerProvider.notifier).start(1);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(container.read(restTimerProvider).active, isFalse);
      expect(spySound.restFinishedCalls, 1);
      expect(
        platformCalls.where((m) => m.contains('Haptic') || m.contains('SystemSound')),
        isEmpty,
      );

      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('does not double-trigger after restTimerProvider invalidation while ActiveWorkoutScreen remains mounted',
        (tester) async {
      final spySound = _SpySoundService(initiallyEnabled: true);
      final session = WorkoutSession(
        workout: Workout(
          id: 78,
          userId: 1,
          startedAt: DateTime.now().subtract(const Duration(minutes: 2)).toIso8601String(),
          isLive: true,
          totalVolume: 0,
          sets: const [],
        ),
        plan: const [
          PlannedExercise(
            exerciseId: 1,
            name: 'Press Banca',
            muscleGroup: 'CHEST',
            targetSets: 3,
            targetReps: '8',
            targetWeight: 80.0,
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
        disableAnimations: true,
        overrides: [
          workoutSoundServiceProvider.overrideWithValue(spySound),
          activeWorkoutProvider.overrideWith((ref) => _FixedSessionNotifier(ref, session)),
        ],
      );

      // Invalidate restTimerProvider while ActiveWorkoutScreen stays mounted (e.g. currentUserId refresh)
      container.invalidate(restTimerProvider);
      await tester.pump();
      await tester.pump();

      container.read(restTimerProvider.notifier).start(1);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
      await tester.pump(const Duration(milliseconds: 600));

      expect(container.read(restTimerProvider).active, isFalse);
      expect(
        spySound.restFinishedCalls,
        1,
        reason: 'Must not double-trigger playRestFinished() after restTimerProvider rebuild',
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('does not double-trigger when Spotter overlay is pushed atop mounted ActiveWorkoutScreen',
        (tester) async {
      final spySound = _SpySoundService(initiallyEnabled: true);
      final session = WorkoutSession(
        workout: Workout(
          id: 80,
          userId: 1,
          startedAt: DateTime.now().subtract(const Duration(minutes: 2)).toIso8601String(),
          isLive: true,
          totalVolume: 0,
          sets: const [],
        ),
        plan: const [
          PlannedExercise(
            exerciseId: 1,
            name: 'Press Militar',
            muscleGroup: 'SHOULDERS',
            targetSets: 3,
            targetReps: '8',
            targetWeight: 50.0,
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
        Stack(
          children: [
            Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const ActiveWorkoutScreen();
              },
            ),
            // Simulated pushed Spotter overlay watching restTimerProvider concurrently
            Consumer(
              builder: (_, ref, __) {
                final rest = ref.watch(restTimerProvider);
                return IgnorePointer(child: Text('Overlay:${rest.remaining}'));
              },
            ),
          ],
        ),
        disableAnimations: true,
        overrides: [
          workoutSoundServiceProvider.overrideWithValue(spySound),
          activeWorkoutProvider.overrideWith((ref) => _FixedSessionNotifier(ref, session)),
        ],
      );

      container.read(restTimerProvider.notifier).start(1);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
      await tester.pump(const Duration(milliseconds: 600));

      expect(container.read(restTimerProvider).active, isFalse);
      expect(spySound.restFinishedCalls, 1);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('plays once when ActiveWorkoutScreen is minimized to a single-watcher screen (Spotter) and stays silent when muted',
        (tester) async {
      final spySound = _SpySoundService(initiallyEnabled: true);
      final session = WorkoutSession(
        workout: Workout(
          id: 79,
          userId: 1,
          startedAt: DateTime.now().subtract(const Duration(minutes: 3)).toIso8601String(),
          isLive: true,
          totalVolume: 0,
          sets: const [],
        ),
        plan: const [
          PlannedExercise(
            exerciseId: 1,
            name: 'Sentadilla',
            muscleGroup: 'QUADRICEPS',
            targetSets: 3,
            targetReps: '5',
            targetWeight: 100.0,
            restSeconds: 1,
          ),
        ],
        history: const {},
        ranksBefore: const [],
        badgesBefore: const {},
      );

      final showActiveScreen = ValueNotifier<bool>(true);
      addTearDown(showActiveScreen.dispose);
      late ProviderContainer container;

      await _pumpViewport(
        tester,
        ValueListenableBuilder<bool>(
          valueListenable: showActiveScreen,
          builder: (context, activeVisible, _) => Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              if (activeVisible) {
                return const ActiveWorkoutScreen();
              }
              // Minimized: ActiveWorkoutScreen unmounted; Spotter-like single watcher mounted
              final rest = ref.watch(restTimerProvider);
              return Scaffold(
                body: Center(child: Text('Spotter rest: ${rest.remaining}')),
              );
            },
          ),
        ),
        disableAnimations: true,
        overrides: [
          workoutSoundServiceProvider.overrideWithValue(spySound),
          activeWorkoutProvider.overrideWith((ref) => _FixedSessionNotifier(ref, session)),
        ],
      );

      // Minimize ActiveWorkoutScreen -> single watcher mounted while activeWorkoutProvider still active
      showActiveScreen.value = false;
      await tester.pump();
      await tester.pump();
      expect(find.text('Spotter rest: 0'), findsOneWidget);

      // Unmuted: MUST play exactly once via RestTimerNotifier
      container.read(restTimerProvider.notifier).start(1);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(container.read(restTimerProvider).active, isFalse);
      expect(spySound.restFinishedCalls, 1);

      // Muted: MUST NOT play
      await container.read(workoutSoundsEnabledProvider.notifier).setEnabled(false);
      container.read(restTimerProvider.notifier).start(1);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(container.read(restTimerProvider).active, isFalse);
      expect(spySound.restFinishedCalls, 1);

      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('3. WorkoutHeatmapCard onSelectionCleared & WorkoutHistoryScreen chip sync', () {
    testWidgets('internal X icon and same-cell toggle fire onSelectionCleared without re-selecting',
        (tester) async {
      var selectedCalls = 0;
      var clearedCalls = 0;

      await _pumpViewport(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: WorkoutHeatmapCard(
              days: [
                HeatmapDayItem(
                  date: DateTime(2026, 12, 3),
                  workoutCount: 1,
                  volumeKg: 8200,
                  totalSets: 18,
                ),
              ],
              totalWorkouts: 1,
              activeDays: 1,
              longestStreak: 1,
              totalVolumeKg: 8200,
              endDate: DateTime(2026, 12, 4),
              onDaySelected: (_) => selectedCalls++,
              onSelectionCleared: () => clearedCalls++,
            ),
          ),
        ),
        disableAnimations: true,
      );

      final dec3 = find.byKey(const Key('heatmap_cell_2026-12-03'));
      await tester.ensureVisible(dec3);
      await tester.tap(dec3);
      await tester.pump();
      expect(selectedCalls, 1);
      expect(clearedCalls, 0);
      expect(find.byKey(const Key('heatmap_detail_pill')), findsOneWidget);

      // Tap internal X close icon inside detail pill
      final closeIcon = find.descendant(
        of: find.byKey(const Key('heatmap_detail_pill')),
        matching: find.byIcon(Icons.close_rounded),
      );
      await tester.tap(closeIcon);
      await tester.pump();
      expect(find.byKey(const Key('heatmap_detail_pill')), findsNothing);
      expect(clearedCalls, 1);
      expect(selectedCalls, 1);

      // Re-select same cell then toggle it off by tapping it again
      await tester.tap(dec3);
      await tester.pump();
      expect(selectedCalls, 2);
      expect(find.byKey(const Key('heatmap_detail_pill')), findsOneWidget);

      await tester.tap(dec3);
      await tester.pump();
      expect(find.byKey(const Key('heatmap_detail_pill')), findsNothing);
      expect(clearedCalls, 2);
      expect(selectedCalls, 2);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('WorkoutHistoryScreen clears date filter chip when heatmap pill X or toggle-off is tapped',
        (tester) async {
      final repo = _FakeHistoryRepository([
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
      ]);

      await _pumpViewport(
        tester,
        const WorkoutHistoryScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          workoutRepositoryProvider.overrideWithValue(repo),
          trainingHeatmapProvider.overrideWith((ref) async => _sampleHeatmap()),
        ],
      );

      expect(find.text('Torso Empuje Pro'), findsOneWidget);
      expect(find.text('Pierna Fuerza'), findsOneWidget);

      // Select 2026-12-03 -> filters list & shows both detail pill and filter chip
      final dec3 = find.byKey(const Key('heatmap_cell_2026-12-03'));
      await tester.ensureVisible(dec3);
      await tester.pump();
      await tester.tap(dec3);
      await tester.pump();

      expect(find.byKey(const Key('heatmap_detail_pill')), findsOneWidget);
      expect(find.byKey(const Key('history_date_filter_chip')), findsOneWidget);
      expect(find.text('Torso Empuje Pro'), findsOneWidget);
      expect(find.text('Pierna Fuerza'), findsNothing);

      // Tap internal X inside heatmap detail pill -> clears BOTH detail pill AND history filter chip!
      final internalClose = find.descendant(
        of: find.byKey(const Key('heatmap_detail_pill')),
        matching: find.byIcon(Icons.close_rounded),
      );
      await tester.tap(internalClose);
      await tester.pump();

      expect(find.byKey(const Key('heatmap_detail_pill')), findsNothing);
      expect(find.byKey(const Key('history_date_filter_chip')), findsNothing);
      expect(find.text('Torso Empuje Pro'), findsOneWidget);
      expect(find.text('Pierna Fuerza'), findsOneWidget);

      // Select again then tap same cell to toggle off -> clears BOTH detail pill AND filter chip!
      await tester.tap(dec3);
      await tester.pump();
      expect(find.byKey(const Key('history_date_filter_chip')), findsOneWidget);
      expect(find.text('Pierna Fuerza'), findsNothing);

      await tester.tap(dec3);
      await tester.pump();
      expect(find.byKey(const Key('heatmap_detail_pill')), findsNothing);
      expect(find.byKey(const Key('history_date_filter_chip')), findsNothing);
      expect(find.text('Pierna Fuerza'), findsOneWidget);

      // Switch directly from Dec 3 -> Dec 1 -> external chip delete -> immediately re-select Dec 1!
      final dec1 = find.byKey(const Key('heatmap_cell_2026-12-01'));
      await tester.tap(dec3);
      await tester.pump();
      expect(find.text('Torso Empuje Pro'), findsOneWidget);
      expect(find.text('Pierna Fuerza'), findsNothing);

      await tester.ensureVisible(dec1);
      await tester.pump();
      await tester.tap(dec1);
      await tester.pump();
      expect(find.byKey(const Key('history_date_filter_chip')), findsOneWidget);
      expect(find.text('Pierna Fuerza'), findsOneWidget);
      expect(find.text('Torso Empuje Pro'), findsNothing);

      // Dismiss via external filter chip X -> clears pill and allows re-tapping Dec 1 on first tap
      final chipDelete = find.descendant(
        of: find.byKey(const Key('history_date_filter_chip')),
        matching: find.byIcon(Icons.close_rounded),
      );
      await tester.tap(chipDelete);
      await tester.pump();
      expect(find.byKey(const Key('history_date_filter_chip')), findsNothing);
      expect(find.byKey(const Key('heatmap_detail_pill')), findsNothing);
      expect(find.text('Torso Empuje Pro'), findsOneWidget);

      await tester.ensureVisible(dec1);
      await tester.pump();
      await tester.tap(dec1);
      await tester.pump();
      expect(find.byKey(const Key('history_date_filter_chip')), findsOneWidget);
      expect(find.text('Pierna Fuerza'), findsOneWidget);
      expect(find.text('Torso Empuje Pro'), findsNothing);

      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('4. GymWallboardScreen: fresh REST snapshots reconcile prior STOMP overrides', () {
    testWidgets('preserves STOMP overrides while REST loads/errors and clears them on fresh REST data',
        (tester) async {
      final ws = _TestWsHarness();
      var fetchCount = 0;
      Completer<WallboardData>? nextRestCompleter;

      final initialWb = _wallboardSnapshot(
        liveOccupancy: 10,
        occupancyPercent: 13,
        bossCurrentHp: 12000,
        bossHpPercent: 24.0,
      );

      late ProviderContainer container;
      await _pumpViewport(
        tester,
        Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const GymWallboardScreen(orgId: 2);
          },
        ),
        size: const Size(1280, 800),
        textScale: 1.0,
        disableAnimations: true,
        overrides: [
          webSocketServiceProvider.overrideWith((ref) => ws.attach(ref)),
          wallboardProvider.overrideWith((ref, id) {
            fetchCount++;
            if (fetchCount == 1) return Future<WallboardData>.value(initialWb);
            nextRestCompleter = Completer<WallboardData>();
            return nextRestCompleter!.future;
          }),
        ],
      );

      expect(find.text('Aforo 10/80'), findsOneWidget);
      expect(find.text('13%'), findsOneWidget);
      expect(find.text('24.0% HP'), findsOneWidget);

      // STOMP overrides occupancy via public-only channel and debounces wallboardProvider refresh (REST in flight).
      // Cross-club /topic/boss events MUST be ignored (zero leak!).
      ws.setState(WebSocketConnectionState.connected);
      ws.emit(
        '/topic/org/2/public',
        jsonEncode({
          'organizationId': 2,
          'eventType': 'CHECK_IN',
          'summary': 'Ana entró al club',
          'liveOccupancy': 52,
          'occupancyPercent': 65,
        }),
      );
      ws.emit(
        '/topic/boss',
        jsonEncode({
          'id': 88,
          'bossId': 44,
          'bossName': 'Coloso de Acero',
          'bossCurrentHp': 4000,
          'bossMaxHp': 50000,
          'bossDefeated': false,
          'justDefeated': false,
          'userId': 1,
          'username': 'ana',
          'displayName': 'Ana Ruiz',
          'damage': 8000,
          'critical': true,
          'headline': '¡Golpe crítico!',
        }),
      );
      await tester.pump(const Duration(milliseconds: 550));

      // While REST fetch is in flight (AsyncLoading), live STOMP overrides MUST stay visible,
      // and /topic/boss must NOT overwrite the club wallboard HP!
      expect(find.text('Aforo 52/80'), findsOneWidget);
      expect(find.text('65%'), findsOneWidget);
      expect(find.text('24.0% HP'), findsOneWidget);
      expect(find.text('8.0% HP'), findsNothing);

      // Fresh authoritative REST snapshot arrives -> clears ALL STOMP overrides without masking!
      nextRestCompleter!.complete(
        _wallboardSnapshot(
          liveOccupancy: 48,
          occupancyPercent: 60,
          bossCurrentHp: 2500,
          bossHpPercent: 5.0,
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Aforo 48/80'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);
      expect(find.text('5.0% HP'), findsOneWidget);
      expect(find.text('Aforo 52/80'), findsNothing);

      // Next STOMP override followed by transient REST error preserves STOMP override safely
      ws.emit(
        '/topic/org/2/public',
        jsonEncode({
          'organizationId': 2,
          'eventType': 'CHECK_IN',
          'summary': 'Luis entró al club',
          'liveOccupancy': 60,
          'occupancyPercent': 75,
        }),
      );
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.text('Aforo 60/80'), findsOneWidget);
      expect(find.text('75%'), findsOneWidget);

      // Transient REST error must NOT wipe live STOMP values while error retries
      nextRestCompleter!.completeError(Exception('network timeout'));
      await tester.pump();
      await tester.pump();
      // Provider enters AsyncError (with previous value); when invalidated & recovers with fresh REST snapshot,
      // STOMP overrides clear cleanly and show authoritative server state!
      container.invalidate(wallboardProvider(2));
      await tester.pump();
      nextRestCompleter!.complete(
        _wallboardSnapshot(
          liveOccupancy: 58,
          occupancyPercent: 73,
          bossCurrentHp: 0,
          bossHpPercent: 0.0,
          bossDefeated: true,
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Aforo 58/80'), findsOneWidget);
      expect(find.text('73%'), findsOneWidget);
      expect(find.text('¡DERROTADO!'), findsOneWidget);

      // STOMP overrides occupancy again via public-only channel, then fresh REST returns a new WallboardData object
      // whose occupancy reverted to 58 (same number, fresh snapshot!) -> clears STOMP override!
      ws.emit(
        '/topic/org/2/public',
        jsonEncode({
          'organizationId': 2,
          'eventType': 'CHECK_IN',
          'summary': 'Marta entró al club',
          'liveOccupancy': 70,
          'occupancyPercent': 88,
        }),
      );
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.text('Aforo 70/80'), findsOneWidget);
      expect(find.text('88%'), findsOneWidget);

      nextRestCompleter!.complete(
        _wallboardSnapshot(
          liveOccupancy: 58,
          occupancyPercent: 73,
          bossCurrentHp: 0,
          bossHpPercent: 0.0,
          bossDefeated: true,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Aforo 58/80'), findsOneWidget);
      expect(find.text('73%'), findsOneWidget);
      expect(find.text('Aforo 70/80'), findsNothing);

      // Keep container referenced cleanly
      expect(container.read(wallboardProvider(2)).hasValue, isTrue);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('5. WelcomeScreen: 3D anatomical mannequin (AnatomyViewer3D) & disableAnimations', () {
    testWidgets('renders auto-rotating compact AnatomyViewer3D on slide 3 at 360x640 @ 1.25x with zero overflow',
        (tester) async {
      await _pumpViewport(
        tester,
        const WelcomeScreen(replay: true),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: false,
      );

      // Advance from slide 0 -> slide 1 -> slide 2 (Bienestar / Anatomy 3D)
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Siguiente'));
        await tester.pump(const Duration(milliseconds: 550));
        await tester.pump(const Duration(milliseconds: 550));
      }

      expect(find.textContaining('Bienestar'), findsOneWidget);
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      expect(find.byType(BodyMap), findsNothing);

      final viewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
      expect(viewer.compact, isTrue);
      expect(viewer.autoRotate, isTrue);
      expect(viewer.showControls, isFalse);
      expect(viewer.interactive, isFalse);
      expect(viewer.muscleColors, isNotEmpty);
      expect(viewer.muscleColors.containsKey('LOWER_BACK'), isTrue);

      // Advance remaining slides to verify zero overflow across entire onboarding
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Siguiente'));
        await tester.pump(const Duration(milliseconds: 550));
        await tester.pump(const Duration(milliseconds: 550));
      }
      expect(find.text('Entendido'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('renders all 5 slides including 3D mannequin cleanly on ultra-compact 320x568 @ 1.25x',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      await _pumpViewport(
        tester,
        const WelcomeScreen(replay: false),
        size: const Size(320, 568),
        textScale: 1.25,
        disableAnimations: true,
      );

      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();
        if (i == 1) {
          expect(find.byType(AnatomyViewer3D), findsOneWidget);
        }
      }
      expect(find.text('Crear mi cuenta'), findsOneWidget);
      expect(errors, isEmpty, reason: 'Expected zero RenderFlex overflow at 320x568 @ 1.25x');
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('disables autoRotate and settles cleanly when MediaQuery.disableAnimations is true',
        (tester) async {
      await _pumpViewport(
        tester,
        const WelcomeScreen(replay: false),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
      );

      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();
      }

      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      final viewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
      expect(viewer.compact, isTrue);
      expect(viewer.autoRotate, isFalse);
      expect(viewer.showControls, isFalse);
      expect(viewer.interactive, isFalse);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });
}
