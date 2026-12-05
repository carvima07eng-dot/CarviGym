import 'dart:async';
import 'dart:io';

import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/gamification.dart' as gam;
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/models/workout_set.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:carvigym/repositories/workout_repository.dart';
import 'package:carvigym/screens/club/gym_wallboard_screen.dart';
import 'package:carvigym/screens/form_coach/form_scanner_screen.dart';
import 'package:carvigym/screens/onboarding/welcome_screen.dart';
import 'package:carvigym/screens/workout/workout_history_screen.dart';
import 'package:carvigym/screens/workout/workout_summary_screen.dart';
import 'package:carvigym/services/websocket_service.dart';
import 'package:carvigym/widgets/charts/workout_heatmap.dart';
import 'package:carvigym/widgets/technique_sheet.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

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

Future<void> _pumpViewport(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(360, 640),
  double textScale = 1.25,
  bool disableAnimations = true,
  BrandTheme? brand,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = Size(size.width * 2, size.height * 2);
  tester.view.devicePixelRatio = 2.0;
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
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

class _ControllableHistoryRepository extends WorkoutRepository {
  final List<int> requestedPages = [];
  bool failNextPage0 = false;
  bool failNextPage1 = false;
  Completer<void>? page0Gate;
  final bool hasSecondPage;

  _ControllableHistoryRepository({this.hasSecondPage = false}) : super(Dio());

  @override
  Future<PagedResponse<WorkoutSummary>> getHistory({
    int page = 0,
    int size = 20,
  }) async {
    requestedPages.add(page);
    if (page == 0 && page0Gate != null) {
      final gate = page0Gate!;
      page0Gate = null;
      await gate.future;
    }
    if (page == 0 && failNextPage0) {
      failNextPage0 = false;
      throw Exception('refresh timeout');
    }
    if (page == 1 && failNextPage1) {
      failNextPage1 = false;
      throw Exception('loadMore timeout');
    }
    if (page == 0) {
      return PagedResponse<WorkoutSummary>(
        content: [
          WorkoutSummary(
            id: 101,
            startedAt: '2026-12-03T18:00:00',
            durationMinutes: 52,
            totalVolume: 7600,
            totalSets: 16,
            exerciseCount: 4,
            routineName: 'Fuerza Tren Superior',
          ),
        ],
        page: 0,
        size: size,
        totalElements: hasSecondPage ? 2 : 1,
        totalPages: hasSecondPage ? 2 : 1,
        last: !hasSecondPage,
      );
    }
    return PagedResponse<WorkoutSummary>(
      content: [
        WorkoutSummary(
          id: 102,
          startedAt: '2026-11-30T17:30:00',
          durationMinutes: 60,
          totalVolume: 9200,
          totalSets: 20,
          exerciseCount: 5,
          routineName: 'Pierna Completa',
        ),
      ],
      page: 1,
      size: size,
      totalElements: 2,
      totalPages: 2,
      last: true,
    );
  }
}

class _SilentWebSocketService extends WebSocketService {
  _SilentWebSocketService(super.ref) : super(isTestEnv: true);

  @override
  WebSocketConnectionState get state => WebSocketConnectionState.disconnected;

  @override
  Stream<WebSocketConnectionState> get stateStream => const Stream.empty();

  @override
  Stream<void> get onReconnect => const Stream.empty();

  @override
  VoidCallback subscribe(
    String destination,
    TopicMessageCallback callback, {
    Map<String, String>? headers,
  }) =>
      () {};
}

class _NoopCoachRepo extends CoachRepository {
  _NoopCoachRepo() : super(Dio());
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
    Intl.defaultLocale = 'es_ES';
    await initializeDateFormatting('es_ES');
  });

  group('1. WorkoutHeatmapCard M6: preserves full 112-day backend window on all anchor weekdays', () {
    testWidgets('preserves oldest day (endDate - 111) on Wednesday anchor and mutes out-of-window padding',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      // Wednesday 2026-12-02: 112-day window is [2026-08-13 .. 2026-12-02].
      // Previously aligning right edge to Sunday 2026-12-06 silently dropped 2026-08-13..2026-08-16!
      final anchorEnd = DateTime(2026, 12, 2);
      final oldestInWindow = DateTime(2026, 8, 13);
      final dayBeforeWindow = DateTime(2026, 8, 12);
      final dayAfterWindow = DateTime(2026, 12, 3);
      HeatmapDayItem? selected;

      await _pumpViewport(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: WorkoutHeatmapCard(
              days: [
                HeatmapDayItem(
                  date: oldestInWindow,
                  workoutCount: 1,
                  volumeKg: 5400,
                  totalSets: 14,
                ),
                HeatmapDayItem(
                  date: anchorEnd,
                  workoutCount: 2,
                  volumeKg: 9100,
                  totalSets: 24,
                ),
              ],
              totalWorkouts: 3,
              activeDays: 2,
              longestStreak: 2,
              totalVolumeKg: 14500,
              weeks: 16,
              endDate: anchorEnd,
              onDaySelected: (item) => selected = item,
            ),
          ),
        ),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
      );
      await tester.pumpAndSettle();

      // Oldest window day (2026-08-13) AND anchor end day (2026-12-02) MUST exist & be interactive.
      final oldestFinder = find.byKey(const Key('heatmap_cell_2026-08-13'));
      final endFinder = find.byKey(const Key('heatmap_cell_2026-12-02'));
      expect(oldestFinder, findsOneWidget);
      expect(endFinder, findsOneWidget);

      // Padding days outside [windowStart .. anchorEnd] MUST NOT be interactive cells.
      expect(
        find.byKey(Key('heatmap_cell_${formatHeatmapDateKey(dayBeforeWindow)}')),
        findsNothing,
      );
      expect(
        find.byKey(Key('heatmap_cell_${formatHeatmapDateKey(dayAfterWindow)}')),
        findsNothing,
      );

      // Scroll left to column 0 and tap the oldest day to prove it is genuinely clickable.
      final hScroll = find.byType(SingleChildScrollView).last;
      await tester.drag(hScroll, const Offset(600, 0));
      await tester.pumpAndSettle();
      await tester.ensureVisible(oldestFinder);
      await tester.tap(oldestFinder);
      await tester.pumpAndSettle();

      expect(selected?.dateKey, '2026-08-13');
      expect(selected?.workoutCount, 1);
      expect(find.byKey(const Key('heatmap_detail_pill')), findsOneWidget);
      expect(find.text('13 ago · 1 entreno · 5.4t · 14 series'), findsOneWidget);
      expect(errors, isEmpty);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('preserves exact 112 active cells for Monday, Saturday, and Sunday anchors without overflow',
        (tester) async {
      final cases = <(DateTime anchor, String expectedOldest, String expectedBefore)>[
        (DateTime(2026, 11, 30), '2026-08-11', '2026-08-10'), // Monday (1 leading pad, 6 trailing)
        (DateTime(2026, 12, 5), '2026-08-16', '2026-08-15'), // Saturday (6 leading pad, 1 trailing)
        (DateTime(2026, 11, 15), '2026-07-27', '2026-07-26'), // Sunday (exact 16 cols, 0 pad)
      ];

      for (final c in cases) {
        await _pumpViewport(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: WorkoutHeatmapCard(
                days: const [],
                totalWorkouts: 0,
                activeDays: 0,
                longestStreak: 0,
                totalVolumeKg: 0,
                weeks: 16,
                endDate: c.$1,
              ),
            ),
          ),
          size: const Size(360, 640),
          textScale: 1.25,
          disableAnimations: true,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(Key('heatmap_cell_${c.$2}')),
          findsOneWidget,
          reason: 'Expected oldest day ${c.$2} for anchor ${c.$1}',
        );
        expect(
          find.byKey(Key('heatmap_cell_${formatHeatmapDateKey(c.$1)}')),
          findsOneWidget,
          reason: 'Expected anchor end day ${c.$1}',
        );
        expect(
          find.byKey(Key('heatmap_cell_${c.$3}')),
          findsNothing,
          reason: 'Day before window ${c.$3} must be non-interactive padding',
        );
        expect(tester.takeException(), isNull);
      }
      await _unmount(tester);
    });
  });

  group('2. WorkoutHistoryScreen H9: retry dispatches _refresh() vs _loadMore() accurately', () {
    testWidgets('failed pull-to-refresh retry calls _refresh() even when hasMore == false',
        (tester) async {
      final repo = _ControllableHistoryRepository(hasSecondPage: false);

      await _pumpViewport(
        tester,
        const WorkoutHistoryScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          workoutRepositoryProvider.overrideWithValue(repo),
          trainingHeatmapProvider.overrideWith(
            (ref) async => const TrainingHeatmap(
              weeks: 16,
              startDate: '2026-08-17',
              endDate: '2026-12-04',
              totalWorkouts: 1,
              totalVolumeKg: 7600,
              activeDays: 1,
              longestStreakInWindow: 1,
              bestDayVolumeKg: 7600,
              days: [],
            ),
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text('Fuerza Tren Superior'), findsOneWidget);
      expect(repo.requestedPages, [0]);

      // Verify AppBar title ellipsis & BrandTheme RefreshIndicator
      final appBarTitle = tester.widget<Text>(find.text('Historial'));
      expect(appBarTitle.maxLines, 1);
      expect(appBarTitle.overflow, TextOverflow.ellipsis);
      final refreshIndicator = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      expect(refreshIndicator.color, BrandTheme.defaultBrand.primary);

      // Trigger pull-to-refresh failure while cached items exist & hasMore == false
      repo.failNextPage0 = true;
      await refreshIndicator.onRefresh();
      await tester.pumpAndSettle();

      expect(repo.requestedPages, [0, 0]);
      expect(find.byKey(const Key('history_retry_btn')), findsOneWidget);
      expect(find.text('Error al cargar · Reintentar'), findsOneWidget);

      // Tap retry -> MUST invoke _refresh() (page 0) rather than no-op loadMore()!
      await tester.ensureVisible(find.byKey(const Key('history_retry_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history_retry_btn')));
      await tester.pumpAndSettle();

      expect(repo.requestedPages, [0, 0, 0]);
      expect(find.byKey(const Key('history_retry_btn')), findsNothing);
      expect(find.text('Fuerza Tren Superior'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('failed refresh retries page 0 even when hasMore == true, while failed loadMore retries page 1',
        (tester) async {
      final repo = _ControllableHistoryRepository(hasSecondPage: true);

      await _pumpViewport(
        tester,
        const WorkoutHistoryScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          workoutRepositoryProvider.overrideWithValue(repo),
          trainingHeatmapProvider.overrideWith(
            (ref) async => const TrainingHeatmap(
              weeks: 16,
              startDate: '2026-08-17',
              endDate: '2026-12-04',
              totalWorkouts: 1,
              totalVolumeKg: 7600,
              activeDays: 1,
              longestStreakInWindow: 1,
              bestDayVolumeKg: 7600,
              days: [],
            ),
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(repo.requestedPages, [0]);

      // 1. Fail a pull-to-refresh while hasMore == true -> retry MUST still hit page 0 (NOT page 1!)
      repo.failNextPage0 = true;
      final refreshIndicator = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      await refreshIndicator.onRefresh();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('history_retry_btn')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('history_retry_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history_retry_btn')));
      await tester.pumpAndSettle();
      expect(repo.requestedPages, [0, 0, 0]);
      expect(find.byKey(const Key('history_load_more_btn')), findsOneWidget);

      // 2. Fail loadMore -> retry MUST hit page 1 and load the second workout!
      repo.failNextPage1 = true;
      await tester.ensureVisible(find.byKey(const Key('history_load_more_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history_load_more_btn')));
      await tester.pumpAndSettle();
      expect(repo.requestedPages, [0, 0, 0, 1]);
      expect(find.byKey(const Key('history_retry_btn')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('history_retry_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history_retry_btn')));
      await tester.pumpAndSettle();
      expect(repo.requestedPages, [0, 0, 0, 1, 1]);
      expect(find.text('Pierna Completa'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('3. WorkoutSummaryScreen: reduced-motion pumpAndSettle, WCAG gradient contrast & 360px layout', () {
    testWidgets('completes pumpAndSettle with disableAnimations: true (no runaway repeat/confetti) & uses WCAG ink',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      final brightClubBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFFC53D),
        secondary: const Color(0xFF22D39B),
        isWhiteLabeled: true,
        clubName: 'Solar Gym',
      );

      final result = WorkoutResult(
        workout: Workout(
          id: 500,
          userId: 1,
          durationMinutes: 64,
          totalVolume: 12450,
          sets: [
            WorkoutSet(
              id: 1,
              exerciseId: 10,
              exerciseName: 'Sentadilla con barra',
              muscleGroup: 'QUADRICEPS',
              setNumber: 1,
              weight: 120,
              reps: 5,
              estimated1RM: 140,
            ),
          ],
        ),
        records: const [
          PersonalRecordHit(
            'Sentadilla con barra',
            140.0,
            132.5,
            120.0,
            5,
            verified: true,
            formScore: 95,
          ),
        ],
        rankChanges: const [
          RankChange('QUADRICEPS', 'GOLD_3', 'PLATINUM_1', 120),
          RankChange('GLUTES', 'SILVER_2', 'SILVER_2', 45),
        ],
        newBadges: [
          gam.Badge(
            id: 7,
            code: 'PR_KING',
            name: 'Rompe-Récords',
            description: 'Superaste tu mejor 1RM',
            category: 'STRENGTH',
            unlocked: true,
          ),
        ],
        streak: 6,
        xp: const XpAward(
          total: 320,
          multiplier: 1.5,
          items: [
            XpItem('Entrenamiento completado', 180),
            XpItem('Récord personal', 140),
          ],
          levelBefore: 5,
          levelAfter: 6,
          level: LevelInfo(
            level: 6,
            totalXp: 2450,
            levelXp: 110,
            levelXpNeeded: 400,
          ),
          league: 'GOLD',
        ),
        bossHit: const BossHit(
          id: 91,
          bossId: 12,
          bossName: 'Titán de Hierro',
          bossCurrentHp: 14000,
          bossMaxHp: 50000,
          bossDefeated: false,
          justDefeated: false,
          userId: 1,
          username: 'carvima',
          damage: 2450,
          critical: true,
          verifiedBonus: true,
          headline: '¡Golpe crítico por PR + técnica verificada!',
        ),
      );

      await _pumpViewport(
        tester,
        WorkoutSummaryScreen(result: result),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        brand: brightClubBrand,
      );

      // Must settle cleanly without hanging on confetti or _RankUpCard repeating pulse!
      await tester.pumpAndSettle();

      expect(find.text('¡Has subido de rango!'), findsOneWidget);
      expect(find.text('x1.5'), findsOneWidget);
      expect(find.text('¡NIVEL 6 DESBLOQUEADO!'), findsOneWidget);

      // Multiplier pill on fireGradient must use dark obsidian ink (not white!)
      final multText = tester.widget<Text>(find.text('x1.5'));
      expect(multText.style?.color, pickOnGradient(AppTheme.fireGradient.colors));
      expect(multText.style?.color, AppTheme.background);

      // Hero trophy icon on successGradient must use high-contrast dark obsidian ink
      final heroIcon = tester.widget<Icon>(find.byIcon(Icons.emoji_events_rounded).first);
      expect(heroIcon.color, pickOnGradient(AppTheme.successGradient.colors));
      expect(heroIcon.color, AppTheme.background);

      // Level-up banner on bright yellow club brandGradient must use brand.onBrandGradient
      final levelUpText = tester.widget<Text>(find.text('¡NIVEL 6 DESBLOQUEADO!'));
      expect(levelUpText.style?.color, brightClubBrand.onBrandGradient);

      // Scroll through entire summary at 360px @ 1.25x to verify zero overflow
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pumpAndSettle();

      expect(errors, isEmpty, reason: 'Expected zero RenderFlex overflow at 360x640 @ 1.25x');
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('4. GymWallboardScreen: shimmer skeleton while loading & AnimatedProgressBar', () {
    testWidgets('displays ClubSkeleton shimmer while loading and settles cleanly with disableAnimations: true',
        (tester) async {
      final completer = Completer<WallboardData>();

      await _pumpViewport(
        tester,
        const GymWallboardScreen(orgId: 2),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          webSocketServiceProvider.overrideWith((ref) => _SilentWebSocketService(ref)),
          wallboardProvider.overrideWith((ref, id) => completer.future),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.byType(ClubSkeleton), findsOneWidget);
      expect(find.byType(ShimmerBox), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Resolve with data -> Boss HP bar uses AnimatedProgressBar (zero raw LinearProgressIndicator)
      completer.complete(
        const WallboardData(
          organizationId: 2,
          name: 'Titan Arena',
          tagline: 'Fuerza · IA',
          brandColor: '#7C5CFF',
          secondaryColor: '#00D9FF',
          liveOccupancy: 32,
          maxCapacity: 80,
          occupancyPercent: 40,
          checkInsToday: 60,
          bossFight: BossWallboardData(
            bossId: 44,
            name: 'Coloso de Acero',
            title: 'Jefe Semanal',
            theme: 'FIRE',
            currentHp: 20000,
            maxHp: 50000,
            hpPercent: 40.0,
            defeated: false,
            clubTotalDamage: 30000,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ClubSkeleton), findsNothing);
      expect(find.byType(AnimatedProgressBar), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      final titleText = tester.widget<Text>(find.text('TV Wallboard en Directo'));
      expect(titleText.maxLines, 1);
      expect(titleText.overflow, TextOverflow.ellipsis);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('5. WelcomeScreen: reduced motion across all 5 slides & WCAG gradient contrast', () {
    testWidgets('passes pumpAndSettle with disableAnimations: true and renders high-contrast gradient labels',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      final brightClubBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFFC53D),
        secondary: const Color(0xFF00D9FF),
        isWhiteLabeled: true,
        clubName: 'Gold Athletics',
      );

      await _pumpViewport(
        tester,
        const WelcomeScreen(replay: true),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        brand: brightClubBrand,
      );
      await tester.pumpAndSettle();

      // Slide 0: '96% ✓' on successGradient must use obsidian dark ink
      final pill96 = tester.widget<Text>(find.text('96% ✓'));
      expect(pill96.style?.color, pickOnGradient(AppTheme.successGradient.colors));
      expect(pill96.style?.color, AppTheme.background);

      // Slide 1: QR badge on BrandTheme brandGradient uses brand.onBrandGradient
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      final qrIcon = tester.widget<Icon>(find.byIcon(Icons.qr_code_2_rounded));
      expect(qrIcon.color, brightClubBrand.onBrandGradient);

      // Slide 2: Wellness 3D
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();

      // Slide 3: Boss Fight fire icon uses obsidian ink on fireGradient + AnimatedProgressBar
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      final fireIcon = tester.widget<Icon>(find.byIcon(Icons.local_fire_department_rounded));
      expect(fireIcon.color, pickOnGradient(AppTheme.fireGradient.colors));
      expect(fireIcon.color, AppTheme.background);
      expect(find.byType(AnimatedProgressBar), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      // Slide 4: Athlete Card
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Entendido'), findsOneWidget);

      expect(errors, isEmpty);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('6. FormScannerScreen: BrandTheme wiring & IconButton tooltip completeness', () {
    testWidgets('wires BrandTheme on primary CTAs and provides tooltip on ask-sheet send IconButton',
        (tester) async {
      final brightClubBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFFC53D),
        secondary: const Color(0xFF00D9FF),
        isWhiteLabeled: true,
        clubName: 'Gold Lab',
      );

      await _pumpViewport(
        tester,
        const FormScannerScreen(
          args: FormScannerArgs(
            exerciseName: 'Sentadilla con barra',
            startInSimulator: true,
          ),
        ),
        size: const Size(360, 640),
        textScale: 1.0,
        disableAnimations: true,
        brand: brightClubBrand,
        overrides: [
          coachRepositoryProvider.overrideWithValue(_NoopCoachRepo()),
        ],
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Verify Hablar button text uses brand.onBrandGradient
      final talkText = tester.widget<Text>(find.text('Hablar'));
      expect(talkText.style?.color, brightClubBrand.onBrandGradient);

      // Verify every mounted IconButton has a non-empty tooltip
      for (final widget in tester.widgetList<IconButton>(find.byType(IconButton))) {
        expect(widget.tooltip, isNotNull);
        expect(widget.tooltip!.trim(), isNotEmpty);
      }

      // Open Ask Sheet -> verify send IconButton has tooltip 'Enviar pregunta'
      await tester.tap(find.byTooltip('Preguntar por texto / chips'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byTooltip('Enviar pregunta'), findsOneWidget);
      for (final widget in tester.widgetList<IconButton>(find.byType(IconButton))) {
        expect(widget.tooltip, isNotNull);
        expect(widget.tooltip!.trim(), isNotEmpty);
      }

      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('7. TechniqueSheet: AnimatedProgressBar on Strength Standards strip', () {
    testWidgets('uses AnimatedProgressBar (zero raw LinearProgressIndicator) at 360x640 @ 1.25x',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      const standards = StrengthStandards(
        bodyWeightKg: 80.0,
        overallScore: 78,
        overallTier: 'INTERMEDIATE',
        powerTotalKg: 420.0,
        dotsScore: 295.0,
        lifts: [
          LiftStandard(
            liftKey: 'SQUAT',
            liftName: 'Sentadilla con barra',
            muscleGroup: 'QUADRICEPS',
            best1RmKg: 140.0,
            bodyWeightRatio: 1.75,
            tier: 'INTERMEDIATE',
            nextTierName: 'ADVANCED',
            kgToNextTier: 16.0,
            tierProgressPct: 72.0,
            verified: true,
          ),
        ],
      );

      await _pumpViewport(
        tester,
        Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showTechniqueSheet(
                  ctx,
                  exerciseId: 10,
                  name: 'Sentadilla con barra',
                  muscleGroup: 'QUADRICEPS',
                  category: 'COMPOUND',
                ),
                child: const Text('Ver técnica'),
              ),
            ),
          ),
        ),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          progressionProvider.overrideWith((ref, id) async => const []),
          strengthStandardsProvider.overrideWith((ref) async => standards),
        ],
      );

      await tester.tap(find.text('Ver técnica'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('technique_strength_standard_strip')), findsOneWidget);
      expect(find.byType(AnimatedProgressBar), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(errors, isEmpty);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('8. Deep Review Regression Attacks (DST, Concurrency, 360px Overflow, WCAG AA Contrast & Reduced Motion)', () {
    testWidgets('WorkoutHeatmapCard preserves exact 112 cells across all 7 weekdays, DST transitions, and 4/52 weeks at 320px',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      // All 7 anchor weekdays (Mon 2026-11-30 .. Sun 2026-12-06) + spring & fall DST crossings
      final anchors = <DateTime>[
        DateTime(2026, 11, 30), // Mon
        DateTime(2026, 12, 1), // Tue
        DateTime(2026, 12, 2), // Wed
        DateTime(2026, 12, 3), // Thu
        DateTime(2026, 12, 4), // Fri
        DateTime(2026, 12, 5), // Sat
        DateTime(2026, 12, 6), // Sun
        DateTime(2026, 4, 15), // Spans Mar 29 DST spring-forward
        DateTime(2026, 11, 2), // Spans Oct 25 DST fall-back
      ];

      for (final anchor in anchors) {
        await _pumpViewport(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: WorkoutHeatmapCard(
                days: const [],
                totalWorkouts: 0,
                activeDays: 0,
                longestStreak: 0,
                totalVolumeKg: 0,
                weeks: 16,
                endDate: anchor,
              ),
            ),
          ),
          size: const Size(360, 640),
          textScale: 1.25,
          disableAnimations: true,
        );
        await tester.pumpAndSettle();

        final activeCellCount = tester
            .widgetList<GestureDetector>(find.byType(GestureDetector))
            .where((g) => g.key is ValueKey<String> && (g.key! as ValueKey<String>).value.startsWith('heatmap_cell_'))
            .length;
        expect(
          activeCellCount,
          112,
          reason: 'Anchor $anchor must expose all 112 interactive backend window cells',
        );

        // Verify every single day in [anchor - 111 .. anchor] exists
        for (var offset = 0; offset < 112; offset++) {
          final day = DateTime(anchor.year, anchor.month, anchor.day - offset);
          expect(
            find.byKey(Key('heatmap_cell_${formatHeatmapDateKey(day)}')),
            findsOneWidget,
            reason: 'Missing cell ${formatHeatmapDateKey(day)} for anchor $anchor',
          );
        }
        expect(tester.takeException(), isNull);
      }

      // Extreme weeks (4 & 52) on ultra-compact 320px viewport
      for (final w in const [4, 52]) {
        await _pumpViewport(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: WorkoutHeatmapCard(
                days: const [],
                totalWorkouts: 0,
                activeDays: 0,
                longestStreak: 0,
                totalVolumeKg: 0,
                weeks: w,
                endDate: DateTime(2026, 11, 2),
              ),
            ),
          ),
          size: const Size(320, 568),
          textScale: 1.25,
          disableAnimations: true,
        );
        await tester.pumpAndSettle();
        final activeCellCount = tester
            .widgetList<GestureDetector>(find.byType(GestureDetector))
            .where((g) => g.key is ValueKey<String> && (g.key! as ValueKey<String>).value.startsWith('heatmap_cell_'))
            .length;
        expect(activeCellCount, w * 7);
        expect(tester.takeException(), isNull);
      }

      FlutterError.onError = prevHandler;
      expect(errors, isEmpty);
      await _unmount(tester);
    });

    testWidgets('WorkoutHistoryScreen prevents in-flight refresh race from corrupting retry and deduplicates double-tap retry',
        (tester) async {
      final repo = _ControllableHistoryRepository(hasSecondPage: true);

      await _pumpViewport(
        tester,
        const WorkoutHistoryScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          workoutRepositoryProvider.overrideWithValue(repo),
          trainingHeatmapProvider.overrideWith(
            (ref) async => const TrainingHeatmap(
              weeks: 16,
              startDate: '2026-08-17',
              endDate: '2026-12-04',
              totalWorkouts: 1,
              totalVolumeKg: 7600,
              activeDays: 1,
              longestStreakInWindow: 1,
              bestDayVolumeKg: 7600,
              days: [],
            ),
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(repo.requestedPages, [0]);

      // Start a slow refresh that will fail, and try tapping "Cargar más" while refresh is in flight
      final failGate = Completer<void>();
      repo.page0Gate = failGate;
      repo.failNextPage0 = true;

      final refreshIndicator = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      final refreshFuture = refreshIndicator.onRefresh();
      await tester.pump();

      // Attempt tapping load-more while refresh is in flight (must be ignored / disabled!)
      final loadMoreFinder = find.byKey(const Key('history_load_more_btn'));
      if (loadMoreFinder.evaluate().isNotEmpty) {
        await tester.ensureVisible(loadMoreFinder);
        await tester.pump();
        await tester.tap(loadMoreFinder, warnIfMissed: false);
        await tester.pump();
      }

      // Now let the refresh fail
      failGate.complete();
      await refreshFuture;
      await tester.pumpAndSettle();

      expect(repo.requestedPages, [0, 0]);
      expect(find.byKey(const Key('history_retry_btn')), findsOneWidget);

      // Double-tap retry while slow retry is in flight -> must show 'Reintentando…' and ONLY issue ONE page-0 request!
      final retryGate = Completer<void>();
      repo.page0Gate = retryGate;
      await tester.ensureVisible(find.byKey(const Key('history_retry_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history_retry_btn')));
      await tester.pump();
      expect(find.text('Reintentando…'), findsOneWidget);

      // Second tap immediately while retry is in flight should NOT trigger a duplicate request
      if (find.byKey(const Key('history_retry_btn')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('history_retry_btn')), warnIfMissed: false);
        await tester.pump();
      }

      retryGate.complete();
      await tester.pumpAndSettle();

      expect(
        repo.requestedPages,
        [0, 0, 0],
        reason: 'Retry after failed refresh must dispatch a single page-0 refresh, never page-1 or duplicate page-0',
      );
      expect(find.byKey(const Key('history_retry_btn')), findsNothing);
      expect(find.text('Reintentando…'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('WorkoutSummaryScreen renders 5-digit XP + multiplier + long verified PR at 360x640 @ 1.35x with zero overflow',
        (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      final result = WorkoutResult(
        workout: Workout(
          id: 501,
          userId: 1,
          durationMinutes: 95,
          totalVolume: 28450,
          sets: [
            WorkoutSet(
              id: 1,
              exerciseId: 10,
              exerciseName: 'Press de banca inclinado con mancuernas',
              muscleGroup: 'CHEST',
              setNumber: 1,
              weight: 100,
              reps: 8,
              estimated1RM: 126.7,
            ),
          ],
        ),
        records: const [
          PersonalRecordHit(
            'Press de banca inclinado con mancuernas',
            126.7,
            120.0,
            100.0,
            8,
            verified: true,
            formScore: 96,
          ),
        ],
        rankChanges: const [
          RankChange('CHEST', 'PLATINUM_3', 'DIAMOND', 180),
        ],
        newBadges: const [],
        streak: 14,
        xp: const XpAward(
          total: 12500,
          multiplier: 2.5,
          items: [
            XpItem('Entrenamiento épico de hipertrofia', 8500),
            XpItem('Récord personal verificado con Spotter IA', 4000),
          ],
          levelBefore: 41,
          levelAfter: 42,
          level: LevelInfo(
            level: 42,
            totalXp: 85000,
            levelXp: 12500,
            levelXpNeeded: 20000,
          ),
          league: 'DIAMOND',
        ),
      );

      await _pumpViewport(
        tester,
        WorkoutSummaryScreen(result: result),
        size: const Size(360, 640),
        textScale: 1.35,
        disableAnimations: true,
      );
      await tester.pumpAndSettle();

      expect(find.text('12500'), findsOneWidget);
      expect(find.text('x2.5'), findsOneWidget);
      FlutterError.onError = prevHandler;
      expect(errors, isEmpty, reason: 'Expected zero RenderFlex overflow with 5-digit XP @ 1.35x: $errors');
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('FormScannerScreen active _HudIconButton meets WCAG AA >= 4.5:1 across default & white-label brands and rest-timer HUD has tooltips',
        (tester) async {
      final brands = <BrandTheme?>[
        null, // default CarviGym purple (#7C5CFF)
        BrandTheme.fromColors(
          primary: const Color(0xFFFFC53D),
          secondary: const Color(0xFF00D9FF),
          isWhiteLabeled: true,
          clubName: 'Solar Club',
        ),
        BrandTheme.fromColors(
          primary: const Color(0xFFD91E36),
          secondary: const Color(0xFFFFB800),
          isWhiteLabeled: true,
          clubName: 'Crimson Club',
        ),
      ];

      for (final clubBrand in brands) {
        await _pumpViewport(
          tester,
          const FormScannerScreen(
            args: FormScannerArgs(
              exerciseName: 'Sentadilla con barra',
              startInSimulator: true,
            ),
          ),
          size: const Size(360, 640),
          textScale: 1.0,
          disableAnimations: true,
          brand: clubBrand,
          overrides: [
            coachRepositoryProvider.overrideWithValue(_NoopCoachRepo()),
          ],
        );
        await tester.pump(const Duration(milliseconds: 250));

        // Active voice HUD button ('Silenciar voz') over black Scaffold
        final voiceTooltip = find.byTooltip('Silenciar voz');
        expect(voiceTooltip, findsOneWidget);
        final container = tester.widget<Container>(
          find.descendant(of: voiceTooltip, matching: find.byType(Container)).first,
        );
        final icon = tester.widget<Icon>(
          find.descendant(of: voiceTooltip, matching: find.byType(Icon)).first,
        );
        final rawBg = (container.decoration! as BoxDecoration).color!;
        final compositedOnBlack = Color.alphaBlend(rawBg, Colors.black);
        final compositedOnWhite = Color.alphaBlend(rawBg, Colors.white);
        final ratioDark = contrastRatio(icon.color!, compositedOnBlack);
        final ratioLight = contrastRatio(icon.color!, compositedOnWhite);
        expect(
          ratioDark,
          greaterThanOrEqualTo(4.5),
          reason: 'Active HUD icon contrast ($ratioDark) over black camera for ${clubBrand?.clubName ?? 'default'} must meet WCAG AA >= 4.5:1',
        );
        expect(
          ratioLight,
          greaterThanOrEqualTo(4.5),
          reason: 'Active HUD icon contrast ($ratioLight) over bright camera for ${clubBrand?.clubName ?? 'default'} must meet WCAG AA >= 4.5:1',
        );

        if (clubBrand == null) {
          // Start active rest timer and confirm both HUD chip controls have Tooltips
          final containerScope = ProviderScope.containerOf(
            tester.element(find.byType(FormScannerScreen)),
          );
          containerScope.read(restTimerProvider.notifier).start(90);
          await tester.pump();
          expect(find.byTooltip('Añadir 30 segundos'), findsOneWidget);
          expect(find.byTooltip('Detener descanso'), findsOneWidget);
          containerScope.read(restTimerProvider.notifier).stop();
          await tester.pump();
        }

        expect(tester.takeException(), isNull);
        await _unmount(tester);
      }
    });

    testWidgets('WelcomeScreen jumps immediately on Siguiente when disableAnimations: true',
        (tester) async {
      await _pumpViewport(
        tester,
        const WelcomeScreen(replay: true),
        size: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Siguiente'));
      // Single frame pump (no 450ms scroll animation!) should immediately show Slide 1
      await tester.pump();
      expect(find.text('PASE QR DE ACCESO'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });
}
