import 'dart:async';
import 'dart:io';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/exercise.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/services/safe_storage.dart';
import 'package:carvigym/services/workout_sound_service.dart';
import 'package:carvigym/widgets/charts/strength_standards_card.dart';
import 'package:carvigym/widgets/charts/workout_heatmap.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:carvigym/widgets/workout/plate_calculator_sheet.dart';
import 'package:carvigym/widgets/workout/warmup_calculator_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _loadAppFonts() async {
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

Widget _wrapHarness(
  Widget child, {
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

Future<void> _setViewport(
  WidgetTester tester,
  Size size, {
  double dpr = 1.0,
}) async {
  tester.view.physicalSize = Size(size.width * dpr, size.height * dpr);
  tester.view.devicePixelRatio = dpr;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

class _InMemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> store = {};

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
}

class _DelayedReadStorage extends _InMemorySecureStorage {
  final Completer<String?> readGate = Completer<String?>();

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) =>
      readGate.future;
}

void main() {
  setUpAll(() async {
    await _loadAppFonts();
  });

  // =========================================================================
  // 1. WarmupPlan pure math & WarmupCalculatorSheet UI
  // =========================================================================
  group('WarmupPlan.generate scientific pyramid math', () {
    test('classic 100 kg x 5 (20 kg bar) yields exact 5-step pyramid & plates', () {
      final plan = WarmupPlan.generate(
        workingWeightKg: 100.0,
        workingReps: 5,
        barWeightKg: 20.0,
      );

      expect(plan.sets.length, 5);
      expect(plan.sets.map((s) => s.weightKg).toList(), [20.0, 50.0, 70.0, 85.0, 92.5]);
      expect(plan.sets.map((s) => s.reps).toList(), [10, 6, 4, 2, 1]);
      expect(plan.sets.first.isEmptyBar, isTrue);
      expect(plan.sets.first.platesPerSide, isEmpty);
      expect(plan.sets[1].platesPerSide, [15.0]);
      expect(plan.sets[2].platesPerSide, [25.0]);
      expect(plan.sets[3].platesPerSide, [25.0, 5.0, 2.5]);
      expect(plan.sets[4].platesPerSide, [25.0, 10.0, 1.25]);
      expect(plan.totalWarmupReps, 23);
      expect(plan.estimatedMinutes, greaterThan(0));
    });

    test('heavy 140 kg x 5 rounds to nearest 2.5 kg & is strictly ascending', () {
      final plan = WarmupPlan.generate(
        workingWeightKg: 140.0,
        workingReps: 5,
        barWeightKg: 20.0,
      );

      expect(plan.sets.length, 5);
      expect(plan.sets.map((s) => s.weightKg).toList(), [20.0, 70.0, 97.5, 120.0, 130.0]);
      for (var i = 0; i < plan.sets.length; i++) {
        expect(plan.sets[i].weightKg % 2.5, closeTo(0.0, 1e-6));
        expect(plan.sets[i].weightKg, lessThan(140.0));
        if (i > 0) {
          expect(plan.sets[i].weightKg, greaterThan(plan.sets[i - 1].weightKg));
        }
      }
      // 120 kg -> 50 kg per side = 25 + 25
      expect(plan.sets[3].platesPerSide, [25.0, 25.0]);
      // 130 kg -> 55 kg per side = 25 + 25 + 5
      expect(plan.sets[4].platesPerSide, [25.0, 25.0, 5.0]);
    });

    test('medium 80 kg x 8 yields 4 clean steps without redundant heavy single', () {
      final plan = WarmupPlan.generate(
        workingWeightKg: 80.0,
        workingReps: 8,
        barWeightKg: 20.0,
      );

      expect(plan.sets.map((s) => s.weightKg).toList(), [20.0, 40.0, 55.0, 67.5]);
      expect(plan.sets.map((s) => s.reps).toList(), [10, 6, 4, 2]);
      expect(plan.sets[1].platesPerSide, [10.0]);
    });

    test('light weight <= barWeightKg (20 kg and 15 kg with 20 kg bar) never exceeds target', () {
      final exactBar = WarmupPlan.generate(
        workingWeightKg: 20.0,
        workingReps: 10,
        barWeightKg: 20.0,
      );
      expect(exactBar.sets.length, 1);
      expect(exactBar.sets.first.weightKg, 20.0);
      expect(exactBar.sets.first.isEmptyBar, isTrue);
      expect(exactBar.sets.first.platesPerSide, isEmpty);

      final underBar = WarmupPlan.generate(
        workingWeightKg: 15.0,
        workingReps: 12,
        barWeightKg: 20.0,
      );
      expect(underBar.sets.length, 1);
      expect(underBar.sets.first.weightKg, 15.0);
      expect(underBar.sets.first.weightKg, lessThanOrEqualTo(15.0));
      expect(underBar.sets.first.platesPerSide, isEmpty);
    });

    test('zero / bodyweight working weight returns activation sets without NaN', () {
      final plan = WarmupPlan.generate(
        workingWeightKg: 0.0,
        workingReps: 12,
        barWeightKg: 20.0,
      );
      expect(plan.sets.length, 2);
      for (final s in plan.sets) {
        expect(s.weightKg, 0.0);
        expect(s.percentOfWorking.isFinite, isTrue);
        expect(s.platesPerSide, isEmpty);
      }
    });

    test('dumbbell / 0 kg bar mode omits empty bar & computes ascending steps', () {
      final plan = WarmupPlan.generate(
        workingWeightKg: 40.0,
        workingReps: 8,
        barWeightKg: 0.0,
      );
      expect(plan.sets.map((s) => s.weightKg).toList(), [20.0, 27.5, 35.0]);
      for (final s in plan.sets) {
        expect(s.isEmptyBar, isFalse);
        expect(s.platesPerSide, isEmpty);
        expect(s.weightKg, lessThan(40.0));
      }

      // Tiny dumbbell edge case (2 kg)
      final tiny = WarmupPlan.generate(
        workingWeightKg: 2.0,
        workingReps: 12,
        barWeightKg: 0.0,
      );
      expect(tiny.sets, isNotEmpty);
      expect(tiny.sets.first.weightKg, lessThan(2.0));
      expect(tiny.sets.first.weightKg, greaterThan(0.0));
    });
  });

  testWidgets('WarmupCalculatorSheet steppers, bar switch & onAddWarmupSets at 360x640 @ 1.25x',
      (tester) async {
    await _setViewport(tester, const Size(360, 640));
    List<WarmupSet>? added;

    await tester.pumpWidget(
      _wrapHarness(
        Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showWarmupCalculatorSheet(
                context,
                initialWeightKg: 100.0,
                workingReps: 5,
                exerciseName: 'Sentadilla con barra',
                onAddWarmupSets: (sets) => added = sets,
              ),
              child: const Text('Abrir calentamiento'),
            ),
          ),
        ),
        textScale: 1.25,
      ),
    );

    await tester.tap(find.text('Abrir calentamiento'));
    await tester.pumpAndSettle();

    expect(find.text('Pirámide de calentamiento'), findsOneWidget);
    expect(find.text('Sentadilla con barra'), findsOneWidget);
    expect(find.text('100 kg'), findsOneWidget);
    expect(find.text('20 kg × 10'), findsOneWidget);
    expect(find.text('92.5 kg × 1'), findsOneWidget);

    // Step weight +10 kg -> 110 kg
    await tester.tap(find.text('+10'));
    await tester.pumpAndSettle();
    expect(find.text('110 kg'), findsOneWidget);

    // Switch to 0 kg dumbbell bar
    await tester.tap(find.text('Sin barra (0 kg)'));
    await tester.pumpAndSettle();
    expect(find.text('Solo barra vacía · 0 discos por lado'), findsNothing);

    // Tap CTA "Añadir al entreno"
    final cta = find.text('Añadir al entreno');
    await tester.ensureVisible(cta);
    await tester.tap(cta);
    await tester.pumpAndSettle();

    expect(added, isNotNull);
    expect(added!.length, greaterThanOrEqualTo(3));
    expect(tester.takeException(), isNull);
  });

  // =========================================================================
  // 2. AppCard variants, SectionHeader, EmptyState & ErrorState
  // =========================================================================
  testWidgets('AppCard variants, SectionHeader, EmptyState & ErrorState render cleanly at 360x640 @ 1.25x',
      (tester) async {
    await _setViewport(tester, const Size(360, 640));
    var tappedCard = false;
    var tappedHeaderAction = false;
    var retried = false;

    final customBrand = BrandTheme.fromColors(
      primary: const Color(0xFFFF6B00),
      secondary: const Color(0xFF00E5A0),
      isWhiteLabeled: true,
      clubName: 'Obsidian Club',
    );

    await tester.pumpWidget(
      _wrapHarness(
        SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                'Tu rendimiento',
                subtitle: 'Últimos 30 días',
                icon: Icons.bolt_rounded,
                action: 'Ver todo',
                onAction: () => tappedHeaderAction = true,
              ),
              AppCard(
                variant: AppCardVariant.standard,
                onTap: () => tappedCard = true,
                child: const Text('Card Standard'),
              ),
              const AppCard(
                variant: AppCardVariant.glass,
                highlight: true,
                child: Text('Card Glass Highlight'),
              ),
              const AppCard(
                variant: AppCardVariant.hero,
                child: Text('Card Hero Brand'),
              ),
              const AppCard(
                variant: AppCardVariant.subtle,
                child: Text('Card Subtle'),
              ),
              SizedBox(
                height: 180,
                child: ErrorState(
                  'Sin conexión al servidor',
                  onRetry: () => retried = true,
                ),
              ),
              const SizedBox(
                height: 220,
                child: EmptyState(
                  icon: Icons.fitness_center_rounded,
                  title: 'Sin entrenamientos',
                  message: 'Empieza tu primera sesión para ver tu progreso.',
                ),
              ),
            ],
          ),
        ),
        brand: customBrand,
        textScale: 1.25,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Card Standard'), findsOneWidget);
    expect(find.text('Card Glass Highlight'), findsOneWidget);
    expect(find.text('Card Hero Brand'), findsOneWidget);
    expect(find.text('Card Subtle'), findsOneWidget);
    expect(find.text('Algo ha fallado'), findsOneWidget);
    expect(find.text('Sin entrenamientos'), findsOneWidget);

    await tester.tap(find.text('Card Standard'));
    await tester.tap(find.text('Ver todo'));
    await tester.ensureVisible(find.text('Reintentar'));
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(tappedCard, isTrue);
    expect(tappedHeaderAction, isTrue);
    expect(retried, isTrue);
    expect(tester.takeException(), isNull);
  });

  // =========================================================================
  // 3. ShimmerBox & composite skeletons (reduced-motion pumpAndSettle + live)
  // =========================================================================
  group('Shimmer skeletons', () {
    testWidgets('ShimmerBox and composite skeletons never hang pumpAndSettle when animations disabled',
        (tester) async {
      await _setViewport(tester, const Size(360, 640));

      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            child: Column(
              children: const [
                ShimmerBox(width: 120, height: 20),
                SizedBox(height: 12),
                DashboardSkeleton(),
                ChartSkeleton(),
                ListCardsSkeleton(count: 3, height: 74),
                ClubSkeleton(),
              ],
            ),
          ),
          disableAnimations: true,
          textScale: 1.25,
        ),
      );

      // Must settle cleanly without hanging on infinite tickers.
      await tester.pumpAndSettle();
      expect(find.byType(ShimmerBox), findsWidgets);
      expect(find.byType(DashboardSkeleton), findsOneWidget);
      expect(find.byType(ChartSkeleton), findsOneWidget);
      expect(find.byType(ListCardsSkeleton), findsOneWidget);
      expect(find.byType(ClubSkeleton), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ShimmerBox animates smoothly when animations are enabled',
        (tester) async {
      await _setViewport(tester, const Size(1280, 800));
      await tester.pumpWidget(
        _wrapHarness(
          const Center(child: ShimmerBox(width: 220, height: 44, radius: 16)),
          disableAnimations: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 4. AnimatedCounter & AnimatedProgressBar
  // =========================================================================
  testWidgets('AnimatedCounter uses tabular figures & AnimatedProgressBar handles edge values',
      (tester) async {
    await _setViewport(tester, const Size(360, 640));
    await tester.pumpWidget(
      _wrapHarness(
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedCounter(
                value: 1425.5,
                decimals: 1,
                prefix: '+',
                suffix: ' kg',
                style: AppTheme.display(32),
              ),
              const AnimatedCounter(
                value: double.nan,
                suffix: ' pts',
              ),
              const SizedBox(height: 16),
              const AnimatedProgressBar(value: 0.0),
              const SizedBox(height: 10),
              const AnimatedProgressBar(value: 0.68, height: 10),
              const SizedBox(height: 10),
              const AnimatedProgressBar(value: 1.4, color: AppTheme.success),
            ],
          ),
        ),
        disableAnimations: false,
      ),
    );

    await tester.pumpAndSettle();

    final textWidget = tester.widget<Text>(find.text('+1425.5 kg'));
    expect(
      textWidget.style?.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    expect(find.text('0 pts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // =========================================================================
  // 5. CommandPalette fuzzy search, keyboard navigation, B2B gating & dispatch
  // =========================================================================
  group('CommandPalette', () {
    test('fuzzyCommandScore handles Spanish diacritics, English aliases & subsequences', () {
      const statsItem = CommandPaletteItem(
        id: 'nav:stats',
        title: 'Estadísticas',
        icon: Icons.bar_chart_rounded,
        section: CommandPaletteSection.navigation,
        route: '/stats',
        keywords: ['stats', 'analytics', 'volumen'],
      );
      const plateItem = CommandPaletteItem(
        id: 'tool:plates',
        title: 'Calculadora de Discos',
        icon: Icons.calculate_rounded,
        section: CommandPaletteSection.tools,
        keywords: ['plates', 'barbell'],
      );

      expect(fuzzyCommandScore('estadisticas', statsItem), greaterThan(50));
      expect(fuzzyCommandScore('stats', statsItem), greaterThan(40));
      expect(fuzzyCommandScore('cal disc', plateItem), greaterThan(0));
      expect(fuzzyCommandScore('plates', plateItem), greaterThan(40));
      expect(fuzzyCommandScore('zzzznotfound', plateItem), 0);
    });

    testWidgets('Ctrl+K opens palette, filters routines/exercises/B2B staff items & dispatches tap',
        (tester) async {
      await _setViewport(tester, const Size(1280, 800));
      final dispatchedRoutes = <(String, bool)>[];

      const staffOrg = OrganizationSummary(
        id: 42,
        name: 'Iron Lab Madrid',
        slug: 'iron-lab',
        orgType: 'GYM',
        inviteCode: 'IRON42',
        myRole: 'OWNER',
        myMembershipStatus: 'ACTIVE',
      );
      final routines = [
        Routine(
          id: 99,
          creatorId: 1,
          creatorUsername: 'carvima',
          name: 'Push Pull Pierna Elite',
        ),
      ];
      final exercises = [
        Exercise(
          id: 7,
          name: 'Press Banca Inclinado',
          muscleGroup: 'CHEST',
          category: 'STRENGTH',
        ),
      ];

      await tester.pumpWidget(
        _wrapHarness(
          CommandPaletteShortcuts(
            onNavigate: (route, {bool push = false}) {
              dispatchedRoutes.add((route, push));
            },
            child: const Center(child: Text('Workspace')),
          ),
          overrides: [
            activeOrganizationProvider.overrideWithValue(staffOrg),
            myRoutinesProvider.overrideWith((_) async => routines),
            allExercisesProvider.overrideWith((_) async => exercises),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Open via Ctrl+K
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('command_palette_search_input')), findsOneWidget);

      // Search B2B Kiosk mode (visible because user is OWNER staff)
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'kiosco',
      );
      await tester.pumpAndSettle();
      expect(find.text('Modo Kiosco QR'), findsOneWidget);

      // Search custom routine and execute via Enter
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'Push Pull',
      );
      await tester.pumpAndSettle();
      expect(find.text('Push Pull Pierna Elite'), findsOneWidget);

      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();

      expect(dispatchedRoutes, [('/routines/99', false)]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hides B2B staff actions for regular MEMBER and launches instant tools cleanly at 360x640',
        (tester) async {
      await _setViewport(tester, const Size(360, 640));
      const memberOrg = OrganizationSummary(
        id: 10,
        name: 'Member Club',
        slug: 'member-club',
        orgType: 'GYM',
        inviteCode: 'MEM10',
        myRole: 'MEMBER',
      );

      await tester.pumpWidget(
        _wrapHarness(
          Consumer(
            builder: (context, ref, _) => Center(
              child: ElevatedButton(
                onPressed: () => showCommandPalette(context, ref),
                child: const Text('Abrir paleta'),
              ),
            ),
          ),
          overrides: [
            activeOrganizationProvider.overrideWithValue(memberOrg),
            myRoutinesProvider.overrideWith((_) async => const []),
            allExercisesProvider.overrideWith((_) async => const []),
          ],
          textScale: 1.25,
        ),
      );

      await tester.tap(find.text('Abrir paleta'));
      await tester.pumpAndSettle();

      // Search for B2B panel -> must not exist for MEMBER
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'Panel B2B',
      );
      await tester.pumpAndSettle();
      expect(find.text('Abrir Panel B2B'), findsNothing);
      expect(find.text('Sin coincidencias'), findsOneWidget);

      // Search for Plate Calculator -> tap -> opens PlateCalculatorSheet
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'discos',
      );
      await tester.pumpAndSettle();
      expect(find.text('Calculadora de Discos'), findsOneWidget);

      await tester.tap(find.text('Calculadora de Discos'));
      await tester.pumpAndSettle();

      expect(find.byType(PlateCalculatorSheet), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('supports ArrowDown/ArrowUp/Enter/Escape keyboard nav and flagship routes',
        (tester) async {
      await _setViewport(tester, const Size(1280, 800));
      final dispatchedRoutes = <(String, bool)>[];
      Exercise? selectedExercise;

      final exercises = [
        Exercise(
          id: 55,
          name: 'Peso Muerto Rumano',
          muscleGroup: 'HAMSTRINGS',
          category: 'STRENGTH',
        ),
      ];

      await tester.pumpWidget(
        _wrapHarness(
          Consumer(
            builder: (context, ref, _) => Center(
              child: ElevatedButton(
                onPressed: () => showCommandPalette(
                  context,
                  ref,
                  onNavigate: (route, {bool push = false}) {
                    dispatchedRoutes.add((route, push));
                  },
                  onSelectExercise: (ex) => selectedExercise = ex,
                ),
                child: const Text('Launch'),
              ),
            ),
          ),
          overrides: [
            activeOrganizationProvider.overrideWithValue(null),
            myRoutinesProvider.overrideWith((_) async => const []),
            allExercisesProvider.overrideWith((_) async => exercises),
          ],
        ),
      );

      // 1. Open -> ArrowDown x2 -> ArrowUp x1 -> selects index 1 ('Entrenar' -> '/workout')
      await tester.tap(find.text('Launch'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(dispatchedRoutes.last, ('/workout', false));

      // 2. Open -> Escape closes without dispatching
      await tester.tap(find.text('Launch'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('command_palette_search_input')), findsNothing);
      expect(dispatchedRoutes.length, 1);

      // 3. Open -> search 'anatomico' -> dispatches '/anatomy'
      await tester.tap(find.text('Launch'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'anatomico',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Estudio Anatómico 3D'));
      await tester.pumpAndSettle();
      expect(dispatchedRoutes.last, ('/anatomy', false));

      // 4. Open -> search 'mesociclos' -> dispatches '/programs'
      await tester.tap(find.text('Launch'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'mesociclos',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Planificador de Mesociclos IA'));
      await tester.pumpAndSettle();
      expect(dispatchedRoutes.last, ('/programs', false));

      // 5. Open -> search 'chat' -> dispatches '/conversations' (live router path)
      await tester.tap(find.text('Launch'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'chat',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mensajes'));
      await tester.pumpAndSettle();
      expect(dispatchedRoutes.last, ('/conversations', false));

      // 6. Open -> search cached exercise -> invokes onSelectExercise
      await tester.tap(find.text('Launch'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'Rumano',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Peso Muerto Rumano'));
      await tester.pumpAndSettle();
      expect(selectedExercise?.id, 55);

      // 7. Open -> search 'calentamiento' -> launches WarmupCalculatorSheet
      await tester.tap(find.text('Launch'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'calentamiento',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generador de Calentamiento'));
      await tester.pumpAndSettle();
      expect(find.byType(WarmupCalculatorSheet), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 6. WorkoutHeatmapCard (360x640 @ 1.25x AND 1280x800 Desktop)
  // =========================================================================
  group('WorkoutHeatmapCard', () {
    final anchor = DateTime(2026, 11, 15);
    final sampleDays = [
      HeatmapDayItem(
        date: DateTime(2026, 11, 14),
        workoutCount: 1,
        volumeKg: 4200,
        totalSets: 18,
      ),
      HeatmapDayItem(
        date: DateTime(2026, 11, 12),
        workoutCount: 2,
        volumeKg: 7500,
        totalSets: 28,
      ),
      HeatmapDayItem(
        date: DateTime(2026, 10, 28),
        workoutCount: 1,
        volumeKg: 1800,
        totalSets: 10,
      ),
    ];

    testWidgets('renders & inspects tapped day pill at 360x640 @ 1.25x with zero overflow',
        (tester) async {
      await _setViewport(tester, const Size(360, 640));
      HeatmapDayItem? tappedDay;

      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: WorkoutHeatmapCard(
              days: sampleDays,
              totalWorkouts: 42,
              activeDays: 36,
              longestStreak: 11,
              totalVolumeKg: 148500,
              endDate: anchor,
              onDaySelected: (d) => tappedDay = d,
            ),
          ),
          textScale: 1.25,
        ),
      );
      await tester.pumpAndSettle();

      // Spanish weekday labels & legend
      expect(find.text('L'), findsOneWidget);
      expect(find.text('X'), findsOneWidget);
      expect(find.text('D'), findsOneWidget);
      expect(find.text('Menos'), findsOneWidget);
      expect(find.text('Más'), findsOneWidget);

      // Tap Nov 14 active day cell
      final nov14 = find.byKey(const Key('heatmap_cell_2026-11-14'));
      expect(nov14, findsOneWidget);
      await tester.ensureVisible(nov14);
      await tester.tap(nov14);
      await tester.pumpAndSettle();

      expect(tappedDay?.workoutCount, 1);
      expect(find.byKey(const Key('heatmap_detail_pill')), findsOneWidget);
      expect(
        find.text('14 nov · 1 entreno · 4.2t · 18 series'),
        findsOneWidget,
      );

      // Tap rest day (Nov 13)
      final nov13 = find.byKey(const Key('heatmap_cell_2026-11-13'));
      await tester.ensureVisible(nov13);
      await tester.tap(nov13);
      await tester.pumpAndSettle();
      expect(find.text('13 nov · Día de descanso'), findsOneWidget);

      // Tap same cell again dismisses pill
      await tester.tap(nov13);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('heatmap_detail_pill')), findsNothing);

      expect(tester.takeException(), isNull);
    });

    testWidgets('merges duplicate same-day entries and formats sub-1000kg volume accurately',
        (tester) async {
      await _setViewport(tester, const Size(360, 640));
      final dupDays = [
        HeatmapDayItem(
          date: DateTime(2026, 11, 14, 9, 0),
          workoutCount: 1,
          volumeKg: 400,
          totalSets: 8,
        ),
        HeatmapDayItem(
          date: DateTime(2026, 11, 14, 18, 0),
          workoutCount: 1,
          volumeKg: 450,
          totalSets: 7,
        ),
      ];
      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: WorkoutHeatmapCard(
              days: dupDays,
              totalWorkouts: 2,
              activeDays: 1,
              longestStreak: 1,
              totalVolumeKg: 850,
              endDate: DateTime(2026, 11, 15),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final nov14 = find.byKey(const Key('heatmap_cell_2026-11-14'));
      await tester.ensureVisible(nov14);
      await tester.tap(nov14);
      await tester.pumpAndSettle();

      expect(
        find.text('14 nov · 2 entrenos · 850 kg · 15 series'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders crisp wide layout at 1280x800 Desktop with empty days gracefully',
        (tester) async {
      await _setViewport(tester, const Size(1280, 800));
      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                WorkoutHeatmapCard(
                  days: sampleDays,
                  totalWorkouts: 42,
                  activeDays: 36,
                  longestStreak: 11,
                  totalVolumeKg: 148500,
                  endDate: anchor,
                ),
                WorkoutHeatmapCard(
                  days: const [],
                  totalWorkouts: 0,
                  activeDays: 0,
                  longestStreak: 0,
                  totalVolumeKg: 0,
                  endDate: anchor,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 7. StrengthStandardsCard (360x640 @ 1.25x & 1280x800 Desktop)
  // =========================================================================
  group('StrengthStandardsCard', () {
    const sampleLifts = [
      LiftStandardItem(
        name: 'Sentadilla',
        estimated1RmKg: 147.5,
        bodyWeightRatio: 1.84,
        tier: 'ADVANCED',
        nextTierKg: 160.0,
        tierProgress: 0.72,
      ),
      LiftStandardItem(
        name: 'Press Banca',
        estimated1RmKg: 112.5,
        bodyWeightRatio: 1.41,
        tier: 'Intermedio',
        nextTier: 'Avanzado',
        kgToNextTier: 7.5,
        tierProgress: 0.85,
      ),
      LiftStandardItem(
        name: 'Peso Muerto',
        estimated1RmKg: 245.0,
        bodyWeightRatio: 3.06,
        tier: 'WORLD_CLASS',
      ),
    ];

    testWidgets('displays Power Score, DOTS, Big 3, segmented bars & motivation pills at 360x640 @ 1.25x',
        (tester) async {
      await _setViewport(tester, const Size(360, 640));
      LiftStandardItem? tappedLift;

      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: StrengthStandardsCard(
              bodyWeightKg: 80.0,
              overallScore: 84,
              overallTier: 'ADVANCED',
              powerTotalKg: 505.0,
              dotsScore: 348.6,
              lifts: sampleLifts,
              onLiftTap: (lift) => tappedLift = lift,
            ),
          ),
          textScale: 1.25,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Estándares de Fuerza'), findsOneWidget);
      expect(find.text('84'), findsOneWidget);
      expect(find.text('DOTS 348.6'), findsOneWidget);
      expect(find.text('505 kg'), findsOneWidget);
      expect(find.text('Sentadilla + Banca + Peso Muerto'), findsOneWidget);
      expect(find.text('+12.5 kg para Élite'), findsOneWidget);
      expect(find.text('+7.5 kg para Avanzado'), findsOneWidget);
      expect(find.text('Nivel máximo Mundial alcanzado'), findsOneWidget);

      await tester.ensureVisible(find.text('Sentadilla'));
      await tester.tap(find.text('Sentadilla'));
      await tester.pumpAndSettle();
      expect(tappedLift?.name, 'Sentadilla');
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders full tier labels on 1280x800 Desktop & empty lift state safely',
        (tester) async {
      await _setViewport(tester, const Size(1280, 800));
      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: const [
                StrengthStandardsCard(
                  bodyWeightKg: 80,
                  overallScore: 84,
                  overallTier: 'Avanzado',
                  powerTotalKg: 505,
                  dotsScore: 348.6,
                  lifts: sampleLifts,
                ),
                StrengthStandardsCard(
                  bodyWeightKg: 75,
                  overallScore: 0,
                  overallTier: 'NOVICE',
                  powerTotalKg: 0,
                  dotsScore: 0,
                  lifts: [],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Novato'), findsWidgets);
      expect(find.text('Principiante'), findsWidgets);
      expect(find.text('Mundial'), findsWidgets);
      expect(
        find.textContaining('Registra tus levantamientos básicos'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 8. WorkoutSoundService toggle persistence & safe feedback dispatch
  // =========================================================================
  group('WorkoutSoundService', () {
    test('defaults to true, persists toggle under workout_sounds_enabled & restores on load',
        () async {
      final fakeDelegate = _InMemorySecureStorage();
      final storage = SafeStorage(fakeDelegate);
      final haptics = <WorkoutHapticType>[];
      final sounds = <SystemSoundType>[];

      final service = WorkoutSoundService(
        storage: storage,
        hapticDispatcher: (t) async => haptics.add(t),
        soundDispatcher: (t) async => sounds.add(t),
      );

      // Default before and after empty load is true
      expect(service.enabled, isTrue);
      expect(await service.load(), isTrue);

      // Trigger all 6 patterns while enabled
      await service.playSetLogged();
      await service.playPrCelebration();
      await service.playRestCountdownTick();
      await service.playRestFinished();
      await service.playCheckInGranted();
      await service.playCheckInDenied();

      expect(haptics, [
        WorkoutHapticType.medium,
        WorkoutHapticType.heavy,
        WorkoutHapticType.selection,
        WorkoutHapticType.selection,
        WorkoutHapticType.heavy,
        WorkoutHapticType.medium,
        WorkoutHapticType.vibrate,
      ]);
      expect(sounds.length, 6);

      // Toggle off and verify persistence key
      expect(await service.toggle(), isFalse);
      expect(fakeDelegate.store[WorkoutSoundService.prefKey], 'false');

      // Silence when disabled
      haptics.clear();
      sounds.clear();
      await service.playSetLogged();
      await service.playPrCelebration();
      await service.playRestCountdownTick();
      await service.playRestFinished();
      await service.playCheckInGranted();
      await service.playCheckInDenied();
      expect(haptics, isEmpty);
      expect(sounds, isEmpty);

      // Fresh instance loads persisted disabled state
      final reloaded = WorkoutSoundService(storage: SafeStorage(fakeDelegate));
      expect(await reloaded.load(), isFalse);
      expect(reloaded.enabled, isFalse);

      // Re-enable and confirm persistence
      await reloaded.setEnabled(true);
      expect(fakeDelegate.store[WorkoutSoundService.prefKey], 'true');
    });

    test('fails safely as no-op when native haptic/sound channels throw', () async {
      final service = WorkoutSoundService(
        storage: SafeStorage(_InMemorySecureStorage()),
        hapticDispatcher: (_) => throw MissingPluginException('no haptics'),
        soundDispatcher: (_) => throw PlatformException(code: 'UNSUPPORTED'),
      );

      await expectLater(service.playSetLogged(), completes);
      await expectLater(service.playPrCelebration(), completes);
      await expectLater(service.playRestCountdownTick(), completes);
      await expectLater(service.playRestFinished(), completes);
      await expectLater(service.playCheckInGranted(), completes);
      await expectLater(service.playCheckInDenied(), completes);
    });

    test('Riverpod workoutSoundsEnabledProvider syncs toggles cleanly', () async {
      final fakeDelegate = _InMemorySecureStorage();
      final service = WorkoutSoundService(storage: SafeStorage(fakeDelegate));
      final container = ProviderContainer(
        overrides: [workoutSoundServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);

      expect(container.read(workoutSoundsEnabledProvider), isTrue);
      await container.read(workoutSoundsEnabledProvider.notifier).toggle();
      expect(container.read(workoutSoundsEnabledProvider), isFalse);
      expect(service.enabled, isFalse);
      expect(fakeDelegate.store[WorkoutSoundService.prefKey], 'false');
    });
  });

  // =========================================================================
  // 9. Deep Review Regression Guards (DST, Focus, Keyboard Insets, Races, Edge Math)
  // =========================================================================
  group('Deep Review Regression Guards', () {
    testWidgets('WorkoutHeatmapCard preserves every date across spring-forward DST & year boundary',
        (tester) async {
      await _setViewport(tester, const Size(1440, 900));

      // 16-week span ending Sun 2026-04-19 crosses Europe/Madrid spring-forward (2026-03-29).
      final dstEnd = DateTime(2026, 4, 19);
      final dstDays = [
        HeatmapDayItem(
          date: DateTime(2026, 3, 29),
          workoutCount: 1,
          volumeKg: 3500,
          totalSets: 14,
        ),
      ];

      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: WorkoutHeatmapCard(
              days: dstDays,
              totalWorkouts: 1,
              activeDays: 1,
              longestStreak: 1,
              totalVolumeKg: 3500,
              endDate: dstEnd,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Every single day in the 112-day span must exist exactly once (including 2026-03-29).
      for (var i = 0; i < 112; i++) {
        final d = DateTime(2025, 12, 29 + i);
        expect(
          find.byKey(Key('heatmap_cell_${formatHeatmapDateKey(d)}')),
          findsOneWidget,
          reason: 'Expected calendar cell for ${formatHeatmapDateKey(d)}',
        );
      }

      // Tap DST transition day 2026-03-29 and confirm exact detail pill.
      final mar29 = find.byKey(const Key('heatmap_cell_2026-03-29'));
      await tester.ensureVisible(mar29);
      await tester.tap(mar29);
      await tester.pumpAndSettle();
      expect(find.text('29 mar · 1 entreno · 3.5t · 14 series'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('WorkoutHeatmapCard handles year-boundary Jan 5 & negative KPI clamps at 360x640 @ 1.5x',
        (tester) async {
      await _setViewport(tester, const Size(360, 640));

      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: WorkoutHeatmapCard(
              days: [
                HeatmapDayItem(
                  date: DateTime(2026, 12, 31),
                  workoutCount: 1,
                  volumeKg: 999.8,
                  totalSets: 12,
                ),
                HeatmapDayItem(
                  date: DateTime(2027, 1, 4),
                  workoutCount: 1,
                  volumeKg: 2100,
                  totalSets: 16,
                ),
              ],
              totalWorkouts: -5,
              activeDays: -2,
              longestStreak: -1,
              totalVolumeKg: -100,
              endDate: DateTime(2027, 1, 5),
            ),
          ),
          textScale: 1.5,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('heatmap_cell_2026-12-31')), findsOneWidget);
      expect(find.byKey(const Key('heatmap_cell_2027-01-01')), findsOneWidget);
      expect(find.byKey(const Key('heatmap_cell_2027-01-04')), findsOneWidget);
      expect(find.text('0d racha'), findsOneWidget);

      final dec31 = find.byKey(const Key('heatmap_cell_2026-12-31'));
      await tester.ensureVisible(dec31);
      await tester.tap(dec31);
      await tester.pumpAndSettle();
      expect(find.text('31 dic · 1 entreno · 1.0t · 12 series'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'CommandPaletteShortcuts preserves child autofocus, works after unfocus, supports Meta+K, ignores Ctrl+Alt+K, and recovers after unmount',
        (tester) async {
      await _setViewport(tester, const Size(1280, 800));
      final inputFocus = FocusNode();
      addTearDown(inputFocus.dispose);

      Widget buildApp() => _wrapHarness(
            CommandPaletteShortcuts(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: TextField(
                  key: const Key('screen_autofocus_input'),
                  focusNode: inputFocus,
                  autofocus: true,
                ),
              ),
            ),
            overrides: [
              activeOrganizationProvider.overrideWithValue(null),
              myRoutinesProvider.overrideWith((_) async => const []),
              allExercisesProvider.overrideWith((_) async => const []),
            ],
          );

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // 1. Child TextField(autofocus: true) MUST retain focus (not stolen!).
      expect(inputFocus.hasFocus, isTrue);

      // 2. Unfocus everything, then press Ctrl+Alt+K -> must NOT open palette.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(inputFocus.hasFocus, isFalse);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('command_palette_search_input')), findsNothing);

      // 3. With NOTHING focused, Meta+K MUST still open the palette.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('command_palette_search_input')), findsOneWidget);

      // 4. Unmount entire app while palette is STILL open (simulating auth redirect).
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pumpAndSettle();

      // 5. Remount and press Ctrl+K -> palette MUST NOT be stuck permanently locked!
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('command_palette_search_input')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'CommandPaletteDialog handles soft-keyboard viewInsets, wrap-around scroll, clear reset, and numpadEnter without overflow',
        (tester) async {
      await _setViewport(tester, const Size(360, 640));
      final dispatched = <(String, bool)>[];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeOrganizationProvider.overrideWithValue(null),
            myRoutinesProvider.overrideWith((_) async => const []),
            allExercisesProvider.overrideWith((_) async => const []),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.buildDarkTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: true,
                textScaler: const TextScaler.linear(1.25),
                viewInsets: const EdgeInsets.only(bottom: 260),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => Center(
                  child: ElevatedButton(
                    onPressed: () => showCommandPalette(
                      context,
                      ref,
                      onNavigate: (route, {bool push = false}) =>
                          dispatched.add((route, push)),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Search with zero matches while 260px soft keyboard is open -> zero overflow!
      await tester.enterText(
        find.byKey(const Key('command_palette_search_input')),
        'zzzznohaynada',
      );
      await tester.pumpAndSettle();
      expect(find.text('Sin coincidencias'), findsOneWidget);

      // Tap clear button -> restores catalog cleanly.
      await tester.tap(find.byTooltip('Limpiar búsqueda'));
      await tester.pumpAndSettle();
      expect(find.text('Inicio'), findsOneWidget);

      // Wrap around from index 0 to last item via ArrowUp, then back to index 0 via ArrowDown,
      // and confirm via numpadEnter!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
      await tester.pumpAndSettle();

      expect(dispatched, [('/', false)]);
      expect(tester.takeException(), isNull);
    });

    test('WorkoutSoundService cold-start lazy hydration & concurrent load/write race', () async {
      // 1. Cold start with persisted 'false' WITHOUT calling load() must stay silent.
      final fakeDelegate = _InMemorySecureStorage();
      fakeDelegate.store[WorkoutSoundService.prefKey] = 'false';
      final haptics = <WorkoutHapticType>[];
      final sounds = <SystemSoundType>[];

      final coldService = WorkoutSoundService(
        storage: SafeStorage(fakeDelegate),
        hapticDispatcher: (t) async => haptics.add(t),
        soundDispatcher: (t) async => sounds.add(t),
      );

      await coldService.playSetLogged();
      await coldService.playPrCelebration();
      expect(coldService.isLoaded, isTrue);
      expect(coldService.enabled, isFalse);
      expect(haptics, isEmpty);
      expect(sounds, isEmpty);

      // 2. Cold start toggle() hydrates 'false' first and flips cleanly to 'true'.
      final toggleService = WorkoutSoundService(
        storage: SafeStorage(fakeDelegate),
      );
      expect(await toggleService.toggle(), isTrue);
      expect(fakeDelegate.store[WorkoutSoundService.prefKey], 'true');

      // 3. Concurrent slow load() returning 'true' must NOT clobber newer setEnabled(false).
      final slowDelegate = _DelayedReadStorage();
      final raceService = WorkoutSoundService(storage: SafeStorage(slowDelegate));
      final loadFuture = raceService.load();
      await raceService.setEnabled(false);
      slowDelegate.readGate.complete('true');
      expect(await loadFuture, isFalse);
      expect(raceService.enabled, isFalse);

      // 4. WorkoutSoundsNotifier auto-hydrates persisted 'false'.
      final notifierStore = _InMemorySecureStorage();
      notifierStore.store[WorkoutSoundService.prefKey] = 'false';
      final autoService = WorkoutSoundService(storage: SafeStorage(notifierStore));
      final container = ProviderContainer(
        overrides: [workoutSoundServiceProvider.overrideWithValue(autoService)],
      );
      addTearDown(container.dispose);

      container.read(workoutSoundsEnabledProvider);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(workoutSoundsEnabledProvider), isFalse);
    });

    testWidgets(
        'StrengthStandardsCard handles 0kg unrecorded lifts, 0..100 tierProgressPct, verified badge & non-finite safety',
        (tester) async {
      await _setViewport(tester, const Size(360, 640));

      const unrecorded = LiftStandardItem(
        name: 'Press Militar',
        estimated1RmKg: 0.0,
        bodyWeightRatio: 0.0,
        tier: 'NOVICE',
        nextTierKg: 40.0,
      );
      const pctInput = LiftStandardItem(
        name: 'Sentadilla',
        estimated1RmKg: 130.0,
        bodyWeightRatio: 1.62,
        tier: 'INTERMEDIATE',
        tierProgress: 35.0,
        kgToNextTier: 30.0,
        verified: true,
      );
      const nanLift = LiftStandardItem(
        name: 'Peso Muerto',
        estimated1RmKg: double.nan,
        bodyWeightRatio: double.nan,
        tier: 'WORLD-CLASS',
      );

      expect(unrecorded.resolvedSegmentProgress, 0.0);
      expect(pctInput.resolvedSegmentProgress, closeTo(0.35, 1e-6));
      expect(StrengthTier.parse('WORLD CLASS'), StrengthTier.worldClass);
      expect(StrengthTier.parse('WORLD-CLASS'), StrengthTier.worldClass);

      await tester.pumpWidget(
        _wrapHarness(
          const SingleChildScrollView(
            padding: EdgeInsets.all(14),
            child: StrengthStandardsCard(
              bodyWeightKg: 80,
              overallScore: 52,
              overallTier: 'INTERMEDIATE',
              powerTotalKg: 350,
              dotsScore: 242.5,
              lifts: [unrecorded, pctInput, nanLift],
            ),
          ),
          textScale: 1.25,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('NaN'), findsNothing);
      expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'ListCardsSkeleton compact heights, ChartSkeleton narrow width, ShimmerBox zero period & AnimatedCounter edge cases',
        (tester) async {
      await _setViewport(tester, const Size(360, 640));

      await tester.pumpWidget(
        _wrapHarness(
          SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: const [
                ListCardsSkeleton(count: 2, height: 44, padding: EdgeInsets.zero),
                SizedBox(height: 10),
                ListCardsSkeleton(count: 2, height: 52, padding: EdgeInsets.zero),
                SizedBox(height: 10),
                Center(
                  child: SizedBox(width: 210, child: ChartSkeleton()),
                ),
                SizedBox(height: 10),
                ShimmerBox(width: 100, height: 18, period: Duration.zero),
                AnimatedCounter(value: -0.01, decimals: 0, suffix: ' kg'),
                AnimatedCounter(value: 42.123, decimals: -2),
                AnimatedCounter(value: 7.5, decimals: 99, duration: Duration(milliseconds: -5)),
              ],
            ),
          ),
          disableAnimations: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 900));

      expect(find.text('0 kg'), findsOneWidget);
      expect(find.text('-0 kg'), findsNothing);
      expect(find.text('42'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'WarmupPlan aligns non-standard bar plates & WarmupCalculatorSheet survives NaN inputs at 360x640 @ 1.5x',
        (tester) async {
      final customBarPlan = WarmupPlan.generate(
        workingWeightKg: 100.0,
        workingReps: 5,
        barWeightKg: 12.0,
      );
      for (final step in customBarPlan.sets) {
        final platesSum = step.platesPerSide.fold(0.0, (a, b) => a + b);
        expect(
          12.0 + platesSum * 2.0,
          closeTo(step.weightKg, 1e-6),
          reason: 'Step ${step.stepNumber} weight must match bar + 2*plates',
        );
      }

      await _setViewport(tester, const Size(360, 640));
      await tester.pumpWidget(
        _wrapHarness(
          const WarmupCalculatorSheet(
            initialWeightKg: double.nan,
            initialBarWeightKg: double.nan,
            workingReps: 5,
          ),
          textScale: 1.5,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('NaN'), findsNothing);
      expect(find.text('100 kg'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
