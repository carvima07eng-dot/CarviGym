import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide Badge;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';

import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/anatomy3d/anatomy3d.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/models/social.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/models/wellness.dart';
import 'package:carvigym/models/wrapped.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/boss_provider.dart';
import 'package:carvigym/providers/gamification_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/progress_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/social_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/user_provider.dart';
import 'package:carvigym/providers/wellness_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/repositories/ranking_repository.dart';
import 'package:carvigym/repositories/social_repository.dart';
import 'package:carvigym/repositories/user_repository.dart';
import 'package:carvigym/screens/auth/login_screen.dart';
import 'package:carvigym/screens/auth/register_screen.dart';
import 'package:carvigym/screens/boss/boss_fight_screen.dart';
import 'package:carvigym/screens/gamification/badges_screen.dart';
import 'package:carvigym/screens/onboarding/setup_screen.dart';
import 'package:carvigym/screens/profile/athlete_card_screen.dart';
import 'package:carvigym/screens/profile/edit_profile_screen.dart';
import 'package:carvigym/screens/profile/profile_screen.dart';
import 'package:carvigym/screens/profile/user_profile_screen.dart';
import 'package:carvigym/screens/progress/league_screen.dart';
import 'package:carvigym/screens/ranking/ranking_screen.dart';
import 'package:carvigym/screens/social/compare_screen.dart';
import 'package:carvigym/screens/wrapped/wrapped_screen.dart';
import 'package:carvigym/services/report_exporter.dart';
import 'package:carvigym/services/safe_storage.dart';
import 'package:carvigym/services/screen_security_service.dart';
import 'package:carvigym/services/websocket_service.dart';
import 'package:carvigym/widgets/symmetry_radar.dart';
import 'package:carvigym/widgets/ui/ui.dart';

import 'support/async_wait.dart';

// ---------------------------------------------------------------------------
// Test Helpers & Fakes

class _InMemoryStorage extends FlutterSecureStorage {
  final Map<String, String> data;
  _InMemoryStorage([Map<String, String>? initial])
      : data = Map<String, String>.from(initial ?? const {});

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
      data[key];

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
      data.remove(key);
    } else {
      data[key] = value;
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
  }) async =>
      data.remove(key);

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      data.clear();
}

class _StubAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  _StubAdapter(this.handler);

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

ResponseBody _jsonBody(Object data, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );

ResponseBody _htmlBody([String html = '<html><body>WiFi Captive Portal</body></html>']) =>
    ResponseBody.fromString(
      html,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=utf-8'],
      },
    );

class _TrackingScreenSecurityService extends ScreenSecurityService {
  final List<bool> calls = [];

  _TrackingScreenSecurityService() : super(isSupportedOverride: true);

  @override
  Future<bool> setScreenSecure(bool enabled) async {
    calls.add(enabled);
    return true;
  }
}

class _FakeAuthRepo extends AuthRepository {
  int logoutAllCalls = 0;
  int changePasswordCalls = 0;
  String? lastCurrentPassword;
  String? lastNewPassword;
  Object? changePasswordError;
  Completer<AuthResponse>? registerCompleter;
  int registerCalls = 0;

  _FakeAuthRepo(SafeStorage storage) : super(Dio(), storage);

  @override
  Future<AuthResponse> register(RegisterRequest request) async {
    registerCalls++;
    if (registerCompleter != null) {
      return registerCompleter!.future;
    }
    return AuthResponse(
      accessToken: 'acc',
      refreshToken: 'ref',
      userId: 1,
      username: request.username,
    );
  }

  @override
  Future<void> logoutAll() async {
    logoutAllCalls++;
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    changePasswordCalls++;
    lastCurrentPassword = currentPassword;
    lastNewPassword = newPassword;
    if (changePasswordError != null) throw changePasswordError!;
  }
}

class _FakeUserRepo extends UserRepository {
  Map<String, dynamic>? lastUpdate;
  int updateCalls = 0;
  Completer<UserProfile>? holdUpdate;
  int exportCalls = 0;
  Completer<Map<String, dynamic>>? holdExport;
  Map<String, dynamic> exportPayload = {
    'exportedAt': '2026-12-05T12:00:00Z',
    'profile': {'username': 'ana', 'email': 'ana@example.com'},
  };
  int deleteCalls = 0;
  String? deletedWithPassword;
  Object? deleteError;

  _FakeUserRepo() : super(Dio());

  @override
  Future<UserProfile> updateProfile(Map<String, dynamic> data) async {
    updateCalls++;
    lastUpdate = Map<String, dynamic>.from(data);
    if (holdUpdate != null) return holdUpdate!.future;
    return _sampleUser(
      profileVisibility: data['profileVisibility']?.toString() ?? 'PUBLIC',
      allowDmsFrom: data['allowDmsFrom']?.toString() ?? 'EVERYONE',
    );
  }

  @override
  Future<Map<String, dynamic>> exportMyData() async {
    exportCalls++;
    if (holdExport != null) return holdExport!.future;
    return exportPayload;
  }

  @override
  Future<void> deleteMyAccount(String password) async {
    deleteCalls++;
    deletedWithPassword = password;
    if (deleteError != null) throw deleteError!;
  }
}

class _FakeSocialRepo extends SocialRepository {
  String? lastPostType;
  String? lastPostContent;
  int createPostCalls = 0;

  _FakeSocialRepo() : super(Dio());

  @override
  Future<Post> createPost({
    required String content,
    dynamic image,
    int? referenceId,
    String postType = 'GENERAL',
    String visibility = 'PUBLIC',
  }) async {
    createPostCalls++;
    lastPostType = postType;
    lastPostContent = content;
    return Post(
      id: 99,
      authorId: 1,
      authorUsername: 'ana',
      content: content,
      postType: postType,
      visibility: visibility,
      createdAt: DateTime.now().toIso8601String(),
    );
  }
}

class _FakeRankingRepo extends RankingRepository {
  final List<UserRank> opponentRanks;
  _FakeRankingRepo(this.opponentRanks) : super(Dio());

  @override
  Future<List<UserRank>> compareRanks(int userId) async => opponentRanks;
}

class _FakeWsService extends WebSocketService {
  final Map<String, List<TopicMessageCallback>> _subs = {};

  _FakeWsService(super.ref) : super(isTestEnv: true);

  @override
  VoidCallback subscribe(
    String destination,
    TopicMessageCallback callback, {
    Map<String, String>? headers,
  }) {
    _subs.putIfAbsent(destination, () => []).add(callback);
    return () => _subs[destination]?.remove(callback);
  }

  void emit(String destination, Map<String, dynamic> payload) {
    final frame = StompFrame(
      command: 'MESSAGE',
      headers: {'destination': destination},
      body: jsonEncode(payload),
    );
    for (final cb in List<TopicMessageCallback>.from(_subs[destination] ?? const [])) {
      cb(frame);
    }
  }
}

UserProfile _sampleUser({
  String profileVisibility = 'PUBLIC',
  String allowDmsFrom = 'EVERYONE',
  String avatarMorphology = 'ATHLETIC',
}) =>
    UserProfile(
      id: 1,
      username: 'ana_pro',
      displayName: 'Ana Campeona',
      bio: 'Entrenando fuerte cada día',
      createdAt: '2026-01-01',
      totalWorkouts: 48,
      followersCount: 120,
      followingCount: 64,
      fitnessGoal: 'STRENGTH',
      experienceLevel: 'ADVANCED',
      weeklyGoal: 5,
      profileVisibility: profileVisibility,
      allowDmsFrom: allowDmsFrom,
      avatarMorphology: avatarMorphology,
    );

BossFight _sampleBoss({String? weekEndsAt}) => BossFight(
      id: 7,
      weekStart: '2026-11-30',
      weekEndsAt: weekEndsAt ??
          DateTime.now().add(const Duration(days: 2, hours: 6)).toIso8601String(),
      name: 'Coloso de Titanio',
      title: 'Guardián del Hierro',
      theme: 'FIRE',
      maxHp: 50000,
      currentHp: 32000,
      hpPercent: 64.0,
      defeated: false,
      rewardXp: 500,
      totalContributors: 14,
      myDamage: 4800,
      leaderboard: const [
        BossContributor(
          userId: 1,
          username: 'ana_pro',
          displayName: 'Ana Campeona',
          totalDamage: 4800,
          hits: 4,
          criticalHits: 1,
          sharePercent: 40,
          me: true,
        ),
        BossContributor(
          userId: 42,
          username: 'carlos',
          displayName: 'Carlos Titan',
          totalDamage: 3200,
          hits: 3,
          criticalHits: 0,
          sharePercent: 27,
          me: false,
        ),
      ],
      recentHits: const [
        BossHit(
          id: 1,
          bossId: 7,
          bossName: 'Coloso de Titanio',
          bossCurrentHp: 32000,
          bossMaxHp: 50000,
          bossDefeated: false,
          justDefeated: false,
          userId: 1,
          username: 'ana_pro',
          damage: 1400,
          critical: false,
          verifiedBonus: true,
          readinessBuff: true,
          headline: 'Ana golpeó con +10% Readiness',
        ),
      ],
    );

Wrapped _sampleWrapped() => const Wrapped(
      year: 2026,
      month: 11,
      monthLabel: 'noviembre 2026',
      workouts: 18,
      activeDays: 16,
      minutes: 960,
      sets: 240,
      reps: 2100,
      volume: 42500,
      previousWorkouts: 14,
      previousVolume: 38000,
      volumeChangePct: 12,
      topExercise: 'Press Banca',
      topExerciseSets: 40,
      topExerciseVolume: 12000,
      topMuscles: [
        WrappedMuscle('BACK', 65),
        WrappedMuscle('CHEST', 58),
      ],
      records: [
        WrappedRecord(1, 'Press Banca', 110, 100),
      ],
      favoriteDay: 'MONDAY',
      favoriteTime: 'MORNING',
      longestWorkoutMinutes: 75,
      longestStreak: 12,
      xpEarned: 3200,
      level: 11,
      volumePercentile: 92,
      archetype: 'Bestia de fuerza',
      archetypeDescription: 'Dominas las cargas pesadas con técnica impecable.',
    );

Future<void> _pumpViewport(
  WidgetTester tester,
  Widget child, {
  List<Override> overrides = const [],
  Size logicalSize = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = true,
  bool settle = true,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = logicalSize;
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
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpRouterViewport(
  WidgetTester tester,
  GoRouter router, {
  List<Override> overrides = const [],
  Size logicalSize = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = true,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = logicalSize;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(
        theme: AppTheme.darkTheme,
        routerConfig: router,
        builder: (context, widget) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: widget!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  tearDown(() {
    ReportExporter.pngExporterOverride = null;
    ReportExporter.reportSaverOverride = null;
  });

  // =========================================================================
  // 1. Auth, GDPR & Provider Security Layer
  // =========================================================================
  group('1. Data & Security Layer: UserProfile, Captive-Portal Guard, Auth & Providers', () {
    test('UserProfile.fromJson parses privacy & morphology fields with safe defaults', () {
      final defaults = UserProfile.fromJson({'id': 1, 'username': 'u1', 'createdAt': ''});
      expect(defaults.profileVisibility, 'PUBLIC');
      expect(defaults.allowDmsFrom, 'EVERYONE');
      expect(defaults.avatarMorphology, 'ATHLETIC');

      final custom = UserProfile.fromJson({
        'id': 2,
        'username': 'u2',
        'createdAt': '',
        'profileVisibility': 'FRIENDS_ONLY',
        'allowDmsFrom': 'NONE',
        'avatarMorphology': 'POWER',
      });
      expect(custom.profileVisibility, 'FRIENDS_ONLY');
      expect(custom.allowDmsFrom, 'NONE');
      expect(custom.avatarMorphology, 'POWER');
    });

    test('AuthRepository & UserRepository reject captive-portal HTML and wire GDPR/Security endpoints', () async {
      final storage = SafeStorage(_InMemoryStorage());
      final adapter = _StubAdapter((req) async {
        if (req.path == '/auth/login') return _htmlBody();
        if (req.path == '/users/me' && req.method == 'GET') return _htmlBody();
        if (req.path == '/users/me/export' && req.method == 'GET') {
          return _jsonBody({'user': 'ana', 'workouts': 12});
        }
        if (req.path == '/users/me' && req.method == 'DELETE') {
          return _jsonBody(const {}, status: 204);
        }
        if (req.path == '/auth/logout-all') return _jsonBody(const {}, status: 204);
        if (req.path == '/auth/change-password') return _jsonBody(const {}, status: 204);
        return _jsonBody(const {});
      });
      final dio = Dio()..httpClientAdapter = adapter;
      final authRepo = AuthRepository(dio, storage);
      final userRepo = UserRepository(dio);

      await expectLater(
        authRepo.login(LoginRequest(usernameOrEmail: 'ana', password: 'secret123')),
        throwsA(isA<DioException>().having(
          (e) => e.message,
          'message',
          captivePortalErrorMessage,
        )),
      );
      await expectLater(
        userRepo.getMyProfile(),
        throwsA(isA<DioException>().having(
          (e) => e.message,
          'message',
          captivePortalErrorMessage,
        )),
      );

      final exported = await userRepo.exportMyData();
      expect(exported['user'], 'ana');

      await userRepo.deleteMyAccount('secret123');
      expect(adapter.requests.last.method, 'DELETE');
      expect(adapter.requests.last.path, '/users/me');
      expect(adapter.requests.last.data, {'password': 'secret123'});

      await authRepo.logoutAll();
      expect(adapter.requests.last.path, '/auth/logout-all');

      await authRepo.changePassword(
        currentPassword: 'oldPassword1',
        newPassword: 'newPassword2',
      );
      expect(adapter.requests.last.path, '/auth/change-password');
      expect(adapter.requests.last.data, {
        'currentPassword': 'oldPassword1',
        'newPassword': 'newPassword2',
      });
    });

    test('AuthNotifier._checkAuth clears orphaned refresh_token when access_token or user_id is corrupt', () async {
      final raw = _InMemoryStorage({
        'refresh_token': 'orphaned-refresh-jwt',
        'user_id': 'not-a-number',
      });
      final safe = SafeStorage(raw);
      final repo = AuthRepository(Dio(), safe);
      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        authRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(container.dispose);

      container.read(authStateProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(container.read(currentUserIdProvider), isNull);
      expect(raw.data.containsKey('refresh_token'), isFalse);
      expect(raw.data.containsKey('user_id'), isFalse);
    });

    test('User-scoped providers fail fast with UnauthenticatedException when uid == null (no Completer hang)', () async {
      final raw = _InMemoryStorage();
      final safe = SafeStorage(raw);
      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        currentUserIdProvider.overrideWithValue(null),
      ]);
      addTearDown(container.dispose);

      await expectLater(
        container.read(myProfileProvider.future).timeout(const Duration(seconds: 1)),
        throwsA(isA<UnauthenticatedException>()),
      );
      await expectLater(
        container.read(userProfileProvider(2).future).timeout(const Duration(seconds: 1)),
        throwsA(isA<UnauthenticatedException>()),
      );
      await expectLater(
        container.read(currentBossProvider.future).timeout(const Duration(seconds: 1)),
        throwsA(isA<UnauthenticatedException>()),
      );
      await expectLater(
        container.read(streakProvider.future).timeout(const Duration(seconds: 1)),
        throwsA(isA<UnauthenticatedException>()),
      );
      await expectLater(
        container.read(weeklySummaryProvider.future).timeout(const Duration(seconds: 1)),
        throwsA(isA<UnauthenticatedException>()),
      );
      await expectLater(
        container.read(progressProvider.future).timeout(const Duration(seconds: 1)),
        throwsA(isA<UnauthenticatedException>()),
      );
      await expectLater(
        container.read(leagueProvider.future).timeout(const Duration(seconds: 1)),
        throwsA(isA<UnauthenticatedException>()),
      );
    });
  });

  // =========================================================================
  // 2. ProfileScreen Bento Grid + Security & GDPR Control Center
  // =========================================================================
  group('2. ProfileScreen: Bento Grid & Security/GDPR Control Center', () {
    List<Override> profileOverrides({
      required _FakeAuthRepo authRepo,
      required _FakeUserRepo userRepo,
      required SafeStorage storage,
      required _TrackingScreenSecurityService security,
      UserProfile? user,
    }) =>
        [
          secureStorageProvider.overrideWithValue(storage),
          screenSecurityServiceProvider.overrideWithValue(security),
          authRepositoryProvider.overrideWithValue(authRepo),
          userRepositoryProvider.overrideWithValue(userRepo),
          currentUserIdProvider.overrideWithValue(1),
          myProfileProvider.overrideWith((ref) async => user ?? _sampleUser()),
          myRanksProvider.overrideWith((ref) async => [
                UserRank(
                  muscleGroup: 'CHEST',
                  currentRank: 'GOLD_2',
                  rankPoints: 1500,
                  best1RM: 110,
                  totalVolume: 15000,
                ),
              ]),
          personalRecordsProvider.overrideWith((ref) async => const <PersonalRecord>[]),
          progressProvider.overrideWith((ref) async => const Progress(
                level: LevelInfo(level: 7, totalXp: 3200, levelXp: 200, levelXpNeeded: 600),
                weekXp: 400,
                league: 'GOLD',
                leaguePosition: 2,
                leagueSize: 10,
              )),
          streakProvider.overrideWith(
            (ref) async => Streak(currentStreak: 5, longestStreak: 14, multiplier: 1.3),
          ),
          badgesProvider.overrideWith((ref) async => const <Badge>[]),
          leagueProvider.overrideWith((ref) async => const LeagueTable(
                league: 'GOLD',
                promoteCount: 2,
                demoteCount: 1,
                standings: [],
              )),
          recoveryProvider.overrideWith((ref) async => const Recovery(overall: 85, muscles: [])),
          myOrganizationsProvider.overrideWith((ref) async => const <OrganizationSummary>[]),
          activeOrganizationProvider.overrideWithValue(null),
        ];

    testWidgets('renders Bento grid + Security & GDPR section at 360x640 @ 1.25x & 1440x900 with zero overflow',
        (tester) async {
      final storage = SafeStorage(_InMemoryStorage({'access_token': 'a', 'user_id': '1'}));
      final authRepo = _FakeAuthRepo(storage);
      final userRepo = _FakeUserRepo();
      final security = _TrackingScreenSecurityService();

      // Mobile 360x640 @ 1.25x
      await _pumpViewport(
        tester,
        const ProfileScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: profileOverrides(
          authRepo: authRepo,
          userRepo: userRepo,
          storage: storage,
          security: security,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('profile_experiences_bento_grid')), findsOneWidget);

      // Verify MEJOR RACHA micro-font lifted to >= 11px
      await tester.scrollUntilVisible(
        find.text('MEJOR RACHA'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final streakLabel = tester.widget<Text>(find.text('MEJOR RACHA'));
      expect(streakLabel.style!.fontSize, greaterThanOrEqualTo(11.0));

      // Scroll to Security & GDPR Control Center
      await tester.scrollUntilVisible(
        find.byKey(const Key('profile_security_gdpr_group')),
        260,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('SEGURIDAD Y PRIVACIDAD (RGPD)'), findsOneWidget);
      expect(find.text('Cambiar contraseña'), findsOneWidget);
      expect(find.text('Cerrar sesión en todos los dispositivos'), findsOneWidget);
      expect(find.text('Exportar mis datos RGPD (JSON)'), findsOneWidget);
      expect(find.text('Eliminar mi cuenta permanentemente'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _unmount(tester);

      // Desktop 1440x900
      await _pumpViewport(
        tester,
        const ProfileScreen(),
        logicalSize: const Size(1440, 900),
        textScale: 1.0,
        overrides: profileOverrides(
          authRepo: authRepo,
          userRepo: userRepo,
          storage: storage,
          security: security,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('profile_experiences_bento_grid')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('profile_security_gdpr_group')),
        260,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('profile_security_gdpr_group')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _unmount(tester);
    });

    testWidgets('executes Change Password, Logout All, Privacy, FLAG_SECURE, GDPR Export & Delete Account flows',
        (tester) async {
      final storage = SafeStorage(_InMemoryStorage({'access_token': 'tok', 'user_id': '1'}));
      final authRepo = _FakeAuthRepo(storage);
      final userRepo = _FakeUserRepo();
      final security = _TrackingScreenSecurityService();

      String? savedJsonFilename;
      String? savedJsonContent;
      ReportExporter.reportSaverOverride = ({
        required String filename,
        required String content,
        required bool openInBrowser,
      }) async {
        savedJsonFilename = filename;
        savedJsonContent = content;
        return ExportSaveResult(savedPath: 'C:/Downloads/$filename');
      };

      await _pumpViewport(
        tester,
        const ProfileScreen(),
        logicalSize: const Size(1280, 900),
        overrides: profileOverrides(
          authRepo: authRepo,
          userRepo: userRepo,
          storage: storage,
          security: security,
        ),
      );

      final scroll = find.byType(Scrollable).first;

      Future<void> bringIntoView(Finder target, {double delta = 240}) async {
        await tester.scrollUntilVisible(target, delta, scrollable: scroll);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
      }

      // 1. Toggle FLAG_SECURE screen privacy switch
      await bringIntoView(find.byKey(const Key('profile_flag_secure_switch')));
      await tester.tap(find.byKey(const Key('profile_flag_secure_switch')));
      await tester.pumpAndSettle();
      expect(security.calls, contains(true));

      // 2. Privacy settings sheet -> update profileVisibility + allowDmsFrom
      await bringIntoView(find.byKey(const Key('profile_privacy_settings_row')));
      await tester.tap(find.byKey(const Key('profile_privacy_settings_row')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Solo amigos'));
      await tester.pump();
      await tester.tap(find.text('Nadie'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('privacy_save_button')));
      await tester.pumpAndSettle();
      expect(userRepo.lastUpdate?['profileVisibility'], 'FRIENDS_ONLY');
      expect(userRepo.lastUpdate?['allowDmsFrom'], 'NONE');

      // 3. Export GDPR JSON
      await bringIntoView(find.byKey(const Key('profile_gdpr_export_row')));
      await tester.tap(find.byKey(const Key('profile_gdpr_export_row')));
      await tester.pumpAndSettle();
      expect(userRepo.exportCalls, 1);
      expect(savedJsonFilename, endsWith('.json'));
      expect(savedJsonContent, contains('"username": "ana"'));

      // 4. Change Password sheet -> validates & submits
      await bringIntoView(
        find.byKey(const Key('profile_change_password_row')),
        delta: -240,
      );
      await tester.tap(find.byKey(const Key('profile_change_password_row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('change_pwd_current_field')), 'OldPass123');
      await tester.enterText(find.byKey(const Key('change_pwd_new_field')), 'NewPass456');
      await tester.enterText(find.byKey(const Key('change_pwd_confirm_field')), 'NewPass456');
      await tester.tap(find.byKey(const Key('change_pwd_submit_button')));
      await tester.pumpAndSettle();
      expect(authRepo.changePasswordCalls, 1);
      expect(authRepo.lastCurrentPassword, 'OldPass123');
      expect(authRepo.lastNewPassword, 'NewPass456');

      // 5. Logout All Devices confirm dialog
      await bringIntoView(find.byKey(const Key('profile_logout_all_row')));
      await tester.tap(find.byKey(const Key('profile_logout_all_row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('obsidian_confirm_dialog_card')), findsOneWidget);
      await tester.tap(find.text('Cerrar todas'));
      await tester.pumpAndSettle();
      expect(authRepo.logoutAllCalls, 1);

      // 6. Delete Account sheet with password confirmation
      await bringIntoView(find.byKey(const Key('profile_delete_account_row')));
      await tester.tap(find.byKey(const Key('profile_delete_account_row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('delete_account_password_field')), 'NewPass456');
      await tester.tap(find.byKey(const Key('delete_account_confirm_button')));
      await tester.pumpAndSettle();
      expect(userRepo.deleteCalls, 1);
      expect(userRepo.deletedWithPassword, 'NewPass456');
      expect(tester.takeException(), isNull);

      await _unmount(tester);
    });
  });

  // =========================================================================
  // 3. Auth & Onboarding Security, Validation & Double-Tap / PopScope Guards
  // =========================================================================
  group('3. LoginScreen, RegisterScreen & SetupScreen Security & Guards', () {
    testWidgets('LoginScreen enables FLAG_SECURE while mounted, releases on dispose & uses glass card on mobile',
        (tester) async {
      final security = _TrackingScreenSecurityService();

      await _pumpViewport(
        tester,
        const LoginScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          screenSecurityServiceProvider.overrideWithValue(security),
        ],
      );

      expect(security.calls, [true]);
      expect(find.byKey(const Key('login_mobile_glass_card')), findsOneWidget);
      final glassCard = tester.widget<AppCard>(find.byKey(const Key('login_mobile_glass_card')));
      expect(glassCard.variant, AppCardVariant.glass);
      expect(tester.takeException(), isNull);

      await _unmount(tester);
      expect(security.calls, [true, false]);
    });

    testWidgets('RegisterScreen enforces Wave 8A password policy, FLAG_SECURE & safe unmount',
        (tester) async {
      final storage = SafeStorage(_InMemoryStorage());
      final authRepo = _FakeAuthRepo(storage)..registerCompleter = Completer<AuthResponse>();
      final security = _TrackingScreenSecurityService();

      await _pumpViewport(
        tester,
        const RegisterScreen(),
        logicalSize: const Size(390, 844),
        overrides: [
          screenSecurityServiceProvider.overrideWithValue(security),
          authRepositoryProvider.overrideWithValue(authRepo),
        ],
      );
      expect(security.calls, [true]);

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Ana Test');
      await tester.enterText(fields.at(1), 'ana_wave9');
      await tester.enterText(fields.at(2), 'ana@example.com');

      // Case 1: >72 chars -> 'Máximo 72 caracteres'
      final passCtrl = tester.widget<TextFormField>(fields.at(3)).controller!;
      final confirmCtrl = tester.widget<TextFormField>(fields.at(4)).controller!;
      passCtrl.text = 'a' * 75;
      confirmCtrl.text = 'a' * 75;
      await tester.ensureVisible(find.text('Crear cuenta'));
      await tester.tap(find.text('Crear cuenta'));
      await tester.pump();
      expect(find.text('Máximo 72 caracteres'), findsOneWidget);

      // Case 2: '123456' (< 8 chars) -> 'Mínimo 8 caracteres'
      await tester.enterText(fields.at(3), '123456');
      await tester.enterText(fields.at(4), '123456');
      await tester.tap(find.text('Crear cuenta'));
      await tester.pump();
      expect(find.text('Mínimo 8 caracteres'), findsOneWidget);

      // Case 3: 'abcdefgh' (8 chars, no digit) -> letter+digit error
      await tester.enterText(fields.at(3), 'abcdefgh');
      await tester.enterText(fields.at(4), 'abcdefgh');
      await tester.tap(find.text('Crear cuenta'));
      await tester.pump();
      expect(find.text('Debe incluir al menos una letra y un número'), findsOneWidget);

      // Case 4: 'secret123' -> valid! Unmount mid-flight without StateError
      await tester.enterText(fields.at(3), 'secret123');
      await tester.enterText(fields.at(4), 'secret123');
      await tester.tap(find.text('Crear cuenta'));
      await tester.pump();
      expect(authRepo.registerCalls, 1);

      await _unmount(tester);
      expect(security.calls, [true, false]);

      // Complete pending registration AFTER unmount — must not throw!
      authRepo.registerCompleter!.complete(
        AuthResponse(accessToken: 'a', refreshToken: 'r', userId: 1, username: 'ana_wave9'),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('SetupScreen blocks duplicate submit via _saving guard & steps back on PopScope',
        (tester) async {
      final userRepo = _FakeUserRepo()..holdUpdate = Completer<UserProfile>();

      await _pumpViewport(
        tester,
        const SetupScreen(),
        logicalSize: const Size(390, 844),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          userRepositoryProvider.overrideWithValue(userRepo),
          myProfileProvider.overrideWith((ref) async => _sampleUser()),
          recoveryProvider.overrideWith((ref) async => const Recovery(overall: 80, muscles: [])),
          wellnessOverviewProvider.overrideWith((ref) async => WellnessOverview.fromJson(const {})),
        ],
      );

      // Step 0 -> Step 1 -> Step 2
      await tester.tap(find.text('Ganar fuerza'));
      await tester.pump();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      expect(find.text('2/3'), findsOneWidget);

      await tester.tap(find.text('Intermedio'));
      await tester.pump();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      expect(find.text('3/3'), findsOneWidget);

      // Simulate system Back via Navigator.maybePop -> PopScope steps back 3/3 -> 2/3!
      final nav = Navigator.of(tester.element(find.byType(SetupScreen)));
      await nav.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('2/3'), findsOneWidget);

      // Advance back to Step 2 and tap submit twice rapidly -> only 1 API call!
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      expect(find.text('3/3'), findsOneWidget);

      await tester.tap(find.text('¡Empezar a entrenar!'));
      await tester.pump();
      await tester.tap(find.byType(GradientButton), warnIfMissed: false);
      await tester.pump();
      expect(userRepo.updateCalls, 1);

      userRepo.holdUpdate!.complete(_sampleUser());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  // =========================================================================
  // 4. 3x HD PNG Share Cards: AthleteCardScreen & WrappedScreen
  // =========================================================================
  group('4. 3x HD PNG Share Cards: AthleteCardScreen & WrappedScreen', () {
    testWidgets('AthleteCardScreen captures 3x HD PNG via RepaintBoundary & ReportExporter.exportPngBytes',
        (tester) async {
      Uint8List? exportedBytes;
      String? exportedFilename;
      ReportExporter.pngExporterOverride = (bytes, filename) async {
        exportedBytes = bytes;
        exportedFilename = filename;
        return 'C:/Downloads/$filename';
      };

      await _pumpViewport(
        tester,
        const AthleteCardScreen(),
        logicalSize: const Size(390, 844),
        overrides: [
          myProfileProvider.overrideWith((ref) async => _sampleUser()),
          myRanksProvider.overrideWith((ref) async => [
                UserRank(
                  muscleGroup: 'CHEST',
                  currentRank: 'PLATINUM_1',
                  rankPoints: 2300,
                  best1RM: 120,
                  totalVolume: 20000,
                ),
              ]),
          personalRecordsProvider.overrideWith((ref) async => const <PersonalRecord>[]),
          progressProvider.overrideWith((ref) async => const Progress(
                level: LevelInfo(level: 8, totalXp: 4000, levelXp: 100, levelXpNeeded: 500),
                weekXp: 400,
                league: 'GOLD',
                leaguePosition: 1,
                leagueSize: 8,
              )),
          streakProvider.overrideWith(
            (ref) async => Streak(currentStreak: 10, longestStreak: 20, multiplier: 1.5),
          ),
          recoveryProvider.overrideWith((ref) async => const Recovery(overall: 90, muscles: [])),
          activeOrganizationProvider.overrideWithValue(null),
        ],
      );

      expect(find.byType(GradientButton), findsOneWidget);
      final exportBtn = find.byKey(const Key('athlete_card_export_png_button'));
      await tester.scrollUntilVisible(exportBtn, 200, scrollable: find.byType(Scrollable).first);
      expect(exportBtn, findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(exportBtn);
        await tester.pump();
        await waitUntil(() => exportedFilename != null);
      });
      await tester.pumpAndSettle();

      expect(exportedFilename, 'carvigym_carta_ana_pro.png');
      expect(exportedBytes, isNotNull);
      expect(exportedBytes!.length, greaterThan(100));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('WrappedScreen locks story taps on _summary, shares ACHIEVEMENT, mirrors LOWER_BACK & exports HD PNG',
        (tester) async {
      final socialRepo = _FakeSocialRepo();
      Uint8List? exportedBytes;
      String? exportedFilename;
      ReportExporter.pngExporterOverride = (bytes, filename) async {
        exportedBytes = bytes;
        exportedFilename = filename;
        return 'C:/Downloads/$filename';
      };

      await _pumpViewport(
        tester,
        const WrappedScreen(year: 2026, month: 11),
        logicalSize: const Size(390, 844),
        overrides: [
          wrappedProvider.overrideWith((ref, _) async => _sampleWrapped()),
          socialRepositoryProvider.overrideWithValue(socialRepo),
        ],
      );

      // Advance through slides until we see the muscles 3D slide (check LOWER_BACK mirroring)
      var sawMirroredLowerBack = false;
      for (var i = 0; i < 9; i++) {
        await tester.tapAt(const Offset(330, 420));
        await tester.pumpAndSettle();
        final viewers = find.byType(AnatomyViewer3D).evaluate();
        if (viewers.isNotEmpty) {
          final viewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
          if (viewer.muscleColors.containsKey('BACK') &&
              viewer.muscleColors.containsKey('LOWER_BACK')) {
            sawMirroredLowerBack = true;
          }
        }
      }
      expect(sawMirroredLowerBack, isTrue);
      expect(find.byKey(const Key('wrapped_export_png_button')), findsOneWidget);

      // Tapping left 30% on _summary slide MUST NOT jump back to previous slide!
      await tester.tapAt(const Offset(30, 420));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wrapped_export_png_button')), findsOneWidget);

      // Sharing to feed passes postType: 'ACHIEVEMENT'
      await tester.tap(find.text('Compartir en el feed'));
      await tester.pumpAndSettle();
      expect(socialRepo.createPostCalls, 1);
      expect(socialRepo.lastPostType, 'ACHIEVEMENT');

      // Export 3x HD PNG
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('wrapped_export_png_button')));
        await tester.pump();
        await waitUntil(() => exportedFilename != null);
      });
      await tester.pumpAndSettle();
      expect(exportedFilename, 'carvigym_wrapped_2026_11.png');
      expect(exportedBytes, isNotNull);
      expect(exportedBytes!.length, greaterThan(100));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  // =========================================================================
  // 5. Ranking, League, Boss, Badges, Compare & EditProfile Polish
  // =========================================================================
  group('5. Ranking, League, Boss, Badges, Compare & EditProfile Polish', () {
    testWidgets('RankingScreen uses 2-col desktop layout at 1280x800 & intrinsic chip strip at 360x640 @ 1.35x',
        (tester) async {
      final ranks = [
        UserRank(muscleGroup: 'CHEST', currentRank: 'GOLD_2', rankPoints: 1500, best1RM: 110, totalVolume: 12000),
      ];
      final entries = [
        LeaderboardEntry(position: 1, userId: 1, username: 'ana', displayName: 'Ana Top', currentRank: 'ELITE', rankPoints: 5800, best1RM: 150),
      ];

      // Desktop 1280x800 -> 2-column layout
      await _pumpViewport(
        tester,
        const RankingScreen(),
        logicalSize: const Size(1280, 800),
        overrides: [
          myRanksProvider.overrideWith((ref) async => ranks),
          currentBossProvider.overrideWith((ref) async => _sampleBoss()),
          leaderboardProvider.overrideWith((ref, _) async => entries),
        ],
      );
      expect(find.byKey(const Key('ranking_desktop_two_col')), findsOneWidget);
      final viewerRect = tester.getRect(find.byType(AnatomyViewer3D));
      final listRect = tester.getRect(find.byKey(const Key('ranking_desktop_muscle_list')));
      expect(listRect.left, greaterThan(viewerRect.right - 10));
      expect(tester.takeException(), isNull);
      await _unmount(tester);

      // Mobile 360x640 @ 1.35x -> Clasificación intrinsic chip strip without overflow
      await _pumpViewport(
        tester,
        const RankingScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.35,
        overrides: [
          myRanksProvider.overrideWith((ref) async => ranks),
          currentBossProvider.overrideWith((ref) async => _sampleBoss()),
          leaderboardProvider.overrideWith((ref, _) async => entries),
        ],
      );
      await tester.tap(find.text('Clasificación'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ranking_muscle_chips_strip')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('LeagueScreen renders Deload Shield badge, updated XP copy & scales at 360x640 @ 1.5x',
        (tester) async {
      final table = LeagueTable.fromJson({
        'league': 'DIAMOND',
        'weekEndsAt': DateTime.now().add(const Duration(days: 1, hours: 5)).toIso8601String(),
        'promoteCount': 1,
        'demoteCount': 2,
        'standings': [
          {'position': 1, 'userId': 1, 'username': 'u1', 'weekXp': 950, 'level': 12, 'zone': 'PROMOTE', 'me': false},
          {'position': 2, 'userId': 2, 'username': 'u2', 'weekXp': 0, 'level': 6, 'zone': 'DEMOTE', 'me': false},
          {'position': 3, 'userId': 3, 'username': 'u3_shield', 'weekXp': 0, 'level': 8, 'zone': 'SAFE', 'me': true},
          {'position': 4, 'userId': 4, 'username': 'u4', 'weekXp': 0, 'level': 4, 'zone': 'DEMOTE', 'me': false},
        ],
      });

      await _pumpViewport(
        tester,
        const LeagueScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.5,
        overrides: [leagueProvider.overrideWith((ref) async => table)],
      );

      await tester.scrollUntilVisible(
        find.text('Escudo Deload'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Escudo Deload'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Racha: multiplica XP de entrenos y PRs'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Racha: multiplica XP de entrenos y PRs'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BossFightScreen blocks self-tap, shows countdown & +10% Readiness, and debounces regular WS hits',
        (tester) async {
      late _FakeWsService ws;
      var loads = 0;
      String? pushedRoute;
      final router = GoRouter(
        initialLocation: '/boss',
        routes: [
          GoRoute(path: '/boss', builder: (_, __) => const BossFightScreen()),
          GoRoute(
            path: '/user/:id',
            builder: (_, state) {
              pushedRoute = '/user/${state.pathParameters['id']}';
              return Scaffold(body: Text('User ${state.pathParameters['id']}'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await _pumpRouterViewport(
        tester,
        router,
        logicalSize: const Size(390, 844),
        overrides: [
          webSocketServiceProvider.overrideWith((ref) => ws = _FakeWsService(ref)),
          currentBossProvider.overrideWith((ref) async {
            loads++;
            return _sampleBoss();
          }),
          bossHistoryProvider.overrideWith((ref) async => const <BossFight>[]),
        ],
      );

      expect(find.textContaining('Termina en'), findsOneWidget);
      expect(find.text('+10% Readiness'), findsOneWidget);

      // Tapping own row ('Ana Campeona (Tú)') must NOT navigate to /user/1!
      await tester.scrollUntilVisible(
        find.text('Ana Campeona (Tú)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Ana Campeona (Tú)'));
      await tester.pumpAndSettle();
      expect(pushedRoute, isNull);

      // Regular non-defeat WS hits are debounced by 3s (2 hits in 1s -> 0 reloads before 3s, 1 reload after 3s)
      final beforeHits = loads;
      ws.emit('/topic/boss', {
        'id': 11,
        'bossId': 7,
        'bossName': 'Coloso',
        'bossCurrentHp': 31000,
        'bossMaxHp': 50000,
        'bossDefeated': false,
        'justDefeated': false,
        'userId': 42,
        'username': 'carlos',
        'damage': 1000,
        'critical': false,
        'verifiedBonus': false,
        'headline': 'Golpe 1',
      });
      await tester.pump(const Duration(seconds: 1));
      ws.emit('/topic/boss', {
        'id': 12,
        'bossId': 7,
        'bossName': 'Coloso',
        'bossCurrentHp': 30000,
        'bossMaxHp': 50000,
        'bossDefeated': false,
        'justDefeated': false,
        'userId': 42,
        'username': 'carlos',
        'damage': 1000,
        'critical': false,
        'verifiedBonus': false,
        'headline': 'Golpe 2',
      });
      await tester.pump(const Duration(seconds: 1));
      expect(loads, beforeHits);

      await tester.pump(const Duration(seconds: 3));
      expect(loads, beforeHits + 1);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BadgesScreen shows frozenByWellness badge, unlockedAt date & obsidian detail dialog',
        (tester) async {
      await _pumpViewport(
        tester,
        const BadgesScreen(),
        logicalSize: const Size(390, 844),
        overrides: [
          streakProvider.overrideWith(
            (ref) async => Streak(
              currentStreak: 9,
              longestStreak: 15,
              multiplier: 1.5,
              frozenByWellness: true,
            ),
          ),
          badgesProvider.overrideWith((ref) async => [
                Badge(
                  id: 1,
                  code: 'IRON_100',
                  name: 'Hierro 100',
                  description: 'Alcanza 100 kg en Press Banca.',
                  category: 'STRENGTH',
                  unlocked: true,
                  unlockedAt: '2026-11-15T10:30:00',
                ),
              ]),
        ],
      );

      expect(find.text('Racha protegida por Bienestar'), findsOneWidget);
      expect(find.textContaining('15 nov 2026'), findsOneWidget);

      await tester.tap(find.text('Hierro 100'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('obsidian_confirm_dialog_card')), findsOneWidget);
      expect(find.textContaining('¡Desbloqueada el 15 nov 2026!'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('CompareScreen wires SymmetryRadar compareRanks overlay & mirrors LOWER_BACK from BACK',
        (tester) async {
      final mine = [
        UserRank(muscleGroup: 'BACK', currentRank: 'GOLD_2', rankPoints: 1800, best1RM: 130, totalVolume: 20000),
      ];
      final theirs = [
        UserRank(muscleGroup: 'BACK', currentRank: 'SILVER_2', rankPoints: 900, best1RM: 95, totalVolume: 11000),
      ];

      await _pumpViewport(
        tester,
        const CompareScreen(userId: 2),
        logicalSize: const Size(1280, 900),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          myProfileProvider.overrideWith((ref) async => _sampleUser()),
          userProfileProvider(2).overrideWith(
            (ref) async => UserProfile(id: 2, username: 'rival', displayName: 'Rival Pro', createdAt: ''),
          ),
          myRanksProvider.overrideWith((ref) async => mine),
          rankingRepositoryProvider.overrideWithValue(_FakeRankingRepo(theirs)),
        ],
      );

      final radar = tester.widget<SymmetryRadar>(find.byType(SymmetryRadar));
      expect(radar.compareRanks, theirs);
      expect(radar.compareLabel, 'Rival Pro');

      final viewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
      expect(viewer.muscleColors['LOWER_BACK'], viewer.muscleColors['BACK']);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('EditProfileScreen uses AppSpinner & invalidates feed, league and leaderboard on save',
        (tester) async {
      final userRepo = _FakeUserRepo();
      var feedLoads = 0;
      var leagueLoads = 0;
      var lbLoads = 0;

      await _pumpViewport(
        tester,
        const EditProfileScreen(),
        logicalSize: const Size(1280, 800),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          userRepositoryProvider.overrideWithValue(userRepo),
          myProfileProvider.overrideWith((ref) async => _sampleUser()),
          feedProvider(0).overrideWith((ref) async {
            feedLoads++;
            return PagedResponse<Post>(
              content: const [],
              page: 0,
              size: 20,
              totalElements: 0,
              totalPages: 0,
              last: true,
            );
          }),
          leagueProvider.overrideWith((ref) async {
            leagueLoads++;
            return const LeagueTable(
              league: 'GOLD',
              promoteCount: 2,
              demoteCount: 1,
              standings: [],
            );
          }),
          leaderboardProvider('CHEST').overrideWith((ref) async {
            lbLoads++;
            return const <LeaderboardEntry>[];
          }),
        ],
      );

      final container = ProviderScope.containerOf(tester.element(find.byType(EditProfileScreen)));
      final subLb = container.listen(leaderboardProvider('CHEST'), (_, __) {});
      addTearDown(subLb.close);
      await container.read(feedProvider(0).future);
      await container.read(leagueProvider.future);
      await container.read(leaderboardProvider('CHEST').future);

      final f0 = feedLoads;
      final l0 = leagueLoads;
      final b0 = lbLoads;

      await tester.enterText(find.byType(TextFormField).first, 'Ana Wave9');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      await container.read(feedProvider(0).future);
      await container.read(leagueProvider.future);
      await container.read(leaderboardProvider('CHEST').future);

      expect(feedLoads, greaterThan(f0));
      expect(leagueLoads, greaterThan(l0));
      expect(lbLoads, greaterThan(b0));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  // =========================================================================
  // 6. Adversarial Security, Concurrency, Error Paths & High-Scale A11y
  // =========================================================================
  group('6. Adversarial Security, Concurrency, Error Paths & High-Scale A11y', () {
    test('Captive-portal 200 OK HTML is rejected on 204 endpoints (logoutAll, changePassword, deleteMyAccount)',
        () async {
      final storage = SafeStorage(_InMemoryStorage());
      final adapter = _StubAdapter((_) async => _htmlBody());
      final dio = Dio()..httpClientAdapter = adapter;
      final authRepo = AuthRepository(dio, storage);
      final userRepo = UserRepository(dio);

      final isCaptive = isA<DioException>().having(
        (e) => e.message,
        'message',
        captivePortalErrorMessage,
      );

      await expectLater(authRepo.logoutAll(), throwsA(isCaptive));
      await expectLater(
        authRepo.changePassword(currentPassword: 'old12345', newPassword: 'new12345'),
        throwsA(isCaptive),
      );
      await expectLater(userRepo.deleteMyAccount('old12345'), throwsA(isCaptive));
    });

    test('AuthRepository never retains stale access_token in memory across non-revoke clears or overrides',
        () async {
      final raw = _InMemoryStorage({
        'access_token': 'sensitive-jwt-1',
        'refresh_token': 'ref-1',
        'user_id': '1',
      });
      final safe = SafeStorage(raw);
      String? capturedAuthHeader;

      final repo = _RecordingRevokeAuthRepo(
        Dio(),
        safe,
        onRevokeTokens: ({refreshToken, accessToken, baseUrl}) async {
          capturedAuthHeader = accessToken;
        },
      );

      // Default clearLocalSession (used by _checkAuth / logoutAll / changePassword) must NOT stash accessToken.
      await repo.clearLocalSession();
      await repo.revokeRefreshToken('ref-1');
      expect(capturedAuthHeader, isNull);

      // Explicit capture for logout clears token after use.
      await safe.write(key: 'access_token', value: 'sensitive-jwt-2');
      await safe.write(key: 'refresh_token', value: 'ref-2');
      await repo.clearLocalSession(captureAccessForRevoke: true);
      await repo.revokeRefreshToken('ref-2');
      expect(capturedAuthHeader, 'sensitive-jwt-2');

      capturedAuthHeader = 'sentinel';
      await repo.revokeRefreshToken('ref-3');
      expect(capturedAuthHeader, isNull);
    });

    test('ScreenPrivacyModeNotifier rapid overlapping toggles never leak FLAG_SECURE ref-count guards',
        () async {
      final raw = _InMemoryStorage();
      final safe = SafeStorage(raw);
      final gate = Completer<void>();
      final security = _DelayedScreenSecurityService(gate);

      final container = ProviderContainer(overrides: [
        secureStorageProvider.overrideWithValue(safe),
        screenSecurityServiceProvider.overrideWithValue(security),
      ]);
      addTearDown(container.dispose);

      final notifier = container.read(screenPrivacyModeProvider.notifier);
      // Fire two overlapping enable calls while acquire() is still pending.
      final f1 = notifier.setEnabled(true);
      final f2 = notifier.setEnabled(true);
      gate.complete();
      await Future.wait([f1, f2]);

      expect(security.acquireCalls, 1);
      expect(security.isSecured, isTrue);

      await notifier.setEnabled(false);
      expect(security.isSecured, isFalse);
      expect(security.calls, [true, false]);
    });

    testWidgets('ProfileScreen GDPR mobile preview sheet at 360x640 @ 1.35x + export double-tap guard',
        (tester) async {
      final storage = SafeStorage(_InMemoryStorage({'access_token': 'a', 'user_id': '1'}));
      final authRepo = _FakeAuthRepo(storage);
      final userRepo = _FakeUserRepo()..holdExport = Completer<Map<String, dynamic>>();
      final security = _TrackingScreenSecurityService();

      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      ReportExporter.reportSaverOverride = ({
        required String filename,
        required String content,
        required bool openInBrowser,
      }) async =>
          const ExportSaveResult(savedPath: null, copiedToClipboard: false);

      await _pumpViewport(
        tester,
        const ProfileScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.35,
        overrides: [
          secureStorageProvider.overrideWithValue(storage),
          screenSecurityServiceProvider.overrideWithValue(security),
          authRepositoryProvider.overrideWithValue(authRepo),
          userRepositoryProvider.overrideWithValue(userRepo),
          currentUserIdProvider.overrideWithValue(1),
          myProfileProvider.overrideWith((ref) async => _sampleUser()),
          myRanksProvider.overrideWith((ref) async => const <UserRank>[]),
          personalRecordsProvider.overrideWith((ref) async => const <PersonalRecord>[]),
          progressProvider.overrideWith((ref) async => const Progress(
                level: LevelInfo(level: 5, totalXp: 1200, levelXp: 100, levelXpNeeded: 400),
                weekXp: 200,
                league: 'SILVER',
                leaguePosition: 3,
                leagueSize: 10,
              )),
          streakProvider.overrideWith(
            (ref) async => Streak(currentStreak: 3, longestStreak: 7, multiplier: 1.1),
          ),
          badgesProvider.overrideWith((ref) async => const <Badge>[]),
          leagueProvider.overrideWith((ref) async => const LeagueTable(
                league: 'SILVER',
                promoteCount: 2,
                demoteCount: 1,
                standings: [],
              )),
          recoveryProvider.overrideWith((ref) async => const Recovery(overall: 80, muscles: [])),
          myOrganizationsProvider.overrideWith((ref) async => const <OrganizationSummary>[]),
          activeOrganizationProvider.overrideWithValue(null),
        ],
      );

      final exportRow = find.byKey(const Key('profile_gdpr_export_row'));
      await tester.scrollUntilVisible(exportRow, 240, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(exportRow);
      await tester.pumpAndSettle();

      // Tap twice rapidly while export is in-flight -> only 1 API call!
      await tester.tap(exportRow);
      await tester.pump();
      await tester.tap(exportRow);
      await tester.pump();
      expect(userRepo.exportCalls, 1);

      userRepo.holdExport!.complete(userRepo.exportPayload);
      await tester.pumpAndSettle();

      expect(find.text('Exportación RGPD (JSON)'), findsOneWidget);
      expect(find.text('Copiar JSON'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Copiar JSON'));
      await tester.pumpAndSettle();
      expect(copiedText, contains('"username": "ana"'));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('ProfileScreen 401 wrong password on Change Password & Delete Account shows inline error, acquires FLAG_SECURE & keeps session alive',
        (tester) async {
      final storage = SafeStorage(_InMemoryStorage({
        'access_token': 'tok',
        'refresh_token': 'ref',
        'user_id': '1',
        'username': 'ana_pro',
      }));
      final authRepo = _FakeAuthRepo(storage)
        ..changePasswordError = DioException(
          requestOptions: RequestOptions(path: '/auth/change-password', method: 'POST'),
          response: Response(
            requestOptions: RequestOptions(path: '/auth/change-password', method: 'POST'),
            statusCode: 401,
            data: const {'error': 'La contraseña actual no es correcta'},
          ),
          type: DioExceptionType.badResponse,
        );
      final userRepo = _FakeUserRepo()
        ..deleteError = DioException(
          requestOptions: RequestOptions(path: '/users/me', method: 'DELETE'),
          response: Response(
            requestOptions: RequestOptions(path: '/users/me', method: 'DELETE'),
            statusCode: 401,
            data: const {'error': 'La contraseña no es correcta'},
          ),
          type: DioExceptionType.badResponse,
        );
      final security = _TrackingScreenSecurityService();

      await _pumpViewport(
        tester,
        const ProfileScreen(),
        logicalSize: const Size(1280, 900),
        overrides: [
          secureStorageProvider.overrideWithValue(storage),
          screenSecurityServiceProvider.overrideWithValue(security),
          authRepositoryProvider.overrideWithValue(authRepo),
          userRepositoryProvider.overrideWithValue(userRepo),
          myProfileProvider.overrideWith((ref) async => _sampleUser()),
          myRanksProvider.overrideWith((ref) async => const <UserRank>[]),
          personalRecordsProvider.overrideWith((ref) async => const <PersonalRecord>[]),
          progressProvider.overrideWith((ref) async => const Progress(
                level: LevelInfo(level: 5, totalXp: 1200, levelXp: 100, levelXpNeeded: 400),
                weekXp: 200,
                league: 'SILVER',
                leaguePosition: 3,
                leagueSize: 10,
              )),
          streakProvider.overrideWith(
            (ref) async => Streak(currentStreak: 3, longestStreak: 7, multiplier: 1.1),
          ),
          badgesProvider.overrideWith((ref) async => const <Badge>[]),
          leagueProvider.overrideWith((ref) async => const LeagueTable(
                league: 'SILVER',
                promoteCount: 2,
                demoteCount: 1,
                standings: [],
              )),
          recoveryProvider.overrideWith((ref) async => const Recovery(overall: 80, muscles: [])),
          myOrganizationsProvider.overrideWith((ref) async => const <OrganizationSummary>[]),
          activeOrganizationProvider.overrideWithValue(null),
        ],
      );

      final container = ProviderScope.containerOf(tester.element(find.byType(ProfileScreen)));
      container.read(authStateProvider);
      await tester.pumpAndSettle();
      expect(container.read(currentUserIdProvider), 1);

      final scroll = find.byType(Scrollable).first;
      // 1. Change Password 401 -> FLAG_SECURE enabled while sheet open, inline error shown, session stays alive
      final pwdRow = find.byKey(const Key('profile_change_password_row'));
      await tester.scrollUntilVisible(pwdRow, 240, scrollable: scroll);
      await tester.ensureVisible(pwdRow);
      await tester.pumpAndSettle();
      await tester.tap(pwdRow);
      await tester.pumpAndSettle();
      expect(security.isSecured, isTrue);

      await tester.enterText(find.byKey(const Key('change_pwd_current_field')), 'WrongPass1');
      await tester.enterText(find.byKey(const Key('change_pwd_new_field')), 'NewPass456');
      await tester.enterText(find.byKey(const Key('change_pwd_confirm_field')), 'NewPass456');
      await tester.tap(find.byKey(const Key('change_pwd_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text('La contraseña actual no es correcta'), findsOneWidget);
      expect(container.read(currentUserIdProvider), 1);

      // Close sheet -> FLAG_SECURE released
      Navigator.of(tester.element(find.byKey(const Key('change_pwd_submit_button')))).pop();
      await tester.pumpAndSettle();
      expect(security.isSecured, isFalse);

      // 2. Delete Account 401 -> FLAG_SECURE enabled while sheet open, inline error shown, session stays alive
      final delRow = find.byKey(const Key('profile_delete_account_row'));
      await tester.scrollUntilVisible(delRow, 240, scrollable: scroll);
      await tester.ensureVisible(delRow);
      await tester.pumpAndSettle();
      await tester.tap(delRow);
      await tester.pumpAndSettle();
      expect(security.isSecured, isTrue);

      await tester.enterText(find.byKey(const Key('delete_account_password_field')), 'WrongPass1');
      await tester.tap(find.byKey(const Key('delete_account_confirm_button')));
      await tester.pumpAndSettle();

      expect(find.text('La contraseña no es correcta'), findsOneWidget);
      expect(container.read(currentUserIdProvider), 1);

      Navigator.of(tester.element(find.byKey(const Key('delete_account_confirm_button')))).pop();
      await tester.pumpAndSettle();
      expect(security.isSecured, isFalse);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BadgesScreen scales cleanly at 360x640 @ 1.6x with unlocked date & UserProfileScreen renders online dot',
        (tester) async {
      await _pumpViewport(
        tester,
        const BadgesScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.6,
        overrides: [
          streakProvider.overrideWith(
            (ref) async => Streak(currentStreak: 9, longestStreak: 15, multiplier: 1.5, frozenByWellness: true),
          ),
          badgesProvider.overrideWith((ref) async => [
                Badge(
                  id: 1,
                  code: 'IRON_200',
                  name: 'Maestro del Hierro Supremo',
                  description: 'Supera 200 kg en sentadilla.',
                  category: 'STRENGTH',
                  unlocked: true,
                  unlockedAt: '2026-11-15T10:30:00',
                ),
              ]),
        ],
      );
      expect(find.text('Maestro del Hierro Supremo'), findsOneWidget);
      expect(find.text('15 nov 2026'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);

      // UserProfileScreen shows AvatarWidget online presence dot when user.isOnline == true
      await _pumpViewport(
        tester,
        const UserProfileScreen(userId: 42),
        logicalSize: const Size(390, 844),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          userProfileProvider(42).overrideWith((ref) async => UserProfile(
                id: 42,
                username: 'carlos',
                displayName: 'Carlos Titan',
                createdAt: '2026-01-01',
                isOnline: true,
              )),
          rankingRepositoryProvider.overrideWithValue(_FakeRankingRepo(const [])),
        ],
      );
      expect(find.byKey(const Key('avatar_online_dot')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('BossFightScreen blocks self-tap by currentUserId even if contributor.me == false',
        (tester) async {
      String? pushedRoute;
      final router = GoRouter(
        initialLocation: '/boss',
        routes: [
          GoRoute(path: '/boss', builder: (_, __) => const BossFightScreen()),
          GoRoute(
            path: '/user/:id',
            builder: (_, state) {
              pushedRoute = '/user/${state.pathParameters['id']}';
              return const Scaffold(body: Text('Other'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      final bossWithUnflaggedSelf = BossFight(
        id: 8,
        weekStart: '2026-11-30',
        weekEndsAt: DateTime.now().add(const Duration(seconds: 30)).toIso8601String(),
        name: 'Titán',
        title: 'Coloso',
        theme: 'ELECTRIC',
        maxHp: 10000,
        currentHp: 5000,
        hpPercent: 50,
        defeated: false,
        rewardXp: 250,
        totalContributors: 1,
        myDamage: 5000,
        leaderboard: const [
          BossContributor(
            userId: 1,
            username: 'ana_pro',
            displayName: 'Ana Sin Flag',
            totalDamage: 5000,
            hits: 3,
            criticalHits: 0,
            sharePercent: 100,
            me: false,
          ),
        ],
      );

      await _pumpRouterViewport(
        tester,
        router,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          webSocketServiceProvider.overrideWith((ref) => _FakeWsService(ref)),
          currentBossProvider.overrideWith((ref) async => bossWithUnflaggedSelf),
          bossHistoryProvider.overrideWith((ref) async => const <BossFight>[]),
        ],
      );

      expect(find.text('Termina en < 1 min'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Ana Sin Flag'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Ana Sin Flag'));
      await tester.pumpAndSettle();
      expect(pushedRoute, isNull);
      await _unmount(tester);
    });

    testWidgets('AthleteCardScreen surfaces error snackbar when IO PNG export fails (returns null)',
        (tester) async {
      var exportAttempted = false;
      ReportExporter.pngExporterOverride = (bytes, filename) async {
        exportAttempted = true;
        return null;
      };

      await _pumpViewport(
        tester,
        const AthleteCardScreen(),
        logicalSize: const Size(390, 844),
        overrides: [
          myProfileProvider.overrideWith((ref) async => _sampleUser()),
          myRanksProvider.overrideWith((ref) async => const <UserRank>[]),
          personalRecordsProvider.overrideWith((ref) async => const <PersonalRecord>[]),
          progressProvider.overrideWith((ref) async => const Progress(
                level: LevelInfo(level: 5, totalXp: 1200, levelXp: 100, levelXpNeeded: 400),
                weekXp: 200,
                league: 'BRONZE',
                leaguePosition: 1,
                leagueSize: 5,
              )),
          streakProvider.overrideWith(
            (ref) async => Streak(currentStreak: 2, longestStreak: 4, multiplier: 1.0),
          ),
          recoveryProvider.overrideWith((ref) async => const Recovery(overall: 85, muscles: [])),
          activeOrganizationProvider.overrideWithValue(null),
        ],
      );

      final exportBtn = find.byKey(const Key('athlete_card_export_png_button'));
      await tester.scrollUntilVisible(exportBtn, 200, scrollable: find.byType(Scrollable).first);
      await tester.runAsync(() async {
        await tester.tap(exportBtn);
        await tester.pump();
        await waitUntil(() => exportAttempted);
      });
      await tester.pumpAndSettle();

      expect(find.text('No se pudo guardar la imagen HD en el dispositivo'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });
}

class _RecordingRevokeAuthRepo extends AuthRepository {
  final Future<void> Function({
    String? refreshToken,
    String? accessToken,
    String? baseUrl,
  }) onRevokeTokens;

  _RecordingRevokeAuthRepo(
    super.dio,
    super.storage, {
    required this.onRevokeTokens,
  });

  @override
  Future<void> revokeSessionTokens({
    String? refreshToken,
    String? accessToken,
    String? baseUrl,
  }) =>
      onRevokeTokens(
        refreshToken: refreshToken,
        accessToken: accessToken,
        baseUrl: baseUrl,
      );
}

class _DelayedScreenSecurityService extends ScreenSecurityService {
  final Completer<void> gate;
  final List<bool> calls = [];
  int acquireCalls = 0;

  _DelayedScreenSecurityService(this.gate) : super(isSupportedOverride: true);

  @override
  Future<Future<void> Function()> acquire() {
    acquireCalls++;
    return super.acquire();
  }

  @override
  Future<bool> setScreenSecure(bool enabled) async {
    if (enabled && !gate.isCompleted) {
      await gate.future;
    }
    calls.add(enabled);
    return true;
  }
}
