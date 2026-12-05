import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/chat.dart';
import 'package:carvigym/models/coach.dart';
import 'package:carvigym/models/coaching.dart';
import 'package:carvigym/models/exercise.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/models/social.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/models/wellness.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/boss_provider.dart';
import 'package:carvigym/providers/chat_provider.dart';
import 'package:carvigym/providers/coach_provider.dart';
import 'package:carvigym/providers/coaching_provider.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/gamification_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/progress_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/user_provider.dart';
import 'package:carvigym/providers/wellness_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/repositories/chat_repository.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:carvigym/repositories/organization_repository.dart';
import 'package:carvigym/repositories/user_repository.dart';
import 'package:carvigym/screens/auth/register_screen.dart';
import 'package:carvigym/screens/boss/boss_fight_screen.dart';
import 'package:carvigym/screens/chat/chat_screen.dart';
import 'package:carvigym/screens/chat/conversations_screen.dart';
import 'package:carvigym/screens/coach/coach_screen.dart';
import 'package:carvigym/screens/gamification/badges_screen.dart';
import 'package:carvigym/screens/gamification/challenges_screen.dart';
import 'package:carvigym/screens/onboarding/setup_screen.dart';
import 'package:carvigym/screens/onboarding/welcome_screen.dart';
import 'package:carvigym/screens/profile/athlete_card_screen.dart';
import 'package:carvigym/screens/profile/edit_profile_screen.dart';
import 'package:carvigym/screens/profile/profile_screen.dart';
import 'package:carvigym/screens/progress/league_screen.dart';
import 'package:carvigym/screens/ranking/ranking_screen.dart';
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

  void emitReconnect() => reconnectCtrl.add(null);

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
}

class _FakeChatRepo extends ChatRepository {
  List<ChatMessage> messages;
  int markAsReadCalls = 0;
  int getMessagesCalls = 0;

  _FakeChatRepo(this.messages) : super(Dio());

  @override
  Future<List<ChatMessage>> getMessages(int otherUserId, {int page = 0, int size = 50}) async {
    getMessagesCalls++;
    return List<ChatMessage>.from(messages);
  }

  @override
  Future<void> markAsRead(int otherUserId) async {
    markAsReadCalls++;
  }

  @override
  Future<ChatMessage> sendMessage(int receiverId, String content) async {
    final msg = ChatMessage(
      id: 999,
      senderId: 1,
      senderUsername: 'ana',
      receiverId: receiverId,
      content: content,
      createdAt: DateTime.now().toIso8601String(),
    );
    messages = [msg, ...messages];
    return msg;
  }
}

class _FakeUserRepo extends UserRepository {
  Map<String, dynamic>? lastUpdate;
  _FakeUserRepo() : super(Dio());

  @override
  Future<UserProfile> updateProfile(Map<String, dynamic> data) async {
    lastUpdate = Map<String, dynamic>.from(data);
    return UserProfile(
      id: 1,
      username: 'ana',
      displayName: data['displayName']?.toString() ?? 'Ana',
      bio: data['bio']?.toString(),
      createdAt: '2026-01-01',
      fitnessGoal: data['fitnessGoal']?.toString() ?? 'HYPERTROPHY',
      experienceLevel: data['experienceLevel']?.toString() ?? 'INTERMEDIATE',
      weeklyGoal: (data['weeklyGoal'] as num?)?.toInt() ?? 4,
      onboardingCompleted: true,
    );
  }
}

class _FakeOrgRepo extends OrganizationRepository {
  String? joinedCode;
  _FakeOrgRepo() : super(Dio());

  @override
  Future<OrganizationSummary> joinByCode(String inviteCode, {String? department}) async {
    joinedCode = inviteCode;
    return const OrganizationSummary(
      id: 7,
      name: 'Titan Gym Madrid',
      slug: 'titan-gym',
      orgType: 'GYM',
      inviteCode: 'TITAN-2026',
      brandColor: '#FF8A00',
      secondaryColor: '#00D9FF',
    );
  }
}

class _FailingDeleteCoachRepo extends CoachRepository {
  _FailingDeleteCoachRepo() : super(Dio());

  @override
  Future<List<CoachConversation>> getConversations() async => [
        CoachConversation(id: 1, title: 'Rutina de fuerza', updatedAt: DateTime.now()),
      ];

  @override
  Future<List<CoachMessage>> getMessages({int? conversationId}) async => const [
        CoachMessage(conversationId: 1, role: 'user', content: 'Hola coach, ¿qué tal?'),
        CoachMessage(
          conversationId: 1,
          role: 'assistant',
          content: 'Aquí tienes un plan muy detallado para tu sesión de hoy con foco en técnica.',
        ),
      ];

  @override
  Future<void> deleteConversation(int id) async =>
      throw DioException(requestOptions: RequestOptions(path: '/coach/conversations/$id'));
}

class _RecordingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  final ResponseBody Function(RequestOptions options) responder;
  _RecordingAdapter(this.responder);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Object body, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Future<void> _pumpViewport(
  WidgetTester tester,
  Widget child, {
  List<Override> overrides = const [],
  Size logicalSize = const Size(360, 640),
  double textScale = 1.0,
  BrandTheme? brand,
}) async {
  tester.view.physicalSize = Size(logicalSize.width * 2, logicalSize.height * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.buildDarkTheme(brand: brand),
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: w!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _pumpRouterViewport(
  WidgetTester tester,
  GoRouter router, {
  List<Override> overrides = const [],
  Size logicalSize = const Size(360, 640),
  double textScale = 1.0,
  BrandTheme? brand,
}) async {
  tester.view.physicalSize = Size(logicalSize.width * 2, logicalSize.height * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(
        theme: AppTheme.buildDarkTheme(brand: brand),
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: w!,
        ),
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

BossFight _sampleBoss({int id = 1, String weekStart = '2026-11-30', int rewardXp = 1000}) =>
    BossFight.fromJson({
      'id': id,
      'weekStart': weekStart,
      'name': 'Titán de Hierro',
      'title': 'El Coloso del Press',
      'theme': 'FIRE',
      'maxHp': 50000,
      'currentHp': 28500,
      'hpPercent': 57.0,
      'defeated': false,
      'rewardXp': rewardXp,
      'totalContributors': 6,
      'myDamage': 6400,
      'leaderboard': [
        {
          'userId': 42,
          'username': 'carlos',
          'displayName': 'Carlos Strong',
          'totalDamage': 8200,
          'hits': 3,
          'criticalHits': 1,
          'sharePercent': 38.0,
          'me': false,
        },
      ],
      'recentHits': const [],
    });

void main() {
  setUpAll(() async {
    await _loadFonts();
    await initializeDateFormatting('es');
    timeago.setLocaleMessages('es', timeago.EsMessages());
  });

  group('1. BossFightScreen: 360px @ 1.25x, Spanish date, tappable rows & unified WS', () {
    testWidgets('renders at 360x640 @ 1.25x without overflow, formats weekStart in Spanish, taps leaderboard & syncs WS',
        (tester) async {
      late _FakeWebSocketService fakeWs;
      var currentBossLoads = 0;
      var historyLoads = 0;
      var progressLoads = 0;
      var leagueLoads = 0;
      String? pushedRoute;

      final currentBoss = _sampleBoss(id: 2, weekStart: '2026-11-30', rewardXp: 1000);
      final pastBoss = _sampleBoss(id: 1, weekStart: '2026-11-23', rewardXp: 250);

      final router = GoRouter(
        initialLocation: '/boss',
        routes: [
          GoRoute(path: '/boss', builder: (_, __) => const BossFightScreen()),
          GoRoute(
            path: '/user/:id',
            builder: (_, state) {
              pushedRoute = '/user/${state.pathParameters['id']}';
              return Scaffold(body: Text('Perfil ${state.pathParameters['id']}'));
            },
          ),
        ],
      );

      await _pumpRouterViewport(
        tester,
        router,
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          webSocketServiceProvider.overrideWith((ref) => fakeWs = _FakeWebSocketService(ref)),
          currentBossProvider.overrideWith((ref) async {
            currentBossLoads++;
            return currentBoss;
          }),
          bossHistoryProvider.overrideWith((ref) async {
            historyLoads++;
            return [currentBoss, pastBoss];
          }),
          progressProvider.overrideWith((ref) async {
            progressLoads++;
            return Progress.fromJson({
              'level': {'level': 5, 'totalXp': 2000, 'levelXp': 100, 'levelXpNeeded': 500},
              'weekXp': 400,
              'league': 'GOLD',
              'leaguePosition': 2,
              'leagueSize': 6,
            });
          }),
          leagueProvider.overrideWith((ref) async {
            leagueLoads++;
            return LeagueTable.fromJson({
              'league': 'GOLD',
              'promoteCount': 2,
              'demoteCount': 1,
              'standings': const [],
            });
          }),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('RAID COOPERATIVO'), findsOneWidget);
      expect(find.text('+1000 XP RECOMPENSA'), findsOneWidget);
      expect(find.byType(ResponsiveContainer), findsOneWidget);

      // Scroll down to history and verify Spanish formatted date instead of raw ISO.
      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('2026-11-23'), findsNothing);
      expect(find.textContaining('23 nov'), findsOneWidget);

      // Watch progress & league in container to confirm invalidation reloads them.
      final container = ProviderScope.containerOf(tester.element(find.byType(BossFightScreen)));
      await container.read(progressProvider.future);
      await container.read(leagueProvider.future);
      final beforeBoss = currentBossLoads;
      final beforeHistory = historyLoads;
      final beforeProgress = progressLoads;
      final beforeLeague = leagueLoads;

      // Emit a live STOMP defeat hit via unified WebSocketService.
      fakeWs.emitFrame('/topic/boss', {
        'id': 99,
        'bossId': 2,
        'bossName': 'Titán de Hierro',
        'bossCurrentHp': 0,
        'bossMaxHp': 50000,
        'bossDefeated': true,
        'justDefeated': true,
        'userId': 42,
        'username': 'carlos',
        'damage': 28500,
        'critical': true,
        'verifiedBonus': true,
        'headline': '¡GOLPE FINAL! Carlos derrotó al Boss',
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await container.read(progressProvider.future);
      await container.read(leagueProvider.future);

      expect(currentBossLoads, greaterThan(beforeBoss));
      expect(historyLoads, greaterThan(beforeHistory));
      expect(progressLoads, greaterThan(beforeProgress));
      expect(leagueLoads, greaterThan(beforeLeague));

      // Emit WS reconnect and verify currentBossProvider resyncs.
      final beforeReconnect = currentBossLoads;
      fakeWs.emitReconnect();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(currentBossLoads, greaterThan(beforeReconnect));

      // Scroll to leaderboard row and verify tap pushes /user/42.
      await tester.scrollUntilVisible(
        find.text('Carlos Strong'),
        -180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Carlos Strong'));
      await tester.pumpAndSettle();
      expect(pushedRoute, '/user/42');
      expect(find.text('Perfil 42'), findsOneWidget);

      await _unmount(tester);
    });
  });

  group('2. ChatScreen & ConversationsScreen: unified WS, desktop bubble cap & COACH pill', () {
    testWidgets('ChatScreen invalidates conversations on other-user STOMP, resyncs on reconnect & caps bubbles at <= 560px',
        (tester) async {
      late _FakeWebSocketService fakeWs;
      var convFetches = 0;
      final chatRepo = _FakeChatRepo([
        ChatMessage(
          id: 10,
          senderId: 2,
          senderUsername: 'luis',
          receiverId: 1,
          content: 'Este es un mensaje muy largo para comprobar que en escritorio 1440px la burbuja nunca se estira hasta los mil píxeles sino que se mantiene legible y elegante.',
          createdAt: DateTime.now().toIso8601String(),
        ),
      ]);

      await _pumpViewport(
        tester,
        const ChatScreen(otherUserId: 2),
        logicalSize: const Size(1440, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(myId: 1)),
          chatRepositoryProvider.overrideWithValue(chatRepo),
          webSocketServiceProvider.overrideWith((ref) => fakeWs = _FakeWebSocketService(ref)),
          userProfileProvider(2).overrideWith(
            (ref) async => UserProfile(id: 2, username: 'luis', displayName: 'Luis', createdAt: ''),
          ),
          conversationsProvider.overrideWith((ref) async {
            convFetches++;
            return const [];
          }),
        ],
      );

      final container = ProviderScope.containerOf(tester.element(find.byType(ChatScreen)));
      await container.read(conversationsProvider.future);
      expect(tester.takeException(), isNull);

      // Verify bubble width is constrained <= 560px on 1440px desktop!
      final bubbleFinder = find.ancestor(
        of: find.textContaining('Este es un mensaje muy largo'),
        matching: find.byType(Container),
      ).first;
      expect(tester.getSize(bubbleFinder).width, lessThanOrEqualTo(560.0));
      expect(find.byType(ResponsiveContainer), findsWidgets);

      // Incoming STOMP from a third user (99) invalidates conversationsProvider so unread badge updates!
      final beforeConv = convFetches;
      fakeWs.emitFrame('/user/queue/messages', {
        'id': 55,
        'senderId': 99,
        'senderUsername': 'marta',
        'receiverId': 1,
        'content': '¿Entrenamos mañana?',
        'isRead': false,
        'createdAt': DateTime.now().toIso8601String(),
      });
      await tester.pump();
      await container.read(conversationsProvider.future);
      expect(convFetches, greaterThan(beforeConv));

      // Reconnect resyncs missed messages and marks chat read.
      final beforeRead = chatRepo.markAsReadCalls;
      chatRepo.messages = [
        ChatMessage(
          id: 11,
          senderId: 2,
          senderUsername: 'luis',
          receiverId: 1,
          content: 'Mensaje recuperado tras reconexión',
          createdAt: DateTime.now().toIso8601String(),
        ),
        ...chatRepo.messages,
      ];
      fakeWs.emitReconnect();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Mensaje recuperado tras reconexión'), findsOneWidget);
      expect(chatRepo.markAsReadCalls, greaterThan(beforeRead));

      await _unmount(tester);
    });

    testWidgets('ConversationsScreen displays COACH pill and wraps in ResponsiveContainer(820)', (tester) async {
      const org = OrganizationSummary(
        id: 5,
        name: 'Iron Club',
        slug: 'iron-club',
        orgType: 'GYM',
        inviteCode: 'IRON',
      );
      await _pumpViewport(
        tester,
        const ConversationsScreen(),
        logicalSize: const Size(1440, 900),
        overrides: [
          activeOrganizationProvider.overrideWithValue(org),
          myCoachingPlanProvider(5).overrideWith(
            (ref) async => const MyCoachingPlan(organizationId: 5, coachUserId: 7, coachName: 'Coach Elena'),
          ),
          organizationDetailProvider(5).overrideWith(
            (ref) async => const OrganizationDetail(
              organization: org,
              occupancyPercent: 40,
              checkInsToday: 12,
              upcomingClasses: [],
              announcements: [],
              leaderboard: [],
            ),
          ),
          conversationsProvider.overrideWith((ref) async => [
                Conversation(
                  userId: 7,
                  username: 'elena',
                  displayName: 'Elena Ruiz',
                  lastMessage: '¡Buen trabajo esta semana!',
                  unreadCount: 2,
                ),
                Conversation(
                  userId: 8,
                  username: 'pablo',
                  displayName: 'Pablo',
                  lastMessage: 'Nos vemos a las 6',
                ),
              ]),
        ],
      );

      expect(find.text('COACH'), findsOneWidget);
      expect(find.text('Elena Ruiz'), findsOneWidget);
      final rc = tester.widget<ResponsiveContainer>(find.byType(ResponsiveContainer).first);
      expect(rc.maxWidth, 820);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('3. RankingScreen: Weekly Boss Raid Banner & navigation', () {
    testWidgets('displays glowing Boss Raid banner tapping /boss without overflow at 360x640 @ 1.25x', (tester) async {
      var openedBoss = false;
      final router = GoRouter(
        initialLocation: '/ranking',
        routes: [
          GoRoute(path: '/ranking', builder: (_, __) => const RankingScreen()),
          GoRoute(
            path: '/boss',
            builder: (_, __) {
              openedBoss = true;
              return const Scaffold(body: Text('Boss Arena'));
            },
          ),
        ],
      );

      await _pumpRouterViewport(
        tester,
        router,
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          myRanksProvider.overrideWith((ref) async => const []),
          currentBossProvider.overrideWith((ref) async => _sampleBoss(rewardXp: 250)),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('BOSS RAID SEMANAL'), findsOneWidget);
      expect(find.text('Titán de Hierro'), findsOneWidget);

      await tester.tap(find.text('BOSS RAID SEMANAL'));
      await tester.pumpAndSettle();
      expect(openedBoss, isTrue);
      expect(find.text('Boss Arena'), findsOneWidget);

      await _unmount(tester);
    });
  });

  group('4. ProfileScreen & EditProfileScreen: BrandTheme, Carta 3D OVR pill & full invalidation', () {
    testWidgets('ProfileScreen shows active club badge and Carta 3D OVR pill tapping /card', (tester) async {
      var openedCard = false;
      const org = OrganizationSummary(
        id: 10,
        name: 'Apex Performance Club',
        slug: 'apex',
        orgType: 'GYM',
        inviteCode: 'APEX',
        brandColor: '#FF8A00',
        secondaryColor: '#00D9FF',
      );
      final brand = BrandTheme.fromColors(
        primary: const Color(0xFFFF8A00),
        secondary: const Color(0xFF00D9FF),
        isWhiteLabeled: true,
        clubName: org.name,
        orgId: org.id,
      );
      final router = GoRouter(
        initialLocation: '/profile',
        routes: [
          GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
          GoRoute(
            path: '/card',
            builder: (_, __) {
              openedCard = true;
              return const Scaffold(body: Text('Mi Carta 3D'));
            },
          ),
        ],
      );

      await _pumpRouterViewport(
        tester,
        router,
        brand: brand,
        logicalSize: const Size(360, 640),
        textScale: 1.15,
        overrides: [
          activeOrganizationProvider.overrideWithValue(org),
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(
              id: 1,
              username: 'ana',
              displayName: 'Ana Titan',
              createdAt: '2026-01-01',
              totalWorkouts: 30,
              fitnessGoal: 'STRENGTH',
              experienceLevel: 'INTERMEDIATE',
              weeklyGoal: 4,
            ),
          ),
          myRanksProvider.overrideWith((ref) async => const []),
          personalRecordsProvider.overrideWith((ref) async => const []),
          streakProvider.overrideWith((ref) async => Streak(currentStreak: 4, longestStreak: 10, multiplier: 1.2)),
          progressProvider.overrideWith((ref) async => Progress.fromJson({
                'level': {'level': 6, 'totalXp': 3000, 'levelXp': 100, 'levelXpNeeded': 500},
                'weekXp': 350,
                'league': 'GOLD',
                'leaguePosition': 2,
                'leagueSize': 6,
              })),
          recoveryProvider.overrideWith((ref) async => const Recovery(overall: 80, muscles: [])),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Apex Performance Club'), findsOneWidget);
      expect(find.textContaining('Carta 3D · OVR'), findsOneWidget);

      await tester.tap(find.textContaining('Carta 3D · OVR'));
      await tester.pumpAndSettle();
      expect(openedCard, isTrue);

      await _unmount(tester);
    });

    testWidgets('EditProfileScreen invalidates userProfile, orgDetail, b2bDashboard & currentBoss on save',
        (tester) async {
      final userRepo = _FakeUserRepo();
      var userProfileLoads = 0;
      var orgDetailLoads = 0;
      var b2bLoads = 0;
      var bossLoads = 0;
      const org = OrganizationSummary(
        id: 3,
        name: 'Club',
        slug: 'club',
        orgType: 'GYM',
        inviteCode: 'CLUB',
      );

      final router = GoRouter(
        initialLocation: '/profile/edit',
        routes: [
          GoRoute(path: '/profile/edit', builder: (_, __) => const EditProfileScreen()),
          GoRoute(path: '/profile', builder: (_, __) => const Scaffold(body: Text('ProfileDone'))),
        ],
      );

      await _pumpRouterViewport(
        tester,
        router,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          userRepositoryProvider.overrideWithValue(userRepo),
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(id: 1, username: 'ana', displayName: 'Ana Old', createdAt: ''),
          ),
          userProfileProvider(1).overrideWith((ref) async {
            userProfileLoads++;
            return UserProfile(id: 1, username: 'ana', displayName: 'Ana', createdAt: '');
          }),
          organizationDetailProvider(3).overrideWith((ref) async {
            orgDetailLoads++;
            return const OrganizationDetail(
              organization: org,
              occupancyPercent: 20,
              checkInsToday: 4,
              upcomingClasses: [],
              announcements: [],
              leaderboard: [],
            );
          }),
          b2bDashboardProvider(3).overrideWith((ref) async {
            b2bLoads++;
            return const B2bDashboard(
              organization: org,
              totalMembers: 10,
              activeMembers: 8,
              trialMembers: 1,
              expiredMembers: 1,
              estimatedMrrEur: 400,
              mrrAtRiskEur: 50,
              saasPlanMonthlyEur: 149,
              liveOccupancy: 3,
              occupancyPercent: 10,
              checkInsToday: 4,
              checkInsLast7Days: 20,
              retentionRatePct: 90,
              activeParticipationPct: 80,
              atRiskCount: 1,
              members: [],
              atRiskMembers: [],
              recentCheckIns: [],
              departments: [],
              peakHours: [],
            );
          }),
          currentBossProvider.overrideWith((ref) async {
            bossLoads++;
            return _sampleBoss();
          }),
        ],
      );

      final container = ProviderScope.containerOf(tester.element(find.byType(EditProfileScreen)));
      // Keep autoDispose family providers alive during save check.
      final subOrg = container.listen(organizationDetailProvider(3), (_, __) {});
      final subB2b = container.listen(b2bDashboardProvider(3), (_, __) {});
      addTearDown(() {
        subOrg.close();
        subB2b.close();
      });

      await container.read(userProfileProvider(1).future);
      await container.read(organizationDetailProvider(3).future);
      await container.read(b2bDashboardProvider(3).future);
      await container.read(currentBossProvider.future);

      final beforeUser = userProfileLoads;
      final beforeOrg = orgDetailLoads;
      final beforeB2b = b2bLoads;
      final beforeBoss = bossLoads;

      await tester.enterText(find.byType(TextFormField).first, 'Ana New');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      await container.read(userProfileProvider(1).future);
      await container.read(organizationDetailProvider(3).future);
      await container.read(b2bDashboardProvider(3).future);
      await container.read(currentBossProvider.future);

      expect(userRepo.lastUpdate?['displayName'], 'Ana New');
      expect(userProfileLoads, greaterThan(beforeUser));
      expect(orgDetailLoads, greaterThan(beforeOrg));
      expect(b2bLoads, greaterThan(beforeB2b));
      expect(bossLoads, greaterThan(beforeBoss));

      await _unmount(tester);
    });
  });

  group('5. AthleteCardScreen: recalibrated ratings, 360px @ 1.25x & 1440px desktop', () {
    test('AthleteRatings.compute calibrates FUE across 0..6000, removes free CON points & keeps 0-workout SIM realistic', () {
      final zeroGoal1 = AthleteRatings.compute(
        user: UserProfile(id: 1, username: 'new1', createdAt: '', totalWorkouts: 0, weeklyGoal: 1),
        ranks: const [],
        prs: const [],
        recovery: Recovery.fromJson({
          'overall': 100,
          'muscles': const [],
          'biomechanics': {'setsLast7Days': 0, 'balanceScore': 100},
        }),
      );
      final zeroGoal7 = AthleteRatings.compute(
        user: UserProfile(id: 2, username: 'new7', createdAt: '', totalWorkouts: 0, weeklyGoal: 7),
        ranks: const [],
        prs: const [],
        recovery: Recovery.fromJson({
          'overall': 100,
          'muscles': const [],
          'biomechanics': {'setsLast7Days': 0, 'balanceScore': 100},
        }),
      );
      // No free CON boost from setting weeklyGoal=7 with 0 workouts.
      expect(zeroGoal7.consistency, equals(zeroGoal1.consistency));
      expect(zeroGoal7.consistency, lessThanOrEqualTo(50));
      // Realistic starting SIM (~55-65), never 85.
      expect(zeroGoal1.symmetry, inInclusiveRange(55, 65));

      // GOLD_1 (1100 pts) should NOT saturate FUE at 99; ELITE (5800 pts) should be near ceiling.
      final gold1 = AthleteRatings.compute(
        user: UserProfile(id: 3, username: 'gold', createdAt: '', totalWorkouts: 20),
        ranks: [UserRank(muscleGroup: 'CHEST', currentRank: 'GOLD_1', rankPoints: 1100, best1RM: 100, totalVolume: 9000)],
        prs: [PersonalRecord(exerciseId: 1, exerciseName: 'Press', muscleGroup: 'CHEST', best1RM: 100, maxWeight: 85, maxReps: 6)],
      );
      final elite = AthleteRatings.compute(
        user: UserProfile(id: 4, username: 'elite', createdAt: '', totalWorkouts: 120),
        ranks: [UserRank(muscleGroup: 'CHEST', currentRank: 'ELITE', rankPoints: 5800, best1RM: 210, totalVolume: 90000)],
        prs: [PersonalRecord(exerciseId: 1, exerciseName: 'Press', muscleGroup: 'CHEST', best1RM: 210, maxWeight: 185, maxReps: 4)],
      );
      expect(gold1.strength, lessThan(72));
      expect(elite.strength, greaterThanOrEqualTo(92));
      expect(elite.strength, greaterThan(gold1.strength + 25));
    });

    testWidgets('renders without overflow at 360x640 @ 1.25x with active club badge', (tester) async {
      const org = OrganizationSummary(
        id: 2,
        name: 'Titan Club',
        slug: 'titan',
        orgType: 'GYM',
        inviteCode: 'TITAN',
        brandColor: '#FF8A00',
      );
      await _pumpViewport(
        tester,
        const AthleteCardScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          activeOrganizationProvider.overrideWithValue(org),
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(
              id: 1,
              username: 'ana',
              displayName: 'Ana Campeona',
              createdAt: '2026-01-01',
              totalWorkouts: 45,
              fitnessGoal: 'STRENGTH',
              weeklyGoal: 5,
            ),
          ),
          myRanksProvider.overrideWith((ref) async => [
                UserRank(muscleGroup: 'CHEST', currentRank: 'PLATINUM_2', rankPoints: 2600, best1RM: 120, totalVolume: 20000),
              ]),
          personalRecordsProvider.overrideWith((ref) async => [
                PersonalRecord(
                  exerciseId: 1,
                  exerciseName: 'Press Banca',
                  muscleGroup: 'CHEST',
                  best1RM: 120,
                  maxWeight: 100,
                  maxReps: 6,
                  verified: true,
                ),
              ]),
          progressProvider.overrideWith((ref) async => Progress.fromJson({
                'level': {'level': 10, 'totalXp': 7000, 'levelXp': 200, 'levelXpNeeded': 1000},
                'weekXp': 820,
                'league': 'DIAMOND',
                'leaguePosition': 1,
                'leagueSize': 8,
              })),
          streakProvider.overrideWith((ref) async => Streak(currentStreak: 12, longestStreak: 25, multiplier: 1.4)),
          recoveryProvider.overrideWith((ref) async => const Recovery(overall: 85, muscles: [])),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('TITAN CLUB'), findsOneWidget);
      expect(find.text('ANA CAMPEONA'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('constrains Share button width to <= 380px on 1440x900 desktop', (tester) async {
      await _pumpViewport(
        tester,
        const AthleteCardScreen(),
        logicalSize: const Size(1440, 900),
        overrides: [
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(id: 1, username: 'ana', displayName: 'Ana', createdAt: ''),
          ),
          myRanksProvider.overrideWith((ref) async => const []),
          personalRecordsProvider.overrideWith((ref) async => const []),
        ],
      );

      expect(tester.takeException(), isNull);
      final shareBtnSize = tester.getSize(find.byType(GradientButton));
      expect(shareBtnSize.width, lessThanOrEqualTo(380.0));
      await _unmount(tester);
    });
  });

  group('6. BadgesScreen: responsive grid & explicit Cerrar dialog button', () {
    testWidgets('uses maxCrossAxisExtent 156 grid without overflow at 360x640 @ 1.25x & closes dialog via Cerrar',
        (tester) async {
      final badges = [
        Badge(
          id: 1,
          code: 'FIRST_PR',
          name: 'Primer Récord Personal',
          description: 'Supera tu primera marca personal.',
          category: 'STRENGTH',
          unlocked: true,
        ),
        Badge(
          id: 2,
          code: 'STREAK_7',
          name: 'Semana Imparable',
          description: 'Entrena 7 días seguidos.',
          category: 'CONSISTENCY',
          unlocked: false,
        ),
      ];

      await _pumpViewport(
        tester,
        const BadgesScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          badgesProvider.overrideWith((ref) async => badges),
          streakProvider.overrideWith((ref) async => Streak(currentStreak: 5, longestStreak: 10, multiplier: 1.2)),
        ],
      );

      expect(tester.takeException(), isNull);
      final grid = tester.widget<GridView>(find.byType(GridView).first);
      final delegate = grid.gridDelegate as SliverGridDelegateWithMaxCrossAxisExtent;
      expect(delegate.maxCrossAxisExtent, 156);
      expect(delegate.mainAxisExtent, 156);

      await tester.tap(find.text('Primer Récord Personal'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Cerrar'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AlertDialog), findsNothing);
      await _unmount(tester);
    });

    testWidgets('keeps badge tiles compact (<= 160px) on 1440x900 desktop', (tester) async {
      final badges = List.generate(
        6,
        (i) => Badge(
          id: i + 1,
          code: 'B$i',
          name: 'Insignia $i',
          description: 'Desc $i',
          category: 'STRENGTH',
          unlocked: i.isEven,
        ),
      );
      await _pumpViewport(
        tester,
        const BadgesScreen(),
        logicalSize: const Size(1440, 900),
        overrides: [
          badgesProvider.overrideWith((ref) async => badges),
        ],
      );
      final tileBox = tester.getSize(find.byType(Pressable).first);
      expect(tileBox.width, lessThanOrEqualTo(160.0));
      expect(tileBox.height, closeTo(156.0, 2.0));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('7. ChallengesScreen: ORGANIZATION/CUSTOM, corporate metrics, leaderboard & create modal', () {
    testWidgets('renders club/department badges, CUSTOM type, corporate metrics, leaderboard modal & create POST',
        (tester) async {
      final adapter = _RecordingAdapter((req) {
        if (req.path.endsWith('/leaderboard') && req.method == 'GET') {
          return _jsonResponse([
            {
              'position': 1,
              'userId': 1,
              'username': 'ana',
              'displayName': 'Ana Steps',
              'currentValue': 12500.0,
            },
          ]);
        }
        if (req.path.endsWith('/gamification/challenges') && req.method == 'POST') {
          return _jsonResponse({
            'id': 99,
            'title': 'Reto Abril',
            'description': 'Completa 12 entrenos',
            'type': 'MONTHLY',
            'scope': 'FRIENDS',
            'targetMetric': 'total_workouts',
            'participantCount': 1,
            'joined': true,
            'myProgress': 0,
          }, 201);
        }
        return _jsonResponse([]);
      });
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))..httpClientAdapter = adapter;

      final challenges = [
        Challenge(
          id: 10,
          title: 'Reto Pasos Corporativo',
          description: 'Suma 50.000 pasos con tu equipo esta quincena.',
          type: 'CUSTOM',
          scope: 'ORGANIZATION',
          targetMetric: 'total_steps',
          participantCount: 18,
          joined: true,
          myProgress: 12500,
          organizationId: 5,
          organizationName: 'Acme Corp',
          teamMode: 'DEPARTMENT',
          targetValue: 50000,
          rewardXp: 200,
        ),
        Challenge(
          id: 11,
          title: 'Bienestar Diario',
          description: 'Registra tu check-in de bienestar 7 días.',
          type: 'CUSTOM',
          scope: 'ORGANIZATION',
          targetMetric: 'wellness_checkins',
          participantCount: 12,
          joined: true,
          myProgress: 5,
          organizationId: 5,
          organizationName: 'Acme Corp',
          targetValue: 7,
          rewardXp: 150,
        ),
        Challenge(
          id: 12,
          title: 'Asistencia al Club',
          description: 'Haz 4 check-ins QR en el gimnasio.',
          type: 'CUSTOM',
          scope: 'ORGANIZATION',
          targetMetric: 'club_checkins',
          participantCount: 9,
          joined: true,
          myProgress: 3,
          organizationId: 5,
          organizationName: 'Acme Corp',
          targetValue: 4,
          rewardXp: 120,
        ),
      ];

      await _pumpViewport(
        tester,
        const ChallengesScreen(),
        logicalSize: const Size(390, 844),
        overrides: [
          dioProvider.overrideWithValue(dio),
          currentUserIdProvider.overrideWithValue(1),
          challengesProvider.overrideWith((ref) async => challenges),
          allExercisesProvider.overrideWith((ref) async => [
                Exercise(id: 1, name: 'Press Banca', muscleGroup: 'CHEST', category: 'COMPOUND'),
              ]),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Personalizado'), findsWidgets);
      expect(find.text('Mensual'), findsNothing);
      expect(find.text('Acme Corp'), findsWidgets);
      expect(find.text('Departamentos'), findsOneWidget);
      expect(find.text('+200 XP'), findsOneWidget);
      expect(find.textContaining('Pasos totales'), findsOneWidget);
      expect(find.textContaining('12500 pasos'), findsOneWidget);
      expect(find.textContaining('Check-ins bienestar'), findsOneWidget);
      expect(find.textContaining('5 check-ins'), findsOneWidget);

      // Scroll down to verify club_checkins metric as well.
      await tester.drag(find.byType(ListView).first, const Offset(0, -400));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Asistencias al club'), findsOneWidget);
      expect(find.textContaining('3 asistencias'), findsOneWidget);

      // Tap Wellness challenge card to open individual leaderboard modal.
      await tester.tap(find.text('Bienestar Diario'));
      await tester.pumpAndSettle();
      expect(find.text('Clasificación'), findsOneWidget);
      expect(find.text('Ana Steps (Tú)'), findsOneWidget);
      expect(
        adapter.requests.any((r) => r.method == 'GET' && r.path == '/gamification/challenges/11/leaderboard'),
        isTrue,
      );
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      // Open Create Challenge FAB and submit a new friends challenge.
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), 'Reto Abril');
      await tester.enterText(find.byType(TextFormField).at(1), 'Completa 12 entrenos');
      await tester.tap(find.widgetWithText(GradientButton, 'Crear desafío'));
      await tester.pumpAndSettle();

      expect(
        adapter.requests.any((r) => r.method == 'POST' && r.path == '/gamification/challenges'),
        isTrue,
      );

      await _unmount(tester);
    });
  });

  group('8. LeagueScreen: honors backend s.zone over index & updated XP guide', () {
    testWidgets('omits ZONA DE DESCENSO when Deload Shield keeps bottom athlete SAFE and updates XP guide',
        (tester) async {
      final protectedTable = LeagueTable.fromJson({
        'league': 'GOLD',
        'weekEndsAt': DateTime.now().add(const Duration(days: 2)).toIso8601String(),
        'promoteCount': 1,
        'demoteCount': 1,
        'standings': [
          {'position': 1, 'userId': 1, 'username': 'u1', 'weekXp': 900, 'level': 8, 'zone': 'PROMOTE', 'me': false},
          {'position': 2, 'userId': 2, 'username': 'u2', 'weekXp': 400, 'level': 6, 'zone': 'SAFE', 'me': false},
          // Bottom player protected by Deload Shield -> backend marks SAFE despite demoteCount=1!
          {'position': 3, 'userId': 3, 'username': 'u3', 'weekXp': 50, 'level': 5, 'zone': 'SAFE', 'me': true},
        ],
      });

      await _pumpViewport(
        tester,
        const LeagueScreen(),
        logicalSize: const Size(390, 844),
        overrides: [
          leagueProvider.overrideWith((ref) async => protectedTable),
        ],
      );

      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('ZONA DE ASCENSO'), findsOneWidget);
      expect(find.text('ZONA SEGURA'), findsOneWidget);
      expect(find.text('ZONA DE DESCENSO'), findsNothing);

      // Scroll further to check updated XP guide items.
      await tester.drag(find.byType(ListView).first, const Offset(0, -700));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Serie verificada Spotter IA'), findsOneWidget);
      expect(find.text('+15 XP'), findsOneWidget);
      expect(find.text('Boss Fight semanal'), findsOneWidget);
      expect(find.text('+250 XP'), findsOneWidget);
      expect(find.text('Hábitos de bienestar'), findsOneWidget);
      expect(find.text('hasta +60 XP/día'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('places ZONA DE DESCENSO before first DEMOTE athlete when multiple 0-XP players demote',
        (tester) async {
      final multiDemote = LeagueTable.fromJson({
        'league': 'GOLD',
        'weekEndsAt': DateTime.now().add(const Duration(days: 2)).toIso8601String(),
        'promoteCount': 1,
        'demoteCount': 1,
        'standings': [
          {'position': 1, 'userId': 1, 'username': 'u1', 'weekXp': 800, 'level': 7, 'zone': 'PROMOTE', 'me': true},
          {'position': 2, 'userId': 2, 'username': 'u2', 'weekXp': 0, 'level': 4, 'zone': 'DEMOTE', 'me': false},
          {'position': 3, 'userId': 3, 'username': 'u3', 'weekXp': 0, 'level': 3, 'zone': 'DEMOTE', 'me': false},
        ],
      });

      await _pumpViewport(
        tester,
        const LeagueScreen(),
        logicalSize: const Size(390, 844),
        overrides: [
          leagueProvider.overrideWith((ref) async => multiDemote),
        ],
      );

      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('ZONA DE DESCENSO'), findsOneWidget);
      expect(find.text('ZONA SEGURA'), findsNothing);
      final demoteLabelY = tester.getTopLeft(find.text('ZONA DE DESCENSO')).dy;
      final u2Y = tester.getTopLeft(find.text('u2')).dy;
      expect(demoteLabelY, lessThan(u2Y));
      await _unmount(tester);
    });
  });

  group('9. PostCard: ACHIEVEMENT styling & feed image maxHeight 520', () {
    testWidgets('styles ACHIEVEMENT posts with LOGRO badge and constrains images to maxHeight 520', (tester) async {
      final post = Post(
        id: 1,
        authorId: 5,
        authorUsername: 'ana',
        authorDisplayName: 'Ana Strong',
        postType: 'ACHIEVEMENT',
        content: 'Mi Carta CarviGym · OVR 89 (TITÁN DE FUERZA)',
        imageUrl: '/uploads/pr_photo.jpg',
        visibility: 'PUBLIC',
        likesCount: 12,
        commentsCount: 3,
        createdAt: DateTime.now().toIso8601String(),
      );

      await _pumpViewport(
        tester,
        Scaffold(body: SingleChildScrollView(child: PostCard(post: post))),
        logicalSize: const Size(1440, 900),
      );

      expect(find.text('LOGRO'), findsOneWidget);
      expect(find.textContaining('OVR 89'), findsOneWidget);

      final imageBoxes = tester.widgetList<ConstrainedBox>(find.byType(ConstrainedBox));
      expect(
        imageBoxes.any((b) => b.constraints.maxHeight == 520.0),
        isTrue,
        reason: 'Feed images must be constrained to maxHeight: 520',
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('10. CoachScreen: desktop bubble cap & inline delete error inside history sheet', () {
    testWidgets('caps bubbles <= 620px on 1440px desktop and shows delete error inline inside bottom sheet',
        (tester) async {
      await _pumpViewport(
        tester,
        const CoachScreen(),
        logicalSize: const Size(1440, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          coachStatusProvider.overrideWith(
            (ref) async => const CoachStatus(configured: true, provider: 'api.groq.com', model: 'gpt'),
          ),
          coachRepositoryProvider.overrideWithValue(_FailingDeleteCoachRepo()),
        ],
      );

      // Bubble max width capped <= 620 on 1440px desktop.
      final bubbleContainer = find.ancestor(
        of: find.textContaining('Aquí tienes un plan muy detallado', findRichText: true),
        matching: find.byType(Container),
      ).first;
      expect(tester.getSize(bubbleContainer).width, lessThanOrEqualTo(620.0));

      // Trigger delete failure inside history bottom sheet -> error appears inline in the sheet.
      await tester.tap(find.byTooltip('Conversaciones guardadas'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Borrar').first);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
        of: find.byKey(const Key('obsidian_confirm_dialog_card')),
        matching: find.text('Borrar'),
      ));
      await tester.pumpAndSettle();

      expect(find.text('No se pudo conectar con el servidor'), findsWidgets);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('11. WelcomeScreen: 5 flagship v2.0 pillar slides at 360x640 @ 1.25x', () {
    testWidgets('walks through all 5 flagship slides without overflow', (tester) async {
      await _pumpViewport(
        tester,
        const WelcomeScreen(replay: true),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
      );

      expect(find.textContaining('Spotter IA'), findsOneWidget);
      expect(tester.takeException(), isNull);

      for (final expected in ['Clubs & Empresas B2B', 'Bienestar', 'Boss Fight', 'Carta 3D']) {
        await tester.tap(find.text('Siguiente'));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.textContaining(expected), findsWidgets);
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Entendido'), findsOneWidget);
      await _unmount(tester);
    });
  });

  group('12. SetupScreen: 1440x900 44x44 day circles, club invite code & provider invalidations', () {
    testWidgets('keeps day circles 44x44 on 1440x900, accepts optional club code & invalidates recovery + wellness',
        (tester) async {
      final userRepo = _FakeUserRepo();
      final orgRepo = _FakeOrgRepo();
      var recoveryLoads = 0;
      var wellnessLoads = 0;
      var myOrgsLoads = 0;

      final router = GoRouter(
        initialLocation: '/setup',
        routes: [
          GoRoute(path: '/setup', builder: (_, __) => const SetupScreen()),
          GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('DashboardHome'))),
        ],
      );

      await _pumpRouterViewport(
        tester,
        router,
        logicalSize: const Size(1440, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          userRepositoryProvider.overrideWithValue(userRepo),
          organizationRepositoryProvider.overrideWithValue(orgRepo),
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(id: 1, username: 'ana', createdAt: ''),
          ),
          recoveryProvider.overrideWith((ref) async {
            recoveryLoads++;
            return const Recovery(overall: 80, muscles: []);
          }),
          wellnessOverviewProvider.overrideWith((ref) async {
            wellnessLoads++;
            return WellnessOverview.fromJson(const {});
          }),
          myOrganizationsProvider.overrideWith((ref) async {
            myOrgsLoads++;
            return const [];
          }),
        ],
      );

      final container = ProviderScope.containerOf(tester.element(find.byType(SetupScreen)));
      await container.read(recoveryProvider.future);
      await container.read(wellnessOverviewProvider.future);
      await container.read(myOrganizationsProvider.future);

      // Step 0 -> pick goal
      await tester.tap(find.text('Ganar fuerza'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Continuar'));
      await tester.pump(const Duration(milliseconds: 500));

      // Step 1 -> pick level
      await tester.tap(find.text('Intermedio'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Continuar'));
      await tester.pump(const Duration(milliseconds: 500));

      // Step 2 -> verify ResponsiveContainer(560), 44x44 day circles, and club invite code field!
      final rc = tester.widget<ResponsiveContainer>(find.byType(ResponsiveContainer).first);
      expect(rc.maxWidth, 560);

      final day5Circle = find.ancestor(of: find.text('5'), matching: find.byType(SizedBox)).first;
      expect(tester.getSize(day5Circle), const Size(44, 44));
      expect(find.text('¿Tienes código de Club o Empresa?'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'TITAN-2026');
      final beforeRec = recoveryLoads;
      final beforeWell = wellnessLoads;
      final beforeOrgs = myOrgsLoads;

      await tester.tap(find.text('¡Empezar a entrenar!'));
      await tester.pumpAndSettle();

      await container.read(recoveryProvider.future);
      await container.read(wellnessOverviewProvider.future);
      await container.read(myOrganizationsProvider.future);

      expect(orgRepo.joinedCode, 'TITAN-2026');
      expect(recoveryLoads, greaterThan(beforeRec));
      expect(wellnessLoads, greaterThan(beforeWell));
      expect(myOrgsLoads, greaterThan(beforeOrgs));
      expect(find.text('DashboardHome'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('13. RegisterScreen: 72-char password & username regex validation', () {
    testWidgets('enforces maxLength 72 on password fields and validates username pattern in Spanish', (tester) async {
      await _pumpViewport(
        tester,
        const RegisterScreen(),
        logicalSize: const Size(390, 844),
      );

      final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
      // Fields order: displayName (0), username (1), email (2), password (3), confirm (4)
      expect(fields[3].maxLength, 72);
      expect(fields[4].maxLength, 72);

      // Invalid username containing spaces & symbols triggers clear Spanish pattern error.
      await tester.enterText(find.byType(TextFormField).at(0), 'Ana');
      await tester.enterText(find.byType(TextFormField).at(1), 'ana invalid!');
      await tester.enterText(find.byType(TextFormField).at(2), 'ana@example.com');
      // Programmatically inject >72-char password via controller to verify validator guard too.
      final passField = tester.widget<TextFormField>(find.byType(TextFormField).at(3));
      final confirmField = tester.widget<TextFormField>(find.byType(TextFormField).at(4));
      final over72 = 'a' * 75;
      passField.controller!.text = over72;
      confirmField.controller!.text = over72;

      await tester.ensureVisible(find.text('Crear cuenta'));
      await tester.tap(find.text('Crear cuenta'));
      await tester.pump();

      expect(
        find.text('El usuario solo puede contener letras, números, punto, guion y guion bajo'),
        findsOneWidget,
      );
      expect(find.text('Máximo 72 caracteres'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('14. Adversarial Break Tests (360px @ 1.25x, Edge Cases & Real Bugs)', () {
    testWidgets('BREAK-1: ConversationsScreen at 360x640 @ 1.25x with COACH pill, long timeago & 3-digit unread',
        (tester) async {
      const org = OrganizationSummary(
        id: 5,
        name: 'Iron Club',
        slug: 'iron-club',
        orgType: 'GYM',
        inviteCode: 'IRON',
      );
      await _pumpViewport(
        tester,
        const ConversationsScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          activeOrganizationProvider.overrideWithValue(org),
          myCoachingPlanProvider(5).overrideWith(
            (ref) async => const MyCoachingPlan(organizationId: 5, coachUserId: 7, coachName: 'Coach Elena'),
          ),
          organizationDetailProvider(5).overrideWith(
            (ref) async => const OrganizationDetail(
              organization: org,
              occupancyPercent: 40,
              checkInsToday: 12,
              upcomingClasses: [],
              announcements: [],
              leaderboard: [],
            ),
          ),
          conversationsProvider.overrideWith((ref) async => [
                Conversation(
                  userId: 7,
                  username: 'elena_coach',
                  displayName: 'Elena Rodríguez Entrenadora',
                  lastMessage: 'Recuerda subir la carga en sentadilla esta semana.',
                  lastMessageAt: DateTime.now().subtract(const Duration(minutes: 55)).toIso8601String(),
                  unreadCount: 105,
                ),
              ]),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('COACH'), findsOneWidget);
      expect(find.text('99+'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('BREAK-2: LeagueScreen at 360x640 @ 1.25x with EMERALD league & high level XP has zero overflow',
        (tester) async {
      final table = LeagueTable.fromJson({
        'league': 'EMERALD',
        'weekEndsAt': DateTime.now().add(const Duration(days: 2, hours: 14)).toIso8601String(),
        'promoteCount': 2,
        'demoteCount': 2,
        'standings': [
          {'position': 1, 'userId': 1, 'username': 'u1', 'displayName': 'Atleta Uno', 'weekXp': 1450, 'level': 15, 'zone': 'PROMOTE', 'me': true},
          {'position': 10, 'userId': 2, 'username': 'u2', 'displayName': 'Atleta Diez', 'weekXp': 0, 'level': 4, 'zone': 'demote', 'me': false},
        ],
      });
      await _pumpViewport(
        tester,
        const LeagueScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          leagueProvider.overrideWith((ref) async => table),
          progressProvider.overrideWith((ref) async => Progress.fromJson({
                'level': {'level': 15, 'totalXp': 14200, 'levelXp': 1450, 'levelXpNeeded': 1600},
                'weekXp': 1450,
                'league': 'EMERALD',
                'leaguePosition': 1,
                'leagueSize': 10,
              })),
        ],
      );

      expect(tester.takeException(), isNull);
      // Scroll through _Ladder (horizontally to Esmeralda!), _LevelCard, _StandingRow and _XpGuide at 360x640 @ 1.25x.
      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView).at(1), const Offset(-260, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BREAK-3: RankingScreen Clasificación tab at 360x640 @ 1.25x has zero ChoiceChip/row overflow',
        (tester) async {
      final entries = [
        LeaderboardEntry(position: 1, userId: 1, username: 'ana', displayName: 'Ana Campeona', currentRank: 'ELITE', rankPoints: 5800, best1RM: 150),
        LeaderboardEntry(position: 2, userId: 2, username: 'luis', displayName: 'Luis Segundo', currentRank: 'DIAMOND', rankPoints: 4400, best1RM: 130),
        LeaderboardEntry(position: 3, userId: 3, username: 'eva', displayName: 'Eva Tercera', currentRank: 'PLATINUM_2', rankPoints: 2600, best1RM: 115),
        LeaderboardEntry(position: 10, userId: 10, username: 'carlos', displayName: 'Carlos Nombre Muy Largo', currentRank: 'GOLD_2', rankPoints: 1450, best1RM: 95),
      ];
      await _pumpViewport(
        tester,
        const RankingScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
          myRanksProvider.overrideWith((ref) async => const []),
          leaderboardProvider.overrideWith((ref, muscle) async => entries),
          currentBossProvider.overrideWith((ref) async => _sampleBoss()),
        ],
      );

      await tester.tap(find.text('Clasificación'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BREAK-4: ChallengesScreen long org pill at 360x640 @ 1.25x & FAB sits above mobile bottom bar',
        (tester) async {
      final challenges = [
        Challenge(
          id: 10,
          title: 'Reto Corporativo de Primavera',
          description: 'Acumula pasos con tu equipo.',
          type: 'CUSTOM',
          scope: 'ORGANIZATION',
          targetMetric: 'total_steps',
          participantCount: 24,
          joined: true,
          myProgress: 18500,
          organizationId: 5,
          organizationName: 'Centro Deportivo Alto Rendimiento Barcelona Norte',
          teamMode: 'DEPARTMENT',
          targetValue: 50000,
          rewardXp: 300,
        ),
      ];
      await _pumpViewport(
        tester,
        const ChallengesScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          challengesProvider.overrideWith((ref) async => challenges),
        ],
      );

      expect(tester.takeException(), isNull);
      // Verify FAB is lifted above HomeScreen's ~74px floating bottom bar on mobile (<960px).
      final fabBottom = tester.getBottomRight(find.byType(FloatingActionButton)).dy;
      expect(fabBottom, lessThanOrEqualTo(640 - 80));
      await _unmount(tester);
    });

    testWidgets('BREAK-5: ChatScreen reconnect recovers from initial network error and clears ErrorState',
        (tester) async {
      late _FakeWebSocketService fakeWs;
      var failFirst = true;
      final repo = _FlakyChatRepo(() {
        if (failFirst) {
          failFirst = false;
          throw DioException(requestOptions: RequestOptions(path: '/chat/messages/2'));
        }
        return [
          ChatMessage(
            id: 20,
            senderId: 2,
            senderUsername: 'luis',
            receiverId: 1,
            content: '¡Conexión recuperada!',
            createdAt: DateTime.now().toIso8601String(),
          ),
        ];
      });

      await _pumpViewport(
        tester,
        const ChatScreen(otherUserId: 2),
        logicalSize: const Size(390, 844),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(myId: 1)),
          chatRepositoryProvider.overrideWithValue(repo),
          webSocketServiceProvider.overrideWith((ref) => fakeWs = _FakeWebSocketService(ref)),
          userProfileProvider(2).overrideWith(
            (ref) async => UserProfile(id: 2, username: 'luis', displayName: 'Luis', createdAt: ''),
          ),
          conversationsProvider.overrideWith((ref) async => const []),
        ],
      );

      expect(find.byType(ErrorState), findsOneWidget);
      fakeWs.emitReconnect();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ErrorState), findsNothing);
      expect(find.text('¡Conexión recuperada!'), findsOneWidget);
      await _unmount(tester);
    });

    test('BREAK-6: AthleteRatings ignores default balanceScore=100 when setsLast7Days == 0 even if totalWorkouts > 0',
        () {
      final staleBio = AthleteRatings.compute(
        user: UserProfile(id: 1, username: 'ana', createdAt: '', totalWorkouts: 5),
        ranks: [
          UserRank(muscleGroup: 'CHEST', currentRank: 'BRONZE_2', rankPoints: 150, best1RM: 60, totalVolume: 2000),
        ],
        prs: const [],
        recovery: Recovery.fromJson({
          'overall': 100,
          'muscles': const [],
          'biomechanics': {'setsLast7Days': 0, 'balanceScore': 100},
        }),
      );
      final noBio = AthleteRatings.compute(
        user: UserProfile(id: 1, username: 'ana', createdAt: '', totalWorkouts: 5),
        ranks: [
          UserRank(muscleGroup: 'CHEST', currentRank: 'BRONZE_2', rankPoints: 150, best1RM: 60, totalVolume: 2000),
        ],
        prs: const [],
      );
      expect(staleBio.symmetry, equals(noBio.symmetry));
    });

    testWidgets('BREAK-7: WelcomeScreen(replay: false) has no English Readiness leak and no overflow on last slide @ 360x640 1.25x',
        (tester) async {
      await _pumpViewport(
        tester,
        const WelcomeScreen(replay: false),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
      );
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('Siguiente'));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.textContaining('Readiness'), findsNothing);
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Ya tengo cuenta · Iniciar sesión'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BREAK-8: RegisterScreen rejects whitespace-only 6-space password matching backend @NotBlank',
        (tester) async {
      await _pumpViewport(
        tester,
        const RegisterScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
      );
      await tester.enterText(find.byType(TextFormField).at(0), 'Ana');
      await tester.enterText(find.byType(TextFormField).at(1), 'ana_ok');
      await tester.enterText(find.byType(TextFormField).at(2), 'ana@example.com');
      await tester.enterText(find.byType(TextFormField).at(3), '      ');
      await tester.enterText(find.byType(TextFormField).at(4), '      ');
      await tester.ensureVisible(find.text('Crear cuenta'));
      await tester.tap(find.text('Crear cuenta'));
      await tester.pump();

      expect(find.text('La contraseña es obligatoria'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BREAK-9: ChatScreen does not drop/wipe STOMP message arriving while initial history is loading',
        (tester) async {
      late _FakeWebSocketService fakeWs;
      final historyCompleter = Completer<List<ChatMessage>>();
      final repo = _SlowInitChatRepo(historyCompleter.future);

      await _pumpViewport(
        tester,
        const ChatScreen(otherUserId: 2),
        logicalSize: const Size(390, 844),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo(myId: 1)),
          chatRepositoryProvider.overrideWithValue(repo),
          webSocketServiceProvider.overrideWith((ref) => fakeWs = _FakeWebSocketService(ref)),
          userProfileProvider(2).overrideWith(
            (ref) async => UserProfile(id: 2, username: 'luis', displayName: 'Luis', createdAt: ''),
          ),
          conversationsProvider.overrideWith((ref) async => const []),
        ],
      );

      // STOMP message arrives while initial getMessages() is still in flight.
      fakeWs.emitFrame('/user/queue/messages', {
        'id': 50,
        'senderId': 2,
        'senderUsername': 'luis',
        'receiverId': 1,
        'content': 'Mensaje en vivo durante carga inicial',
        'isRead': false,
        'createdAt': DateTime.now().toIso8601String(),
      });
      await tester.pump();

      // Now older history resolves without id 50.
      historyCompleter.complete([
        ChatMessage(
          id: 10,
          senderId: 2,
          senderUsername: 'luis',
          receiverId: 1,
          content: 'Mensaje antiguo',
          createdAt: DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Mensaje antiguo'), findsOneWidget);
      expect(find.text('Mensaje en vivo durante carga inicial'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('BREAK-10: ConversationsScreen shows COACH pill for coaches across all user clubs (not only activeOrg)',
        (tester) async {
      const org1 = OrganizationSummary(id: 5, name: 'Club Uno', slug: 'club-1', orgType: 'GYM', inviteCode: 'C1');
      const org2 = OrganizationSummary(id: 6, name: 'Club Dos', slug: 'club-2', orgType: 'GYM', inviteCode: 'C2');
      await _pumpViewport(
        tester,
        const ConversationsScreen(),
        logicalSize: const Size(390, 844),
        overrides: [
          activeOrganizationProvider.overrideWithValue(org1),
          myOrganizationsProvider.overrideWith((ref) async => const [org1, org2]),
          myCoachingPlanProvider(5).overrideWith((ref) async => const MyCoachingPlan(organizationId: 5)),
          myCoachingPlanProvider(6).overrideWith(
            (ref) async => const MyCoachingPlan(organizationId: 6, coachUserId: 77, coachName: 'Coach Marcos'),
          ),
          organizationDetailProvider(5).overrideWith(
            (ref) async => const OrganizationDetail(
              organization: org1, occupancyPercent: 10, checkInsToday: 2,
              upcomingClasses: [], announcements: [], leaderboard: [],
            ),
          ),
          organizationDetailProvider(6).overrideWith(
            (ref) async => const OrganizationDetail(
              organization: org2, occupancyPercent: 10, checkInsToday: 2,
              upcomingClasses: [], announcements: [], leaderboard: [],
            ),
          ),
          conversationsProvider.overrideWith((ref) async => [
                Conversation(
                  userId: 77,
                  username: 'marcos',
                  displayName: 'Marcos Coach',
                  lastMessage: 'Buena sesión ayer',
                ),
              ]),
        ],
      );

      expect(find.text('COACH'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('BREAK-11: CoachScreen _RoutineSheet shows error inline inside open sheet instead of hidden SnackBar',
        (tester) async {
      await _pumpViewport(
        tester,
        const CoachScreen(),
        logicalSize: const Size(390, 844),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          coachStatusProvider.overrideWith(
            (ref) async => const CoachStatus(configured: true, provider: 'api.groq.com', model: 'gpt'),
          ),
          coachRepositoryProvider.overrideWithValue(_FailingRoutineCoachRepo()),
        ],
      );

      await tester.tap(find.byTooltip('Crear rutina con IA'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Torso en 45 min');
      await tester.tap(find.widgetWithText(GradientButton, 'Crear rutina'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Sin conexión con el servidor'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await _unmount(tester);
    });

    testWidgets('BREAK-12: ChallengesScreen department leaderboard switcher, max_weight creation & 400 inline error',
        (tester) async {
      var rejectPost = true;
      Map<String, dynamic>? postedBody;
      final adapter = _RecordingAdapter((req) {
        if (req.path.endsWith('/leaderboard') && req.method == 'GET') {
          return _jsonResponse([
            {'position': 1, 'userId': 1, 'username': 'ana', 'displayName': 'Ana', 'currentValue': 18500.0},
          ]);
        }
        if (req.path.endsWith('/gamification/challenges') && req.method == 'POST') {
          if (rejectPost) {
            rejectPost = false;
            return _jsonResponse({'error': 'Título duplicado'}, 400);
          }
          postedBody = Map<String, dynamic>.from(req.data as Map);
          return _jsonResponse({
            'id': 101,
            'title': postedBody!['title'],
            'description': postedBody!['description'],
            'type': postedBody!['type'],
            'scope': 'FRIENDS',
            'targetMetric': postedBody!['targetMetric'],
            'participantCount': 1,
            'joined': true,
            'myProgress': 0,
          }, 201);
        }
        return _jsonResponse([]);
      });
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api'))..httpClientAdapter = adapter;
      final orgRepo = _FakeDeptOrgRepo();

      final deptChallenge = Challenge(
        id: 10,
        title: 'Reto Departamentos Pasos',
        description: 'Compite por departamentos.',
        type: 'CUSTOM',
        scope: 'ORGANIZATION',
        targetMetric: 'total_steps',
        participantCount: 20,
        joined: true,
        myProgress: 18500,
        organizationId: 5,
        organizationName: 'Acme Corp',
        teamMode: 'DEPARTMENT',
        targetValue: 50000,
        rewardXp: 200,
      );

      await _pumpViewport(
        tester,
        const ChallengesScreen(),
        logicalSize: const Size(390, 844),
        overrides: [
          dioProvider.overrideWithValue(dio),
          currentUserIdProvider.overrideWithValue(1),
          organizationRepositoryProvider.overrideWithValue(orgRepo),
          challengesProvider.overrideWith((ref) async => [deptChallenge]),
          allExercisesProvider.overrideWith((ref) async => [
                Exercise(id: 42, name: 'Press Banca', muscleGroup: 'CHEST', category: 'COMPOUND'),
              ]),
        ],
      );

      // 1) Open department leaderboard modal, verify department standings & switch to Individual.
      await tester.tap(find.text('Reto Departamentos Pasos'));
      await tester.pumpAndSettle();
      expect(find.text('Ingeniería'), findsOneWidget);
      expect(find.text('42000 pasos'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Individual'));
      await tester.pumpAndSettle();
      expect(find.text('Ana (Tú)'), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      // 2) Open Create Challenge modal, pick max_weight, verify missing-exercise guard, 400 error & valid POST.
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), 'PR Banca');
      await tester.enterText(find.byType(TextFormField).at(1), 'Mejor 1RM en banca');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Peso máximo'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(GradientButton, 'Crear desafío'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Selecciona un ejercicio objetivo'), findsOneWidget);

      // Select exercise from dropdown.
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Press Banca').last);
      await tester.pumpAndSettle();

      // First POST returns 400 -> inline error inside sheet (sheet stays open).
      await tester.tap(find.widgetWithText(GradientButton, 'Crear desafío'));
      await tester.pumpAndSettle();
      expect(find.text('Título duplicado'), findsOneWidget);

      // Second POST succeeds -> sends targetExerciseId: 42 and closes sheet.
      await tester.tap(find.widgetWithText(GradientButton, 'Crear desafío'));
      await tester.pumpAndSettle();
      expect(postedBody?['targetMetric'], 'max_weight');
      expect(postedBody?['targetExerciseId'], 42);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BREAK-13: SetupScreen at 360x640 @ 1.25x handles invalid club code & allows clearing to finish',
        (tester) async {
      final userRepo = _FakeUserRepo();
      final orgRepo = _RejectingOnceOrgRepo();
      final router = GoRouter(
        initialLocation: '/setup',
        routes: [
          GoRoute(path: '/setup', builder: (_, __) => const SetupScreen()),
          GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('HomeReached'))),
        ],
      );

      await _pumpRouterViewport(
        tester,
        router,
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          userRepositoryProvider.overrideWithValue(userRepo),
          organizationRepositoryProvider.overrideWithValue(orgRepo),
          myProfileProvider.overrideWith((ref) async => UserProfile(id: 1, username: 'ana', createdAt: '')),
          recoveryProvider.overrideWith((ref) async => const Recovery(overall: 80, muscles: [])),
          wellnessOverviewProvider.overrideWith((ref) async => WellnessOverview.fromJson(const {})),
          myOrganizationsProvider.overrideWith((ref) async => const []),
        ],
      );

      await tester.tap(find.text('Ganar fuerza'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Continuar'));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Intermedio'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Continuar'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);

      // Enter invalid club code -> stays on step 2 with error SnackBar.
      await tester.enterText(find.byType(TextField), 'INVALID-CODE');
      await tester.tap(find.text('¡Empezar a entrenar!'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('el código no es válido'), findsOneWidget);
      expect(find.text('HomeReached'), findsNothing);

      // Clear code and submit again -> navigates cleanly to Home.
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.text('¡Empezar a entrenar!'));
      await tester.pumpAndSettle();
      expect(find.text('HomeReached'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BREAK-14: AthleteCardScreen vertical drag on 3D card scrolls ListView at 360x640 @ 1.25x',
        (tester) async {
      await _pumpViewport(
        tester,
        const AthleteCardScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(
              id: 1,
              username: 'ana',
              displayName: 'Ana Strong',
              createdAt: '',
              totalWorkouts: 30,
              fitnessGoal: 'STRENGTH',
            ),
          ),
          myRanksProvider.overrideWith((ref) async => const []),
          personalRecordsProvider.overrideWith((ref) async => const []),
        ],
      );

      final beforeShareY = tester.getTopLeft(find.byType(GradientButton)).dy;
      await tester.drag(find.text('ANA STRONG'), const Offset(0, -240));
      await tester.pump(const Duration(milliseconds: 300));
      final afterShareY = tester.getTopLeft(find.byType(GradientButton)).dy;
      expect(afterShareY, lessThan(beforeShareY - 40));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BREAK-15: ProfileScreen & PostCard at 360x640 @ 1.25x handle unknown goal & own ACHIEVEMENT post without overflow',
        (tester) async {
      await _pumpViewport(
        tester,
        const ProfileScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(
              id: 1,
              username: 'ana',
              displayName: 'Ana Perfil Largo',
              createdAt: '',
              totalWorkouts: 120,
              followersCount: 999,
              followingCount: 450,
              fitnessGoal: 'UNKNOWN_FUTURE_GOAL',
              experienceLevel: 'UNKNOWN_LEVEL',
              weeklyGoal: 4,
            ),
          ),
          myRanksProvider.overrideWith((ref) async => const []),
          personalRecordsProvider.overrideWith((ref) async => const []),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.text('4 días/semana'), findsOneWidget);
      await _unmount(tester);

      final ownPost = Post(
        id: 7,
        authorId: 1,
        authorUsername: 'ana',
        authorDisplayName: 'Ana Nombre Super Largo Atleta',
        postType: 'ACHIEVEMENT',
        content: 'Mi Carta CarviGym · OVR 92',
        imageUrl: '/uploads/card.jpg',
        visibility: 'PUBLIC',
        likesCount: 5,
        commentsCount: 2,
        createdAt: DateTime.now().subtract(const Duration(minutes: 55)).toIso8601String(),
      );
      await _pumpViewport(
        tester,
        Scaffold(body: SingleChildScrollView(child: PostCard(post: ownPost))),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [currentUserIdProvider.overrideWithValue(1)],
      );
      expect(find.text('LOGRO'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BREAK-16: LeagueScreen honors interleaved DEMOTE / Deload-Shield SAFE / DEMOTE rows accurately',
        (tester) async {
      final interleaved = LeagueTable.fromJson({
        'league': 'GOLD',
        'weekEndsAt': DateTime.now().add(const Duration(days: 2)).toIso8601String(),
        'promoteCount': 1,
        'demoteCount': 2,
        'standings': [
          {'position': 1, 'userId': 1, 'username': 'u1', 'weekXp': 900, 'level': 8, 'zone': 'PROMOTE', 'me': false},
          {'position': 2, 'userId': 2, 'username': 'u2', 'weekXp': 0, 'level': 6, 'zone': 'DEMOTE', 'me': false},
          {'position': 3, 'userId': 3, 'username': 'u3_shield', 'weekXp': 0, 'level': 5, 'zone': 'SAFE', 'me': true},
          {'position': 4, 'userId': 4, 'username': 'u4', 'weekXp': 0, 'level': 4, 'zone': 'DEMOTE', 'me': false},
        ],
      });
      await _pumpViewport(
        tester,
        const LeagueScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [leagueProvider.overrideWith((ref) async => interleaved)],
      );

      await tester.drag(find.byType(ListView).first, const Offset(0, -520));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('u3_shield (tú)'), findsOneWidget);
      expect(find.text('ZONA SEGURA'), findsOneWidget);
      expect(find.text('ZONA DE DESCENSO'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });
}

class _FakeDeptOrgRepo extends OrganizationRepository {
  _FakeDeptOrgRepo() : super(Dio());

  @override
  Future<List<DepartmentChallengeStanding>> getChallengeDepartmentLeaderboard(int orgId, int challengeId) async =>
      const [
        DepartmentChallengeStanding(
          position: 1,
          department: 'Ingeniería',
          participants: 12,
          totalScore: 42000,
          averageScorePerParticipant: 3500,
        ),
      ];
}

class _RejectingOnceOrgRepo extends OrganizationRepository {
  _RejectingOnceOrgRepo() : super(Dio());

  @override
  Future<OrganizationSummary> joinByCode(String inviteCode, {String? department}) async {
    throw DioException(
      requestOptions: RequestOptions(path: '/organizations/join'),
      response: Response(
        requestOptions: RequestOptions(path: '/organizations/join'),
        statusCode: 404,
        data: {'error': 'Código de club o empresa no encontrado'},
      ),
    );
  }
}

class _SlowInitChatRepo extends ChatRepository {
  final Future<List<ChatMessage>> historyFuture;
  _SlowInitChatRepo(this.historyFuture) : super(Dio());

  @override
  Future<List<ChatMessage>> getMessages(int otherUserId, {int page = 0, int size = 50}) => historyFuture;

  @override
  Future<void> markAsRead(int otherUserId) async {}
}

class _FailingRoutineCoachRepo extends _FailingDeleteCoachRepo {
  @override
  Future<Routine> generateRoutine(String goal) async =>
      throw DioException(
        requestOptions: RequestOptions(path: '/coach/routine'),
        type: DioExceptionType.connectionError,
      );
}

class _FlakyChatRepo extends ChatRepository {
  final List<ChatMessage> Function() loader;
  _FlakyChatRepo(this.loader) : super(Dio());

  @override
  Future<List<ChatMessage>> getMessages(int otherUserId, {int page = 0, int size = 50}) async => loader();

  @override
  Future<void> markAsRead(int otherUserId) async {}
}
