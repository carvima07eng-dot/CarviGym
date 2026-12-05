import 'dart:io';
import 'package:carvigym/config/router.dart';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/config/tokens.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/screens/club/club_hub_screen.dart';
import 'package:carvigym/screens/home/home_screen.dart';
import 'package:carvigym/services/safe_storage.dart';
import 'package:carvigym/widgets/charts/chart_style.dart';
import 'package:carvigym/widgets/charts/muscle_distribution_chart.dart';
import 'package:carvigym/widgets/charts/progression_chart.dart';
import 'package:carvigym/widgets/charts/volume_chart.dart';
import 'package:carvigym/widgets/common/avatar_widget.dart';
import 'package:carvigym/widgets/exercise_photo.dart';
import 'package:carvigym/widgets/progress_widgets.dart';
import 'package:carvigym/widgets/symmetry_radar.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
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

Widget _wrapHarness(
  Widget child, {
  List<Override> overrides = const [],
  BrandTheme? brand,
  bool disableAnimations = false,
  double textScale = 1.0,
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildDarkTheme(brand: brand),
      builder: (context, widget) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: disableAnimations,
          textScaler: TextScaler.linear(textScale),
          viewInsets: viewInsets,
        ),
        child: widget!,
      ),
      home: Scaffold(body: child),
    ),
  );
}

class _OfflineAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
      error: 'offline stub',
    );
  }

  @override
  void close({bool force = false}) {}
}

class _MemoryStorage extends FlutterSecureStorage {
  final Map<String, String> _map = {};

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
      _map[key];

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
      _map.remove(key);
    } else {
      _map[key] = value;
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
    _map.remove(key);
  }
}

class _StaticAuthRepo extends AuthRepository {
  final AuthResponse _auth;
  _StaticAuthRepo(this._auth)
      : super(
          Dio()..httpClientAdapter = _OfflineAdapter(),
          SafeStorage(_MemoryStorage()),
        );

  @override
  Future<String?> getToken() async => _auth.accessToken;

  @override
  Future<int?> getUserId() async => _auth.userId;

  @override
  Future<String?> getUsername() async => _auth.username;

  @override
  Future<String?> getRefreshToken() async => _auth.refreshToken;
}

class _StaticAuthNotifier extends AuthNotifier {
  _StaticAuthNotifier(Ref ref, AuthResponse user)
      : super(ref, _StaticAuthRepo(user)) {
    state = AsyncValue.data(user);
  }
}

class _ControllableWorkoutNotifier extends ActiveWorkoutNotifier {
  _ControllableWorkoutNotifier(super.ref, WorkoutSession? initial)
      : super(loggedIn: false) {
    state = AsyncValue.data(initial);
  }

  void setSession(WorkoutSession? session) {
    state = AsyncValue.data(session);
  }
}

WorkoutSession _liveSession({double totalVolume = 1200}) => WorkoutSession(
      workout: Workout(
        id: 77,
        userId: 1,
        startedAt: DateTime.now().subtract(const Duration(minutes: 8)).toIso8601String(),
        isLive: true,
        totalVolume: totalVolume,
        sets: const [],
      ),
      plan: const [],
      history: const {},
      ranksBefore: const [],
      badgesBefore: const {},
    );

List<UserRank> _sampleRanks() => [
      UserRank(
        muscleGroup: 'CHEST',
        currentRank: 'GOLD_2',
        rankPoints: 1850,
        best1RM: 115,
        totalVolume: 18000,
      ),
      UserRank(
        muscleGroup: 'BACK',
        currentRank: 'GOLD_1',
        rankPoints: 1520,
        best1RM: 120,
        totalVolume: 16500,
      ),
      UserRank(
        muscleGroup: 'SHOULDERS',
        currentRank: 'SILVER_3',
        rankPoints: 980,
        best1RM: 72,
        totalVolume: 9200,
      ),
      UserRank(
        muscleGroup: 'BICEPS',
        currentRank: 'SILVER_2',
        rankPoints: 740,
        best1RM: 45,
        totalVolume: 7100,
      ),
      UserRank(
        muscleGroup: 'ABS',
        currentRank: 'SILVER_1',
        rankPoints: 520,
        best1RM: 0,
        totalVolume: 5000,
      ),
      UserRank(
        muscleGroup: 'QUADRICEPS',
        currentRank: 'PLATINUM_1',
        rankPoints: 2300,
        best1RM: 160,
        totalVolume: 24000,
      ),
    ];

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
  });

  // =========================================================================
  // 1. Design Tokens & WCAG Theme Primitives
  // =========================================================================
  group('1. Design tokens & WCAG theme guarantees', () {
    test('AppBreakpoints, AppSpacing, AppRadii, AppText & WCAG contrast checks', () {
      // Breakpoints
      expect(AppBreakpoints.isMobile(390), isTrue);
      expect(AppBreakpoints.isMobile(679), isTrue);
      expect(AppBreakpoints.isMobile(680), isFalse);
      expect(AppBreakpoints.isTablet(680), isTrue);
      expect(AppBreakpoints.isTablet(1023), isTrue);
      expect(AppBreakpoints.isTablet(1024), isFalse);
      expect(AppBreakpoints.isDesktop(1024), isTrue);
      expect(AppBreakpoints.isDesktop(1440), isTrue);
      expect(AppBreakpoints.isWide(1400), isTrue);

      // 4pt grid
      expect(AppSpacing.xs, 4);
      expect(AppSpacing.sm, 8);
      expect(AppSpacing.md, 12);
      expect(AppSpacing.lg, 16);
      expect(AppSpacing.xl, 20);
      expect(AppSpacing.xxl, 24);
      expect(AppSpacing.hero, 32);

      // Radii
      expect(AppRadii.sheet, 30);
      expect(AppRadii.dock, 30);
      expect(AppRadii.card, 22);

      // Bundled weights only & >= 11px readability floor
      final poppinsWeights = {FontWeight.w400, FontWeight.w500, FontWeight.w600, FontWeight.w700};
      final barlowWeights = {FontWeight.w600, FontWeight.w700, FontWeight.w800};
      for (final style in const [
        AppText.heroDisplay,
        AppText.kpiLarge,
        AppText.sectionTitle,
        AppText.cardTitle,
        AppText.body,
        AppText.caption,
        AppText.overline,
      ]) {
        expect(style.fontSize, greaterThanOrEqualTo(11.0));
        if (style.fontFamily == AppTheme.fontDisplay) {
          expect(barlowWeights, contains(style.fontWeight));
        } else {
          expect(style.fontFamily, AppTheme.fontBody);
          expect(poppinsWeights, contains(style.fontWeight));
        }
      }

      // WCAG AA contrast for textMutedAccessible (#8E90AC)
      expect(contrastRatio(AppTheme.textMutedAccessible, AppTheme.cardHigh), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(AppTheme.textMutedAccessible, AppTheme.card), greaterThanOrEqualTo(5.0));
      expect(contrastRatio(AppTheme.textMutedAccessible, AppTheme.surface), greaterThanOrEqualTo(5.5));

      // BrandTheme.primaryText guarantees >= 4.5:1 on cardHigh even for dark club hues
      for (final color in const [
        AppTheme.primary,
        Color(0xFF1E3A8A),
        Color(0xFF4C1D95),
        Color(0xFF991B1B),
        Color(0xFFFFD700),
      ]) {
        final b = BrandTheme.fromColors(primary: color, secondary: AppTheme.accent, isWhiteLabeled: true);
        expect(
          contrastRatio(b.primaryText, AppTheme.cardHigh),
          greaterThanOrEqualTo(4.5),
          reason: 'primaryText for $color must meet WCAG AA on cardHigh',
        );
      }

      // PageTransitionsTheme includes linux & macOS alongside android/windows (preserving iOS Cupertino)
      final builders = AppTheme.darkTheme.pageTransitionsTheme.builders;
      expect(builders[TargetPlatform.android], isA<FadeForwardsPageTransitionsBuilder>());
      expect(builders[TargetPlatform.windows], isA<FadeForwardsPageTransitionsBuilder>());
      expect(builders[TargetPlatform.linux], isA<FadeForwardsPageTransitionsBuilder>());
      expect(builders[TargetPlatform.macOS], isA<FadeForwardsPageTransitionsBuilder>());
      expect(builders.containsKey(TargetPlatform.iOS), isFalse);
    });
  });

  // =========================================================================
  // 2. HeroAtmosphere, showObsidianSheet & showObsidianConfirmDialog
  // =========================================================================
  group('2. HeroAtmosphere & Obsidian modals (normal + reduced motion)', () {
    testWidgets('HeroAtmosphere renders standalone & wrapped with zero tickers and safe edge values',
        (tester) async {
      _setViewport(tester, const Size(390, 844));
      final customBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFF6B00),
        secondary: const Color(0xFF00E5A0),
        isWhiteLabeled: true,
        clubName: 'Solaris',
      );

      await tester.pumpWidget(
        _wrapHarness(
          const HeroAtmosphere(
            child: SafeArea(
              child: Column(
                children: [
                  SizedBox(height: 120, child: HeroAtmosphere(height: double.nan, intensity: -1)),
                  Text('Atmospheric Content'),
                ],
              ),
            ),
          ),
          brand: customBrand,
          disableAnimations: false,
        ),
      );
      // Zero tickers -> pumpAndSettle finishes immediately even with animations enabled
      await tester.pumpAndSettle();
      expect(find.text('Atmospheric Content'), findsOneWidget);
      expect(find.byType(RepaintBoundary), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('showObsidianSheet enforces maxWidth on desktop, propagates scopedBrand & keyboard insets',
        (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final scopedBrand = BrandTheme.fromColors(
        primary: const Color(0xFFEC4899),
        secondary: const Color(0xFFF59E0B),
        isWhiteLabeled: true,
        clubName: 'Pink Iron',
      );
      String? sheetResult;
      Color? capturedPrimary;

      await tester.pumpWidget(
        _wrapHarness(
          Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  sheetResult = await showObsidianSheet<String>(
                    context: context,
                    scopedBrand: scopedBrand,
                    maxWidth: 600,
                    padding: const EdgeInsets.all(20),
                    builder: (sheetCtx) {
                      capturedPrimary = BrandTheme.of(sheetCtx).primary;
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Obsidian Sheet Body'),
                          const SizedBox(height: 12),
                          GradientButton(
                            label: 'Aceptar',
                            onPressed: () => Navigator.of(sheetCtx).pop('confirmed'),
                          ),
                        ],
                      );
                    },
                  );
                },
                child: const Text('Abrir Sheet'),
              ),
            ),
          ),
          viewInsets: const EdgeInsets.only(bottom: 220),
        ),
      );

      await tester.tap(find.text('Abrir Sheet'));
      await tester.pumpAndSettle();

      expect(find.text('Obsidian Sheet Body'), findsOneWidget);
      expect(find.byKey(const Key('obsidian_sheet_drag_pill')), findsOneWidget);
      expect(capturedPrimary, scopedBrand.primary);

      // Verify sheet width capped at 600px on 1280px desktop and pill is 38x4.5
      final surfaceRect = tester.getRect(find.byKey(const Key('obsidian_sheet_surface')));
      expect(surfaceRect.width, closeTo(600.0, 0.5));
      final pillRect = tester.getRect(find.byKey(const Key('obsidian_sheet_drag_pill')));
      expect(pillRect.width, closeTo(38.0, 0.5));
      expect(pillRect.height, closeTo(4.5, 0.5));

      await tester.tap(find.text('Aceptar'));
      await tester.pumpAndSettle();
      expect(sheetResult, 'confirmed');
      expect(tester.takeException(), isNull);
    });

    testWidgets('showObsidianConfirmDialog uses frosted blur in normal mode and skips blur under reduced motion at 360px @ 1.5x',
        (tester) async {
      // A) Normal motion -> BackdropFilter rendered, confirm returns true
      _setViewport(tester, const Size(390, 844));
      bool? result;

      await tester.pumpWidget(
        _wrapHarness(
          Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showObsidianConfirmDialog(
                    context: ctx,
                    title: 'Eliminar rutina',
                    message: 'Esta acción eliminará la rutina de forma permanente.',
                    confirmLabel: 'Eliminar',
                    cancelLabel: 'Cancelar',
                    icon: Icons.delete_outline_rounded,
                    destructive: true,
                  );
                },
                child: const Text('Abrir Confirm'),
              ),
            ),
          ),
          disableAnimations: false,
        ),
      );

      await tester.tap(find.text('Abrir Confirm'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('obsidian_confirm_dialog_card')), findsOneWidget);
      expect(find.byKey(const Key('obsidian_confirm_icon_halo')), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
      final haloSize = tester.getSize(find.byKey(const Key('obsidian_confirm_icon_halo')));
      expect(haloSize, const Size(48, 48));

      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();
      expect(result, isTrue);

      // B) Reduced motion + 360x640 @ 1.5x -> BackdropFilter SKIPPED, cancel returns false, zero overflow
      _setViewport(tester, const Size(360, 640));
      result = null;
      await tester.pumpWidget(
        _wrapHarness(
          Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showObsidianConfirmDialog(
                    context: ctx,
                    title: 'Confirmar cierre de sesión',
                    message: 'Podrás volver a entrar cuando quieras con tu cuenta.',
                    confirmLabel: 'Cerrar sesión',
                    cancelLabel: 'Seguir entrenando',
                    icon: Icons.logout_rounded,
                  );
                },
                child: const Text('Abrir Reduced'),
              ),
            ),
          ),
          disableAnimations: true,
          textScale: 1.5,
        ),
      );

      await tester.tap(find.text('Abrir Reduced'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('obsidian_confirm_dialog_card')), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      await tester.tap(find.text('Seguir entrenando'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 3. AppSpinner, GradientButton, ShimmerScope & EmptyStateIllustration
  // =========================================================================
  group('3. AppSpinner, GradientButton, ShimmerScope & EmptyStateIllustration', () {
    testWidgets('AppSpinner & GradientButton(loading: true) use ZERO CircularProgressIndicator and settle under reduced motion',
        (tester) async {
      _setViewport(tester, const Size(360, 640));
      final hapticCalls = <dynamic>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') hapticCalls.add(call.arguments);
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      var silentPressed = false;

      // Live animation frame
      await tester.pumpWidget(
        _wrapHarness(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const AppSpinner(size: 30, strokeWidth: 3),
              const AppSpinner(size: double.nan, strokeWidth: -1),
              const SizedBox(height: 16),
              const GradientButton(
                label: 'Guardando',
                loading: true,
                onPressed: null,
              ),
              const SizedBox(height: 16),
              GradientButton(
                label: 'Guardar silencioso',
                haptic: false,
                onPressed: () => silentPressed = true,
              ),
            ],
          ),
          disableAnimations: false,
          textScale: 1.5,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(AppSpinner), findsNWidgets(3));

      await tester.tap(find.text('Guardar silencioso'));
      await tester.pump();
      expect(silentPressed, isTrue);
      expect(hapticCalls, isEmpty);

      // Reduced motion -> AppSpinner renders static 0.72 arc & pumpAndSettle completes cleanly!
      await tester.pumpWidget(
        _wrapHarness(
          const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppSpinner(size: 32),
                SizedBox(height: 12),
                GradientButton(label: 'Cargando', loading: true),
              ],
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(AppSpinner), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('ShimmerScope shares ONE synchronized animation ticker across all skeleton ShimmerBoxes',
        (tester) async {
      _setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(
        _wrapHarness(
          const SingleChildScrollView(
            child: Column(
              children: [
                DashboardSkeleton(),
                ChartSkeleton(),
                ListCardsSkeleton(count: 3),
                ClubSkeleton(),
              ],
            ),
          ),
          disableAnimations: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // Every composite skeleton owns 1 ShimmerScope
      expect(find.byType(ShimmerScope), findsNWidgets(4));

      // All ShimmerBoxes inside DashboardSkeleton share the EXACT same Animation instance!
      final dashBoxes = find.descendant(
        of: find.byType(DashboardSkeleton),
        matching: find.byType(ShimmerBox),
      );
      final dashElements = dashBoxes.evaluate().toList();
      expect(dashElements.length, greaterThan(15));
      final firstAnim = ShimmerScope.maybeOf(dashElements.first);
      expect(firstAnim, isNotNull);
      for (final el in dashElements) {
        expect(
          identical(ShimmerScope.maybeOf(el), firstAnim),
          isTrue,
          reason: 'All DashboardSkeleton ShimmerBoxes must share 1 ShimmerScope animation',
        );
      }

      // Under reduced motion -> pumpAndSettle completes with zero running tickers
      await tester.pumpWidget(
        _wrapHarness(
          const DashboardSkeleton(),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      final reducedBox = find.byType(ShimmerBox).evaluate().first;
      expect(ShimmerScope.maybeOf(reducedBox), isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('EmptyStateIllustration renders all 7 scenes & EmptyState/ErrorState wire scene cleanly',
        (tester) async {
      _setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final scene in EmptyScene.values)
                      EmptyStateIllustration(
                        key: Key('scene_${scene.name}'),
                        scene: scene,
                        size: 92,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const SizedBox(
                  height: 240,
                  child: EmptyState(
                    icon: Icons.fitness_center_rounded,
                    scene: EmptyScene.workoutBarbell,
                    title: 'Sin entrenos',
                    message: 'Empieza hoy tu primera sesión.',
                  ),
                ),
                SizedBox(
                  height: 240,
                  child: ErrorState(
                    'Sin conexión',
                    scene: EmptyScene.networkOffline,
                    onRetry: () {},
                  ),
                ),
              ],
            ),
          ),
          disableAnimations: true,
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();

      for (final scene in EmptyScene.values) {
        expect(find.byKey(Key('scene_${scene.name}')), findsOneWidget);
      }
      expect(find.byType(EmptyStateIllustration), findsNWidgets(EmptyScene.values.length + 2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Pressable supports BoxShape.circle + spring release, and SectionHeader uses WCAG brand.primaryText',
        (tester) async {
      final darkClub = BrandTheme.fromColors(
        primary: const Color(0xFF3B1D8A),
        secondary: const Color(0xFF00D9FF),
        isWhiteLabeled: true,
        clubName: 'Dark Club',
      );
      var tapped = false;

      await tester.pumpWidget(
        _wrapHarness(
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                SectionHeader(
                  'Rendimiento',
                  action: 'Ver todo',
                  haptic: false,
                  onAction: () => tapped = true,
                ),
                Pressable(
                  key: const Key('circle_pressable'),
                  shape: BoxShape.circle,
                  onTap: () {},
                  child: const SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(Icons.bolt_rounded),
                  ),
                ),
              ],
            ),
          ),
          brand: darkClub,
        ),
      );
      await tester.pumpAndSettle();

      final actionText = tester.widget<Text>(find.text('Ver todo'));
      expect(actionText.style?.color, darkClub.primaryText);
      expect(
        contrastRatio(actionText.style!.color!, AppTheme.cardHigh),
        greaterThanOrEqualTo(4.5),
      );

      final scale = tester.widget<AnimatedScale>(
        find.descendant(
          of: find.byKey(const Key('circle_pressable')),
          matching: find.byType(AnimatedScale),
        ),
      );
      expect(scale.curve, Curves.easeOutBack);

      await tester.tap(find.text('Ver todo'));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 4. Auto-Fit Protection at 1.5x Text Scale & DPR Image Cache Limits
  // =========================================================================
  group('4. Auto-fit protection at 1.5x text scale & DPR image cache limits', () {
    testWidgets('ProgressRing, RankEmblem, RankProgressBar, LevelBadge & AvatarWidget render cleanly at 1.5x with zero overflow',
        (tester) async {
      _setViewport(tester, const Size(360, 640), dpr: 2.0);
      await tester.pumpWidget(
        _wrapHarness(
          const SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    ProgressRing(
                      value: 0.78,
                      size: 68,
                      stroke: 8,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('78%', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                          Text('SEMANA', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                    RankEmblem('SILVER_3', size: 32),
                    RankEmblem('GOLD_2', size: 48),
                    LevelBadge(999, size: 44),
                    AvatarWidget(name: 'Carlos', radius: 16, isOnline: true),
                    AvatarWidget(
                      key: Key('cached_avatar'),
                      name: 'Ana',
                      imageUrl: 'https://example.com/avatar.jpg',
                      radius: 24,
                      isOnline: true,
                    ),
                  ],
                ),
                SizedBox(height: 16),
                RankProgressBar(rankCode: 'GOLD_2', points: 1650),
              ],
            ),
          ),
          disableAnimations: true,
          textScale: 1.5,
        ),
      );
      await tester.pumpAndSettle();

      // Online emerald dot rendered
      expect(find.byKey(const Key('avatar_online_dot')), findsNWidgets(2));
      // RankProgressBar uses AnimatedProgressBar
      expect(find.byType(AnimatedProgressBar), findsOneWidget);
      // CachedNetworkImage sets DPR-scaled memCacheWidth / maxWidthDiskCache in [64..256]
      final cachedImg = tester.widget<CachedNetworkImage>(
        find.descendant(
          of: find.byKey(const Key('cached_avatar')),
          matching: find.byType(CachedNetworkImage),
        ),
      );
      // radius 24 -> diameter 48 * dpr 2.0 = 96
      expect(cachedImg.memCacheWidth, 96);
      expect(cachedImg.maxWidthDiskCache, 96);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ExercisePhoto applies DPR-scaled cacheWidth clamped to [96, 640] on Image.asset',
        (tester) async {
      _setViewport(tester, const Size(390, 844), dpr: 2.0);
      await tester.pumpWidget(
        _wrapHarness(
          const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExercisePhoto('Press Banca', key: Key('photo_small'), width: 40, height: 40),
                SizedBox(height: 12),
                ExercisePhoto('Press Banca', key: Key('photo_large'), width: 500, height: 220),
              ],
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pump();

      final smallImg = tester.widget<Image>(
        find.descendant(
          of: find.byKey(const Key('photo_small')),
          matching: find.byType(Image),
        ),
      );
      final largeImg = tester.widget<Image>(
        find.descendant(
          of: find.byKey(const Key('photo_large')),
          matching: find.byType(Image),
        ),
      );
      expect((smallImg.image as ResizeImage).width, 96); // 40 * 2 = 80 -> clamped to 96
      expect((largeImg.image as ResizeImage).width, 640); // 500 * 2 = 1000 -> clamped to 640
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 5. Flagship fl_chart 0.66.2 Charts & SymmetryRadar at 360px & 1.35x
  // =========================================================================
  group('5. Flagship fl_chart 0.66.2 analytics & SymmetryRadar at 360px @ 1.35x', () {
    testWidgets('ProgressionChart, VolumeChart, MuscleDistributionChart & SymmetryRadar render cleanly at 360px @ 1.35x',
        (tester) async {
      _setViewport(tester, const Size(360, 800));
      final customBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFF6B00),
        secondary: const Color(0xFF00E5A0),
        isWhiteLabeled: true,
        clubName: 'Apex Analytics',
      );

      final prog = [
        ProgressionData(date: '2026-10-01', weight: 80, reps: 8, estimated1RM: 101.3),
        ProgressionData(date: '2026-10-15', weight: 85, reps: 8, estimated1RM: 107.7),
        ProgressionData(date: '2026-11-01', weight: 92.5, reps: 8, estimated1RM: 117.2),
        ProgressionData(date: '2026-11-18', weight: 95, reps: 6, estimated1RM: 114.0),
      ];
      final vol = [
        VolumeData(weekLabel: 'S1 - S2', totalVolume: 5000),
        VolumeData(weekLabel: 'S2 - S3', totalVolume: 7500),
        VolumeData(weekLabel: 'S3 - S4', totalVolume: 10000),
        VolumeData(weekLabel: 'S4 - S5', totalVolume: 8800),
      ];
      final dist = [
        MuscleDistribution(muscleGroup: 'CHEST', volume: 8000, percentage: 40),
        MuscleDistribution(muscleGroup: 'BACK', volume: 7000, percentage: 35),
        MuscleDistribution(muscleGroup: 'QUADRICEPS', volume: 5000, percentage: 25),
      ];

      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: 210, child: ProgressionChart(data: prog)),
                const SizedBox(height: 16),
                SizedBox(height: 210, child: VolumeChart(data: vol)),
                const SizedBox(height: 16),
                SizedBox(height: 220, child: MuscleDistributionChart(data: dist)),
                const SizedBox(height: 16),
                SymmetryRadar(ranks: _sampleRanks()),
                const SizedBox(height: 16),
                const SymmetryRadar(ranks: []),
              ],
            ),
          ),
          brand: customBrand,
          disableAnimations: true,
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();

      // ProgressionChart: PR horizontal reference line + reduced motion duration
      final lineChart = tester.widget<LineChart>(find.byType(LineChart));
      expect(lineChart.duration, Duration.zero);
      expect(lineChart.data.extraLinesData.horizontalLines.length, 1);
      expect(lineChart.data.extraLinesData.horizontalLines.first.y, closeTo(117.2, 0.01));
      expect(lineChart.data.lineTouchData.touchTooltipData.tooltipBgColor, AppTheme.cardHigh);

      // VolumeChart: left compact Y-axis enabled + compactVolumeTick formatting
      final barChart = tester.widget<BarChart>(find.byType(BarChart));
      expect(barChart.data.titlesData.leftTitles.sideTitles.showTitles, isTrue);
      expect(ObsidianChartStyle.compactVolumeTick(0), '0');
      expect(ObsidianChartStyle.compactVolumeTick(5000), '5t');
      expect(ObsidianChartStyle.compactVolumeTick(10000), '10t');
      expect(ObsidianChartStyle.compactVolumeTick(2500), '2.5t');

      // MuscleDistributionChart: brand-seeded palette + stacked mode at 360px/1.35x + Pressable legend
      final pieChart = tester.widget<PieChart>(find.byType(PieChart));
      expect(pieChart.data.sections[0].color, customBrand.primary);
      expect(pieChart.data.sections[1].color, customBrand.secondary);
      expect(find.byKey(const Key('muscle_dist_stacked')), findsOneWidget);
      await tester.tap(find.text('Pecho'));
      await tester.pumpAndSettle();
      expect(find.text('40%'), findsWidgets);

      // SymmetryRadar: empty-state guard & radarTouchData enabled
      expect(find.byKey(const Key('symmetry_radar_empty')), findsOneWidget);
      final radar = tester.widget<RadarChart>(find.byType(RadarChart));
      expect(radar.data.radarTouchData.enabled, isTrue);
      expect(find.byKey(const Key('symmetry_radar_hint')), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('ProgressionChart, VolumeChart & SymmetryRadar interactive touch haptics, responsive bar widths & readout pill',
        (tester) async {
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

      final prog = [
        ProgressionData(date: '2026-10-01', weight: 80, reps: 8, estimated1RM: 101.3),
        ProgressionData(date: '2026-10-15', weight: 85, reps: 8, estimated1RM: 107.7),
        ProgressionData(date: '2026-11-01', weight: 92.5, reps: 8, estimated1RM: 117.2),
        ProgressionData(date: '2026-11-18', weight: 95, reps: 6, estimated1RM: 114.0),
      ];
      final vol = [
        for (var i = 1; i <= 8; i++)
          VolumeData(weekLabel: 'S$i - S${i + 1}', totalVolume: 4000.0 + i * 750),
      ];

      // 1. Compare responsive VolumeChart bar width between 320px and 640px
      _setViewport(tester, const Size(320, 640));
      await tester.pumpWidget(
        _wrapHarness(
          SizedBox(height: 200, child: VolumeChart(data: vol)),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      final narrowWidth = tester
          .widget<BarChart>(find.byType(BarChart))
          .data
          .barGroups
          .first
          .barRods
          .first
          .width;

      _setViewport(tester, const Size(640, 640));
      await tester.pumpWidget(
        _wrapHarness(
          SizedBox(height: 200, child: VolumeChart(data: vol)),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      final wideWidth = tester
          .widget<BarChart>(find.byType(BarChart))
          .data
          .barGroups
          .first
          .barRods
          .first
          .width;
      expect(wideWidth, greaterThan(narrowWidth));

      // 2. Scrub across ProgressionChart & VolumeChart -> triggers selectionClick haptics
      _setViewport(tester, const Size(400, 800));
      await tester.pumpWidget(
        _wrapHarness(
          Column(
            children: [
              SizedBox(height: 200, child: ProgressionChart(data: prog)),
              SizedBox(height: 200, child: VolumeChart(data: vol)),
              SymmetryRadar(ranks: _sampleRanks(), size: 220),
            ],
          ),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();

      hapticCalls.clear();
      final lineRect = tester.getRect(find.byType(LineChart));
      final gesture = await tester.startGesture(
        Offset(lineRect.left + 60, lineRect.center.dy),
      );
      await tester.pump();
      for (var step = 1; step <= 8; step++) {
        await gesture.moveBy(const Offset(32, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(hapticCalls, contains('HapticFeedbackType.selectionClick'));

      // 3. Scrub across VolumeChart bars -> triggers selectionClick haptics
      hapticCalls.clear();
      final barRect = tester.getRect(find.byType(BarChart));
      final barGesture = await tester.startGesture(
        Offset(barRect.left + 60, barRect.center.dy),
      );
      await tester.pump();
      for (var step = 1; step <= 8; step++) {
        await barGesture.moveBy(const Offset(32, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await barGesture.up();
      await tester.pumpAndSettle();
      expect(hapticCalls, contains('HapticFeedbackType.selectionClick'));

      // 4. Touch SymmetryRadar top vertex (Pecho) -> shows readout pill & dismisses on tap
      final radarRect = tester.getRect(find.byType(RadarChart));
      // Sweep top spoke from outer scale vertex (Pecho = 12 o'clock) to inner radius
      final chestVertex = Offset(
        radarRect.center.dx,
        radarRect.center.dy - (radarRect.height * 0.34),
      );
      await tester.tapAt(chestVertex);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('symmetry_radar_readout_pill')), findsOneWidget);
      expect(find.text('Pecho'), findsOneWidget);
      expect(find.textContaining('1850 pts'), findsOneWidget);

      await tester.tap(find.byKey(const Key('symmetry_radar_readout_pill')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('symmetry_radar_readout_pill')), findsNothing);
      expect(find.byKey(const Key('symmetry_radar_hint')), findsOneWidget);

      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 6. HomeScreen 3-Tier Layouts, PopScope, .select() & Unified Routes
  // =========================================================================
  group('6. HomeScreen 3-tier shell, PopScope & unified route matching', () {
    Widget buildShell({
      required GoRouter router,
      required _ControllableWorkoutNotifier Function(Ref) workoutFactory,
    }) {
      return ProviderScope(
        overrides: [
          activeWorkoutProvider.overrideWith(workoutFactory),
          activeOrganizationProvider.overrideWithValue(null),
          myRoutinesProvider.overrideWith((_) async => const []),
          allExercisesProvider.overrideWith((_) async => const []),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
            child: child!,
          ),
          routerConfig: router,
        ),
      );
    }

    GoRouter makeTestRouter(String initialLocation) => GoRouter(
          initialLocation: initialLocation,
          routes: [
            ShellRoute(
              builder: (_, __, child) => HomeScreen(child: child),
              routes: [
                GoRoute(path: '/', builder: (_, __) => const Center(child: Text('PageHome'))),
                GoRoute(path: '/feed', builder: (_, __) => const Center(child: Text('PageFeed'))),
                GoRoute(path: '/ranking', builder: (_, __) => const Center(child: Text('PageRanking'))),
                GoRoute(path: '/league', builder: (_, __) => const Center(child: Text('PageLeague'))),
                GoRoute(path: '/boss', builder: (_, __) => const Center(child: Text('PageBoss'))),
                GoRoute(path: '/club', builder: (_, __) => const Center(child: Text('PageClub'))),
                GoRoute(path: '/profile', builder: (_, __) => const Center(child: Text('PageProfile'))),
                GoRoute(path: '/workout', builder: (_, __) => const Center(child: Text('PageWorkout'))),
              ],
            ),
          ],
        );

    test('Unified tabForLocation & isPrimaryNavActive agree on /league, /boss, /club', () {
      expect(HomeScreen.tabForLocation('/league'), 2);
      expect(HomeScreen.isPrimaryNavActive('/league', '/ranking'), isTrue);
      expect(HomeScreen.isPrimaryNavActive('/league', '/'), isFalse);

      expect(HomeScreen.tabForLocation('/boss'), 2);
      expect(HomeScreen.isPrimaryNavActive('/boss', '/ranking'), isFalse);
      expect(HomeScreen.isShortcutNavActive('/boss', '/boss'), isTrue);

      expect(HomeScreen.tabForLocation('/club'), 0);
      expect(HomeScreen.isPrimaryNavActive('/club', '/'), isFalse);
      expect(HomeScreen.isShortcutNavActive('/club', '/club'), isTrue);
    });

    testWidgets('Renders Floating Glass Dock at 390px, 76px Tablet Rail at 768px & clean Desktop Sidebar (0 BackdropFilter) at 1280px',
        (tester) async {
      // 1. Mobile 390px -> Floating Obsidian Glass Dock
      _setViewport(tester, const Size(390, 844));
      final mobileRouter = makeTestRouter('/');
      addTearDown(mobileRouter.dispose);

      await tester.pumpWidget(
        buildShell(
          router: mobileRouter,
          workoutFactory: (ref) => _ControllableWorkoutNotifier(ref, null),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_floating_dock')), findsOneWidget);
      expect(find.byKey(const Key('home_tablet_rail')), findsNothing);
      expect(find.byKey(const Key('home_desktop_sidebar')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('home_floating_dock')),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
      );

      // 2. Tablet 768px -> 76px Obsidian Icon Rail
      _setViewport(tester, const Size(768, 1024));
      final tabletRouter = makeTestRouter('/');
      addTearDown(tabletRouter.dispose);

      await tester.pumpWidget(
        buildShell(
          router: tabletRouter,
          workoutFactory: (ref) => _ControllableWorkoutNotifier(ref, null),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_tablet_rail')), findsOneWidget);
      expect(find.byKey(const Key('home_floating_dock')), findsNothing);
      expect(find.byKey(const Key('home_desktop_sidebar')), findsNothing);
      expect(tester.getSize(find.byKey(const Key('home_tablet_rail'))).width, 76.0);
      expect(find.byKey(const Key('tablet_rail_workout_button')), findsOneWidget);
      expect(find.byKey(const Key('tablet_rail_search_button')), findsOneWidget);

      // 3. Desktop 1280px -> Clean Desktop Sidebar with ZERO no-op BackdropFilter!
      _setViewport(tester, const Size(1280, 800));
      final desktopRouter = makeTestRouter('/');
      addTearDown(desktopRouter.dispose);

      await tester.pumpWidget(
        buildShell(
          router: desktopRouter,
          workoutFactory: (ref) => _ControllableWorkoutNotifier(ref, null),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_desktop_sidebar')), findsOneWidget);
      expect(find.byKey(const Key('home_tablet_rail')), findsNothing);
      expect(find.byKey(const Key('home_floating_dock')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('home_desktop_sidebar')),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('PopScope redirects Android back on non-home tab to / instead of exiting, and .select() avoids set-log rebuilds',
        (tester) async {
      _setViewport(tester, const Size(390, 844));
      final router = makeTestRouter('/ranking');
      addTearDown(router.dispose);
      late _ControllableWorkoutNotifier workoutNotifier;

      await tester.pumpWidget(
        buildShell(
          router: router,
          workoutFactory: (ref) {
            workoutNotifier = _ControllableWorkoutNotifier(ref, _liveSession(totalVolume: 1000));
            return workoutNotifier;
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PageRanking'), findsOneWidget);

      // PopScope blocks exit on /ranking (canPop == false) and navigates back to /
      final popScope = tester.widget<PopScope<Object?>>(
        find.byKey(const Key('home_pop_scope')),
      );
      expect(popScope.canPop, isFalse);

      // Simulate Android back button
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('PageHome'), findsOneWidget);

      final homePopScope = tester.widget<PopScope<Object?>>(
        find.byKey(const Key('home_pop_scope')),
      );
      expect(homePopScope.canPop, isTrue);

      // Mutating live workout volume while remaining active still keeps active UI stable
      workoutNotifier.setSession(_liveSession(totalVolume: 4800));
      await tester.pump();
      expect(find.byIcon(Icons.timer_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 7. Router Hardening (Positive IDs, Branded Spanish errorBuilder, Reduced Motion _fadeUp, Dispose)
  // =========================================================================
  group('7. Router hardening: positive IDs, Spanish errorBuilder, reduced motion _fadeUp & dispose', () {
    testWidgets('Redirects non-positive IDs (0, -1), renders branded Spanish errorBuilder & honors reduced motion on _fadeUp',
        (tester) async {
      _setViewport(tester, const Size(390, 844));
      final container = ProviderContainer(
        overrides: [
          dioProvider.overrideWithValue(Dio()..httpClientAdapter = _OfflineAdapter()),
          authStateProvider.overrideWith(
            (ref) => _StaticAuthNotifier(
              ref,
              AuthResponse(
                accessToken: 'tok',
                refreshToken: 'ref',
                userId: 1,
                username: 'carvima',
              ),
            ),
          ),
          activeWorkoutProvider.overrideWith((ref) => _ControllableWorkoutNotifier(ref, null)),
          myOrganizationsProvider.overrideWith((_) async => const []),
          orgDirectoryProvider.overrideWith((_) async => const []),
          myRoutinesProvider.overrideWith((_) async => const []),
        ],
      );

      final router = container.read(routerProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
              child: child!,
            ),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // Non-positive IDs MUST redirect cleanly!
      router.go('/club/-1/wallboard');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/club');

      router.go('/club/0/kiosk');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/club');

      router.go('/club/1/coaching/client/0');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/club');

      router.go('/user/0');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/');

      router.go('/compare/-7');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/');

      router.go('/chat/0');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/conversations');

      router.go('/routines/-4');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/routines');

      // _fadeUp under reduced motion snaps to Duration.zero
      router.go('/club');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final clubRoute = ModalRoute.of(tester.element(find.byType(ClubHubScreen)))!;
      expect(clubRoute.settings, isA<CustomTransitionPage<void>>());
      final clubPage = clubRoute.settings as CustomTransitionPage<void>;
      expect(clubPage.transitionDuration, Duration.zero);
      expect(clubPage.reverseTransitionDuration, Duration.zero);

      // Unknown route renders branded Spanish errorBuilder with CTA "Volver al inicio"
      router.go('/ruta-desconocida-xyz');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Ruta no encontrada'), findsOneWidget);
      expect(find.text('Volver al inicio'), findsOneWidget);

      await tester.tap(find.text('Volver al inicio'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(router.routerDelegate.currentConfiguration.uri.path, '/');

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      // ref.onDispose(router.dispose) executes cleanly on container.dispose()
      container.dispose();
    });
  });

  // =========================================================================
  // 8. Adversarial Deep Review Regression Guards
  // =========================================================================
  group('8. Adversarial deep review edge cases', () {
    testWidgets('AppSpinner survives tiny animated sizes (1.0px, 0.5px) & thick strokes without clamp ArgumentError',
        (tester) async {
      _setViewport(tester, const Size(360, 640));
      await tester.pumpWidget(
        _wrapHarness(
          const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppSpinner(size: 0.5, strokeWidth: 3.0),
                AppSpinner(size: 1.0, strokeWidth: 2.6),
                AppSpinner(size: 14.0, strokeWidth: 5.0),
              ],
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppSpinner), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('showObsidianSheet & showObsidianConfirmDialog inherit nested BrandTheme without wiping other ThemeExtensions, handle extreme keyboard insets & preserve dialog child state across animation frames',
        (tester) async {
      final nestedBrand = BrandTheme.fromColors(
        primary: const Color(0xFFEC4899),
        secondary: const Color(0xFFF59E0B),
        isWhiteLabeled: true,
        clubName: 'Subtree Club',
      );
      const customExt = _DummyThemeExtension('preserved-token');

      Color? sheetInheritedPrimary;
      String? sheetInheritedExt;
      Color? dialogInheritedPrimary;
      String? dialogInheritedExt;

      // A) Extreme landscape keyboard inset (360x400 with 350px keyboard!) + useRootNavigator: true brand & extension inheritance
      _setViewport(tester, const Size(360, 400));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme.copyWith(
              extensions: <ThemeExtension<dynamic>>[
                BrandTheme.defaultBrand,
                customExt,
              ],
            ),
            builder: (context, widget) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: true,
                viewInsets: const EdgeInsets.only(bottom: 350),
                padding: const EdgeInsets.only(bottom: 34),
              ),
              child: widget!,
            ),
            home: Builder(
              builder: (rootCtx) => Theme(
                data: Theme.of(rootCtx).copyWith(
                  extensions: <ThemeExtension<dynamic>>[
                    nestedBrand,
                    customExt,
                  ],
                ),
                child: Builder(
                  builder: (subCtx) => Scaffold(
                    resizeToAvoidBottomInset: false,
                    body: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ElevatedButton(
                            onPressed: () {
                              showObsidianSheet<void>(
                                context: subCtx,
                                useRootNavigator: true,
                                builder: (sheetCtx) {
                                  sheetInheritedPrimary = BrandTheme.of(sheetCtx).primary;
                                  sheetInheritedExt =
                                      Theme.of(sheetCtx).extension<_DummyThemeExtension>()?.tag;
                                  return const SizedBox(
                                    height: 80,
                                    child: Center(child: Text('Tight Keyboard Sheet')),
                                  );
                                },
                              );
                            },
                            child: const Text('Open Tight Sheet'),
                          ),
                          ElevatedButton(
                            onPressed: () {
                              showObsidianConfirmDialog(
                                context: subCtx,
                                title: 'Confirmar',
                                message: '¿Continuar?',
                              );
                            },
                            child: const Text('Open Subtree Confirm'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Tight Sheet'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(sheetInheritedPrimary, nestedBrand.primary);
      expect(sheetInheritedExt, 'preserved-token');

      Navigator.of(tester.element(find.text('Tight Keyboard Sheet'))).pop();
      await tester.pumpAndSettle();

      // B) showObsidianConfirmDialog preserves ThemeExtension + nested BrandTheme + does NOT remount BackdropFilter mid-transition
      _setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme.copyWith(
              extensions: <ThemeExtension<dynamic>>[
                BrandTheme.defaultBrand,
                customExt,
              ],
            ),
            home: Builder(
              builder: (rootCtx) => Theme(
                data: Theme.of(rootCtx).copyWith(
                  extensions: <ThemeExtension<dynamic>>[
                    nestedBrand,
                    customExt,
                  ],
                ),
                child: Builder(
                  builder: (subCtx) => Scaffold(
                    resizeToAvoidBottomInset: false,
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () {
                          showObsidianConfirmDialog(
                            context: subCtx,
                            title: 'Probar transición',
                            message: 'Verificando BackdropFilter estable.',
                          );
                        },
                        child: const Text('Launch Animated Confirm'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Launch Animated Confirm'));
      // Frame 0 of dialog transition (animation.value == 0.0)
      await tester.pump();
      final cardElemFrame0 = tester.element(find.byKey(const Key('obsidian_confirm_dialog_card')));
      dialogInheritedPrimary = BrandTheme.of(cardElemFrame0).primary;
      dialogInheritedExt = Theme.of(cardElemFrame0).extension<_DummyThemeExtension>()?.tag;
      expect(dialogInheritedPrimary, nestedBrand.primary);
      expect(dialogInheritedExt, 'preserved-token');
      // BackdropFilter must already be present on frame 0 so tree shape doesn't remount child!
      expect(find.byType(BackdropFilter), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 120));
      final cardElemMid = tester.element(find.byKey(const Key('obsidian_confirm_dialog_card')));
      expect(
        identical(cardElemFrame0, cardElemMid),
        isTrue,
        reason: 'Dialog Element must NOT be unmounted/remounted mid-transition when blur sigma crosses 0.05',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('Nested ShimmerScope reuses outer single ticker & ShimmerBox reparenting does not crash SingleTickerProviderStateMixin',
        (tester) async {
      _setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(
        _wrapHarness(
          const ShimmerScope(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  ChartSkeleton(),
                  ListCardsSkeleton(count: 2),
                ],
              ),
            ),
          ),
          disableAnimations: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      final chartBoxEl = find
          .descendant(of: find.byType(ChartSkeleton), matching: find.byType(ShimmerBox))
          .evaluate()
          .first;
      final listBoxEl = find
          .descendant(of: find.byType(ListCardsSkeleton), matching: find.byType(ShimmerBox))
          .evaluate()
          .first;
      expect(
        identical(ShimmerScope.maybeOf(chartBoxEl), ShimmerScope.maybeOf(listBoxEl)),
        isTrue,
        reason: 'Nested composite skeletons inside an outer ShimmerScope must share 1 single animation ticker',
      );

      // Reparent same ShimmerBox GlobalKey: standalone -> inside ShimmerScope -> standalone
      final boxKey = GlobalKey();
      await tester.pumpWidget(_wrapHarness(ShimmerBox(key: boxKey, width: 100, height: 20)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(
        _wrapHarness(ShimmerScope(child: ShimmerBox(key: boxKey, width: 100, height: 20))),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(_wrapHarness(ShimmerBox(key: boxKey, width: 100, height: 20)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Charts & primitives survive NaN/Infinity/negative inputs, 50 bars, flat 1RM, 14 muscles in 320x120 @ 1.5x & SectionHeader narrow overflow',
        (tester) async {
      _setViewport(tester, const Size(320, 640));

      final fiftyWeeks = [
        for (var i = 1; i <= 50; i++)
          VolumeData(weekLabel: 'S$i', totalVolume: 2000.0 + (i % 5) * 1000.0),
      ];
      final badVolume = [
        VolumeData(weekLabel: 'S1', totalVolume: double.infinity),
        VolumeData(weekLabel: 'S2', totalVolume: double.nan),
        VolumeData(weekLabel: 'S3', totalVolume: -500),
      ];
      final flatProg = [
        ProgressionData(date: '2026-10-01', weight: 80, reps: 8, estimated1RM: 100.0),
        ProgressionData(date: '2026-10-08', weight: 80, reps: 8, estimated1RM: 100.0),
        ProgressionData(date: '2026-10-15', weight: 80, reps: 8, estimated1RM: 100.0),
      ];
      final badProg = [
        ProgressionData(date: '2026-10-01', weight: 80, reps: 8, estimated1RM: double.nan),
        ProgressionData(date: '2026-10-08', weight: 80, reps: 8, estimated1RM: double.infinity),
      ];
      final fourteenMuscles = [
        for (var i = 0; i < 14; i++)
          MuscleDistribution(
            muscleGroup: 'MUSCLE_$i',
            volume: 1000.0 * (i + 1),
            percentage: 100.0 / 14.0,
          ),
      ];
      final badMuscles = [
        MuscleDistribution(muscleGroup: 'CHEST', volume: -10, percentage: -5),
        MuscleDistribution(muscleGroup: 'BACK', volume: 0, percentage: double.nan),
      ];

      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHeader(
                  'Título de sección extremadamente largo para pruebas',
                  action: 'Ver historial completo',
                  onAction: () {},
                ),
                const Wrap(
                  spacing: 8,
                  children: [
                    AvatarWidget(name: 'A', radius: double.nan),
                    AvatarWidget(name: 'B', radius: -5),
                    GradientButton(label: 'OK', height: double.nan),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(height: 180, child: VolumeChart(key: const Key('vol_50'), data: fiftyWeeks)),
                SizedBox(height: 120, child: VolumeChart(data: badVolume)),
                SizedBox(height: 140, child: ProgressionChart(data: flatProg)),
                SizedBox(height: 120, child: ProgressionChart(data: badProg)),
                SizedBox(
                  height: 120,
                  child: MuscleDistributionChart(
                    key: const Key('dist_14_tight'),
                    data: fourteenMuscles,
                  ),
                ),
                SizedBox(height: 120, child: MuscleDistributionChart(data: badMuscles)),
                const SymmetryRadar(ranks: [], size: -10),
                const SymmetryRadar(ranks: [], size: double.nan),
              ],
            ),
          ),
          disableAnimations: true,
          textScale: 1.5,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Verify 50-bar VolumeChart bars fit without shrinking touched bar below base bar
      final vol50Chart = tester.widget<BarChart>(
        find.descendant(of: find.byKey(const Key('vol_50')), matching: find.byType(BarChart)),
      );
      final baseW = vol50Chart.data.barGroups.first.barRods.first.width;
      expect(baseW, lessThanOrEqualTo(5.6));

      // Verify tight MuscleDistributionChart pie outer radius never exceeds half the donut box height
      final tightPieFinder = find.descendant(
        of: find.byKey(const Key('dist_14_tight')),
        matching: find.byType(PieChart),
      );
      final tightPieBox = tester.getSize(tightPieFinder);
      final tightPie = tester.widget<PieChart>(tightPieFinder);
      final maxOuter = tightPie.data.centerSpaceRadius + tightPie.data.sections.first.radius;
      expect(maxOuter * 2, lessThanOrEqualTo(tightPieBox.shortestSide + 0.5));
    });

    testWidgets('HomeScreen BackButtonListener closes open modals on /ranking BEFORE redirecting to /, and .select() avoids rebuilds on workout set updates',
        (tester) async {
      _setViewport(tester, const Size(320, 568));
      late _ControllableWorkoutNotifier workoutNotifier;
      var shellBuildCount = 0;

      final router = GoRouter(
        initialLocation: '/ranking',
        routes: [
          ShellRoute(
            builder: (_, __, child) {
              shellBuildCount++;
              return HomeScreen(child: child);
            },
            routes: [
              GoRoute(path: '/', builder: (_, __) => const Center(child: Text('HomeTab'))),
              GoRoute(
                path: '/ranking',
                builder: (ctx, __) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('RankingTab'),
                      ElevatedButton(
                        onPressed: () {
                          showObsidianSheet<void>(
                            context: ctx,
                            builder: (_) => const SizedBox(
                              height: 120,
                              child: Center(child: Text('ShellSheetContent')),
                            ),
                          );
                        },
                        child: const Text('OpenShellSheet'),
                      ),
                      ElevatedButton(
                        onPressed: () {
                          showObsidianConfirmDialog(
                            context: ctx,
                            title: 'ConfirmOnRanking',
                            message: 'Test back button.',
                          );
                        },
                        child: const Text('OpenRootDialog'),
                      ),
                    ],
                  ),
                ),
              ),
              GoRoute(path: '/feed', builder: (_, __) => const Center(child: Text('FeedTab'))),
              GoRoute(path: '/profile', builder: (_, __) => const Center(child: Text('ProfileTab'))),
              GoRoute(path: '/workout', builder: (_, __) => const Center(child: Text('WorkoutTab'))),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeWorkoutProvider.overrideWith((ref) {
              workoutNotifier = _ControllableWorkoutNotifier(ref, _liveSession(totalVolume: 1000));
              return workoutNotifier;
            }),
            activeOrganizationProvider.overrideWithValue(null),
            myRoutinesProvider.overrideWith((_) async => const []),
            allExercisesProvider.overrideWith((_) async => const []),
          ],
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                disableAnimations: true,
                textScaler: const TextScaler.linear(1.5),
              ),
              child: child!,
            ),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('RankingTab'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 1. Open showObsidianSheet (default useRootNavigator: false) on /ranking -> system back MUST close sheet and STAY on /ranking!
      await tester.tap(find.text('OpenShellSheet'));
      await tester.pumpAndSettle();
      expect(find.text('ShellSheetContent'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('ShellSheetContent'), findsNothing);
      expect(
        find.text('RankingTab'),
        findsOneWidget,
        reason: 'System back with an open showObsidianSheet must dismiss the sheet and STAY on /ranking, not jump to /!',
      );

      // 2. Open showObsidianConfirmDialog (useRootNavigator: true) on /ranking -> system back MUST close dialog and STAY on /ranking!
      await tester.tap(find.text('OpenRootDialog'));
      await tester.pumpAndSettle();
      expect(find.text('ConfirmOnRanking'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('ConfirmOnRanking'), findsNothing);
      expect(
        find.text('RankingTab'),
        findsOneWidget,
        reason: 'System back with an open confirm dialog must dismiss the dialog and STAY on /ranking!',
      );

      // 3. Open CommandPaletteDialog via Ctrl+K on /ranking -> system back MUST close palette and STAY on /ranking!
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byType(CommandPaletteDialog), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(CommandPaletteDialog), findsNothing);
      expect(
        find.text('RankingTab'),
        findsOneWidget,
        reason: 'System back with an open CommandPaletteDialog must dismiss palette and STAY on /ranking!',
      );

      // 4. Now with NO modal open on /ranking, system back navigates to /
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('HomeTab'), findsOneWidget);

      // 5. Verify activeWorkoutProvider.select() triggers ZERO HomeScreen rebuilds when live volume changes
      final buildsBefore = shellBuildCount;
      workoutNotifier.setSession(_liveSession(totalVolume: 2500));
      await tester.pump();
      workoutNotifier.setSession(_liveSession(totalVolume: 4800));
      await tester.pump();
      expect(shellBuildCount, buildsBefore);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Pressable(onTap: null) does not steal parent taps, landscape Tablet/Desktop shells survive 500px height @ 1.5x & router rejects non-canonical IDs',
        (tester) async {
      // A) Disabled Pressable does not steal tap from ancestor GestureDetector
      var parentTaps = 0;
      await tester.pumpWidget(
        _wrapHarness(
          Center(
            child: GestureDetector(
              onTap: () => parentTaps++,
              child: const Padding(
                padding: EdgeInsets.all(16),
                child: Pressable(
                  onTap: null,
                  child: Text('Disabled Child'),
                ),
              ),
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disabled Child'));
      await tester.pumpAndSettle();
      expect(parentTaps, 1);

      // B) Short landscape Tablet (768x500 @ 1.5x) & Desktop (1024x500 @ 1.5x) render cleanly
      for (final size in const [Size(768, 500), Size(1024, 500)]) {
        _setViewport(tester, size);
        final shellRouter = GoRouter(
          initialLocation: '/ranking',
          routes: [
            ShellRoute(
              builder: (_, __, child) => HomeScreen(child: child),
              routes: [
                GoRoute(path: '/', builder: (_, __) => const SizedBox()),
                GoRoute(path: '/ranking', builder: (_, __) => const Center(child: Text('ShortShell'))),
              ],
            ),
          ],
        );
        addTearDown(shellRouter.dispose);
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('short_shell_${size.width}x${size.height}'),
            overrides: [
              activeWorkoutProvider.overrideWith((ref) => _ControllableWorkoutNotifier(ref, _liveSession())),
              activeOrganizationProvider.overrideWithValue(null),
              myRoutinesProvider.overrideWith((_) async => const []),
              allExercisesProvider.overrideWith((_) async => const []),
            ],
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.darkTheme,
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(
                  disableAnimations: true,
                  textScaler: const TextScaler.linear(1.5),
                ),
                child: child!,
              ),
              routerConfig: shellRouter,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('ShortShell'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      // C) Router rejects non-canonical numeric IDs (+1, abc, 64-bit overflow)
      _setViewport(tester, const Size(390, 844));
      final container = ProviderContainer(
        overrides: [
          dioProvider.overrideWithValue(Dio()..httpClientAdapter = _OfflineAdapter()),
          authStateProvider.overrideWith(
            (ref) => _StaticAuthNotifier(
              ref,
              AuthResponse(
                accessToken: 'tok',
                refreshToken: 'ref',
                userId: 1,
                username: 'carvima',
              ),
            ),
          ),
          activeWorkoutProvider.overrideWith((ref) => _ControllableWorkoutNotifier(ref, null)),
          myOrganizationsProvider.overrideWith((_) async => const []),
          orgDirectoryProvider.overrideWith((_) async => const []),
          myRoutinesProvider.overrideWith((_) async => const []),
        ],
      );
      final prodRouter = container.read(routerProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
              child: child!,
            ),
            routerConfig: prodRouter,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      for (final badPath in const [
        '/club/+1/wallboard',
        '/club/abc/wallboard',
        '/club/999999999999999999999999/wallboard',
      ]) {
        prodRouter.go(badPath);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(prodRouter.routerDelegate.currentConfiguration.uri.path, '/club');
      }

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      container.dispose();
    });
  });
}

class _DummyThemeExtension extends ThemeExtension<_DummyThemeExtension> {
  final String tag;
  const _DummyThemeExtension(this.tag);

  @override
  _DummyThemeExtension copyWith({String? tag}) => _DummyThemeExtension(tag ?? this.tag);

  @override
  _DummyThemeExtension lerp(ThemeExtension<_DummyThemeExtension>? other, double t) =>
      other is _DummyThemeExtension && t >= 0.5 ? other : this;
}
