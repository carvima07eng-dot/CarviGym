import 'dart:io';
import 'dart:ui' show ImageByteFormat, PointerDeviceKind;
import 'package:carvigym/config/router.dart';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/models/exercise.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/screens/home/dashboard_screen.dart';
import 'package:carvigym/screens/home/home_screen.dart';
import 'package:carvigym/screens/profile/profile_screen.dart';
import 'package:carvigym/screens/ranking/ranking_screen.dart';
import 'package:carvigym/screens/social/feed_screen.dart';
import 'package:carvigym/services/safe_storage.dart';
import 'package:carvigym/widgets/common/avatar_widget.dart';
import 'package:carvigym/widgets/progress_widgets.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

class _MemorySecureStorage extends FlutterSecureStorage {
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
          SafeStorage(_MemorySecureStorage()),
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

class _ListenerCountingAnimation extends Animation<double> {
  final VoidCallback onAddStatus;
  _ListenerCountingAnimation({required this.onAddStatus});

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void addStatusListener(AnimationStatusListener listener) => onAddStatus();

  @override
  void removeStatusListener(AnimationStatusListener listener) {}

  @override
  AnimationStatus get status => AnimationStatus.forward;

  @override
  double get value => 0.5;
}

class _FixedWorkoutNotifier extends ActiveWorkoutNotifier {
  _FixedWorkoutNotifier(super.ref, WorkoutSession? session) : super(loggedIn: false) {
    state = AsyncValue.data(session);
  }
}

WorkoutSession _sampleLiveSession() => WorkoutSession(
      workout: Workout(
        id: 101,
        userId: 1,
        startedAt: DateTime.now().subtract(const Duration(minutes: 12)).toIso8601String(),
        isLive: true,
        totalVolume: 3200,
        sets: const [],
      ),
      plan: const [],
      history: const {},
      ranksBefore: const [],
      badgesBefore: const {},
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
  });

  // =========================================================================
  // 1. AppCard & Pressable — Margin Isolation & Radius-Accurate Hover/Focus
  // =========================================================================
  group('1. AppCard & Pressable radius-accurate desktop hover/focus & margin isolation', () {
    testWidgets('AppCard places margin strictly outside Pressable and clips hover/focus to card radius',
        (tester) async {
      _setViewport(tester, const Size(1280, 800));
      var taps = 0;

      final customBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFF6B00),
        secondary: const Color(0xFF00E5A0),
        isWhiteLabeled: true,
        clubName: 'Apex Club',
      );

      await tester.pumpWidget(
        _wrapHarness(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 320,
              child: AppCard(
                key: const Key('test_app_card'),
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                radius: 22,
                onTap: () => taps++,
                child: const SizedBox(
                  height: 60,
                  child: Center(child: Text('Luxury Card')),
                ),
              ),
            ),
          ),
          brand: customBrand,
        ),
      );
      await tester.pumpAndSettle();

      final cardRect = tester.getRect(find.byKey(const Key('test_app_card')));
      final pressableFinder = find.descendant(
        of: find.byKey(const Key('test_app_card')),
        matching: find.byType(Pressable),
      );
      expect(pressableFinder, findsOneWidget);
      final pressableRect = tester.getRect(pressableFinder);

      // Margin MUST sit strictly outside Pressable bounds!
      expect(pressableRect.left - cardRect.left, closeTo(12.0, 0.5));
      expect(cardRect.right - pressableRect.right, closeTo(12.0, 0.5));
      expect(pressableRect.top - cardRect.top, closeTo(8.0, 0.5));
      expect(cardRect.bottom - pressableRect.bottom, closeTo(24.0, 0.5));

      final pressable = tester.widget<Pressable>(pressableFinder);
      expect(pressable.borderRadius, BorderRadius.circular(22));

      // Tapping inside the 24px bottom margin gap MUST NOT trigger onTap!
      final marginPoint = Offset(cardRect.center.dx, cardRect.bottom - 10);
      await tester.tapAt(marginPoint);
      await tester.pumpAndSettle();
      expect(taps, 0);

      // Hovering inside the margin gap MUST NOT show hover highlight
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: marginPoint);
      await tester.pumpAndSettle();

      AnimatedContainer overlayContainer() => tester.widget<AnimatedContainer>(
            find.descendant(
              of: pressableFinder,
              matching: find.byType(AnimatedContainer),
            ),
          );

      expect((overlayContainer().decoration as BoxDecoration).color, Colors.transparent);

      // Moving pointer onto the card surface triggers ~5% white hover overlay clipped to radius 22
      await mouse.moveTo(pressableRect.center);
      await tester.pumpAndSettle();

      final hoveredDec = overlayContainer().decoration as BoxDecoration;
      expect(hoveredDec.borderRadius, BorderRadius.circular(22));
      expect(hoveredDec.color, Colors.white.withValues(alpha: 0.05));

      final detector = tester.widget<FocusableActionDetector>(
        find.descendant(
          of: pressableFinder,
          matching: find.byType(FocusableActionDetector),
        ),
      );
      expect(detector.mouseCursor, SystemMouseCursors.click);

      // Move pointer away, then focus via Tab -> shows visible 1.5px BrandTheme focus ring
      await mouse.moveTo(const Offset(1000, 700));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();

      final focusedDec = overlayContainer().decoration as BoxDecoration;
      expect(focusedDec.borderRadius, BorderRadius.circular(22));
      final border = focusedDec.border! as Border;
      expect(border.top.width, 1.5);
      expect(border.top.color, customBrand.primary);

      // Pressing Enter activates focused AppCard
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Pressable supports tooltip, haptic toggle, disabled state & zero overflow across variants at 360x640 @ 1.25x',
        (tester) async {
      _setViewport(tester, const Size(360, 640));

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

      var silentTaps = 0;
      var hapticTaps = 0;

      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Pressable(
                  key: const Key('silent_pressable'),
                  onTap: () => silentTaps++,
                  haptic: false,
                  tooltip: 'Silencioso',
                  borderRadius: BorderRadius.circular(14),
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Sin háptica'),
                  ),
                ),
                Pressable(
                  key: const Key('haptic_pressable'),
                  onTap: () => hapticTaps++,
                  haptic: true,
                  borderRadius: BorderRadius.circular(14),
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Con háptica'),
                  ),
                ),
                const Pressable(
                  key: Key('disabled_pressable'),
                  onTap: null,
                  tooltip: 'Desactivado',
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Desactivado'),
                  ),
                ),
                for (final variant in AppCardVariant.values)
                  AppCard(
                    variant: variant,
                    onTap: () {},
                    child: Text('Variante ${variant.name}'),
                  ),
              ],
            ),
          ),
          textScale: 1.25,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('silent_pressable')));
      await tester.pumpAndSettle();
      expect(silentTaps, 1);
      expect(hapticCalls, isEmpty);

      await tester.tap(find.byKey(const Key('haptic_pressable')));
      await tester.pumpAndSettle();
      expect(hapticTaps, 1);
      expect(hapticCalls.length, 1);

      // Disabled Pressable has no FocusableActionDetector & fires no haptic
      expect(
        find.descendant(
          of: find.byKey(const Key('disabled_pressable')),
          matching: find.byType(FocusableActionDetector),
        ),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('disabled_pressable')));
      await tester.pumpAndSettle();
      expect(hapticCalls.length, 1);
      expect(find.byType(Tooltip), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Pressable transitioning onTap from non-null to null mid-hover clears state without setState-during-build crash',
        (tester) async {
      _setViewport(tester, const Size(1280, 800));
      late void Function(bool) setEnabled;
      var parentHovered = false;
      var enabled = true;

      await tester.pumpWidget(
        _wrapHarness(
          StatefulBuilder(
            builder: (context, setLocalState) {
              setEnabled = (v) => setLocalState(() => enabled = v);
              return Center(
                child: Pressable(
                  key: const Key('dynamic_pressable'),
                  onTap: enabled ? () {} : null,
                  semanticLabel: 'Acción dinámica',
                  borderRadius: BorderRadius.circular(14),
                  onHoverChanged: (v) {
                    setLocalState(() => parentHovered = v);
                  },
                  child: const SizedBox(width: 140, height: 48, child: Center(child: Text('Dinámico'))),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rect = tester.getRect(find.byKey(const Key('dynamic_pressable')));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: rect.center);
      await tester.pumpAndSettle();
      expect(parentHovered, isTrue);

      // Disable while hovered -> MUST NOT throw "setState() called during build"!
      setEnabled(false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(parentHovered, isFalse);

      // Disabled Pressable with semanticLabel still exposes Semantics label + enabled=false
      final semantics = tester.getSemantics(find.byKey(const Key('dynamic_pressable')));
      expect(semantics.label, contains('Acción dinámica'));
    });
  });

  // =========================================================================
  // 2. Apple Watch / Whoop ProgressRing, AnimatedCount & XpBar Reduced Motion
  // =========================================================================
  group('2. Apple Watch ProgressRing, AnimatedCount & XpBar reduced motion', () {
    testWidgets('ProgressRing renders cleanly at 0.0, 0.01, 0.5, 0.95, 1.0, NaN & edge sizes with custom duration, BrandTheme & reduced motion',
        (tester) async {
      _setViewport(tester, const Size(420, 740));

      final clubBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFF6B00),
        secondary: const Color(0xFF00E5A0),
        isWhiteLabeled: true,
        clubName: 'Solaris Gym',
      );

      // 1. Live animations enabled with custom 280ms duration
      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: const Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                ProgressRing(key: Key('ring_0'), value: 0.0, size: 72, stroke: 8),
                ProgressRing(key: Key('ring_tiny'), value: 0.01, size: 72, stroke: 8),
                ProgressRing(
                  key: Key('ring_half'),
                  value: 0.5,
                  size: 84,
                  stroke: 10,
                  duration: Duration(milliseconds: 280),
                  child: Text('50%'),
                ),
                ProgressRing(key: Key('ring_near_full'), value: 0.95, size: 72, stroke: 9),
                ProgressRing(
                  key: Key('ring_full'),
                  value: 1.0,
                  size: 84,
                  stroke: 10,
                  duration: Duration(milliseconds: 280),
                  child: Text('100%'),
                ),
                ProgressRing(key: Key('ring_nan'), value: double.nan, size: 60, stroke: 6),
                ProgressRing(key: Key('ring_over'), value: 1.8, size: 60, stroke: 6),
                ProgressRing(
                  key: Key('ring_single_color'),
                  value: 0.65,
                  size: 64,
                  stroke: 7,
                  color: AppTheme.success,
                ),
                ProgressRing(
                  key: Key('ring_explicit_colors'),
                  value: 0.75,
                  size: 64,
                  stroke: 7,
                  colors: [Color(0xFFFF6B00), Color(0xFF00E5A0)],
                ),
                ProgressRing(key: Key('ring_zero_size'), value: 0.5, size: 0, stroke: 12),
                ProgressRing(key: Key('ring_neg_size'), value: 0.5, size: -10, stroke: -4),
              ],
            ),
          ),
          brand: clubBrand,
          disableAnimations: false,
        ),
      );

      // Mid-animation frame + settled completion
      await tester.pump(const Duration(milliseconds: 140));
      await tester.pumpAndSettle();

      expect(find.text('50%'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);

      // Verify custom duration passed into TweenAnimationBuilder
      final halfTween = tester.widget<TweenAnimationBuilder<double>>(
        find.descendant(
          of: find.byKey(const Key('ring_half')),
          matching: find.byType(TweenAnimationBuilder<double>),
        ),
      );
      expect(halfTween.duration, const Duration(milliseconds: 280));
      expect(tester.takeException(), isNull);

      // 2. Reduced motion -> snaps immediately to Duration.zero & settles with zero pending timers
      await tester.pumpWidget(
        _wrapHarness(
          const Center(
            child: ProgressRing(
              key: Key('ring_reduced'),
              value: 0.72,
              size: 110,
              stroke: 12,
              duration: Duration(milliseconds: 600),
              child: Text('72%'),
            ),
          ),
          brand: clubBrand,
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();

      final reducedTween = tester.widget<TweenAnimationBuilder<double>>(
        find.descendant(
          of: find.byKey(const Key('ring_reduced')),
          matching: find.byType(TweenAnimationBuilder<double>),
        ),
      );
      expect(reducedTween.duration, Duration.zero);
      expect(reducedTween.tween.begin, closeTo(0.72, 1e-6));
      expect(reducedTween.tween.end, closeTo(0.72, 1e-6));
      expect(tester.takeException(), isNull);
    });

    testWidgets('ProgressRing rasterizes seamless 12-o-clock start cap (zero SweepGradient wrap seam) and bright leading tip',
        (tester) async {
      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        _wrapHarness(
          Center(
            child: RepaintBoundary(
              key: boundaryKey,
              child: const ColoredBox(
                color: AppTheme.background,
                child: Padding(
                  padding: EdgeInsets.all(10),
                  child: ProgressRing(
                    value: 0.5,
                    size: 100,
                    stroke: 14,
                    gradient: LinearGradient(
                      colors: [Color(0xFFFF0000), Color(0xFF0000FF)],
                    ),
                  ),
                ),
              ),
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();

      final rgba = await tester.runAsync(() async {
        final boundary =
            boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final data = await image.toByteData(format: ImageByteFormat.rawRgba);
        final width = image.width;
        final bytes = data!.buffer.asUint8List();
        image.dispose();
        return (width: width, bytes: bytes);
      });
      expect(rgba, isNotNull);

      ({int r, int g, int b}) pixelAt(int x, int y) {
        final idx = (y * rgba!.width + x) * 4;
        return (
          r: rgba.bytes[idx],
          g: rgba.bytes[idx + 1],
          b: rgba.bytes[idx + 2],
        );
      }

      // Ring box is 100x100 inset by 10px padding -> center=(60,60), radius=43.
      // 12 o'clock center = (60, 17). Left side of 12-o'clock start cap = (57, 17);
      // Right side of 12-o'clock start cap = (63, 17).
      // With the old SweepGradient bug, (57, 17) wrapped to pure blue (b >> r).
      // With our seamless capPad + TileMode.clamp shader, BOTH sides MUST be pure red!
      final leftCap = pixelAt(57, 17);
      final rightCap = pixelAt(63, 17);
      expect(leftCap.r, greaterThan(180), reason: 'Left of 12-o-clock cap should be start red, got $leftCap');
      expect(leftCap.b, lessThan(60), reason: 'Left of 12-o-clock cap must NOT bleed end blue, got $leftCap');
      expect(rightCap.r, greaterThan(180), reason: 'Right of 12-o-clock cap should be start red, got $rightCap');
      expect(rightCap.b, lessThan(60), reason: 'Right of 12-o-clock cap should be start red, got $rightCap');

      // 6 o'clock leading tip for value=0.5 sits at (60, 103) -> bright white specular dot!
      final tipDot = pixelAt(60, 103);
      expect(tipDot.r, greaterThan(180), reason: 'Expected bright specular dot at 6-o-clock tip, got $tipDot');
      expect(tipDot.g, greaterThan(180), reason: 'Expected bright specular dot at 6-o-clock tip, got $tipDot');
      expect(tipDot.b, greaterThan(180), reason: 'Expected bright specular dot at 6-o-clock tip, got $tipDot');
    });

    testWidgets('ProgressRing rasterizes zero seam on thick stroke (36px/12px) AND smooth 6-o-clock join + 12-o-clock close at value=1.0',
        (tester) async {
      // A) Extreme thick stroke: size=36, stroke=12 -> radius=12, asin(6/12)=0.5236 rad (> 0.38!)
      final thickKey = GlobalKey();
      await tester.pumpWidget(
        _wrapHarness(
          Center(
            child: RepaintBoundary(
              key: thickKey,
              child: const ColoredBox(
                color: AppTheme.background,
                child: Padding(
                  padding: EdgeInsets.all(10),
                  child: ProgressRing(
                    value: 0.5,
                    size: 36,
                    stroke: 12,
                    gradient: LinearGradient(
                      colors: [Color(0xFFFF0000), Color(0xFF0000FF)],
                    ),
                  ),
                ),
              ),
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();

      final thickRgba = await tester.runAsync(() async {
        final boundary =
            thickKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final data = await image.toByteData(format: ImageByteFormat.rawRgba);
        final width = image.width;
        final bytes = data!.buffer.asUint8List();
        image.dispose();
        return (width: width, bytes: bytes);
      });

      ({int r, int g, int b}) thickPixel(int x, int y) {
        final idx = (y * thickRgba!.width + x) * 4;
        return (
          r: thickRgba.bytes[idx],
          g: thickRgba.bytes[idx + 1],
          b: thickRgba.bytes[idx + 2],
        );
      }

      // Box=36x36 + 10px pad -> center=(28,28), radius=12.
      // 12 o'clock center=(28,16). Far-left of start round cap=(23,16) and lower-left
      // rim=(23,18) sits at angle -pi/2 - 0.464 rad (beyond old 0.38 capPad clamp!).
      final farLeftCap = thickPixel(23, 16);
      final lowerLeftCap = thickPixel(23, 18);
      expect(farLeftCap.r, greaterThan(160),
          reason: 'Thick-stroke far-left 12-o-clock cap must stay start RED, got $farLeftCap');
      expect(farLeftCap.b, lessThan(60),
          reason: 'Thick-stroke far-left 12-o-clock cap must NOT wrap to end BLUE, got $farLeftCap');
      expect(lowerLeftCap.r, greaterThan(160),
          reason: 'Thick-stroke lower-left 12-o-clock cap must stay start RED, got $lowerLeftCap');
      expect(lowerLeftCap.b, lessThan(60),
          reason: 'Thick-stroke lower-left 12-o-clock cap must NOT wrap to end BLUE, got $lowerLeftCap');

      // B) Full 100% ring (value=1.0, size=100, stroke=14) -> check 6-o-clock join smoothness
      //    and 12-o-clock closing specular dot.
      final fullKey = GlobalKey();
      await tester.pumpWidget(
        _wrapHarness(
          Center(
            child: RepaintBoundary(
              key: fullKey,
              child: const ColoredBox(
                color: AppTheme.background,
                child: Padding(
                  padding: EdgeInsets.all(10),
                  child: ProgressRing(
                    value: 1.0,
                    size: 100,
                    stroke: 14,
                    gradient: LinearGradient(
                      colors: [Color(0xFFFF0000), Color(0xFF0000FF)],
                    ),
                  ),
                ),
              ),
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();

      final fullRgba = await tester.runAsync(() async {
        final boundary =
            fullKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final data = await image.toByteData(format: ImageByteFormat.rawRgba);
        final width = image.width;
        final bytes = data!.buffer.asUint8List();
        image.dispose();
        return (width: width, bytes: bytes);
      });

      ({int r, int g, int b}) fullPixel(int x, int y) {
        final idx = (y * fullRgba!.width + x) * 4;
        return (
          r: fullRgba.bytes[idx],
          g: fullRgba.bytes[idx + 1],
          b: fullRgba.bytes[idx + 2],
        );
      }

      // Center=(60,60), radius=43.
      // 6 o'clock (t=0.50) is (60, 103). Slightly BEFORE 6 o'clock (5:48, t=0.47) is (68, 102).
      // Slightly AFTER 6 o'clock (6:12, t=0.53) is (52, 102).
      // Before 6 o'clock MUST be strictly redder than after 6 o'clock (no flat solid-purple cap bulge!).
      final beforeSix = fullPixel(66, 103); // angle +pi/2 - 0.14 (inside old round cap overlap!)
      final atSix = fullPixel(60, 103);     // angle +pi/2 (t=0.50)
      final afterSix = fullPixel(54, 103);  // angle +pi/2 + 0.14
      expect(beforeSix.r, greaterThan(atSix.r + 4),
          reason: 'Before 6 o-clock ($beforeSix) must be redder than at 6 o-clock ($atSix), not overwritten by a flat round cap');
      expect(afterSix.b, greaterThan(atSix.b + 4),
          reason: 'After 6 o-clock ($afterSix) must be bluer than at 6 o-clock ($atSix)');

      // 12 o'clock closing head (60, 17) must show the bright white specular tip dot!
      final closedTip = fullPixel(60, 17);
      expect(closedTip.r, greaterThan(180), reason: 'Expected white tip dot at closed 12-o-clock head, got $closedTip');
      expect(closedTip.g, greaterThan(180), reason: 'Expected white tip dot at closed 12-o-clock head, got $closedTip');
      expect(closedTip.b, greaterThan(180), reason: 'Expected white tip dot at closed 12-o-clock head, got $closedTip');
    });

    testWidgets('AnimatedCount delegates to AnimatedCounter with tabular figures & reduced motion',
        (tester) async {
      await tester.pumpWidget(
        _wrapHarness(
          Column(
            children: [
              AnimatedCount(
                142.5,
                decimals: 1,
                suffix: ' kg',
                style: AppTheme.display(28),
              ),
              AnimatedCount(
                double.nan,
                suffix: ' pts',
                style: AppTheme.display(20),
              ),
            ],
          ),
          disableAnimations: true,
        ),
      );
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(AnimatedCount),
          matching: find.byType(AnimatedCounter),
        ),
        findsNWidgets(2),
      );
      final text = tester.widget<Text>(find.text('142.5 kg'));
      expect(text.style?.fontFeatures, contains(const FontFeature.tabularFigures()));
      expect(find.text('0 pts'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('XpBar disables repeating shimmer under reduced motion so pumpAndSettle completes',
        (tester) async {
      await tester.pumpWidget(
        _wrapHarness(
          const Padding(
            padding: EdgeInsets.all(20),
            child: XpBar(0.68, from: 0.2, height: 10),
          ),
          disableAnimations: true,
        ),
      );

      // Must settle cleanly without hanging on flutter_animate repeat()!
      await tester.pumpAndSettle();
      expect(find.byType(XpBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('XpBar at 0.0 fraction does not spin an infinite repeating shimmer ticker',
        (tester) async {
      await tester.pumpWidget(
        _wrapHarness(
          const Padding(
            padding: EdgeInsets.all(20),
            child: XpBar(0.0, from: 0.0, height: 10),
          ),
          disableAnimations: false,
        ),
      );
      // An empty 0% bar has nothing visible to shimmer and should settle cleanly
      await tester.pumpAndSettle();
      expect(find.byType(XpBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 3. BrandTheme Sealing in AvatarWidget & CommandPalette
  // =========================================================================
  group('3. BrandTheme white-label sealing in AvatarWidget & CommandPalette', () {
    testWidgets('AvatarWidget adopts white-label BrandTheme gradient & WCAG onBrandGradient monogram',
        (tester) async {
      final goldClub = BrandTheme.fromColors(
        primary: const Color(0xFFFFD700),
        secondary: const Color(0xFF22D39B),
        isWhiteLabeled: true,
        clubName: 'Gold Athletics',
      );

      await tester.pumpWidget(
        _wrapHarness(
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AvatarWidget(key: Key('avatar_carlos'), name: 'carlos', radius: 24),
              SizedBox(width: 12),
              AvatarWidget(key: Key('avatar_empty'), name: '   ', radius: 20),
            ],
          ),
          brand: goldClub,
        ),
      );
      await tester.pumpAndSettle();

      final container = tester.widget<Container>(
        find.descendant(
          of: find.byKey(const Key('avatar_carlos')),
          matching: find.byType(Container),
        ),
      );
      final dec = container.decoration! as BoxDecoration;
      expect(dec.gradient, equals(goldClub.brandGradient));

      final monogram = tester.widget<Text>(find.text('C'));
      expect(monogram.style?.color, goldClub.onBrandGradient);
      // Bright gold club MUST use dark obsidian foreground for WCAG AA contrast!
      expect(monogram.style?.color, AppTheme.background);

      // Whitespace-only name falls back to '?'
      expect(find.text('?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AvatarWidget handles emoji surrogate pairs and whitespace imageUrl safely',
        (tester) async {
      await tester.pumpWidget(
        _wrapHarness(
          const Row(
            children: [
              AvatarWidget(key: Key('avatar_emoji'), name: '🔥Alex', radius: 22),
              AvatarWidget(key: Key('avatar_blank_url'), name: 'Maria', imageUrl: '   ', radius: 22),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Must preserve full emoji grapheme cluster instead of splitting UTF-16 surrogate pair
      expect(find.text('🔥'), findsOneWidget);
      // Whitespace imageUrl should render monogram directly without ClipOval/CachedNetworkImage
      expect(find.text('M'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('avatar_blank_url')), matching: find.byType(ClipOval)), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CommandPalette seals raw AppTheme.primary leaks with white-label BrandTheme',
        (tester) async {
      _setViewport(tester, const Size(1280, 800));

      final crimsonBrand = BrandTheme.fromColors(
        primary: const Color(0xFFE11D48),
        secondary: const Color(0xFFF59E0B),
        isWhiteLabeled: true,
        clubName: 'Crimson Iron',
      );
      expect(crimsonBrand.primary, isNot(equals(AppTheme.primary)));

      final exercises = [
        Exercise(
          id: 1,
          name: 'Press Banca',
          muscleGroup: 'CHEST',
          category: 'STRENGTH',
        ),
      ];

      await tester.pumpWidget(
        _wrapHarness(
          const CommandPaletteDialog(),
          brand: crimsonBrand,
          disableAnimations: true,
          overrides: [
            activeOrganizationProvider.overrideWithValue(null),
            myRoutinesProvider.overrideWith((_) async => const []),
            allExercisesProvider.overrideWith((_) async => exercises),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Search icon uses crimsonBrand.primary (not hardcoded AppTheme.primary)
      final searchIcon = tester.widget<Icon>(find.byIcon(Icons.search_rounded));
      expect(searchIcon.color, crimsonBrand.primary);

      // Previously-leaking items MUST NOT render raw AppTheme.primary (0xFF7C5CFF)!
      final resultsScrollable = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      );
      for (final itemKey in const [
        'command_item_nav:programs',
        'command_item_nav:coach',
        'command_item_nav:routines',
        'command_item_nav:profile',
        'command_item_exercise:1',
      ]) {
        final itemFinder = find.byKey(Key(itemKey));
        await tester.scrollUntilVisible(
          itemFinder,
          220,
          scrollable: resultsScrollable,
        );
        await tester.pumpAndSettle();

        final icon = tester.widget<Icon>(
          find.descendant(of: itemFinder, matching: find.byType(Icon)).first,
        );
        expect(icon.color, isNot(equals(AppTheme.primary)), reason: '$itemKey leaked AppTheme.primary');
        expect(
          icon.color == crimsonBrand.primary || icon.color == crimsonBrand.onBrandGradient,
          isTrue,
          reason: '$itemKey should use BrandTheme primary/onBrandGradient',
        );
      }

      // Verify footer result count passes WCAG AA (>= 4.5:1) on AppTheme.surface
      final countText = tester.widget<Text>(
        find.byWidgetPredicate(
          (w) => w is Text && (w.data?.contains('resultado') ?? false),
        ),
      );
      expect(
        contrastRatio(countText.style!.color!, AppTheme.surface),
        greaterThanOrEqualTo(4.5),
      );

      // Verify nav:spotter adopts white-label brand.secondary instead of hardcoded AppTheme.accent
      await tester.scrollUntilVisible(
        find.byKey(const Key('command_item_nav:spotter')),
        -220,
        scrollable: resultsScrollable,
      );
      await tester.pumpAndSettle();
      final spotterIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byKey(const Key('command_item_nav:spotter')),
          matching: find.byType(Icon),
        ).first,
      );
      expect(spotterIcon.color, equals(crimsonBrand.secondary));

      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 4. HomeScreen Navigation Shell Harmony, Single Haptic & Reduced Motion
  // =========================================================================
  group('4. HomeScreen shell harmony, single-haptic verification & reduced motion', () {
    Widget buildHomeShell({
      required String initialLocation,
      required WorkoutSession? activeSession,
      required BrandTheme brand,
      required bool disableAnimations,
      double textScale = 1.0,
    }) {
      final router = GoRouter(
        initialLocation: initialLocation,
        routes: [
          ShellRoute(
            builder: (_, __, child) => HomeScreen(child: child),
            routes: [
              GoRoute(path: '/', builder: (_, __) => const Center(child: Text('TabHome'))),
              GoRoute(path: '/feed', builder: (_, __) => const Center(child: Text('TabSocial'))),
              GoRoute(path: '/ranking', builder: (_, __) => const Center(child: Text('TabRanking'))),
              GoRoute(path: '/profile', builder: (_, __) => const Center(child: Text('TabProfile'))),
              GoRoute(path: '/workout', builder: (_, __) => const Center(child: Text('WorkoutPage'))),
            ],
          ),
        ],
      );
      return ProviderScope(
        overrides: [
          activeWorkoutProvider.overrideWith((ref) => _FixedWorkoutNotifier(ref, activeSession)),
          activeOrganizationProvider.overrideWithValue(null),
          myRoutinesProvider.overrideWith((_) async => const []),
          allExercisesProvider.overrideWith((_) async => const []),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.buildDarkTheme(brand: brand),
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(
              disableAnimations: disableAnimations,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          routerConfig: router,
        ),
      );
    }

    testWidgets('Active workout with disableAnimations: true settles cleanly (zero runaway timers) on Desktop & Mobile',
        (tester) async {
      final clubBrand = BrandTheme.fromColors(
        primary: const Color(0xFF00E5A0),
        secondary: const Color(0xFF00B4D8),
        isWhiteLabeled: true,
        clubName: 'Pulse Club',
      );
      final liveSession = _sampleLiveSession();

      // Desktop 1280x800 with active workout + reduced motion
      _setViewport(tester, const Size(1280, 800));
      await tester.pumpWidget(
        buildHomeShell(
          initialLocation: '/',
          activeSession: liveSession,
          brand: clubBrand,
          disableAnimations: true,
        ),
      );
      // MUST succeed without timing out on runaway repeating .animate() timers!
      await tester.pumpAndSettle();

      expect(find.text('Entreno activo'), findsOneWidget);
      expect(find.byKey(const Key('sidebar_workout_live_dot')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Mobile 360x640 @ 1.25x with active workout + reduced motion
      _setViewport(tester, const Size(360, 640));
      await tester.pumpWidget(
        buildHomeShell(
          initialLocation: '/',
          activeSession: liveSession,
          brand: clubBrand,
          disableAnimations: true,
          textScale: 1.25,
        ),
      );
      // MUST succeed without timing out on _WorkoutButton's repeat() pulse!
      await tester.pumpAndSettle();

      expect(find.text('Inicio'), findsOneWidget);
      expect(find.byIcon(Icons.timer_rounded), findsOneWidget);
      // Mobile active tab icon adopts white-label BrandTheme primary
      final activeHomeIcon = tester.widget<Icon>(find.byIcon(Icons.home_rounded));
      expect(activeHomeIcon.color, clubBrand.primary);
      // Mobile inactive tab labels use WCAG AA contrast (>= 4.5:1) & single-line ellipsis
      final socialLabel = tester.widget<Text>(find.text('Social'));
      expect(socialLabel.maxLines, 1);
      expect(socialLabel.overflow, TextOverflow.ellipsis);
      expect(
        contrastRatio(socialLabel.style!.color!, AppTheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('HomeScreen fires EXACTLY ONE haptic per interaction on Desktop & Mobile (zero double-haptic)',
        (tester) async {
      final hapticEvents = <dynamic>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          hapticEvents.add(call.arguments);
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final brand = BrandTheme.defaultBrand;

      // 1. Desktop sidebar interactions
      _setViewport(tester, const Size(1280, 800));
      await tester.pumpWidget(
        buildHomeShell(
          initialLocation: '/',
          activeSession: null,
          brand: brand,
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();

      // Sidebar nav tile -> exactly 1 selectionClick
      hapticEvents.clear();
      await tester.tap(find.text('Social'));
      await tester.pumpAndSettle();
      expect(hapticEvents, ['HapticFeedbackType.selectionClick']);
      expect(find.text('TabSocial'), findsOneWidget);

      // Sidebar search trigger pill -> exactly 1 selectionClick
      hapticEvents.clear();
      await tester.tap(find.byKey(const Key('sidebar_command_palette_trigger')));
      await tester.pumpAndSettle();
      expect(hapticEvents, ['HapticFeedbackType.selectionClick']);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Desktop Workout CTA -> exactly 1 mediumImpact (NO extra selectionClick!)
      hapticEvents.clear();
      await tester.tap(find.text('Entrenar'));
      await tester.pumpAndSettle();
      expect(hapticEvents, ['HapticFeedbackType.mediumImpact']);
      expect(find.text('WorkoutPage'), findsOneWidget);

      // 2. Mobile bottom bar interactions
      _setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(
        buildHomeShell(
          initialLocation: '/',
          activeSession: null,
          brand: brand,
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();

      // Mobile tab -> exactly 1 selectionClick
      hapticEvents.clear();
      await tester.tap(find.text('Ranking'));
      await tester.pumpAndSettle();
      expect(hapticEvents, ['HapticFeedbackType.selectionClick']);
      expect(find.text('TabRanking'), findsOneWidget);

      // Mobile workout button -> exactly 1 mediumImpact (NO extra selectionClick!)
      hapticEvents.clear();
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(hapticEvents, ['HapticFeedbackType.mediumImpact']);
      expect(find.text('WorkoutPage'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 5. Router Peer-Tab 180ms Cross-Fade & Reduced-Motion Support
  // =========================================================================
  group('5. routerProvider peer-tab 180ms cross-fade & reduced motion', () {
    Future<void> verifyPeerTabTransitions(
      WidgetTester tester, {
      required bool disableAnimations,
      required Duration expectedDuration,
    }) async {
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
          activeWorkoutProvider.overrideWith((ref) => _FixedWorkoutNotifier(ref, null)),
        ],
      );
      addTearDown(container.dispose);

      final router = container.read(routerProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(disableAnimations: disableAnimations),
              child: child!,
            ),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final peerTabs = <(String route, Type screenType)>[
        ('/', DashboardScreen),
        ('/feed', FeedScreen),
        ('/ranking', RankingScreen),
        ('/profile', ProfileScreen),
      ];

      for (final (route, screenType) in peerTabs) {
        router.go(route);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final screenFinder = find.byType(screenType);
        expect(screenFinder, findsOneWidget, reason: 'Expected $screenType on $route');
        final element = tester.element(screenFinder);
        final modalRoute = ModalRoute.of(element);
        expect(modalRoute, isNotNull);
        expect(
          modalRoute!.settings,
          isA<CustomTransitionPage<void>>(),
          reason: 'Peer tab $route must use CustomTransitionPage cross-fade',
        );
        final page = modalRoute.settings as CustomTransitionPage<void>;
        expect(page.transitionDuration, expectedDuration);
        expect(page.reverseTransitionDuration, expectedDuration);

        // Verify transitionsBuilder uses stateless CurveTween (zero leaked status listeners)
        if (!disableAnimations) {
          var statusListenersAdded = 0;
          final probe = _ListenerCountingAnimation(
            onAddStatus: () => statusListenersAdded++,
          );
          page.transitionsBuilder(
            element,
            probe,
            kAlwaysDismissedAnimation,
            const SizedBox.shrink(),
          );
          expect(
            statusListenersAdded,
            0,
            reason: '_tabFade on $route must not leak undisposed CurvedAnimation status listeners',
          );
        }
      }

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('uses 180ms CustomTransitionPage cross-fade on /, /feed, /ranking, /profile',
        (tester) async {
      await verifyPeerTabTransitions(
        tester,
        disableAnimations: false,
        expectedDuration: const Duration(milliseconds: 180),
      );
    });

    testWidgets('snaps instantly (Duration.zero) on peer-tab routes when disableAnimations is true',
        (tester) async {
      await verifyPeerTabTransitions(
        tester,
        disableAnimations: true,
        expectedDuration: Duration.zero,
      );
    });
  });
}
