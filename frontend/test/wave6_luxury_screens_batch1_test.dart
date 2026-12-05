import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/chat.dart';
import 'package:carvigym/models/coach.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/models/social.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/boss_provider.dart';
import 'package:carvigym/providers/coach_provider.dart';
import 'package:carvigym/providers/gamification_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/progress_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/user_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/repositories/chat_repository.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:carvigym/repositories/social_repository.dart';
import 'package:carvigym/repositories/user_repository.dart';
import 'package:carvigym/screens/auth/register_screen.dart';
import 'package:carvigym/screens/boss/boss_fight_screen.dart';
import 'package:carvigym/screens/chat/chat_screen.dart';
import 'package:carvigym/screens/coach/coach_screen.dart';
import 'package:carvigym/screens/gamification/badges_screen.dart';
import 'package:carvigym/screens/gamification/challenges_screen.dart';
import 'package:carvigym/screens/onboarding/setup_screen.dart';
import 'package:carvigym/screens/profile/edit_profile_screen.dart';
import 'package:carvigym/screens/profile/profile_screen.dart';
import 'package:carvigym/screens/progress/league_screen.dart';
import 'package:carvigym/screens/ranking/ranking_screen.dart';
import 'package:carvigym/screens/routine/routine_detail_screen.dart';
import 'package:carvigym/screens/routine/routines_screen.dart';
import 'package:carvigym/services/websocket_service.dart';
import 'package:carvigym/widgets/social/post_card.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide Badge;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';
import 'package:timeago/timeago.dart' as timeago;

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

class _FakeWebSocketService extends WebSocketService {
  final Map<String, List<TopicMessageCallback>> topicCallbacks = {};
  final StreamController<void> reconnectCtrl = StreamController<void>.broadcast();

  _FakeWebSocketService(super.ref) : super(isTestEnv: true);

  @override
  Stream<void> get onReconnect => reconnectCtrl.stream;

  @override
  VoidCallback subscribe(
    String destination,
    TopicMessageCallback callback, {
    Map<String, String>? headers,
  }) {
    final list = topicCallbacks.putIfAbsent(destination, () => []);
    list.add(callback);
    return () => list.remove(callback);
  }

  void emitFrame(String destination, Map<String, dynamic> body) {
    final frame = StompFrame(
      command: 'MESSAGE',
      headers: {'destination': destination},
      body: jsonEncode(body),
    );
    for (final cb in List<TopicMessageCallback>.from(topicCallbacks[destination] ?? const [])) {
      cb(frame);
    }
  }

  @override
  void dispose() {
    reconnectCtrl.close();
    super.dispose();
  }
}

class _FakeAuthRepo extends AuthRepository {
  final int myId;
  _FakeAuthRepo({this.myId = 1}) : super(Dio(), const FlutterSecureStorage());

  @override
  Future<int?> getUserId() async => myId;

  @override
  Future<String?> getToken() async => 'fake.jwt.token';

  @override
  Future<String?> getUsername() async => 'ana_lifts';

  @override
  Future<String?> getRefreshToken() async => 'fake.refresh.token';
}

class _FixedAuthNotifier extends AuthNotifier {
  _FixedAuthNotifier(Ref ref, {AuthResponse? user})
      : super(ref, _FakeAuthRepo(myId: user?.userId ?? 1)) {
    state = AsyncValue.data(user);
  }
}

class _FailingRegisterAuthNotifier extends AuthNotifier {
  _FailingRegisterAuthNotifier(Ref ref) : super(ref, _FakeAuthRepo()) {
    state = const AsyncValue.data(null);
  }

  @override
  Future<void> register(
    String username,
    String email,
    String password,
    String displayName,
  ) async {
    state = AsyncValue.error(
      DioException(
        requestOptions: RequestOptions(path: '/auth/register'),
        response: Response(
          requestOptions: RequestOptions(path: '/auth/register'),
          statusCode: 409,
          data: {'message': 'El email ya está registrado'},
        ),
        type: DioExceptionType.badResponse,
      ),
      StackTrace.current,
    );
  }
}

class _IdleWorkoutNotifier extends ActiveWorkoutNotifier {
  int startCalls = 0;
  _IdleWorkoutNotifier(super.ref) : super(loggedIn: false) {
    state = const AsyncValue.data(null);
  }

  @override
  Future<void> start({Routine? routine, List<PlannedExercise>? plan, int? routineId}) async {
    startCalls++;
  }
}

class _FixedCoachChatNotifier extends CoachChatNotifier {
  final List<String> sentQuestions = [];
  _FixedCoachChatNotifier(AsyncValue<CoachChatState> initial)
      : super(CoachRepository(Dio()), autoLoad: false) {
    state = initial;
  }

  @override
  Future<void> load([int? conversationId]) async {}

  @override
  Future<void> send(String question) async {
    sentQuestions.add(question);
  }
}

class _FakeSocialRepo extends SocialRepository {
  _FakeSocialRepo() : super(Dio());

  @override
  Future<void> likePost(int postId) async {}

  @override
  Future<void> unlikePost(int postId) async {}
}

class _FakeImagePicker extends ImagePicker {
  final XFile? fileToReturn;
  _FakeImagePicker(this.fileToReturn);

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async =>
      fileToReturn;
}

class _AvatarControllableUserRepo extends UserRepository {
  final Completer<String> uploadCompleter;
  _AvatarControllableUserRepo(this.uploadCompleter) : super(Dio());

  @override
  Future<String> updateAvatar(XFile file) => uploadCompleter.future;

  @override
  Future<UserProfile> updateProfile(Map<String, dynamic> data) async => _sampleUser();
}

class _PendingCoachRepo extends CoachRepository {
  final Completer<List<CoachConversation>> conversationsCompleter;
  _PendingCoachRepo(this.conversationsCompleter) : super(Dio());

  @override
  Future<List<CoachConversation>> getConversations() => conversationsCompleter.future;

  @override
  Future<List<CoachMessage>> getMessages({int? conversationId}) async => const [];
}

class _FakeChatRepo extends ChatRepository {
  final Completer<List<ChatMessage>> historyCompleter;
  final bool failSend;

  _FakeChatRepo(this.historyCompleter, {this.failSend = false}) : super(Dio());

  @override
  Future<List<ChatMessage>> getMessages(int otherUserId, {int page = 0, int size = 50}) =>
      historyCompleter.future;

  @override
  Future<void> markAsRead(int otherUserId) async {}

  @override
  Future<ChatMessage> sendMessage(int receiverId, String content) async {
    if (failSend) {
      throw DioException(
        requestOptions: RequestOptions(path: '/chat/messages'),
        response: Response(
          requestOptions: RequestOptions(path: '/chat/messages'),
          statusCode: 500,
          data: {'message': 'Error al enviar el mensaje'},
        ),
        type: DioExceptionType.badResponse,
      );
    }
    return ChatMessage(
      id: 99,
      senderId: 1,
      senderUsername: 'ana',
      receiverId: receiverId,
      content: content,
      createdAt: DateTime.now().toIso8601String(),
    );
  }
}

class _FailingUserRepo extends UserRepository {
  _FailingUserRepo() : super(Dio());

  @override
  Future<UserProfile> updateProfile(Map<String, dynamic> data) async {
    throw DioException(
      requestOptions: RequestOptions(path: '/users/me'),
      response: Response(
        requestOptions: RequestOptions(path: '/users/me'),
        statusCode: 500,
        data: {'message': 'No se pudo guardar el perfil'},
      ),
      type: DioExceptionType.badResponse,
    );
  }
}

class _PendingDioAdapter implements HttpClientAdapter {
  final Completer<ResponseBody> completer;
  _PendingDioAdapter(this.completer);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      completer.future;

  @override
  void close({bool force = false}) {}
}

Future<void> _pumpViewport(
  WidgetTester tester,
  Widget child, {
  List<Override> overrides = const [],
  Size logicalSize = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = false,
  BrandTheme? brand,
  bool settle = false,
}) async {
  tester.view.physicalSize = Size(logicalSize.width * 2, logicalSize.height * 2);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.buildDarkTheme(brand: brand),
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: w!,
        ),
        home: child,
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }
}

Future<void> _pumpRouterViewport(
  WidgetTester tester,
  GoRouter router, {
  List<Override> overrides = const [],
  Size logicalSize = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = false,
  BrandTheme? brand,
}) async {
  tester.view.physicalSize = Size(logicalSize.width * 2, logicalSize.height * 2);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(
        theme: AppTheme.buildDarkTheme(brand: brand),
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: w!,
        ),
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

AuthResponse _sampleAuth() => AuthResponse(
      accessToken: 'fake.access',
      refreshToken: 'fake.refresh',
      userId: 1,
      username: 'ana_lifts',
    );

UserProfile _sampleUser() => UserProfile(
      id: 1,
      username: 'ana_lifts',
      displayName: 'Ana Martínez',
      bio: 'Fuerza, hipertrofia y constancia.',
      createdAt: '2026-01-01',
      fitnessGoal: 'HYPERTROPHY',
      experienceLevel: 'INTERMEDIATE',
      weeklyGoal: 4,
      onboardingCompleted: true,
      totalWorkouts: 42,
      followersCount: 18,
      followingCount: 12,
    );

Routine _sampleRoutine({int id = 10, int creatorId = 1}) => Routine(
      id: id,
      name: 'Empuje Hipertrofia Pro',
      description: 'Sesión enfocada en pecho, hombro y tríceps.',
      creatorId: creatorId,
      creatorUsername: 'ana_lifts',
      isPublic: false,
      timesImported: 0,
      exercises: [
        RoutineExercise(
          id: 1,
          exerciseId: 101,
          exerciseName: 'Press de Banca',
          muscleGroup: 'CHEST',
          orderIndex: 0,
          targetSets: 4,
          targetReps: '8',
          targetWeight: 80,
          restSeconds: 120,
        ),
      ],
    );

BossFight _sampleBoss() => BossFight.fromJson({
      'id': 7,
      'weekStart': '2026-11-30',
      'name': 'Coloso Solar',
      'title': 'Guardián de la Barra',
      'theme': 'FIRE',
      'maxHp': 50000,
      'currentHp': 24000,
      'hpPercent': 48.0,
      'defeated': false,
      'rewardXp': 1000,
      'totalContributors': 8,
      'myDamage': 9500,
      'leaderboard': [
        {
          'userId': 1,
          'username': 'ana_lifts',
          'displayName': 'Ana Martínez',
          'totalDamage': 9500,
          'hits': 4,
          'criticalHits': 2,
          'sharePercent': 42.0,
          'me': true,
        },
        {
          'userId': 2,
          'username': 'carlos',
          'displayName': 'Carlos',
          'totalDamage': 6500,
          'hits': 3,
          'criticalHits': 0,
          'sharePercent': 29.0,
          'me': false,
        },
      ],
      'recentHits': const [],
    });

void main() {
  setUpAll(() async {
    await _loadFonts();
    await initializeDateFormatting('es', null);
    timeago.setLocaleMessages('es', timeago.EsMessages());
  });

  group('1. RoutinesScreen: mobile vs desktop FAB offset & zero overflow', () {
    List<Override> routineOverrides() => [
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          myRoutinesProvider.overrideWith((ref) async => [_sampleRoutine()]),
          publicRoutinesProvider(null).overrideWith(
            (ref) async => PagedResponse<Routine>(
              content: [_sampleRoutine(id: 20, creatorId: 9)],
              page: 0,
              size: 20,
              totalElements: 1,
              totalPages: 1,
              last: true,
            ),
          ),
        ];

    testWidgets('uses 84px bottom FAB padding on mobile 390x844 and 0px on desktop 1440x900',
        (tester) async {
      await _pumpViewport(
        tester,
        const RoutinesScreen(),
        overrides: routineOverrides(),
        logicalSize: const Size(390, 844),
        disableAnimations: true,
        settle: true,
      );
      expect(tester.takeException(), isNull);

      final mobilePad = tester.widget<Padding>(find.byKey(const Key('routines_fab_padding')));
      expect(mobilePad.padding, const EdgeInsets.only(bottom: 84));

      final appBarTitle = tester.widget<Text>(find.text('Rutinas'));
      expect(appBarTitle.maxLines, 1);
      expect(appBarTitle.overflow, TextOverflow.ellipsis);

      // Re-mount at desktop 1440x900
      await _unmount(tester);
      await _pumpViewport(
        tester,
        const RoutinesScreen(),
        overrides: routineOverrides(),
        logicalSize: const Size(1440, 900),
        disableAnimations: true,
        settle: true,
      );
      expect(tester.takeException(), isNull);

      final desktopPad = tester.widget<Padding>(find.byKey(const Key('routines_fab_padding')));
      expect(desktopPad.padding, EdgeInsets.zero);

      await _unmount(tester);
    });
  });

  group('2. ProfileScreen: shimmer loading & mobile /anatomy, /programs, /coach shortcuts', () {
    testWidgets('shows obsidian ShimmerBox skeleton while loading with zero CircularProgressIndicator',
        (tester) async {
      final completer = Completer<UserProfile>();
      await _pumpViewport(
        tester,
        const ProfileScreen(),
        overrides: [
          myProfileProvider.overrideWith((ref) => completer.future),
        ],
        logicalSize: const Size(390, 844),
        disableAnimations: true,
        settle: true,
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(ShimmerBox), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await _unmount(tester);
    });

    testWidgets('renders /anatomy, /programs, /coach quick shortcuts on mobile 360px @ 1.25x without overflow',
        (tester) async {
      final pushed = <String>[];
      final customBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFF8A00),
        secondary: const Color(0xFF00D9FF),
        isWhiteLabeled: true,
        clubName: 'Obsidian Club',
      );
      final router = GoRouter(
        initialLocation: '/profile',
        routes: [
          GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
          for (final path in const ['/anatomy', '/programs', '/coach'])
            GoRoute(
              path: path,
              builder: (_, __) {
                pushed.add(path);
                return Scaffold(body: Text('ROUTE:$path'));
              },
            ),
        ],
      );
      addTearDown(router.dispose);

      final overrides = <Override>[
        myProfileProvider.overrideWith((ref) async => _sampleUser()),
        myRanksProvider.overrideWith((ref) async => const <UserRank>[]),
        personalRecordsProvider.overrideWith((ref) async => const <PersonalRecord>[]),
        progressProvider.overrideWith(
          (ref) async => const Progress(
            level: LevelInfo(level: 5, totalXp: 1200, levelXp: 200, levelXpNeeded: 500),
            league: 'GOLD',
            weekXp: 350,
            leaguePosition: 2,
            leagueSize: 15,
          ),
        ),
        streakProvider.overrideWith(
          (ref) async => Streak(
            currentStreak: 6,
            longestStreak: 12,
            multiplier: 1.4,
          ),
        ),
        myOrganizationsProvider.overrideWith((ref) async => const <OrganizationSummary>[]),
        activeOrganizationProvider.overrideWith((ref) => null),
      ];

      await _pumpRouterViewport(
        tester,
        router,
        overrides: overrides,
        logicalSize: const Size(360, 800),
        textScale: 1.25,
        disableAnimations: true,
        brand: customBrand,
      );
      expect(tester.takeException(), isNull);

      final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      expect(refresh.color, customBrand.primary);
      expect(refresh.backgroundColor, AppTheme.card);

      for (final (label, expectedPath) in const [
        ('Estudio 3D', '/anatomy'),
        ('Mesociclo IA', '/programs'),
        ('Coach IA', '/coach'),
      ]) {
        final tile = find.text(label);
        await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
        expect(tile, findsOneWidget);
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(pushed, contains(expectedPath));
        expect(find.text('ROUTE:$expectedPath'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
      }

      await _unmount(tester);
    });
  });

  group('3. RegisterScreen: 360px mobile, 1440px desktop glass card & WCAG errorSnackBar', () {
    testWidgets('renders cleanly at 360px mobile and 1440px desktop with elevated glass card',
        (tester) async {
      await _pumpViewport(
        tester,
        const RegisterScreen(),
        logicalSize: const Size(360, 780),
        textScale: 1.25,
        disableAnimations: true,
        settle: true,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('register_desktop_glass_card')), findsNothing);

      await _unmount(tester);
      await _pumpViewport(
        tester,
        const RegisterScreen(),
        logicalSize: const Size(1440, 900),
        disableAnimations: true,
        settle: true,
      );
      expect(tester.takeException(), isNull);
      final glassFinder = find.byKey(const Key('register_desktop_glass_card'));
      expect(glassFinder, findsOneWidget);
      final glassCard = tester.widget<AppCard>(glassFinder);
      expect(glassCard.variant, AppCardVariant.glass);

      await _unmount(tester);
    });

    testWidgets('shows WCAG high-contrast errorSnackBar on failed registration', (tester) async {
      await _pumpViewport(
        tester,
        const RegisterScreen(),
        overrides: [
          authStateProvider.overrideWith((ref) => _FailingRegisterAuthNotifier(ref)),
        ],
        logicalSize: const Size(390, 844),
        disableAnimations: true,
        settle: true,
      );

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Ana Test');
      await tester.enterText(fields.at(1), 'ana_test');
      await tester.enterText(fields.at(2), 'ana@example.com');
      await tester.enterText(fields.at(3), 'secret123');
      await tester.enterText(fields.at(4), 'secret123');

      final submitBtn = find.text('Crear cuenta');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snack.backgroundColor, AppTheme.error);
      final snackText = snack.content as Text;
      expect(
        contrastRatio(snackText.style!.color!, snack.backgroundColor!),
        greaterThanOrEqualTo(4.5),
      );

      await _unmount(tester);
    });
  });

  group('4. CoachScreen & BadgesScreen: reduced-motion pumpAndSettle, shimmers & BrandTheme', () {
    testWidgets('CoachScreen shows ShimmerBox while loading and settles welcome + typing with disableAnimations',
        (tester) async {
      final statusCompleter = Completer<CoachStatus>();
      await _pumpViewport(
        tester,
        const CoachScreen(),
        overrides: [
          coachStatusProvider.overrideWith((ref) => statusCompleter.future),
        ],
        disableAnimations: true,
        settle: true,
      );
      expect(find.byType(ShimmerBox), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await _unmount(tester);

      // Welcome state (empty messages) settles under disableAnimations
      await _pumpViewport(
        tester,
        const CoachScreen(),
        overrides: [
          coachStatusProvider.overrideWith(
            (ref) async => const CoachStatus(configured: true, provider: 'groq', model: 'llama'),
          ),
          coachChatProvider.overrideWith(
            (ref) => _FixedCoachChatNotifier(const AsyncValue.data(CoachChatState())),
          ),
        ],
        disableAnimations: true,
        settle: true,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Tu entrenador personal'), findsOneWidget);
      await _unmount(tester);

      // Thinking state (_TypingBubble) settles under disableAnimations + propagates bright BrandTheme
      final brightBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFACC15),
        secondary: const Color(0xFF22D39B),
        isWhiteLabeled: true,
        clubName: 'Solar Gym',
      );
      await _pumpViewport(
        tester,
        const CoachScreen(),
        brand: brightBrand,
        overrides: [
          coachStatusProvider.overrideWith(
            (ref) async => const CoachStatus(configured: true, provider: 'groq', model: 'llama'),
          ),
          coachChatProvider.overrideWith(
            (ref) => _FixedCoachChatNotifier(
              const AsyncValue.data(
                CoachChatState(
                  messages: [
                    CoachMessage(conversationId: 1, role: 'user', content: '¿Qué entreno hoy?'),
                  ],
                  thinking: true,
                ),
              ),
            ),
          ),
        ],
        disableAnimations: true,
        settle: true,
      );
      expect(tester.takeException(), isNull);
      final userMsg = tester.widget<Text>(find.text('¿Qué entreno hoy?'));
      expect(userMsg.style?.color, brightBrand.onBrandGradient);
      for (final stop in brightBrand.brandGradient.colors) {
        expect(contrastRatio(userMsg.style!.color!, stop), greaterThanOrEqualTo(4.4));
      }
      await _unmount(tester);
    });

    testWidgets('CoachScreen history sheet uses ListCardsSkeleton while loading', (tester) async {
      final convCompleter = Completer<List<CoachConversation>>();
      await _pumpViewport(
        tester,
        const CoachScreen(),
        overrides: [
          currentUserIdProvider.overrideWith((ref) => 1),
          coachStatusProvider.overrideWith(
            (ref) async => const CoachStatus(configured: true, provider: 'groq', model: 'llama'),
          ),
          coachRepositoryProvider.overrideWithValue(_PendingCoachRepo(convCompleter)),
          coachChatProvider.overrideWith(
            (ref) => _FixedCoachChatNotifier(const AsyncValue.data(CoachChatState())),
          ),
        ],
        disableAnimations: true,
        settle: true,
      );

      await tester.tap(find.byTooltip('Conversaciones guardadas'));
      await tester.pumpAndSettle();

      expect(find.byType(ListCardsSkeleton), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await _unmount(tester);
    });

    testWidgets('BadgesScreen settles active streak flame under disableAnimations & uses high-contrast medal ink',
        (tester) async {
      await _pumpViewport(
        tester,
        const BadgesScreen(),
        overrides: [
          streakProvider.overrideWith(
            (ref) async => Streak(
              currentStreak: 12,
              longestStreak: 20,
              multiplier: 1.8,
            ),
          ),
          badgesProvider.overrideWith(
            (ref) async => [
              Badge(
                id: 1,
                code: 'SPECIAL_1',
                name: 'Explorador 3D',
                description: 'Descubriste el Estudio 3D',
                category: 'SPECIAL',
                unlocked: true,
              ),
            ],
          ),
        ],
        disableAnimations: true,
        settle: true,
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Explorador 3D'), findsOneWidget);
      final badgeIcon = tester.widget<Icon>(find.byIcon(Icons.auto_awesome_rounded).first);
      // SPECIAL gradient is [0xFF22D39B, 0xFF00B4D8]; dark ink guarantees >= 4.5:1 on both stops.
      expect(badgeIcon.color, pickOnGradient(const [Color(0xFF22D39B), Color(0xFF00B4D8)]));
      expect(contrastRatio(badgeIcon.color!, const Color(0xFF22D39B)), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(badgeIcon.color!, const Color(0xFF00B4D8)), greaterThanOrEqualTo(4.5));

      await _unmount(tester);
    });
  });

  group('5. WCAG Bright Gradients, Destructive Buttons, Shimmers & AnimatedProgressBar', () {
    testWidgets('PostCard uses high-contrast dark ink on successGradient ENTRENO & delete dialog button',
        (tester) async {
      final workoutPost = Post(
        id: 11,
        authorId: 1,
        authorUsername: 'ana_lifts',
        authorDisplayName: 'Ana Martínez',
        content: 'Sesión brutal de pierna completada.',
        postType: 'WORKOUT_SUMMARY',
        visibility: 'PUBLIC',
        likesCount: 4,
        commentsCount: 1,
        likedByMe: false,
        createdAt: DateTime.now().toIso8601String(),
      );

      await _pumpViewport(
        tester,
        Scaffold(body: SingleChildScrollView(child: PostCard(post: workoutPost))),
        overrides: [
          currentUserIdProvider.overrideWith((ref) => 1),
        ],
        disableAnimations: true,
        settle: true,
      );

      final entrenoText = tester.widget<Text>(find.text('ENTRENO'));
      final entrenoIcon = tester.widget<Icon>(find.byIcon(Icons.fitness_center_rounded));
      final expectedFg = pickOnGradient(AppTheme.successGradient.colors);
      expect(entrenoText.style?.color, expectedFg);
      expect(entrenoIcon.color, expectedFg);
      for (final stop in AppTheme.successGradient.colors) {
        expect(contrastRatio(entrenoText.style!.color!, stop), greaterThanOrEqualTo(4.5));
      }

      // Open delete dialog and verify WCAG contrast on destructive ElevatedButton
      await tester.tap(find.byTooltip('Eliminar publicación'));
      await tester.pumpAndSettle();
      final deleteBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Eliminar'),
      );
      final bg = deleteBtn.style?.backgroundColor?.resolve({});
      final fg = deleteBtn.style?.foregroundColor?.resolve({});
      expect(bg, AppTheme.error);
      expect(fg, pickOnColor(AppTheme.error));
      expect(contrastRatio(fg!, bg!), greaterThanOrEqualTo(4.5));

      await _unmount(tester);
    });

    testWidgets('BossFightScreen renders AnimatedProgressBars & high-contrast fireGradient live hit banner',
        (tester) async {
      late _FakeWebSocketService fakeWs;
      final customBrand = BrandTheme.fromColors(
        primary: const Color(0xFF00C2FF),
        secondary: const Color(0xFFFFD166),
        isWhiteLabeled: true,
        clubName: 'Apex Arena',
      );
      await _pumpViewport(
        tester,
        const BossFightScreen(),
        brand: customBrand,
        overrides: [
          webSocketServiceProvider.overrideWith((ref) {
            fakeWs = _FakeWebSocketService(ref);
            ref.onDispose(fakeWs.dispose);
            return fakeWs;
          }),
          currentBossProvider.overrideWith((ref) async => _sampleBoss()),
          bossHistoryProvider.overrideWith((ref) async => const <BossFight>[]),
        ],
        disableAnimations: true,
        settle: true,
      );

      expect(tester.takeException(), isNull);
      // 1 Boss HP bar + 2 leaderboard contribution bars, zero raw LinearProgressIndicator
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(AnimatedProgressBar), findsNWidgets(3));

      final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      expect(refresh.color, customBrand.primary);
      expect(refresh.backgroundColor, AppTheme.card);

      // Trigger live hit banner over fireGradient and verify foreground contrast
      fakeWs.emitFrame('/topic/boss', {
        'bossId': 7,
        'bossName': 'Coloso Solar',
        'attackerName': 'Ana',
        'damage': 2400,
        'critical': true,
        'verifiedBonus': true,
        'justDefeated': false,
        'headline': 'Ana asestó 2.400 HP CRÍTICOS al Boss',
      });
      await tester.pumpAndSettle();

      final hitText = tester.widget<Text>(find.text('Ana asestó 2.400 HP CRÍTICOS al Boss'));
      final hitIcon = tester.widget<Icon>(find.byIcon(Icons.flash_on_rounded));
      final expectedOnFire = pickOnGradient(AppTheme.fireGradient.colors);
      expect(hitText.style?.color, expectedOnFire);
      expect(hitIcon.color, expectedOnFire);
      for (final stop in AppTheme.fireGradient.colors) {
        expect(contrastRatio(expectedOnFire, stop), greaterThanOrEqualTo(4.5));
      }

      await _unmount(tester);
    });

    testWidgets('RankingScreen BossRaidBanner uses AnimatedProgressBar & high-contrast fireGradient icon',
        (tester) async {
      await _pumpViewport(
        tester,
        const RankingScreen(),
        overrides: [
          authStateProvider.overrideWith((ref) => _FixedAuthNotifier(ref, user: _sampleAuth())),
          myRanksProvider.overrideWith((ref) async => const <UserRank>[]),
          currentBossProvider.overrideWith((ref) async => _sampleBoss()),
        ],
        disableAnimations: true,
        settle: true,
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(AnimatedProgressBar), findsOneWidget);

      final fireIcons = tester.widgetList<Icon>(find.byIcon(Icons.whatshot_rounded)).toList();
      final expectedOnFire = pickOnGradient(AppTheme.fireGradient.colors);
      expect(fireIcons.any((i) => i.color == expectedOnFire), isTrue);

      await _unmount(tester);
    });

    testWidgets('ChatScreen shows ShimmerBox skeleton, ellipsis title & WCAG errorSnackBar on send failure',
        (tester) async {
      final historyCompleter = Completer<List<ChatMessage>>();
      await _pumpViewport(
        tester,
        const ChatScreen(otherUserId: 2),
        overrides: [
          currentUserIdProvider.overrideWith((ref) => 1),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(myId: 1)),
          chatRepositoryProvider.overrideWithValue(_FakeChatRepo(historyCompleter, failSend: true)),
          webSocketServiceProvider.overrideWith((ref) => _FakeWebSocketService(ref)),
          userProfileProvider(2).overrideWith(
            (ref) async => UserProfile(
              id: 2,
              username: 'very_long_username_athlete',
              displayName: 'Alejandro Maximiliano Fernández de la Torre',
              createdAt: '2026-01-01',
              weeklyGoal: 4,
              onboardingCompleted: true,
            ),
          ),
        ],
        logicalSize: const Size(360, 640),
        disableAnimations: true,
        settle: true,
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(ShimmerBox), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final titleText = tester.widget<Text>(
        find.text('Alejandro Maximiliano Fernández de la Torre'),
      );
      expect(titleText.maxLines, 1);
      expect(titleText.overflow, TextOverflow.ellipsis);

      // Complete history and trigger a failed send to verify errorSnackBar WCAG contrast
      historyCompleter.complete(const []);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Hola equipo');
      await tester.tap(find.byTooltip('Enviar mensaje'));
      await tester.pumpAndSettle();

      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snack.backgroundColor, AppTheme.error);
      final snackText = snack.content as Text;
      expect(
        contrastRatio(snackText.style!.color!, snack.backgroundColor!),
        greaterThanOrEqualTo(4.5),
      );

      await _unmount(tester);
    });

    testWidgets('ChallengesScreen renders AnimatedProgressBar & ListCardsSkeleton in leaderboard modal',
        (tester) async {
      final pendingDio = Dio()..httpClientAdapter = _PendingDioAdapter(Completer<ResponseBody>());
      final challenge = Challenge.fromJson({
        'id': 3,
        'title': 'Reto Volumen Pecho',
        'description': 'Acumula 10.000 kg esta semana',
        'type': 'WEEKLY',
        'scope': 'GLOBAL',
        'targetMetric': 'total_volume',
        'targetValue': 10000,
        'myProgress': 4500,
        'joined': true,
        'rewardClaimed': false,
        'rewardXp': 250,
        'participantCount': 14,
      });

      await _pumpViewport(
        tester,
        const ChallengesScreen(),
        overrides: [
          currentUserIdProvider.overrideWith((ref) => 1),
          dioProvider.overrideWithValue(pendingDio),
          challengesProvider.overrideWith((ref) async => [challenge]),
        ],
        disableAnimations: true,
        settle: true,
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(AnimatedProgressBar), findsOneWidget);

      await tester.tap(find.text('Ranking'));
      await tester.pumpAndSettle();

      expect(find.byType(ListCardsSkeleton), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await _unmount(tester);
    });

    testWidgets('RoutineDetailScreen delete dialog button has WCAG contrast on AppTheme.error',
        (tester) async {
      await _pumpViewport(
        tester,
        const RoutineDetailScreen(routineId: 10),
        overrides: [
          authStateProvider.overrideWith((ref) => _FixedAuthNotifier(ref, user: _sampleAuth())),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          routineDetailProvider(10).overrideWith((ref) async => _sampleRoutine(id: 10, creatorId: 1)),
        ],
        disableAnimations: true,
        settle: true,
      );

      await tester.tap(find.byTooltip('Eliminar rutina'));
      await tester.pumpAndSettle();

      final deleteBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Eliminar'),
      );
      final bg = deleteBtn.style?.backgroundColor?.resolve({});
      final fg = deleteBtn.style?.foregroundColor?.resolve({});
      expect(bg, AppTheme.error);
      expect(fg, pickOnColor(AppTheme.error));
      expect(contrastRatio(fg!, bg!), greaterThanOrEqualTo(4.5));

      await _unmount(tester);
    });

    testWidgets('LeagueScreen & SetupScreen render AnimatedProgressBar, BrandTheme & settle under reduced motion',
        (tester) async {
      final customBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFFD166),
        secondary: const Color(0xFF06D6A0),
        isWhiteLabeled: true,
        clubName: 'Gold Gym',
      );

      await _pumpViewport(
        tester,
        const LeagueScreen(),
        brand: customBrand,
        overrides: [
          leagueProvider.overrideWith(
            (ref) async => LeagueTable(
              league: 'GOLD',
              weekEndsAt: DateTime.now().add(const Duration(days: 2)),
              promoteCount: 3,
              demoteCount: 2,
              standings: const [
                LeagueStanding(
                  position: 1,
                  userId: 1,
                  username: 'ana_lifts',
                  displayName: 'Ana Martínez',
                  weekXp: 640,
                  level: 6,
                  zone: 'PROMOTE',
                  me: true,
                ),
              ],
            ),
          ),
          progressProvider.overrideWith(
            (ref) async => const Progress(
              level: LevelInfo(level: 6, totalXp: 2100, levelXp: 300, levelXpNeeded: 500),
              league: 'GOLD',
              weekXp: 640,
              leaguePosition: 1,
              leagueSize: 15,
            ),
          ),
        ],
        disableAnimations: true,
        settle: true,
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(AnimatedProgressBar), findsOneWidget);
      final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      expect(refresh.color, customBrand.primary);
      expect(refresh.backgroundColor, AppTheme.card);
      await _unmount(tester);

      await _pumpViewport(
        tester,
        const SetupScreen(),
        brand: customBrand,
        overrides: [
          myProfileProvider.overrideWith((ref) async => _sampleUser()),
        ],
        disableAnimations: true,
        settle: true,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(AnimatedProgressBar), findsOneWidget);

      // Step through all 3 steps and confirm day circle uses brand.onBrandGradient
      await tester.tap(find.text('Ganar músculo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Intermedio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      final activeDay = tester.widget<Text>(find.text('1'));
      expect(activeDay.style?.color, customBrand.onBrandGradient);

      await _unmount(tester);
    });

    testWidgets('EditProfileScreen shows ListCardsSkeleton loading, ellipsis AppBar & WCAG errorSnackBar',
        (tester) async {
      final profileCompleter = Completer<UserProfile>();
      await _pumpViewport(
        tester,
        const EditProfileScreen(),
        overrides: [
          myProfileProvider.overrideWith((ref) => profileCompleter.future),
          userRepositoryProvider.overrideWithValue(_FailingUserRepo()),
        ],
        disableAnimations: true,
        settle: true,
      );

      expect(find.byType(ListCardsSkeleton), findsOneWidget);
      final title = tester.widget<Text>(find.text('Editar Perfil'));
      expect(title.maxLines, 1);
      expect(title.overflow, TextOverflow.ellipsis);

      profileCompleter.complete(_sampleUser());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snack.backgroundColor, AppTheme.error);
      final snackText = snack.content as Text;
      expect(
        contrastRatio(snackText.style!.color!, snack.backgroundColor!),
        greaterThanOrEqualTo(4.5),
      );

      await _unmount(tester);
    });
  });

  group('6. Deep Edge Cases: Avatar Scrim, Single Haptics, All Boss Themes, Medals & Plain Navigator', () {
    testWidgets('EditProfileScreen renders 100x100 0.58 black scrim during avatar upload & shows errorSnackBar on failure',
        (tester) async {
      final uploadCompleter = Completer<String>();
      final fakePicker = _FakeImagePicker(XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'avatar.jpg'));
      final userRepo = _AvatarControllableUserRepo(uploadCompleter);

      await _pumpViewport(
        tester,
        EditProfileScreen(imagePicker: fakePicker),
        overrides: [
          currentUserIdProvider.overrideWith((ref) => 1),
          myProfileProvider.overrideWith((ref) async => _sampleUser()),
          userRepositoryProvider.overrideWithValue(userRepo),
        ],
        disableAnimations: true,
        settle: true,
      );

      expect(find.byKey(const Key('avatar_upload_scrim')), findsNothing);

      // Tap avatar -> picker returns file -> upload in flight shows 0.58 black scrim + disables Guardar
      await tester.tap(find.byKey(const Key('edit_profile_avatar_tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final scrimFinder = find.byKey(const Key('avatar_upload_scrim'));
      expect(scrimFinder, findsOneWidget);
      final scrimContainer = tester.widget<Container>(scrimFinder);
      final scrimDecoration = scrimContainer.decoration as BoxDecoration;
      expect(scrimDecoration.shape, BoxShape.circle);
      expect(scrimDecoration.color, Colors.black.withValues(alpha: 0.58));
      expect(tester.getSize(scrimFinder), const Size(100, 100));

      final saveBtn = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Guardar'));
      expect(saveBtn.onPressed, isNull);

      // Fail upload -> scrim disappears and high-contrast errorSnackBar appears
      uploadCompleter.completeError(
        DioException(
          requestOptions: RequestOptions(path: '/users/me/avatar'),
          response: Response(
            requestOptions: RequestOptions(path: '/users/me/avatar'),
            statusCode: 413,
            data: {'message': 'La imagen supera el tamaño máximo'},
          ),
          type: DioExceptionType.badResponse,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('avatar_upload_scrim')), findsNothing);
      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snack.backgroundColor, AppTheme.error);
      final snackText = snack.content as Text;
      expect(contrastRatio(snackText.style!.color!, snack.backgroundColor!), greaterThanOrEqualTo(4.5));

      await _unmount(tester);
    });

    testWidgets('SystemChannels.platform emits strictly 1 haptic (no double-haptics) and 0 on empty Coach send',
        (tester) async {
      final haptics = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments?.toString() ?? 'default');
          }
          return null;
        },
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      // 1. PostCard like -> 1 haptic
      final achievementPost = Post(
        id: 22,
        authorId: 2,
        authorUsername: 'mario',
        authorDisplayName: 'Mario',
        content: '¡Nuevo PR de sentadilla!',
        postType: 'ACHIEVEMENT',
        visibility: 'PUBLIC',
        likesCount: 3,
        commentsCount: 0,
        likedByMe: false,
        createdAt: DateTime.now().toIso8601String(),
      );
      await _pumpViewport(
        tester,
        Scaffold(body: SingleChildScrollView(child: PostCard(post: achievementPost))),
        overrides: [
          currentUserIdProvider.overrideWith((ref) => 1),
          socialRepositoryProvider.overrideWithValue(_FakeSocialRepo()),
        ],
        disableAnimations: true,
        settle: true,
      );

      // Verify LOGRO badge WCAG AA contrast across all 3 stops
      const achievementStops = [Color(0xFFFFE27A), Color(0xFFFF9F1C), Color(0xFFFF4D8D)];
      final logroText = tester.widget<Text>(find.text('LOGRO'));
      for (final stop in achievementStops) {
        expect(contrastRatio(logroText.style!.color!, stop), greaterThanOrEqualTo(4.5));
      }

      haptics.clear();
      await tester.tap(find.byIcon(Icons.favorite_border_rounded));
      await tester.pumpAndSettle();
      expect(haptics, hasLength(1));
      await _unmount(tester);

      // 2. RankingScreen 3D/2D mode pill -> 1 haptic
      await _pumpViewport(
        tester,
        const RankingScreen(),
        overrides: [
          authStateProvider.overrideWith((ref) => _FixedAuthNotifier(ref, user: _sampleAuth())),
          myRanksProvider.overrideWith((ref) async => const <UserRank>[]),
          currentBossProvider.overrideWith((ref) async => _sampleBoss()),
        ],
        disableAnimations: true,
        settle: true,
      );
      haptics.clear();
      await tester.tap(find.text('2D'));
      await tester.pumpAndSettle();
      expect(haptics, hasLength(1));
      await _unmount(tester);

      // 3. CoachScreen send button: 0 haptics when empty, strictly 1 when non-empty
      final coachNotifier = _FixedCoachChatNotifier(const AsyncValue.data(CoachChatState()));
      await _pumpViewport(
        tester,
        const CoachScreen(),
        overrides: [
          coachStatusProvider.overrideWith(
            (ref) async => const CoachStatus(configured: true, provider: 'groq', model: 'llama'),
          ),
          coachChatProvider.overrideWith((ref) => coachNotifier),
        ],
        disableAnimations: true,
        settle: true,
      );
      haptics.clear();
      await tester.tap(find.byTooltip('Enviar'));
      await tester.pumpAndSettle();
      expect(haptics, isEmpty, reason: 'Empty send button tap must not fire a phantom haptic');
      expect(coachNotifier.sentQuestions, isEmpty);

      await tester.enterText(find.byType(TextField), 'Plan de fuerza');
      await tester.tap(find.byTooltip('Enviar'));
      await tester.pumpAndSettle();
      expect(haptics, hasLength(1), reason: 'Non-empty send tap must emit strictly 1 haptic');
      expect(coachNotifier.sentQuestions, ['Plan de fuerza']);
      await _unmount(tester);

      // 4. RoutineDetailScreen start CTA -> strictly 1 haptic
      late _IdleWorkoutNotifier workoutNotifier;
      final router = GoRouter(
        initialLocation: '/routines/10',
        routes: [
          GoRoute(
            path: '/routines/10',
            builder: (_, __) => const RoutineDetailScreen(routineId: 10),
          ),
          GoRoute(
            path: '/workout',
            builder: (_, __) => const Scaffold(body: Text('WORKOUT')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await _pumpRouterViewport(
        tester,
        router,
        overrides: [
          authStateProvider.overrideWith((ref) => _FixedAuthNotifier(ref, user: _sampleAuth())),
          activeWorkoutProvider.overrideWith((ref) => workoutNotifier = _IdleWorkoutNotifier(ref)),
          routineDetailProvider(10).overrideWith((ref) async => _sampleRoutine(id: 10, creatorId: 1)),
        ],
        disableAnimations: true,
      );
      final startBtn = find.text('Empezar esta rutina');
      await tester.scrollUntilVisible(startBtn, 200, scrollable: find.byType(Scrollable).first);
      haptics.clear();
      await tester.tap(startBtn);
      await tester.pumpAndSettle();
      expect(haptics, hasLength(1), reason: 'GradientButton start CTA must emit strictly 1 haptic');
      expect(workoutNotifier.startCalls, 1);
      await _unmount(tester);
    });

    testWidgets('BossFightScreen handles all 6 themes WCAG AA (incl. SHADOW) plus 100%/0%/NaN edge values',
        (tester) async {
      final themes = <String, List<Color>>{
        'FIRE': const [Color(0xFFFF8A00), Color(0xFFFF3D54)],
        'ELECTRIC': const [Color(0xFF00D9FF), Color(0xFF4F7BFF)],
        'TOXIC': const [Color(0xFF22D39B), Color(0xFF00A878)],
        'SHADOW': const [Color(0xFFA678FF), Color(0xFF8E67F6)],
        'PLASMA': const [Color(0xFFFF4D8D), Color(0xFF7C5CFF)],
        'CYBER': const [Color(0xFF00E5FF), Color(0xFFFF4D8D)],
      };

      for (final entry in themes.entries) {
        final fg = pickOnGradient(entry.value);
        for (final stop in entry.value) {
          expect(
            contrastRatio(fg, stop),
            greaterThanOrEqualTo(4.5),
            reason: 'Boss theme ${entry.key} must satisfy >= 4.5:1 WCAG AA on every stop',
          );
        }
      }

      // Stress test SHADOW theme with NaN/out-of-range values & 0% defeated boss
      const nanBoss = BossFight(
        id: 99,
        weekStart: '2026-12-01',
        name: 'Espectro Sombrío',
        title: 'Señor del Vacío',
        theme: 'SHADOW',
        maxHp: 0,
        currentHp: double.nan,
        hpPercent: double.nan,
        defeated: true,
        rewardXp: 500,
        totalContributors: 2,
        myDamage: double.nan,
        leaderboard: [
          BossContributor(
            userId: 1,
            username: 'ana',
            totalDamage: double.nan,
            hits: 1,
            criticalHits: 0,
            sharePercent: double.nan,
            me: true,
          ),
        ],
      );

      await _pumpViewport(
        tester,
        const BossFightScreen(),
        overrides: [
          webSocketServiceProvider.overrideWith((ref) {
            final ws = _FakeWebSocketService(ref);
            ref.onDispose(ws.dispose);
            return ws;
          }),
          currentBossProvider.overrideWith((ref) async => nanBoss),
          bossHistoryProvider.overrideWith((ref) async => const <BossFight>[]),
        ],
        disableAnimations: true,
        settle: true,
      );

      expect(tester.takeException(), isNull);
      expect(find.textContaining('NaN'), findsNothing);
      final listView = tester.widget<ListView>(find.byType(ListView));
      expect(listView.physics, isA<AlwaysScrollableScrollPhysics>());
      await _unmount(tester);

      // 100% HP ELECTRIC boss
      const fullBoss = BossFight(
        id: 100,
        weekStart: '2026-12-01',
        name: 'Titán Voltaico',
        title: 'Tormenta Pura',
        theme: 'ELECTRIC',
        maxHp: 50000,
        currentHp: 50000,
        hpPercent: 100,
        defeated: false,
        rewardXp: 1000,
        totalContributors: 0,
        myDamage: 0,
      );
      await _pumpViewport(
        tester,
        const BossFightScreen(),
        overrides: [
          webSocketServiceProvider.overrideWith((ref) {
            final ws = _FakeWebSocketService(ref);
            ref.onDispose(ws.dispose);
            return ws;
          }),
          currentBossProvider.overrideWith((ref) async => fullBoss),
          bossHistoryProvider.overrideWith((ref) async => const <BossFight>[]),
        ],
        disableAnimations: true,
        settle: true,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('100.0%'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('LeagueScreen #3 Bronze medal satisfies >= 4.5:1 WCAG AA & uses AlwaysScrollableScrollPhysics',
        (tester) async {
      await _pumpViewport(
        tester,
        const LeagueScreen(),
        overrides: [
          leagueProvider.overrideWith(
            (ref) async => LeagueTable(
              league: 'SILVER',
              weekEndsAt: DateTime.now().add(const Duration(days: 1)),
              promoteCount: 3,
              demoteCount: 1,
              standings: const [
                LeagueStanding(position: 1, userId: 1, username: 'a', weekXp: 900, level: 8, zone: 'PROMOTE', me: false),
                LeagueStanding(position: 2, userId: 2, username: 'b', weekXp: 700, level: 7, zone: 'PROMOTE', me: false),
                LeagueStanding(position: 3, userId: 3, username: 'c', weekXp: 500, level: 6, zone: 'PROMOTE', me: true),
              ],
            ),
          ),
          progressProvider.overrideWith(
            (ref) async => const Progress(
              level: LevelInfo(level: 6, totalXp: 2100, levelXp: 300, levelXpNeeded: 500),
              league: 'SILVER',
              weekXp: 500,
              leaguePosition: 3,
              leagueSize: 15,
            ),
          ),
        ],
        disableAnimations: true,
        settle: true,
      );

      expect(tester.takeException(), isNull);
      final listViews = tester.widgetList<ListView>(find.byType(ListView)).toList();
      expect(listViews.any((lv) => lv.physics is AlwaysScrollableScrollPhysics), isTrue);

      final bronzeFinder = find.text('3');
      await tester.scrollUntilVisible(
        bronzeFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final bronzeNum = tester.widget<Text>(bronzeFinder);
      const bronzeStops = [Color(0xFFE6A774), Color(0xFFB67545)];
      for (final stop in bronzeStops) {
        expect(contrastRatio(bronzeNum.style!.color!, stop), greaterThanOrEqualTo(4.5));
      }
      await _unmount(tester);
    });

    testWidgets('RegisterScreen survives narrow desktop 900x540 & mobile 360x640 at 1.5x textScale with zero overflow',
        (tester) async {
      await _pumpViewport(
        tester,
        const RegisterScreen(),
        logicalSize: const Size(900, 540),
        textScale: 1.5,
        disableAnimations: true,
        settle: true,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('register_desktop_glass_card')), findsOneWidget);
      await _unmount(tester);

      await _pumpViewport(
        tester,
        const RegisterScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.5,
        disableAnimations: true,
        settle: true,
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('SetupScreen close button pops cleanly inside plain Navigator without GoRouter',
        (tester) async {
      await _pumpViewport(
        tester,
        Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(ctx).push(
                  MaterialPageRoute<void>(builder: (_) => const SetupScreen()),
                ),
                child: const Text('Abrir setup'),
              ),
            ),
          ),
        ),
        overrides: [
          myProfileProvider.overrideWith((ref) async => _sampleUser()),
        ],
        disableAnimations: true,
        settle: true,
      );

      await tester.tap(find.text('Abrir setup'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cancelar'), findsOneWidget);

      await tester.tap(find.byTooltip('Cancelar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Abrir setup'), findsOneWidget);

      await _unmount(tester);
    });
  });
}
