import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/form_coach/pose_analyzer.dart';
import 'package:carvigym/models/exercise.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/models/workout_set.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/workout_repository.dart';
import 'package:carvigym/screens/workout/active_workout_screen.dart';
import 'package:carvigym/services/workout_sound_service.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:carvigym/widgets/workout/plate_calculator_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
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
      final file = File('assets/fonts/${entry.key}-$weight.ttf');
      if (file.existsSync()) {
        final bytes = file.readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
      }
    }
    await loader.load();
  }
}

void _setViewport(WidgetTester tester, Size size, {double dpr = 2.0}) {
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

class _LoadingWorkoutNotifier extends ActiveWorkoutNotifier {
  _LoadingWorkoutNotifier(super.ref) : super(loggedIn: false) {
    state = const AsyncValue.loading();
  }
}

class _FixedSessionNotifier extends ActiveWorkoutNotifier {
  _FixedSessionNotifier(super.ref, WorkoutSession? session)
      : super(loggedIn: false) {
    state = AsyncValue.data(session);
  }
}

class _PrRecordingWorkoutRepository extends WorkoutRepository {
  int _nextSetId = 500;
  _PrRecordingWorkoutRepository() : super(Dio());

  @override
  Future<WorkoutSet> addSet(int workoutId, WorkoutSetRequest req) async {
    final id = _nextSetId++;
    final e1rm = req.weight * (1 + req.reps / 30.0);
    return WorkoutSet(
      id: id,
      exerciseId: req.exerciseId,
      exerciseName: 'Press Banca',
      muscleGroup: 'CHEST',
      setNumber: 2,
      weight: req.weight,
      reps: req.reps,
      estimated1RM: e1rm,
    );
  }
}

class _SilentSoundService extends WorkoutSoundService {
  @override
  bool get enabled => true;

  @override
  bool get isLoaded => true;

  @override
  Future<bool> load() async => true;

  @override
  Future<void> playSetLogged() async {}

  @override
  Future<void> playPrCelebration() async {}

  @override
  Future<void> playRestFinished() async {}
}

OrganizationSummary _org({
  int id = 42,
  String name = 'Titan Arena',
  required String? myRole,
  required String? myMembershipStatus,
}) =>
    OrganizationSummary(
      id: id,
      name: name,
      slug: 'titan-arena',
      orgType: 'GYM',
      inviteCode: 'TITAN42',
      myRole: myRole,
      myMembershipStatus: myMembershipStatus,
    );

WorkoutSession _sampleActiveSession({bool withPrSet = true}) {
  final prSet = WorkoutSet(
    id: 101,
    exerciseId: 10,
    exerciseName: 'Press Banca',
    muscleGroup: 'CHEST',
    setNumber: 1,
    weight: 105.0,
    reps: 5,
    rpe: 9,
    estimated1RM: 122.5,
    formScore: 94,
    verified: true,
  );
  return WorkoutSession(
    workout: Workout(
      id: 700,
      userId: 1,
      startedAt: DateTime.now()
          .subtract(const Duration(minutes: 18, seconds: 25))
          .toIso8601String(),
      isLive: true,
      totalVolume: withPrSet ? 525.0 : 0.0,
      sets: withPrSet ? [prSet] : const [],
    ),
    plan: const [
      PlannedExercise(
        exerciseId: 10,
        name: 'Press Banca',
        muscleGroup: 'CHEST',
        targetSets: 4,
        targetReps: '5',
        targetWeight: 100.0,
        restSeconds: 90,
      ),
    ],
    history: {
      10: [
        ProgressionData(
          date: '2026-11-28',
          weight: 95.0,
          reps: 5,
          estimated1RM: 110.8,
        ),
        ProgressionData(
          date: '2026-11-28',
          weight: 95.0,
          reps: 5,
          estimated1RM: 110.8,
        ),
      ],
    },
    ranksBefore: const [],
    badgesBefore: const {},
    readinessScore: 50,
  );
}

Widget _wrapApp(
  Widget home, {
  List<Override> overrides = const [],
  BrandTheme? brand,
  bool disableAnimations = true,
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildDarkTheme(brand: brand),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: disableAnimations,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
  });

  // =========================================================================
  // 1. ActiveWorkoutScreen — Shimmer Loader, IdleView Tooltips & Haptics
  // =========================================================================
  group('ActiveWorkoutScreen — Shimmer, IdleView Tooltips, Ellipsis & Haptics',
      () {
    testWidgets(
        'renders obsidian ShimmerBox/ListCardsSkeleton while loading (zero CircularProgressIndicator) and settles cleanly with disableAnimations at 360x800',
        (tester) async {
      _setViewport(tester, const Size(360, 800));

      await tester.pumpWidget(
        _wrapApp(
          const ActiveWorkoutScreen(),
          disableAnimations: true,
          overrides: [
            activeWorkoutProvider
                .overrideWith((ref) => _LoadingWorkoutNotifier(ref)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ShimmerBox), findsWidgets);
      expect(find.byType(ListCardsSkeleton), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'IdleView has tooltip on leading close IconButton, ellipsis AppBar title, BrandTheme accent, deduplicated AppCard haptic & zero overflow',
        (tester) async {
      _setViewport(tester, const Size(360, 800));

      final hapticCalls = <dynamic>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          hapticCalls.add(call.arguments);
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final customBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFF6B00),
        secondary: const Color(0xFF00E5A0),
        isWhiteLabeled: true,
        clubName: 'Apex Club',
      );
      final pushedRoutes = <String>[];
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => const ActiveWorkoutScreen(),
          ),
          GoRoute(
            path: '/form-scanner',
            builder: (_, __) {
              pushedRoutes.add('/form-scanner');
              return const Scaffold(body: Text('Scanner'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeWorkoutProvider
                .overrideWith((ref) => _FixedSessionNotifier(ref, null)),
            myRoutinesProvider.overrideWith((_) async => const <Routine>[]),
          ],
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.buildDarkTheme(brand: customBrand),
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Every IconButton must have a non-empty tooltip
      final iconButtons = tester.widgetList<IconButton>(find.byType(IconButton));
      expect(iconButtons, isNotEmpty);
      for (final btn in iconButtons) {
        expect(
          btn.tooltip,
          isNotNull,
          reason: 'Every IconButton in IdleView must provide a tooltip',
        );
        expect(btn.tooltip!.trim(), isNotEmpty);
      }

      // AppBar title must enforce single-line ellipsis
      final titleText = tester.widget<Text>(find.text('Entrenar'));
      expect(titleText.maxLines, 1);
      expect(titleText.overflow, TextOverflow.ellipsis);

      // Spotter IA card chevron adopts white-label BrandTheme.secondary
      final spotterCard = find.ancestor(
        of: find.text('Spotter IA en Vivo'),
        matching: find.byType(AppCard),
      );
      final chevron = tester.widget<Icon>(
        find.descendant(
          of: spotterCard,
          matching: find.byIcon(Icons.chevron_right_rounded),
        ),
      );
      expect(chevron.color, customBrand.secondary);

      // Tapping Spotter IA AppCard fires selectionClick haptic ONCE (no duplicate AppTheme.tap)
      hapticCalls.clear();
      await tester.tap(find.text('Spotter IA en Vivo'));
      await tester.pumpAndSettle();
      expect(pushedRoutes, ['/form-scanner']);
      expect(
        hapticCalls.where((arg) => arg == 'HapticFeedbackType.selectionClick').length,
        1,
      );
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 2. ActiveWorkoutScreen — Frosted RestTimer, Tabular Figures, WCAG, Progress, Reduced Motion
  // =========================================================================
  group(
      'ActiveWorkoutScreen — Frosted RestTimer, Tabular Timers, WCAG & Reduced Motion',
      () {
    testWidgets(
        'renders frosted BackdropFilter RestTimerBar with 280ms ProgressRing, tabularFigures timers, AnimatedProgressBar, WCAG PR ink, tooltips & settles at 360x800',
        (tester) async {
      _setViewport(tester, const Size(360, 800));

      final customBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFF6B00),
        secondary: const Color(0xFF00E5A0),
        isWhiteLabeled: true,
        clubName: 'Obsidian Gym',
      );
      final session = _sampleActiveSession(withPrSet: true);
      late ProviderContainer container;

      await tester.pumpWidget(
        _wrapApp(
          Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const ActiveWorkoutScreen();
            },
          ),
          brand: customBrand,
          disableAnimations: true,
          overrides: [
            workoutSoundServiceProvider.overrideWithValue(_SilentSoundService()),
            activeWorkoutProvider
                .overrideWith((ref) => _FixedSessionNotifier(ref, session)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Start a 90s rest timer and confirm frosted glass bar renders & settles cleanly
      container.read(restTimerProvider.notifier).start(90);
      await tester.pumpAndSettle();

      // 1. Frosted Obsidian Glass _RestTimerBar: ClipRRect + BackdropFilter(14, 14)
      final backdropFinder = find.byType(BackdropFilter);
      expect(backdropFinder, findsOneWidget);
      final backdrop = tester.widget<BackdropFilter>(backdropFinder);
      expect(backdrop.filter, ImageFilter.blur(sigmaX: 14, sigmaY: 14));
      expect(
        find.ancestor(of: backdropFinder, matching: find.byType(ClipRRect)),
        findsWidgets,
      );

      // 2. ProgressRing inside _RestTimerBar uses 280ms duration & brand.brandGradient
      final ring = tester.widget<ProgressRing>(find.byType(ProgressRing));
      expect(ring.duration, const Duration(milliseconds: 280));
      expect(ring.gradient, customBrand.brandGradient);

      // 3. Both _ElapsedTimer and _RestTimerBar use FontFeature.tabularFigures()
      final elapsedText =
          tester.widget<Text>(find.byKey(const Key('elapsed_timer_readout')));
      expect(
        elapsedText.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      final restText =
          tester.widget<Text>(find.byKey(const Key('rest_timer_readout')));
      expect(
        restText.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(restText.data, '1:30');

      // Interactive rest chips (+15 / -15) & Skip button work cleanly
      await tester.tap(find.byTooltip('Sumar 15 segundos'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('rest_timer_readout'))).data,
        '1:45',
      );
      await tester.tap(find.byTooltip('Restar 15 segundos'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('rest_timer_readout'))).data,
        '1:30',
      );

      // Exercise photo Pressable also exposes descriptive tooltip
      expect(find.byTooltip('Ver técnica de Press Banca'), findsOneWidget);

      // 4. Ghost Mode uses AnimatedProgressBar and ZERO raw LinearProgressIndicator
      expect(find.byType(AnimatedProgressBar), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      // 5. PR pill over fireGradient passes WCAG AA >= 4.5:1 against EVERY stop
      final prPillFinder = find.byKey(const Key('pr_pill_101'));
      expect(prPillFinder, findsOneWidget);
      final prText = tester.widget<Text>(
        find.descendant(of: prPillFinder, matching: find.text('PR')),
      );
      final expectedFireInk = pickOnGradient(AppTheme.fireGradient.colors);
      expect(prText.style?.color, expectedFireInk);
      for (final stop in AppTheme.fireGradient.colors) {
        expect(
          contrastRatio(prText.style!.color!, stop),
          greaterThanOrEqualTo(4.5),
          reason: 'PR pill ink must pass WCAG AA >= 4.5:1 against every fireGradient stop',
        );
      }

      // 6. Every IconButton in ActiveWorkoutScreen has a non-empty tooltip
      final iconButtons = tester.widgetList<IconButton>(find.byType(IconButton));
      expect(iconButtons.length, greaterThanOrEqualTo(3));
      for (final btn in iconButtons) {
        expect(btn.tooltip, isNotNull);
        expect(btn.tooltip!.trim(), isNotEmpty);
      }

      // 7. Sound toggle icon reflects BrandTheme.secondary when enabled
      final soundBtn = tester.widget<IconButton>(
        find.byKey(const Key('workout_sound_toggle_btn')),
      );
      expect((soundBtn.icon as Icon).color, customBrand.secondary);

      // Tapping Skip button dismisses frosted RestTimerBar cleanly
      await tester.tap(find.byTooltip('Saltar'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rest_timer_readout')), findsNothing);
      expect(tester.takeException(), isNull);

      await _unmount(tester);
    });

    testWidgets(
        'active workout with frosted RestTimerBar renders zero overflow at ultra-narrow 320x568 @ 1.25x',
        (tester) async {
      _setViewport(tester, const Size(320, 568));
      final session = _sampleActiveSession(withPrSet: true);
      late ProviderContainer container;

      await tester.pumpWidget(
        _wrapApp(
          Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const ActiveWorkoutScreen();
            },
          ),
          disableAnimations: true,
          textScale: 1.25,
          overrides: [
            workoutSoundServiceProvider.overrideWithValue(_SilentSoundService()),
            activeWorkoutProvider
                .overrideWith((ref) => _FixedSessionNotifier(ref, session)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      container.read(restTimerProvider.notifier).start(75);
      await tester.pumpAndSettle();

      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(find.byKey(const Key('rest_timer_readout')), findsOneWidget);
      expect(find.byType(AnimatedProgressBar), findsOneWidget);
      expect(tester.takeException(), isNull);

      container.read(restTimerProvider.notifier).stop();
      await _unmount(tester);
    });

    testWidgets(
        'ActionChip deduplicates haptics, wide icon-only log Pressable has tooltip & PRBanner uses WCAG fire ink',
        (tester) async {
      _setViewport(tester, const Size(900, 800));
      final hapticCalls = <dynamic>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          hapticCalls.add(call.arguments);
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final session = _sampleActiveSession(withPrSet: false);
      late ProviderContainer container;

      await tester.pumpWidget(
        _wrapApp(
          Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const ActiveWorkoutScreen();
            },
          ),
          disableAnimations: true,
          overrides: [
            workoutRepositoryProvider
                .overrideWithValue(_PrRecordingWorkoutRepository()),
            workoutSoundServiceProvider.overrideWithValue(_SilentSoundService()),
            activeWorkoutProvider
                .overrideWith((ref) => _FixedSessionNotifier(ref, session)),
            secureStorageProvider.overrideWithValue(memorySafeStorage()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Wide desktop icon-only log button Pressable must have a tooltip!
      final logTooltipFinder = find.byTooltip('Registrar serie 1');
      expect(logTooltipFinder, findsOneWidget);

      // Tapping Discos _ActionChip fires selectionClick haptic EXACTLY ONCE (not double!)
      hapticCalls.clear();
      await tester.tap(find.text('Discos'));
      await tester.pumpAndSettle();
      expect(find.byType(PlateCalculatorSheet), findsOneWidget);
      expect(
        hapticCalls.where((arg) => arg == 'HapticFeedbackType.selectionClick').length,
        1,
      );

      // Dismiss plate calculator sheet
      Navigator.of(tester.element(find.byType(PlateCalculatorSheet))).pop();
      await tester.pumpAndSettle();

      // Log a heavy PR set (120 kg x 5 -> e1RM 140 > 110.8) to trigger _PRBanner!
      final weightField = find.byType(TextField).first;
      await tester.enterText(weightField, '120');
      await tester.pumpAndSettle();

      await tester.tap(logTooltipFinder);
      await tester.pumpAndSettle();

      final prBanner = find.byKey(const Key('pr_celebration_banner'));
      expect(prBanner, findsOneWidget);
      final expectedFireInk = pickOnGradient(AppTheme.fireGradient.colors);
      final trophyIcon = tester.widget<Icon>(
        find.descendant(
          of: prBanner,
          matching: find.byIcon(Icons.emoji_events_rounded),
        ),
      );
      final prTitle = tester.widget<Text>(
        find.descendant(of: prBanner, matching: find.text('¡NUEVO RÉCORD!')),
      );
      expect(trophyIcon.color, expectedFireInk);
      expect(prTitle.style?.color, expectedFireInk);
      for (final stop in AppTheme.fireGradient.colors) {
        expect(contrastRatio(prTitle.style!.color!, stop), greaterThanOrEqualTo(4.5));
      }

      container.read(restTimerProvider.notifier).stop();
      // Let PR banner timer elapse cleanly before unmount
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  // =========================================================================
  // 3. CommandPalette — QA Fix M11b (Operational Staff Gate)
  // =========================================================================
  group('CommandPaletteDialog — M11b Operational Staff Gate', () {
    testWidgets(
        'hides B2B/Kiosk/Wallboard actions for TRIAL, PAUSED, EXPIRED, PENDING & LEFT staff memberships',
        (tester) async {
      _setViewport(tester, const Size(1280, 800));

      for (final status in const ['TRIAL', 'PAUSED', 'EXPIRED', 'PENDING', 'LEFT']) {
        final nonOperationalOrg = _org(
          myRole: 'OWNER',
          myMembershipStatus: status,
        );

        await tester.pumpWidget(
          _wrapApp(
            const CommandPaletteDialog(),
            overrides: [
              activeOrganizationProvider.overrideWithValue(nonOperationalOrg),
              myRoutinesProvider.overrideWith((_) async => const []),
              allExercisesProvider.overrideWith((_) async => const []),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Abrir Panel B2B'),
          findsNothing,
          reason: 'OWNER with status=$status must NOT see Abrir Panel B2B',
        );
        expect(
          find.text('Modo Kiosco QR'),
          findsNothing,
          reason: 'OWNER with status=$status must NOT see Modo Kiosco QR',
        );
        expect(
          find.text('Modo TV Wallboard'),
          findsNothing,
          reason: 'OWNER with status=$status must NOT see Modo TV Wallboard',
        );

        // Search explicitly for 'kiosco' -> zero matches
        await tester.enterText(
          find.byKey(const Key('command_palette_search_input')),
          'kiosco',
        );
        await tester.pumpAndSettle();
        expect(find.text('Modo Kiosco QR'), findsNothing);
        expect(find.text('Sin coincidencias'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
        'shows B2B/Kiosk/Wallboard actions when isStaff && myMembershipStatus == ACTIVE (and hides for ACTIVE MEMBER)',
        (tester) async {
      _setViewport(tester, const Size(1280, 800));

      for (final role in const ['OWNER', 'ADMIN', 'COACH']) {
        final activeStaffOrg = _org(
          myRole: role,
          myMembershipStatus: 'ACTIVE',
        );

        await tester.pumpWidget(
          _wrapApp(
            const CommandPaletteDialog(),
            overrides: [
              activeOrganizationProvider.overrideWithValue(activeStaffOrg),
              myRoutinesProvider.overrideWith((_) async => const []),
              allExercisesProvider.overrideWith((_) async => const []),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('command_palette_search_input')),
          'kiosco',
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Modo Kiosco QR'),
          findsOneWidget,
          reason: '$role with ACTIVE status must see Modo Kiosco QR',
        );

        await tester.enterText(
          find.byKey(const Key('command_palette_search_input')),
          'Panel B2B',
        );
        await tester.pumpAndSettle();
        expect(find.text('Abrir Panel B2B'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('command_palette_search_input')),
          'wallboard',
        );
        await tester.pumpAndSettle();
        expect(find.text('Modo TV Wallboard'), findsOneWidget);
      }

      // ACTIVE non-staff MEMBER must NEVER see B2B staff actions
      final activeMemberOrg = _org(
        myRole: 'MEMBER',
        myMembershipStatus: 'ACTIVE',
      );
      await tester.pumpWidget(
        _wrapApp(
          const CommandPaletteDialog(),
          overrides: [
            activeOrganizationProvider.overrideWithValue(activeMemberOrg),
            myRoutinesProvider.overrideWith((_) async => const []),
            allExercisesProvider.overrideWith((_) async => const []),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'kiosco',
      );
      await tester.pumpAndSettle();
      expect(find.text('Modo Kiosco QR'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 4. CommandPalette — QA Fix M11a (Direct TechniqueSheet for Exercises)
  // =========================================================================
  group('CommandPalette — M11a Direct TechniqueSheet for Exercises', () {
    testWidgets(
        'opens TechniqueSheet directly when selecting an exercise with onSelectExercise == null (does not fall back to /exercises)',
        (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final navigatedRoutes = <String>[];
      final sampleExercise = Exercise(
        id: 88,
        name: 'Press Banca Inclinado',
        muscleGroup: 'CHEST',
        category: 'STRENGTH',
        description: 'Empuje inclinado en banco a 30 grados.',
      );

      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: ElevatedButton(
                  onPressed: () => showCommandPalette(
                    context,
                    ref,
                    onNavigate: (route, {bool push = false}) =>
                        navigatedRoutes.add(route),
                  ),
                  child: const Text('Abrir Paleta'),
                ),
              ),
            ),
          ),
          disableAnimations: true,
          overrides: [
            activeOrganizationProvider.overrideWithValue(null),
            myRoutinesProvider.overrideWith((_) async => const []),
            allExercisesProvider.overrideWith((_) async => [sampleExercise]),
            progressionProvider(88).overrideWith((_) async => const []),
            strengthStandardsProvider.overrideWith((_) async => const StrengthStandards()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Abrir Paleta'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'Inclinado',
      );
      await tester.pumpAndSettle();
      expect(find.text('Press Banca Inclinado'), findsOneWidget);

      await tester.tap(find.text('Press Banca Inclinado'));
      await tester.pumpAndSettle();

      // Palette dismissed, TechniqueSheet opened directly with the chosen exercise!
      expect(find.byKey(const Key('command_palette_search_input')), findsNothing);
      expect(navigatedRoutes, isEmpty);
      expect(find.text('TÉCNICA'), findsOneWidget);
      expect(find.text('Press Banca Inclinado'), findsOneWidget);
      expect(find.text('Empuje inclinado en banco a 30 grados.'), findsOneWidget);
      expect(find.byKey(const Key('technique_warmup_button')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'preserves onSelectExercise callback precedence over TechniqueSheet when explicitly provided',
        (tester) async {
      _setViewport(tester, const Size(1280, 800));
      Exercise? picked;
      final navigatedRoutes = <String>[];
      final sampleExercise = Exercise(
        id: 89,
        name: 'Sentadilla Frontal',
        muscleGroup: 'QUADRICEPS',
        category: 'STRENGTH',
      );

      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: ElevatedButton(
                  onPressed: () => showCommandPalette(
                    context,
                    ref,
                    onNavigate: (route, {bool push = false}) =>
                        navigatedRoutes.add(route),
                    onSelectExercise: (ex) => picked = ex,
                  ),
                  child: const Text('Abrir Paleta'),
                ),
              ),
            ),
          ),
          disableAnimations: true,
          overrides: [
            activeOrganizationProvider.overrideWithValue(null),
            myRoutinesProvider.overrideWith((_) async => const []),
            allExercisesProvider.overrideWith((_) async => [sampleExercise]),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Abrir Paleta'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'Frontal',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sentadilla Frontal'));
      await tester.pumpAndSettle();

      expect(picked?.id, 89);
      expect(picked?.name, 'Sentadilla Frontal');
      expect(navigatedRoutes, isEmpty);
      expect(find.text('TÉCNICA'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'keyboard Enter selection on an exercise with onSelectExercise == null opens TechniqueSheet directly',
        (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final sampleExercise = Exercise(
        id: 91,
        name: 'Remo con Barra',
        muscleGroup: 'BACK',
        category: 'STRENGTH',
      );

      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: ElevatedButton(
                  onPressed: () => showCommandPalette(context, ref),
                  child: const Text('Abrir Paleta'),
                ),
              ),
            ),
          ),
          disableAnimations: true,
          overrides: [
            activeOrganizationProvider.overrideWithValue(null),
            myRoutinesProvider.overrideWith((_) async => const []),
            allExercisesProvider.overrideWith((_) async => [sampleExercise]),
            progressionProvider(91).overrideWith((_) async => const []),
            strengthStandardsProvider
                .overrideWith((_) async => const StrengthStandards()),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Abrir Paleta'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'Remo con Barra',
      );
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('command_palette_search_input')), findsNothing);
      expect(find.text('TÉCNICA'), findsOneWidget);
      expect(find.text('Remo con Barra'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 5. Adversarial Stress & Deep Review Regression Guards
  // =========================================================================
  group('Adversarial Stress & Deep Review Regression Guards', () {
    testWidgets(
        'ActiveWorkoutScreen handles _pendingScan + _PRBanner + frosted _RestTimerBar + 10th set simultaneously at 320x568 @ 1.5x with zero overflow and legible timer readout',
        (tester) async {
      _setViewport(tester, const Size(320, 568));

      final existingSets = [
        for (var i = 1; i <= 9; i++)
          WorkoutSet(
            id: 200 + i,
            exerciseId: 10,
            exerciseName: 'Press Banca',
            muscleGroup: 'CHEST',
            setNumber: i,
            weight: 90.0,
            reps: 5,
            estimated1RM: 105.0,
          ),
      ];
      final session = WorkoutSession(
        workout: Workout(
          id: 701,
          userId: 1,
          startedAt: DateTime.now()
              .subtract(const Duration(minutes: 42, seconds: 10))
              .toIso8601String(),
          isLive: true,
          totalVolume: 4050.0,
          sets: existingSets,
        ),
        plan: const [
          PlannedExercise(
            exerciseId: 10,
            name: 'Press Banca',
            muscleGroup: 'CHEST',
            targetSets: 10,
            targetReps: '5',
            targetWeight: 120.0,
            restSeconds: 605,
          ),
        ],
        history: {
          10: [
            ProgressionData(
              date: '2026-11-28',
              weight: 90.0,
              reps: 5,
              estimated1RM: 105.0,
            ),
          ],
        },
        ranksBefore: const [],
        badgesBefore: const {},
        readinessScore: 45,
      );
      late ProviderContainer container;

      await tester.pumpWidget(
        _wrapApp(
          Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const ActiveWorkoutScreen();
            },
          ),
          disableAnimations: true,
          textScale: 1.5,
          overrides: [
            workoutRepositoryProvider
                .overrideWithValue(_PrRecordingWorkoutRepository()),
            workoutSoundServiceProvider.overrideWithValue(_SilentSoundService()),
            activeWorkoutProvider
                .overrideWith((ref) => _FixedSessionNotifier(ref, session)),
            secureStorageProvider.overrideWithValue(memorySafeStorage()),
            formScanLauncherProvider.overrideWithValue(
              (_, __) async => const FormScanResult(
                reps: 5,
                formScore: 93,
                avgVelocity: 0.58,
                velocityLossPct: 12.0,
                estimatedRir: 2,
                verified: true,
                feedback: 'Excelente control',
                profile: FormProfile.press,
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      try {
        // Launch mocked Spotter IA to produce _pendingScan badge
        await tester.tap(find.text('Spotter IA'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Descartar escaneo IA'), findsOneWidget);
        ScaffoldMessenger.of(
          tester.element(find.byType(ActiveWorkoutScreen)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();

        // Scroll to weight field + compact 'Registrar serie 10' button and enter 125 kg (PR!)
        final weightField = find.byType(TextField).first;
        await tester.drag(find.byType(ListView), const Offset(0, -600));
        await tester.pumpAndSettle();
        await tester.enterText(weightField, '125');
        await tester.pumpAndSettle();

        final logBtn = find.byTooltip('Registrar serie 10');
        await tester.drag(find.byType(ListView), const Offset(0, -180));
        await tester.pumpAndSettle();
        await tester.tap(logBtn);
        await tester.pumpAndSettle();

        // Scroll back to top so SummaryStrip & Spotter IA are visible, then re-trigger _pendingScan
        // while _PRBanner and _RestTimerBar are BOTH active
        await tester.drag(find.byType(ListView), const Offset(0, 780));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Spotter IA'));
        await tester.pumpAndSettle();
        ScaffoldMessenger.of(
          tester.element(find.byType(ActiveWorkoutScreen)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pr_celebration_banner')), findsOneWidget);
        expect(find.byKey(const Key('rest_timer_readout')), findsOneWidget);
        expect(find.byTooltip('Descartar escaneo IA'), findsOneWidget);

        // Rest timer readout FittedBox must remain legible (>= 48px actual rendered width), not crushed
        final timerFittedBox = find
            .ancestor(
              of: find.byKey(const Key('rest_timer_readout')),
              matching: find.byType(FittedBox),
            )
            .first;
        final renderedTimerSize = tester.getSize(timerFittedBox);
        expect(
          renderedTimerSize.width,
          greaterThanOrEqualTo(48),
          reason:
              'RestTimerBar countdown readout must stay legible at 320px @ 1.5x (got ${renderedTimerSize.width}px)',
        );

        // SummaryStrip 'EJERCICIOS' label must stay on 1 crisp line
        final ejerciciosRect = tester.getRect(find.text('EJERCICIOS'));
        expect(
          ejerciciosRect.height,
          lessThan(28),
          reason: 'SummaryStrip EJERCICIOS label must not wrap into 2 lines at 320px @ 1.5x',
        );

        expect(tester.takeException(), isNull);
      } finally {
        container.read(restTimerProvider.notifier).stop();
        await tester.pump(const Duration(seconds: 3));
        await _unmount(tester);
      }
    });

    testWidgets(
        'ActiveWorkoutScreen frosted _RestTimerBar renders zero overflow at extreme 320x568 @ 1.8x and aligns to maxWidth 880 on 1280x800 desktop',
        (tester) async {
      // Part A: extreme 320x568 @ 1.8x with 10th set ('Registrar serie 10') + 10:05 rest timer
      _setViewport(tester, const Size(320, 568));
      final session = WorkoutSession(
        workout: Workout(
          id: 702,
          userId: 1,
          startedAt: DateTime.now()
              .subtract(const Duration(minutes: 20))
              .toIso8601String(),
          isLive: true,
          totalVolume: 4500.0,
          sets: [
            for (var i = 1; i <= 9; i++)
              WorkoutSet(
                id: 300 + i,
                exerciseId: 10,
                exerciseName: 'Press Banca',
                muscleGroup: 'CHEST',
                setNumber: i,
                weight: 100.0,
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
            targetSets: 10,
            targetReps: '5',
            targetWeight: 100.0,
            restSeconds: 90,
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
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const ActiveWorkoutScreen();
            },
          ),
          disableAnimations: true,
          textScale: 1.8,
          overrides: [
            workoutSoundServiceProvider.overrideWithValue(_SilentSoundService()),
            activeWorkoutProvider
                .overrideWith((ref) => _FixedSessionNotifier(ref, session)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      try {
        container.read(restTimerProvider.notifier).start(605);
        await tester.pumpAndSettle();

        // Scroll to bottom so compact 'Registrar serie 10' button is materialized and laid out
        await tester.drag(find.byType(ListView), const Offset(0, -800));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Registrar serie 10'), findsOneWidget);
        expect(tester.takeException(), isNull);

        expect(find.byKey(const Key('rest_timer_readout')), findsOneWidget);
        final timerFittedBox = find
            .ancestor(
              of: find.byKey(const Key('rest_timer_readout')),
              matching: find.byType(FittedBox),
            )
            .first;
        expect(
          tester.getSize(timerFittedBox).width,
          greaterThanOrEqualTo(48),
          reason:
              'RestTimerBar readout must stay legible (>= 48px) even at 320x568 @ 1.8x (got ${tester.getSize(timerFittedBox).width}px)',
        );
      } finally {
        container.read(restTimerProvider.notifier).stop();
        await _unmount(tester);
      }

      // Part B: Desktop 1280x800 alignment with maxWidth 880 workout column
      _setViewport(tester, const Size(1280, 800));
      await tester.pumpWidget(
        _wrapApp(
          Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const ActiveWorkoutScreen();
            },
          ),
          disableAnimations: true,
          overrides: [
            workoutSoundServiceProvider.overrideWithValue(_SilentSoundService()),
            activeWorkoutProvider
                .overrideWith((ref) => _FixedSessionNotifier(ref, session)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      try {
        container.read(restTimerProvider.notifier).start(90);
        await tester.pumpAndSettle();

        final backdropSize = tester.getSize(find.byType(BackdropFilter));
        expect(
          backdropSize.width,
          lessThanOrEqualTo(880.5),
          reason: 'Frosted RestTimerBar should align to maxWidth 880 on wide desktop',
        );
        expect(tester.takeException(), isNull);
      } finally {
        container.read(restTimerProvider.notifier).stop();
        await _unmount(tester);
      }
    });

    testWidgets(
        'CommandPaletteDialog renders zero overflow at 470x700 @ 1.5x, rejects empty/lowercase staff status, and opens TechniqueSheet via Ctrl+K with live animations',
        (tester) async {
      // Part A: 470x700 @ 1.5x footer hints overflow check
      _setViewport(tester, const Size(470, 700));

      for (final badStatus in const ['', 'active', 'TRIAL']) {
        await tester.pumpWidget(
          _wrapApp(
            const CommandPaletteDialog(),
            textScale: 1.5,
            overrides: [
              activeOrganizationProvider.overrideWithValue(
                _org(myRole: 'OWNER', myMembershipStatus: badStatus),
              ),
              myRoutinesProvider.overrideWith((_) async => const []),
              allExercisesProvider.overrideWith((_) async => const []),
            ],
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Modo Kiosco QR'), findsNothing);
        expect(find.text('Abrir Panel B2B'), findsNothing);
        expect(find.byTooltip('Cerrar paleta'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      await _unmount(tester);

      // Part B: Ctrl+K via CommandPaletteShortcuts with disableAnimations: false -> Enter opens TechniqueSheet directly
      _setViewport(tester, const Size(1280, 800));
      final ex = Exercise(
        id: 95,
        name: 'Peso Muerto Convencional',
        muscleGroup: 'BACK',
        category: 'STRENGTH',
        description: 'Tirón desde el suelo con espalda neutra.',
      );
      await tester.pumpWidget(
        _wrapApp(
          const CommandPaletteShortcuts(
            child: Scaffold(body: Center(child: Text('Workspace'))),
          ),
          disableAnimations: false,
          overrides: [
            activeOrganizationProvider.overrideWithValue(null),
            myRoutinesProvider.overrideWith((_) async => const []),
            allExercisesProvider.overrideWith((_) async => [ex]),
            progressionProvider(95).overrideWith((_) async => const []),
            strengthStandardsProvider
                .overrideWith((_) async => const StrengthStandards()),
          ],
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byKey(const Key('command_palette_search_input')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'Peso Muerto',
      );
      await tester.pump(const Duration(milliseconds: 100));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byKey(const Key('command_palette_search_input')), findsNothing);
      expect(find.text('TÉCNICA'), findsOneWidget);
      expect(find.text('Peso Muerto Convencional'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _unmount(tester);
    });
  });
}
