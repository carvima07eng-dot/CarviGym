import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/body_measurement.dart';
import 'package:carvigym/models/boss.dart';
import 'package:carvigym/models/chat.dart';
import 'package:carvigym/models/coach.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/organization.dart';
import 'package:carvigym/models/program.dart';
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
import 'package:carvigym/providers/coach_provider.dart';
import 'package:carvigym/providers/gamification_provider.dart';
import 'package:carvigym/providers/organization_provider.dart';
import 'package:carvigym/providers/program_provider.dart';
import 'package:carvigym/providers/progress_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/user_provider.dart';
import 'package:carvigym/providers/wellness_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/chat_repository.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:carvigym/repositories/friends_repository.dart';
import 'package:carvigym/repositories/gamification_repository.dart';
import 'package:carvigym/repositories/social_repository.dart';
import 'package:carvigym/repositories/stats_repository.dart';
import 'package:carvigym/repositories/wellness_repository.dart';
import 'package:carvigym/screens/chat/chat_screen.dart';
import 'package:carvigym/screens/coach/coach_screen.dart';
import 'package:carvigym/screens/gamification/challenges_screen.dart';
import 'package:carvigym/screens/home/dashboard_screen.dart';
import 'package:carvigym/screens/social/create_post_screen.dart';
import 'package:carvigym/screens/stats/stats_screen.dart';
import 'package:carvigym/screens/wellness/wellness_screen.dart';
import 'package:carvigym/services/report_exporter.dart';
import 'package:carvigym/widgets/recovery_widgets.dart';
import 'package:carvigym/widgets/social/post_card.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/async_wait.dart';

// ---------------------------------------------------------------------------
// Custom Dio HTTP Adapters for deterministic captive-portal & SSE tests
// ---------------------------------------------------------------------------

class _StaticAdapter implements HttpClientAdapter {
  final ResponseBody Function(RequestOptions options) responder;
  final List<RequestOptions> requests = [];

  _StaticAdapter(this.responder);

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

Dio _captivePortalDio() {
  final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api'));
  dio.httpClientAdapter = _StaticAdapter(
    (opts) => ResponseBody.fromString(
      '<!DOCTYPE html><html><body><h1>Airport Wi-Fi Captive Login</h1></body></html>',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=utf-8'],
      },
    ),
  );
  return dio;
}

Matcher _isCaptivePortalDioError() => throwsA(
      isA<DioException>()
          .having((e) => e.type, 'type', DioExceptionType.badResponse)
          .having((e) => e.message, 'message', captivePortalErrorMessage),
    );

// ---------------------------------------------------------------------------
// Test Fakes for Widget & Provider Lifecycle Tests
// ---------------------------------------------------------------------------

class _FakeCoachRepository extends CoachRepository {
  _FakeCoachRepository() : super(Dio());

  CoachStatus statusResult = const CoachStatus(
    configured: false,
    provider: 'LOCAL',
    model: 'LOCAL_ATHLETE_ENGINE',
    canWriteLocalKey: true,
  );
  List<CoachConversation> conversations = [
    CoachConversation(
      id: 10,
      title: 'Plan Empuje 4 días',
      updatedAt: DateTime(2026, 5, 1),
    ),
    CoachConversation(
      id: 11,
      title: 'Nutrición definición',
      updatedAt: DateTime(2026, 5, 2),
    ),
  ];
  List<CoachMessage> historyMessages = const [];
  List<CoachStreamEvent> nextStreamEvents = const [];
  bool holdStreamUntilCancel = false;
  bool streamCancelled = false;
  int generateRoutineCalls = 0;
  int generateMesocycleCalls = 0;
  String? renamedTitle;
  int? renamedId;
  bool clearAllCalled = false;
  bool failDelete = false;
  String? savedKey;

  @override
  Future<CoachStatus> getStatus() async => statusResult;

  @override
  Future<List<CoachConversation>> getConversations() async =>
      List<CoachConversation>.from(conversations);

  @override
  Future<List<CoachConversation>> searchConversations({
    String? query,
    int page = 0,
    int size = 40,
  }) async {
    final q = (query ?? '').trim().toLowerCase();
    if (q.isEmpty) return getConversations();
    return conversations
        .where((c) => c.title.toLowerCase().contains(q))
        .toList();
  }

  @override
  Future<List<CoachMessage>> getMessages({int? conversationId}) async =>
      List<CoachMessage>.from(historyMessages);

  @override
  Future<CoachMessage> ask(String content, {int? conversationId}) async =>
      CoachMessage(
        id: 99,
        conversationId: conversationId ?? 10,
        role: 'assistant',
        content: 'Respuesta local: $content',
        source: 'LOCAL',
        createdAt: DateTime(2026, 5, 3),
      );

  @override
  Stream<CoachStreamEvent> streamAsk(
    String content, {
    int? conversationId,
    CancelToken? cancelToken,
  }) async* {
    if (holdStreamUntilCancel) {
      yield CoachStreamEvent(
        type: CoachStreamEventType.meta,
        conversationId: conversationId ?? 10,
        source: 'LOCAL',
      );
      yield const CoachStreamEvent(
        type: CoachStreamEventType.delta,
        token: 'Analizando ',
      );
      final completer = Completer<void>();
      cancelToken?.whenCancel.then((_) {
        streamCancelled = true;
        if (!completer.isCompleted) completer.complete();
      });
      await completer.future;
      return;
    }
    if (nextStreamEvents.isNotEmpty) {
      for (final ev in nextStreamEvents) {
        if (cancelToken?.isCancelled == true) {
          streamCancelled = true;
          return;
        }
        yield ev;
      }
      return;
    }
    yield CoachStreamEvent(
      type: CoachStreamEventType.meta,
      conversationId: conversationId ?? 10,
      source: 'LOCAL',
    );
    yield const CoachStreamEvent(
      type: CoachStreamEventType.delta,
      token: '¡Gran consulta! ',
    );
    yield const CoachStreamEvent(
      type: CoachStreamEventType.delta,
      token: 'Aquí tienes tu plan.',
    );
    yield CoachStreamEvent(
      type: CoachStreamEventType.done,
      conversationId: conversationId ?? 10,
      source: 'LOCAL',
      message: CoachMessage(
        id: 101,
        conversationId: conversationId ?? 10,
        role: 'assistant',
        content: '¡Gran consulta! Aquí tienes tu plan.',
        source: 'LOCAL',
        createdAt: DateTime(2026, 5, 3),
      ),
    );
  }

  @override
  Future<CoachConversation> renameConversation(int id, String title) async {
    renamedId = id;
    renamedTitle = title;
    final idx = conversations.indexWhere((c) => c.id == id);
    final updated = CoachConversation(
      id: id,
      title: title,
      updatedAt: DateTime(2026, 5, 4),
    );
    if (idx >= 0) conversations[idx] = updated;
    return updated;
  }

  @override
  Future<void> deleteConversation(int id) async {
    if (failDelete) {
      throw DioException(
        requestOptions: RequestOptions(path: '/coach/conversations/$id'),
        response: Response(
          requestOptions: RequestOptions(path: '/coach/conversations/$id'),
          statusCode: 500,
          data: const {'error': 'No se pudo borrar la conversación'},
        ),
      );
    }
    conversations.removeWhere((c) => c.id == id);
  }

  @override
  Future<void> clearConversations() async {
    clearAllCalled = true;
    conversations.clear();
  }

  @override
  Future<Routine> generateRoutine(String prompt) async {
    generateRoutineCalls++;
    return Routine(
      id: 77,
      name: 'Rutina IA',
      description: prompt,
      creatorId: 1,
      creatorUsername: 'carlos',
      exercises: const [],
    );
  }

  @override
  Future<TrainingProgram> generateMesocycle({
    String? goal,
    int? durationWeeks,
    int? daysPerWeek,
    bool includeDeloadWeek = true,
    String? name,
    String? notes,
  }) async {
    generateMesocycleCalls++;
    return TrainingProgram(
      id: 88,
      name: name ?? 'Mesociclo Hipertrofia 6S',
      goal: goal ?? 'HYPERTROPHY',
      durationWeeks: durationWeeks ?? 6,
      daysPerWeek: daysPerWeek ?? 4,
      active: true,
    );
  }

  @override
  Future<CoachStatus> saveKey(String apiKey) async {
    savedKey = apiKey;
    statusResult = const CoachStatus(
      configured: true,
      provider: 'GROQ',
      model: 'llama-3.3-70b-versatile',
      canWriteLocalKey: true,
    );
    return statusResult;
  }
}

class _FakeWellnessRepository extends WellnessRepository {
  _FakeWellnessRepository() : super(Dio());

  WellnessOverview currentOverview = WellnessOverview(
    today: DailyWellness(
      date: '2026-05-03',
      waterMl: 0,
      waterTargetMl: 2500,
      caloriesConsumed: 0,
      caloriesTarget: 2400,
      proteinG: 0,
      proteinTargetG: 160,
      carbsG: 0,
      carbsTargetG: 260,
      fatG: 0,
      fatTargetG: 70,
      sleepHours: 0,
      energyLevel: 3,
      stressLevel: 2,
      steps: 0,
      readinessScore: 70,
      readinessLabel: '',
      wellbeingCheckInLogged: false,
    ),
    meals: const [],
    recentDays: const [],
    coachInsight: 'Registra tu primer check-in para calcular tu readiness.',
  );

  List<MealPreset> presets = const [
    MealPreset(
      id: 1,
      name: 'Batido Proteína + Avena',
      mealType: 'POST_WORKOUT',
      calories: 420,
      proteinG: 40,
      carbsG: 45,
      fatG: 8,
      global: true,
    ),
    MealPreset(
      id: 2,
      name: 'Pollo con Arroz',
      mealType: 'LUNCH',
      calories: 650,
      proteinG: 52,
      carbsG: 78,
      fatG: 12,
      global: false,
    ),
  ];

  int? lastLoggedPresetId;
  MealPreset? createdPreset;
  bool failAddMeal = false;
  bool tdeeCalculateCalled = false;
  bool tdeeApplyCalled = false;
  int? lastTdeeAge;
  int? lastTdeeBirthYear;
  final List<int> deletedMealIds = [];
  int addMealCalls = 0;

  @override
  Future<WellnessOverview> getToday({String? date}) async => currentOverview;

  @override
  Future<List<MealPreset>> listMealPresets() async =>
      List<MealPreset>.from(presets);

  @override
  Future<WellnessOverview> logMealPreset(int id, {String? date}) async {
    lastLoggedPresetId = id;
    final p = presets.firstWhere((e) => e.id == id);
    final updatedToday = DailyWellness(
      date: currentOverview.today.date,
      waterMl: currentOverview.today.waterMl,
      waterTargetMl: currentOverview.today.waterTargetMl,
      caloriesConsumed: currentOverview.today.caloriesConsumed + p.calories,
      caloriesTarget: currentOverview.today.caloriesTarget,
      proteinG: currentOverview.today.proteinG + p.proteinG,
      proteinTargetG: currentOverview.today.proteinTargetG,
      carbsG: currentOverview.today.carbsG + p.carbsG,
      carbsTargetG: currentOverview.today.carbsTargetG,
      fatG: currentOverview.today.fatG + p.fatG,
      fatTargetG: currentOverview.today.fatTargetG,
      sleepHours: currentOverview.today.sleepHours,
      energyLevel: currentOverview.today.energyLevel,
      stressLevel: currentOverview.today.stressLevel,
      steps: currentOverview.today.steps,
      readinessScore: currentOverview.today.readinessScore,
      readinessLabel: currentOverview.today.readinessLabel,
      wellbeingCheckInLogged: currentOverview.today.wellbeingCheckInLogged,
    );
    currentOverview = WellnessOverview(
      today: updatedToday,
      meals: [
        ...currentOverview.meals,
        NutritionEntry(
          id: 500 + id,
          logDate: updatedToday.date,
          mealType: p.mealType,
          name: p.name,
          calories: p.calories,
          proteinG: p.proteinG,
          carbsG: p.carbsG,
          fatG: p.fatG,
        ),
      ],
      recentDays: currentOverview.recentDays,
      coachInsight: currentOverview.coachInsight,
    );
    return currentOverview;
  }

  @override
  Future<WellnessOverview> addMeal({
    String? date,
    required String mealType,
    required String name,
    required int calories,
    int proteinG = 0,
    int carbsG = 0,
    int fatG = 0,
  }) async {
    if (failAddMeal) {
      throw DioException(
        requestOptions: RequestOptions(path: '/wellness/meals'),
        response: Response(
          requestOptions: RequestOptions(path: '/wellness/meals'),
          statusCode: 400,
          data: const {'error': 'Error al guardar comida en el servidor'},
        ),
      );
    }
    addMealCalls++;
    final nextToday = DailyWellness(
      date: currentOverview.today.date,
      waterMl: currentOverview.today.waterMl,
      waterTargetMl: currentOverview.today.waterTargetMl,
      caloriesConsumed: currentOverview.today.caloriesConsumed + calories,
      caloriesTarget: currentOverview.today.caloriesTarget,
      proteinG: currentOverview.today.proteinG + proteinG,
      proteinTargetG: currentOverview.today.proteinTargetG,
      carbsG: currentOverview.today.carbsG + carbsG,
      carbsTargetG: currentOverview.today.carbsTargetG,
      fatG: currentOverview.today.fatG + fatG,
      fatTargetG: currentOverview.today.fatTargetG,
      sleepHours: currentOverview.today.sleepHours,
      energyLevel: currentOverview.today.energyLevel,
      stressLevel: currentOverview.today.stressLevel,
      steps: currentOverview.today.steps,
      readinessScore: currentOverview.today.readinessScore,
      readinessLabel: currentOverview.today.readinessLabel,
      wellbeingCheckInLogged: currentOverview.today.wellbeingCheckInLogged,
    );
    currentOverview = WellnessOverview(
      today: nextToday,
      meals: [
        ...currentOverview.meals,
        NutritionEntry(
          id: 700,
          logDate: nextToday.date,
          mealType: mealType,
          name: name,
          calories: calories,
          proteinG: proteinG,
          carbsG: carbsG,
          fatG: fatG,
        ),
      ],
      recentDays: currentOverview.recentDays,
      coachInsight: currentOverview.coachInsight,
    );
    return currentOverview;
  }

  @override
  Future<MealPreset> createMealPreset({
    required String name,
    required String mealType,
    required int calories,
    int proteinG = 0,
    int carbsG = 0,
    int fatG = 0,
  }) async {
    final p = MealPreset(
      id: 99,
      name: name,
      mealType: mealType,
      calories: calories,
      proteinG: proteinG,
      carbsG: carbsG,
      fatG: fatG,
      global: false,
    );
    createdPreset = p;
    presets = [...presets, p];
    return p;
  }

  @override
  Future<WellnessOverview> deleteMeal(int id) async {
    deletedMealIds.add(id);
    final remaining = currentOverview.meals.where((m) => m.id != id).toList();
    currentOverview = WellnessOverview(
      today: currentOverview.today,
      meals: remaining,
      recentDays: currentOverview.recentDays,
      coachInsight: currentOverview.coachInsight,
    );
    return currentOverview;
  }

  @override
  Future<TdeeCalculation> calculateTdee({
    required String biologicalSex,
    int? age,
    int? birthYear,
    required double heightCm,
    required double weightKg,
    required String activityLevel,
    String? goal,
    bool applyToProfile = false,
  }) async {
    tdeeCalculateCalled = true;
    lastTdeeAge = age;
    lastTdeeBirthYear = birthYear;
    if (applyToProfile) tdeeApplyCalled = true;
    return TdeeCalculation(
      bmr: 1780,
      tdee: 2760,
      targetCalories: 3010,
      proteinG: 165,
      carbsG: 410,
      fatG: 79,
      waterMl: 2800,
      goal: goal ?? 'HYPERTROPHY',
      activityLevel: activityLevel,
      biologicalSex: biologicalSex,
      appliedToProfile: applyToProfile,
    );
  }
}

class _FakeSocialRepository extends SocialRepository {
  _FakeSocialRepository() : super(Dio());

  String? lastReactionType;
  int? lastReactedPostId;
  int? lastBlockedUserId;
  int? lastUnblockedUserId;
  String? lastCreatedVisibility;
  String? lastReportReason;
  List<BlockedUser> blockedUsers = [
    BlockedUser(
      userId: 8,
      username: 'spammer',
      displayName: 'Spammer Cuenta',
      blockedAt: DateTime(2026, 5, 3, 9, 0),
    ),
  ];

  @override
  Future<List<BlockedUser>> listBlockedUsers() async =>
      List<BlockedUser>.from(blockedUsers);

  @override
  Future<void> unblockUser(int userId) async {
    lastUnblockedUserId = userId;
    blockedUsers.removeWhere((b) => b.userId == userId);
  }

  @override
  Future<Post> reactToPost(int postId, String type) async {
    lastReactedPostId = postId;
    lastReactionType = type;
    return Post(
      id: postId,
      authorId: 2,
      authorUsername: 'elena',
      authorDisplayName: 'Elena Ruiz',
      postType: 'GENERAL',
      content: '¡Nuevo récord en peso muerto!',
      visibility: 'PUBLIC',
      likesCount: 5,
      commentsCount: 2,
      likedByMe: true,
      myReaction: type,
      reactionCounts: {'FIRE': 3, 'MUSCLE': 1, type: 1},
      createdAt: '2026-05-03T10:00:00Z',
    );
  }

  @override
  Future<BlockedUser> blockUser(int userId) async {
    lastBlockedUserId = userId;
    return BlockedUser(
      userId: userId,
      username: 'elena',
      displayName: 'Elena Ruiz',
      blockedAt: DateTime(2026, 5, 3, 10, 15),
    );
  }

  @override
  Future<ContentReport> reportContent({
    required String targetType,
    required int targetId,
    required String reason,
    String? details,
  }) async {
    lastReportReason = reason;
    return ContentReport(
      id: 42,
      targetType: targetType,
      targetId: targetId,
      reason: reason,
      details: details,
      status: 'OPEN',
      createdAt: DateTime(2026, 5, 3, 10, 20),
    );
  }

  @override
  Future<Post> createPost({
    required String content,
    dynamic image,
    int? referenceId,
    String postType = 'GENERAL',
    String visibility = 'PUBLIC',
  }) async {
    lastCreatedVisibility = visibility;
    return Post(
      id: 300,
      authorId: 1,
      authorUsername: 'carlos',
      authorDisplayName: 'Carlos',
      postType: postType,
      content: content,
      visibility: visibility,
      createdAt: '2026-05-03T11:00:00Z',
    );
  }
}

class _FakeChatRepository extends ChatRepository {
  _FakeChatRepository() : super(Dio());

  final Map<int, Completer<List<ChatMessage>>> pendingGetMessages = {};
  final Map<String, List<ChatMessage>> pages = {};
  bool failMarkAsRead = false;
  int markAsReadCalls = 0;

  @override
  Future<List<ChatMessage>> getMessages(
    int otherUserId, {
    int page = 0,
    int size = 50,
  }) async {
    if (page == 0 && pendingGetMessages.containsKey(otherUserId)) {
      return pendingGetMessages[otherUserId]!.future;
    }
    return List<ChatMessage>.from(pages['$otherUserId:$page'] ?? const []);
  }

  @override
  Future<void> markAsRead(int otherUserId) async {
    markAsReadCalls++;
    if (failMarkAsRead) {
      throw DioException(
        requestOptions: RequestOptions(path: '/chat/$otherUserId/read'),
        type: DioExceptionType.connectionTimeout,
      );
    }
  }
}

// ---------------------------------------------------------------------------
// Shared Viewport Helper
// ---------------------------------------------------------------------------

Future<void> _pumpApp(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = true,
  BrandTheme? brandTheme,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (_, __) => home),
      GoRoute(
        path: '/routines/:id',
        builder: (_, state) =>
            Scaffold(body: Text('RoutineStub:${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/workout',
        builder: (_, __) => const Scaffold(body: Text('WorkoutStub')),
      ),
      GoRoute(
        path: '/wellness',
        builder: (_, __) => const Scaffold(body: Text('WellnessStub')),
      ),
      GoRoute(
        path: '/coach',
        builder: (_, __) => const Scaffold(body: Text('CoachStub')),
      ),
      GoRoute(
        path: '/exercises',
        builder: (_, __) => const Scaffold(body: Text('ExercisesStub')),
      ),
      GoRoute(
        path: '/programs',
        builder: (_, __) => const Scaffold(body: Text('ProgramsStub')),
      ),
      GoRoute(
        path: '/anatomy',
        builder: (_, __) => const Scaffold(body: Text('AnatomyStub')),
      ),
      GoRoute(
        path: '/ranking',
        builder: (_, __) => const Scaffold(body: Text('RankingStub')),
      ),
      GoRoute(
        path: '/profile',
        builder: (_, __) => const Scaffold(body: Text('ProfileStub')),
      ),
      GoRoute(
        path: '/club',
        builder: (_, __) => const Scaffold(body: Text('ClubStub')),
      ),
      GoRoute(
        path: '/card',
        builder: (_, __) => const Scaffold(body: Text('CardStub')),
      ),
      GoRoute(
        path: '/boss',
        builder: (_, __) => const Scaffold(body: Text('BossStub')),
      ),
      GoRoute(
        path: '/badges',
        builder: (_, __) => const Scaffold(body: Text('BadgesStub')),
      ),
      GoRoute(
        path: '/league',
        builder: (_, __) => const Scaffold(body: Text('LeagueStub')),
      ),
      GoRoute(
        path: '/challenges',
        builder: (_, __) => const Scaffold(body: Text('ChallengesStub')),
      ),
      GoRoute(
        path: '/wrapped',
        builder: (_, __) => const Scaffold(body: Text('WrappedStub')),
      ),
      GoRoute(
        path: '/form-scanner',
        builder: (_, __) => const Scaffold(body: Text('FormScannerStub')),
      ),
    ],
  );

  final theme = brandTheme == null
      ? AppTheme.darkTheme
      : AppTheme.darkTheme.copyWith(extensions: [brandTheme]);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(
        theme: theme,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es', null);
  });

  // =========================================================================
  // 1. Captive-Portal HTML Guard across ALL 7 Owned Repositories
  // =========================================================================
  group('1. Captive-Portal Guard (all 7 owned repositories)', () {
    test('rejects 200 OK HTML login portals with typed DioException everywhere', () async {
      final dio = _captivePortalDio();

      final coachRepo = CoachRepository(dio);
      await expectLater(coachRepo.getStatus(), _isCaptivePortalDioError());
      await expectLater(coachRepo.getConversations(), _isCaptivePortalDioError());
      await expectLater(coachRepo.ask('hola'), _isCaptivePortalDioError());

      final wellnessRepo = WellnessRepository(dio);
      await expectLater(wellnessRepo.getToday(), _isCaptivePortalDioError());
      await expectLater(wellnessRepo.listMealPresets(), _isCaptivePortalDioError());
      await expectLater(
        wellnessRepo.calculateTdee(
          biologicalSex: 'MALE',
          age: 28,
          heightCm: 180,
          weightKg: 80,
          activityLevel: 'MODERATE',
        ),
        _isCaptivePortalDioError(),
      );

      final socialRepo = SocialRepository(dio);
      await expectLater(socialRepo.getFeed(), _isCaptivePortalDioError());
      await expectLater(socialRepo.reactToPost(1, 'FIRE'), _isCaptivePortalDioError());
      await expectLater(socialRepo.listBlockedUsers(), _isCaptivePortalDioError());
      await expectLater(
        socialRepo.reportContent(targetType: 'POST', targetId: 1, reason: 'SPAM'),
        _isCaptivePortalDioError(),
      );

      final chatRepo = ChatRepository(dio);
      await expectLater(chatRepo.getConversations(), _isCaptivePortalDioError());
      await expectLater(chatRepo.getMessages(5), _isCaptivePortalDioError());

      final friendsRepo = FriendsRepository(dio);
      await expectLater(friendsRepo.getFriends(), _isCaptivePortalDioError());
      await expectLater(friendsRepo.getPendingRequests(), _isCaptivePortalDioError());

      final statsRepo = StatsRepository(dio);
      await expectLater(statsRepo.getPersonalRecords(), _isCaptivePortalDioError());
      await expectLater(statsRepo.getRecovery(), _isCaptivePortalDioError());
      await expectLater(statsRepo.getTrainingHeatmap(), _isCaptivePortalDioError());

      final gamRepo = GamificationRepository(dio);
      await expectLater(gamRepo.getStreak(), _isCaptivePortalDioError());
      await expectLater(gamRepo.getChallenges(), _isCaptivePortalDioError());
      await expectLater(gamRepo.getWeeklySummary(), _isCaptivePortalDioError());
    });
  });

  // =========================================================================
  // 2. Model Parsing, SSE Streaming Chunk Decoder & Recovery Thresholds
  // =========================================================================
  group('2. Wave 9E Model Parsing, SSE Streaming & Recovery Thresholds', () {
    test('parses CoachStatus, CoachActionCard, actionsJson fallback & SSE frames', () {
      final status = CoachStatus.fromJson({
        'configured': false,
        'provider': 'LOCAL',
        'model': 'LOCAL_ATHLETE_ENGINE',
        'canWriteLocalKey': true,
      });
      expect(status.isLocalMode, isTrue);
      expect(status.canWriteLocalKey, isTrue);

      final msgFromJsonStr = CoachMessage.fromJson({
        'id': 7,
        'conversationId': 3,
        'role': 'assistant',
        'content': 'Plan sugerido',
        'source': 'LOCAL',
        'actionsJson': jsonEncode([
          {
            'type': 'GENERATE_MESOCYCLE',
            'title': 'Mesociclo 6 semanas',
            'description': 'Hipertrofia 4 días/sem',
            'payload': {'goal': 'HYPERTROPHY', 'durationWeeks': 6, 'daysPerWeek': 4},
          }
        ]),
      });
      expect(msgFromJsonStr.actions, hasLength(1));
      expect(msgFromJsonStr.actions.first.type, 'GENERATE_MESOCYCLE');
      expect(msgFromJsonStr.actions.first.payload['durationWeeks'], 6);

      // Malformed actionsJson degrades safely without throwing.
      final malformed = CoachMessage.fromJson({
        'role': 'assistant',
        'content': 'ok',
        'actionsJson': '{not-valid-json',
      });
      expect(malformed.actions, isEmpty);

      final evMeta = CoachStreamEvent.parseSseFrame(
        'meta',
        '{"conversationId":15,"source":"LOCAL"}',
      );
      expect(evMeta?.type, CoachStreamEventType.meta);
      expect(evMeta?.conversationId, 15);
      expect(evMeta?.source, 'LOCAL');

      final evDelta = CoachStreamEvent.parseSseFrame('delta', '{"token":"Hola "}');
      expect(evDelta?.type, CoachStreamEventType.delta);
      expect(evDelta?.token, 'Hola ');

      final evError = CoachStreamEvent.parseSseFrame('error', '{"error":"Rate limit"}');
      expect(evError?.type, CoachStreamEventType.error);
      expect(evError?.errorMessage, 'Rate limit');
    });

    test('CoachRepository.streamAsk decodes multi-byte UTF-8 SSE chunks & spotterChatWithContext forwards weight/cues', () async {
      final fullSse = utf8.encode(
        'event:meta\ndata:{"conversationId":21,"source":"LOCAL"}\n\n'
        'event:delta\ndata:{"token":"¡Fuerza "}\n\n'
        'event:delta\ndata:{"token":"máxima! 💪"}\n\n'
        'event:done\ndata:{"id":55,"conversationId":21,"role":"assistant","content":"¡Fuerza máxima! 💪","source":"LOCAL"}\n\n',
      );
      // Split deliberately inside multi-byte UTF-8 sequence (every 7 bytes).
      final chunks = <Uint8List>[];
      for (var i = 0; i < fullSse.length; i += 7) {
        final end = (i + 7) > fullSse.length ? fullSse.length : (i + 7);
        chunks.add(Uint8List.fromList(fullSse.sublist(i, end)));
      }

      final adapter = _StaticAdapter((opts) {
        if (opts.path.endsWith('/coach/messages/stream')) {
          return ResponseBody(
            Stream<Uint8List>.fromIterable(chunks),
            200,
            headers: {
              Headers.contentTypeHeader: ['text/event-stream; charset=utf-8'],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({'reply': 'Baja controlado y bloquea arriba.'}),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api'))
        ..httpClientAdapter = adapter;
      final repo = CoachRepository(dio);

      final events = await repo.streamAsk('¿Cómo subo banca?').toList();
      expect(events.where((e) => e.type == CoachStreamEventType.meta), hasLength(1));
      final tokens = events
          .where((e) => e.type == CoachStreamEventType.delta)
          .map((e) => e.token ?? '')
          .join();
      expect(tokens, '¡Fuerza máxima! 💪');
      final done = events.last;
      expect(done.type, CoachStreamEventType.done);
      expect(done.message?.id, 55);

      final spotterReply = await repo.spotterChatWithContext(
        exerciseName: 'Press Banca',
        profile: 'BENCH_PRESS',
        question: '¿Cómo voy?',
        weight: 100.0,
        exerciseCues: const ['Escápulas retraídas', 'Codos a 45°'],
      );
      expect(spotterReply.reply, contains('Baja controlado'));
      final spotterReq = adapter.requests.last;
      expect(spotterReq.data['weight'], 100.0);
      expect(spotterReq.data['exerciseCues'], ['Escápulas retraídas', 'Codos a 45°']);
    });

    test('parses MealPreset, TdeeCalculation, Post reactions, BlockedUser, ContentReport, PR Sparklines & Heatmap readinessScore', () {
      final preset = MealPreset.fromJson({
        'id': 4,
        'name': 'Tostadas + Huevos',
        'mealType': 'BREAKFAST',
        'calories': 480,
        'proteinG': 28,
        'carbsG': 42,
        'fatG': 20,
        'global': true,
      });
      expect(preset.global, isTrue);
      expect(preset.calories, 480);

      final tdee = TdeeCalculation.fromJson({
        'bmr': 1750,
        'tdee': 2650,
        'targetCalories': 2900,
        'proteinG': 160,
        'carbsG': 380,
        'fatG': 80,
        'waterMl': 2700,
        'goal': 'HYPERTROPHY',
        'activityLevel': 'MODERATE',
        'biologicalSex': 'MALE',
        'appliedToProfile': true,
      });
      expect(tdee.targetCalories, 2900);
      expect(tdee.appliedToProfile, isTrue);

      final post = Post.fromJson({
        'id': 12,
        'authorId': 3,
        'authorUsername': 'ana',
        'content': 'PR hoy!',
        'visibility': 'PUBLIC',
        'myReaction': 'FIRE',
        'reactionCounts': {'FIRE': 5, 'BOLT': 2},
        'createdAt': '2026-05-03T10:00:00Z',
      });
      expect(post.myReaction, 'FIRE');
      expect(post.reactionCounts['FIRE'], 5);
      expect(post.reactionCounts['BOLT'], 2);

      final blocked = BlockedUser.fromJson({
        'userId': 8,
        'username': 'spammer',
        'displayName': 'Spammer',
        'blockedAt': '2026-05-03T10:00:00Z',
      });
      expect(blocked.userId, 8);

      final report = ContentReport.fromJson({
        'id': 1,
        'targetType': 'POST',
        'targetId': 12,
        'reason': 'HARASSMENT',
        'status': 'OPEN',
        'createdAt': '2026-05-03T10:00:00Z',
      });
      expect(report.reason, 'HARASSMENT');

      final pr = PersonalRecord.fromJson({
        'exerciseId': 1,
        'exerciseName': 'Press Banca',
        'muscleGroup': 'CHEST',
        'best1RM': 120.0,
        'previousBest1RM': 112.5,
        'delta1RM': 7.5,
        'deltaPercent': 6.67,
        'prCount': 4,
        'maxWeight': 110.0,
        'maxReps': 3,
        'verified': true,
        'sparkline': [
          {'date': '2026-04-01', 'estimated1RM': 105.0},
          {'date': '2026-04-15', 'estimated1RM': 112.5},
          {'date': '2026-05-01', 'estimated1RM': 120.0},
        ],
      });
      expect(pr.delta1RM, 7.5);
      expect(pr.deltaPercent, closeTo(6.67, 0.01));
      expect(pr.prCount, 4);
      expect(pr.sparkline, hasLength(3));

      const hmDay = HeatmapDay(
        date: '2026-05-02',
        workouts: 1,
        sets: 18,
        volumeKg: 6400,
        intensityLevel: 3,
        readinessScore: 86,
      );
      final item = hmDay.toHeatmapDayItem();
      expect(item, isA<ReadinessHeatmapDayItem>());
      expect(item.readinessScore, 86);

      final rec = Recovery.fromJson({
        'overall': 76,
        'readinessSummary': {
          'readyMuscles': 6,
          'recoveringSoonMuscles': 3,
          'fatiguedMuscles': 2,
        },
        'muscles': [
          {
            'muscleGroup': 'CHEST',
            'recovery': 42,
            'status': 'FATIGUED',
            'hoursUntilFresh': 36,
            'hoursUntilFull': 52,
            'readyAtIso': '2026-05-05T14:00:00Z',
            'recentSets': 16,
          }
        ],
      });
      expect(rec.readinessSummary?.readyMuscles, 6);
      expect(rec.muscles.first.effectiveHoursUntilFull, 52);
      expect(rec.muscles.first.parsedReadyAt, isNotNull);

      // Strict backend RecoveryService thresholds: >=85 / 65..84 / 50..64 / <50
      expect(recoveryColor(90), AppTheme.success);
      expect(recoveryColor(85), AppTheme.success);
      expect(recoveryTierLabel(85), 'Listo');
      expect(recoveryColor(84), AppTheme.accent);
      expect(recoveryColor(65), AppTheme.accent);
      expect(recoveryTierLabel(70), 'Moderado');
      expect(recoveryColor(64), AppTheme.warning);
      expect(recoveryColor(50), AppTheme.warning);
      expect(recoveryTierLabel(55), 'Fatigado');
      expect(recoveryColor(49), AppTheme.error);
      expect(recoveryTierLabel(35), 'Agotado');
    });
  });

  // =========================================================================
  // 3. Riverpod Lifecycle: Zero Completer Hangs & SSE CancelToken Stop
  // =========================================================================
  group('3. Riverpod Lifecycle & CoachChatNotifier Streaming CancelToken', () {
    test('unauthenticated providers resolve cleanly without hanging Completers', () async {
      final container = ProviderContainer(
        overrides: [
          currentUserIdProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);

      final status = await container
          .read(coachStatusProvider.future)
          .timeout(const Duration(seconds: 1));
      expect(status.isLocalMode, isTrue);

      final wellness = await container
          .read(wellnessOverviewProvider.future)
          .timeout(const Duration(seconds: 1));
      expect(wellness.today.wellbeingCheckInLogged, isFalse);

      final presets = await container
          .read(mealPresetsProvider.future)
          .timeout(const Duration(seconds: 1));
      expect(presets, isEmpty);

      final recovery = await container
          .read(recoveryProvider.future)
          .timeout(const Duration(seconds: 1));
      expect(recovery.muscles, isEmpty);

      final wrapped = await container
          .read(wrappedProvider((year: 2026, month: 5)).future)
          .timeout(const Duration(seconds: 1));
      expect(wrapped.workouts, 0);
    });

    test('CoachChatNotifier streams live tokens, cancels via stopGenerating() & exposes lastDeleteError', () async {
      final repo = _FakeCoachRepository()..holdStreamUntilCancel = true;
      final notifier = CoachChatNotifier(repo, autoLoad: false);
      addTearDown(notifier.dispose);

      final sendFuture = notifier.send('Dame un plan');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(notifier.state.valueOrNull?.streaming, isTrue);
      expect(notifier.state.valueOrNull?.messages.last.content, contains('Analizando'));

      notifier.stopGenerating();
      await sendFuture;
      expect(repo.streamCancelled, isTrue);
      expect(notifier.state.valueOrNull?.streaming, isFalse);
      expect(notifier.state.valueOrNull?.thinking, isFalse);

      repo.failDelete = true;
      final deleted = await notifier.deleteConversation(10);
      expect(deleted, isFalse);
      expect(notifier.lastDeleteError, isNotNull);
    });
  });

  // =========================================================================
  // 4. CoachScreen v4.0 Widget Tests
  // =========================================================================
  group('4. CoachScreen v4.0 (LocalAthleteCoach, Action Cards, RichMessage, History)', () {
    testWidgets('unlocks chat immediately in LOCAL mode with dismissible banner, renders inline Action Card & Markdown table', (tester) async {
      final fakeCoach = _FakeCoachRepository()
        ..historyMessages = [
          CoachMessage(
            id: 1,
            conversationId: 10,
            role: 'user',
            content: 'Dame una tabla y genera un mesociclo',
            createdAt: DateTime(2026, 5, 3, 10, 0),
          ),
          CoachMessage(
            id: 2,
            conversationId: 10,
            role: 'assistant',
            content:
                'Aquí tienes tu **plan semanal** con *progresión* y `RPE 8`:\n\n'
                '| Día | Enfoque | Series |\n'
                '| --- | --- | --- |\n'
                '| Lunes | Empuje | 16 |\n'
                '| Miércoles | Tirón | 16 |\n',
            source: 'LOCAL',
            actions: const [
              CoachActionCard(
                type: 'GENERATE_MESOCYCLE',
                title: 'Mesociclo Hipertrofia',
                description: '6 semanas · 4 días/semana',
                payload: {'goal': 'HYPERTROPHY', 'durationWeeks': 6, 'daysPerWeek': 4},
              ),
            ],
            createdAt: DateTime(2026, 5, 3, 10, 1),
          ),
        ];

      await _pumpApp(
        tester,
        const CoachScreen(),
        size: const Size(390, 844),
        textScale: 1.15,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          coachRepositoryProvider.overrideWithValue(fakeCoach),
        ],
      );
      await tester.pumpAndSettle();

      // Zero-config Local mode: banner visible, input unlocked, no API-key blocker!
      expect(find.byKey(const Key('coach_local_banner')), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      // RichMessage wrapped in SelectionArea + Markdown table rendered cleanly.
      expect(find.byType(SelectionArea), findsWidgets);
      expect(find.text('Empuje'), findsOneWidget);
      expect(find.text('Tirón'), findsOneWidget);

      // Inline Action Card executes generateMesocycle and transitions to saved checkmark.
      final cardFinder = find.byKey(
        const ValueKey('coach-action-GENERATE_MESOCYCLE-Mesociclo Hipertrofia'),
      );
      await tester.ensureVisible(cardFinder);
      await tester.tap(cardFinder);
      await tester.pumpAndSettle();
      expect(fakeCoach.generateMesocycleCalls, 1);

      // Open History sheet and filter conversations via Search bar.
      await tester.tap(find.byTooltip('Conversaciones guardadas'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('coach_history_search_field')), findsOneWidget);
      expect(find.text('Plan Empuje 4 días'), findsOneWidget);
      expect(find.text('Nutrición definición'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('coach_history_search_field')),
        'Nutrición',
      );
      await tester.pumpAndSettle();
      expect(find.text('Nutrición definición'), findsOneWidget);
      expect(find.text('Plan Empuje 4 días'), findsNothing);

      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 5. WellnessScreen v4.0 Widget Tests
  // =========================================================================
  group('5. WellnessScreen v4.0 (Honest Unlogged State, Meal Presets, TDEE Calculator)', () {
    testWidgets('shows honest unlogged prompt, logs 1-tap meal preset & runs Mifflin-St Jeor TDEE sheet', (tester) async {
      final fakeWellness = _FakeWellnessRepository();

      await _pumpApp(
        tester,
        const WellnessScreen(),
        size: const Size(412, 915),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          wellnessRepositoryProvider.overrideWithValue(fakeWellness),
          bodyMeasurementsProvider.overrideWith(
            (_) async => const BodyMeasurementOverview(),
          ),
          myOrganizationsProvider.overrideWith((_) async => const []),
          activeOrganizationProvider.overrideWith((_) => null),
        ],
      );
      await tester.pumpAndSettle();

      // Honest unlogged state: prompt chip shown instead of fake 70/3/5 metrics.
      expect(find.byKey(const Key('wellness_unlogged_prompt_chip')), findsOneWidget);
      expect(find.text('Haz tu check-in diario'), findsOneWidget);

      // Scroll to Meal Presets strip and 1-tap log preset #1.
      final presetFinder = find.byKey(const ValueKey('meal-preset-1'));
      await tester.ensureVisible(presetFinder);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wellness_meal_presets_strip')), findsOneWidget);
      await tester.tap(presetFinder);
      await tester.pumpAndSettle();
      expect(fakeWellness.lastLoggedPresetId, 1);

      // Open Mifflin-St Jeor TDEE Calculator sheet from AppBar.
      await tester.tap(find.byKey(const Key('wellness_tdee_appbar_btn')));
      await tester.pumpAndSettle();
      final calcBtn = find.byKey(const Key('tdee_calculate_btn'));
      expect(calcBtn, findsOneWidget);
      await tester.ensureVisible(calcBtn);
      await tester.tap(calcBtn);
      await tester.pumpAndSettle();
      expect(fakeWellness.tdeeCalculateCalled, isTrue);
      expect(find.byKey(const Key('tdee_result_card')), findsOneWidget);

      final applyBtn = find.byKey(const Key('tdee_apply_btn'));
      await tester.ensureVisible(applyBtn);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();
      expect(fakeWellness.tdeeApplyCalled, isTrue);

      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 6. Social v4.0: PostCard Emoji Reactions, Safety Menu & CreatePostScreen Visibility
  // =========================================================================
  group('6. Social v4.0 (Emoji Reactions, Safety Block/Report, Post Visibility)', () {
    testWidgets('PostCard renders emoji reaction pills, reacts with BOLT & opens Safety menu', (tester) async {
      final fakeSocial = _FakeSocialRepository();
      final post = Post(
        id: 20,
        authorId: 2,
        authorUsername: 'elena',
        authorDisplayName: 'Elena Ruiz',
        postType: 'GENERAL',
        content: '¡Nuevo récord en peso muerto!',
        visibility: 'PUBLIC',
        likesCount: 4,
        commentsCount: 1,
        likedByMe: false,
        myReaction: 'FIRE',
        reactionCounts: const {'FIRE': 3, 'MUSCLE': 1},
        createdAt: '2026-05-03T10:00:00Z',
      );

      await _pumpApp(
        tester,
        Scaffold(body: SingleChildScrollView(child: PostCard(post: post))),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(fakeSocial),
        ],
      );
      await tester.pumpAndSettle();

      // Existing live emoji reaction pills shown.
      expect(find.byKey(const ValueKey('post-reaction-pill-20-FIRE')), findsOneWidget);
      expect(find.byKey(const ValueKey('post-reaction-pill-20-MUSCLE')), findsOneWidget);

      // Open reaction picker tray & tap BOLT.
      await tester.tap(find.byKey(const ValueKey('post-react-picker-trigger-20')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('post-reaction-tray-20')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('post-react-btn-20-BOLT')));
      await tester.pumpAndSettle();
      expect(fakeSocial.lastReactedPostId, 20);
      expect(fakeSocial.lastReactionType, 'BOLT');

      // Open Safety popup menu -> verifies Reportar contenido & Bloquear usuario.
      await tester.tap(find.byKey(const ValueKey('post-safety-menu-20')));
      await tester.pumpAndSettle();
      expect(find.text('Reportar contenido'), findsOneWidget);
      expect(find.text('Bloquear usuario'), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('CreatePostScreen toggles PUBLIC / FRIENDS_ONLY visibility selector cleanly', (tester) async {
      final fakeSocial = _FakeSocialRepository();

      await _pumpApp(
        tester,
        const CreatePostScreen(),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(fakeSocial),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('create_post_visibility_public')), findsOneWidget);
      expect(find.byKey(const Key('create_post_visibility_friends')), findsOneWidget);

      await tester.tap(find.byKey(const Key('create_post_visibility_friends')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Solo para amigos hoy');
      await tester.tap(find.text('Publicar'));
      await tester.pumpAndSettle();

      expect(fakeSocial.lastCreatedVisibility, 'FRIENDS_ONLY');
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 7. DashboardScreen v4.0: 3D Orbit Preservation, Countdown Timeline & Responsive
  // =========================================================================
  group('7. DashboardScreen v4.0 (3D Orbit Preservation, Countdown Timeline, Responsive)', () {
    List<Override> dashboardOverrides() => [
          currentUserIdProvider.overrideWithValue(1),
          myProfileProvider.overrideWith(
            (_) async => UserProfile(
              id: 1,
              username: 'carlos',
              displayName: 'Carlos Martínez-Villanueva',
              createdAt: '2026-01-01T00:00:00Z',
              weeklyGoal: 4,
              onboardingCompleted: true,
            ),
          ),
          weeklySummaryProvider.overrideWith(
            (_) async => WeeklySummary(
              totalWorkouts: 3,
              totalVolume: 18500,
              newPRs: const ['Press Banca'],
              volumeChangePercent: 12.0,
              currentStreak: 6,
            ),
          ),
          streakProvider.overrideWith(
            (_) async => Streak(currentStreak: 6, longestStreak: 14, multiplier: 1.3),
          ),
          myRanksProvider.overrideWith(
            (_) async => [
              UserRank(
                muscleGroup: 'CHEST',
                currentRank: 'GOLD_2',
                rankPoints: 1850,
                best1RM: 120,
                totalVolume: 18000,
              ),
              UserRank(
                muscleGroup: 'BACK',
                currentRank: 'PLATINUM_3',
                rankPoints: 2300,
                best1RM: 150,
                totalVolume: 22000,
              ),
            ],
          ),
          personalRecordsProvider.overrideWith((_) async => const []),
          challengesProvider.overrideWith((_) async => const <Challenge>[]),
          progressProvider.overrideWith(
            (_) async => const Progress(
              level: LevelInfo(level: 12, totalXp: 3400, levelXp: 150, levelXpNeeded: 300),
              weekXp: 420,
              league: 'GOLD',
              leaguePosition: 3,
              leagueSize: 20,
            ),
          ),
          recoveryProvider.overrideWith(
            (_) async => const Recovery(
              overall: 74,
              readinessSummary: RecoverySummary(
                readyMuscles: 1,
                recoveringSoonMuscles: 1,
                fatiguedMuscles: 2,
              ),
              muscles: [
                MuscleRecovery(
                  muscleGroup: 'BICEPS',
                  recovery: 95,
                  status: 'FRESH',
                  hoursUntilFresh: 0,
                  hoursUntilFull: 0,
                  recentSets: 4,
                ),
                MuscleRecovery(
                  muscleGroup: 'CHEST',
                  recovery: 72,
                  status: 'MODERATE',
                  hoursUntilFresh: 14,
                  hoursUntilFull: 18,
                  recentSets: 12,
                ),
                MuscleRecovery(
                  muscleGroup: 'QUADRICEPS',
                  recovery: 55,
                  status: 'RECOVERING',
                  hoursUntilFresh: 32,
                  hoursUntilFull: 38,
                  recentSets: 16,
                ),
                MuscleRecovery(
                  muscleGroup: 'BACK',
                  recovery: 34,
                  status: 'FATIGUED',
                  hoursUntilFresh: 56,
                  hoursUntilFull: 60,
                  recentSets: 18,
                ),
              ],
            ),
          ),
          currentBossProvider.overrideWith(
            (_) async => const BossFight(
              id: 1,
              weekStart: '2026-05-01',
              name: 'Titán de Hierro',
              title: 'Guardián',
              theme: 'FIRE',
              maxHp: 50000,
              currentHp: 21400,
              hpPercent: 42.8,
              defeated: false,
              rewardXp: 350,
              totalContributors: 8,
              myDamage: 4800,
            ),
          ),
          myOrganizationsProvider.overrideWith((_) async => const <OrganizationSummary>[]),
          activeOrganizationProvider.overrideWith((_) => null),
          wellnessOverviewProvider.overrideWith(
            (_) async => WellnessOverview.empty(),
          ),
          activeProgramProvider.overrideWith((_) async => null as TrainingProgram?),
          activeWorkoutProvider.overrideWith(
            (ref) => ActiveWorkoutNotifier(ref, loggedIn: false),
          ),
        ];

    testWidgets('preserves 3D AnatomyViewer3D Element/State across Rangos <-> Recuperación toggle & renders 24h/48h/72h timeline at 360x640 @ 1.25x', (tester) async {
      await _pumpApp(
        tester,
        const DashboardScreen(),
        size: const Size(360, 640),
        textScale: 1.25,
        overrides: dashboardOverrides(),
      );
      await tester.pumpAndSettle();

      final anatomyFinder = find.byKey(const ValueKey('anatomy3d-body'));
      await tester.ensureVisible(anatomyFinder);
      await tester.pumpAndSettle();
      final elementBefore = tester.element(anatomyFinder);

      // Switch to Recuperación mode -> same AnatomyViewer3D Element preserved!
      final recToggle = find.text('Recuperación');
      await tester.ensureVisible(recToggle);
      await tester.pumpAndSettle();
      await tester.tap(recToggle);
      await tester.pumpAndSettle();

      final elementAfter = tester.element(anatomyFinder);
      expect(identical(elementBefore, elementAfter), isTrue);

      // Smart 24h / 48h / 72h Muscle Readiness Countdown Timeline buckets visible.
      final timelineFinder =
          find.byKey(const Key('muscle_readiness_countdown_timeline'));
      await tester.ensureVisible(timelineFinder);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('readiness_bucket_ready')), findsOneWidget);
      expect(find.byKey(const Key('readiness_bucket_24h')), findsOneWidget);
      expect(find.byKey(const Key('readiness_bucket_48h')), findsOneWidget);
      expect(find.byKey(const Key('readiness_bucket_72h')), findsOneWidget);
      expect(find.text('Músculos listos hoy'), findsOneWidget);
      expect(find.text('En 24h'), findsOneWidget);
      expect(find.text('En 48h'), findsOneWidget);
      expect(find.text('En 72h'), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('renders 2-column Tablet layout at 768x1024 and 4-col Bento + 2-col Executive layout at Desktop 1440x900', (tester) async {
      await _pumpApp(
        tester,
        const DashboardScreen(),
        size: const Size(768, 1024),
        overrides: dashboardOverrides(),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dashboard_tablet_two_col')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _pumpApp(
        tester,
        const DashboardScreen(),
        size: const Size(1440, 900),
        overrides: dashboardOverrides(),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dashboard_bento_4col')), findsOneWidget);
      expect(find.byKey(const Key('dashboard_desktop_two_col')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 8. StatsScreen v4.0: PR Trophy Room, Muscle Filters, 1RM Sparklines & 3× HD PNG Share
  // =========================================================================
  group('8. StatsScreen v4.0 (PR Trophy Room, Sparklines, 3× HD PNG Export)', () {
    testWidgets('filters PRs by muscle group, paints 1RM sparklines & exports 3× HD PNG via ReportExporter', (tester) async {
      Uint8List? exportedBytes;
      String? exportedFilename;
      ReportExporter.pngExporterOverride = (bytes, filename) async {
        exportedBytes = bytes;
        exportedFilename = filename;
        return '/tmp/$filename';
      };
      addTearDown(() => ReportExporter.pngExporterOverride = null);

      final prs = [
        PersonalRecord(
          exerciseId: 1,
          exerciseName: 'Press Banca',
          muscleGroup: 'CHEST',
          best1RM: 120.0,
          previousBest1RM: 112.5,
          delta1RM: 7.5,
          deltaPercent: 6.7,
          prCount: 3,
          maxWeight: 110.0,
          maxReps: 3,
          verified: true,
          sparkline: const [
            PrSparklinePoint(date: '2026-04-01', estimated1RM: 105.0),
            PrSparklinePoint(date: '2026-04-15', estimated1RM: 112.5),
            PrSparklinePoint(date: '2026-05-01', estimated1RM: 120.0),
          ],
        ),
        PersonalRecord(
          exerciseId: 2,
          exerciseName: 'Sentadilla',
          muscleGroup: 'QUADRICEPS',
          best1RM: 165.0,
          previousBest1RM: 160.0,
          delta1RM: 5.0,
          deltaPercent: 3.1,
          prCount: 2,
          maxWeight: 150.0,
          maxReps: 3,
          sparkline: const [
            PrSparklinePoint(date: '2026-04-10', estimated1RM: 160.0),
            PrSparklinePoint(date: '2026-05-01', estimated1RM: 165.0),
          ],
        ),
      ];

      await _pumpApp(
        tester,
        const StatsScreen(),
        size: const Size(412, 915),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          weeklySummaryProvider.overrideWith(
            (_) async => WeeklySummary(
              totalWorkouts: 4,
              totalVolume: 22000,
              newPRs: const ['Press Banca'],
              volumeChangePercent: 8.0,
              currentStreak: 4,
            ),
          ),
          weeklyVolumeProvider.overrideWith(
            (_) async => [VolumeData(weekLabel: 'S1', totalVolume: 22000)],
          ),
          muscleDistributionProvider.overrideWith(
            (_) async => [
              MuscleDistribution(muscleGroup: 'CHEST', volume: 12000, percentage: 55),
              MuscleDistribution(muscleGroup: 'QUADRICEPS', volume: 10000, percentage: 45),
            ],
          ),
          trainingHeatmapProvider.overrideWith(
            (_) async => const TrainingHeatmap(
              weeks: 16,
              totalWorkouts: 24,
              activeDays: 20,
              longestStreakInWindow: 5,
              totalVolumeKg: 120000,
              days: [
                HeatmapDay(
                  date: '2026-05-02',
                  workouts: 1,
                  sets: 15,
                  volumeKg: 5400,
                  intensityLevel: 3,
                  readinessScore: 88,
                ),
              ],
            ),
          ),
          strengthStandardsProvider.overrideWith(
            (_) async => const StrengthStandards(
              bodyWeightKg: 80,
              overallScore: 76,
              overallTier: 'INTERMEDIATE',
              powerTotalKg: 430,
              dotsScore: 300,
            ),
          ),
          personalRecordsProvider.overrideWith((_) async => prs),
        ],
      );
      await tester.pumpAndSettle();

      // Scroll to PR Trophy Room
      final filterBar = find.byKey(const Key('stats_pr_filter_bar'));
      await tester.ensureVisible(filterBar);
      await tester.pumpAndSettle();

      expect(find.text('ORO'), findsOneWidget);
      expect(find.text('+7.5 kg'), findsOneWidget);
      expect(find.text('+6.7%'), findsOneWidget);
      expect(find.byKey(const Key('pr_sparkline_1')), findsOneWidget);
      expect(find.text('Press Banca'), findsOneWidget);
      expect(find.text('Sentadilla'), findsOneWidget);

      // Filter by CHEST -> Sentadilla hidden, Press Banca visible.
      final chestChip = find.byKey(const Key('stats_pr_filter_CHEST'));
      await tester.ensureVisible(chestChip);
      await tester.pumpAndSettle();
      await tester.tap(chestChip);
      await tester.pumpAndSettle();
      expect(find.text('Press Banca'), findsOneWidget);
      expect(find.text('Sentadilla'), findsNothing);

      // Tap Share button -> opens 3× HD Obsidian share sheet & exports PNG!
      final shareBtn = find.byKey(const Key('pr_share_btn_1'));
      await tester.ensureVisible(shareBtn);
      await tester.pumpAndSettle();
      await tester.tap(shareBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('pr_share_card_preview')), findsOneWidget);
      final exportBtn = find.byKey(const Key('pr_export_png_btn'));
      await tester.ensureVisible(exportBtn);
      await tester.runAsync(() async {
        await tester.tap(exportBtn);
        await waitUntil(() => exportedFilename != null);
      });
      await tester.pumpAndSettle();

      expect(exportedFilename, 'carvigym_pr_1.png');
      expect(exportedBytes, isNotNull);
      // Verify real PNG magic header (89 50 4E 47)
      expect(exportedBytes!.length, greaterThan(100));
      expect(exportedBytes!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);

      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 9. Edge Cases: SSE Fallback, Safety Execution, Awaited Sheet Error, Challenges 2-Col & Sparkline Bounds
  // =========================================================================
  group('9. Edge Cases & Boundary Guards', () {
    test('CoachRepository.streamAsk falls back to POST /coach/messages on pre-token 503 error', () async {
      final adapter = _StaticAdapter((opts) {
        if (opts.path.endsWith('/coach/messages/stream')) {
          return ResponseBody.fromString(
            jsonEncode({'error': 'SSE temporarily unavailable'}),
            503,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'id': 333,
            'conversationId': 40,
            'role': 'assistant',
            'content': 'Respuesta fallback sin streaming',
            'source': 'LOCAL',
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api'))
        ..httpClientAdapter = adapter;
      final repo = CoachRepository(dio);

      final events = await repo.streamAsk('Hola').toList();
      expect(events, hasLength(1));
      expect(events.single.type, CoachStreamEventType.done);
      expect(events.single.message?.content, 'Respuesta fallback sin streaming');
    });

    testWidgets('PostCard Safety menu executes Block confirmation and Report sheet end-to-end', (tester) async {
      final fakeSocial = _FakeSocialRepository();
      final post = Post(
        id: 25,
        authorId: 9,
        authorUsername: 'troll',
        authorDisplayName: 'Usuario Molesto',
        postType: 'GENERAL',
        content: 'Contenido inapropiado',
        visibility: 'PUBLIC',
        createdAt: '2026-05-03T10:00:00Z',
      );

      await _pumpApp(
        tester,
        Scaffold(body: SingleChildScrollView(child: PostCard(post: post))),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(fakeSocial),
        ],
      );
      await tester.pumpAndSettle();

      // Report flow
      await tester.tap(find.byKey(const ValueKey('post-safety-menu-25')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reportar contenido'));
      await tester.pumpAndSettle();
      final submitReportBtn = find.byKey(const Key('safety_submit_report_btn'));
      expect(submitReportBtn, findsOneWidget);
      await tester.ensureVisible(submitReportBtn);
      await tester.tap(submitReportBtn);
      await tester.pumpAndSettle();
      expect(fakeSocial.lastReportReason, isNotNull);

      // Block flow
      await tester.tap(find.byKey(const ValueKey('post-safety-menu-25')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bloquear usuario'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bloquear'));
      await tester.pumpAndSettle();
      expect(fakeSocial.lastBlockedUserId, 9);

      expect(tester.takeException(), isNull);
    });

    testWidgets('PrSparkline paints safely for 0, 1, flat, and NaN/Infinity points', (tester) async {
      await _pumpApp(
        tester,
        const Scaffold(
          body: Column(
            children: [
              PrSparkline(points: [], color: AppTheme.success),
              PrSparkline(
                points: [PrSparklinePoint(date: '2026-05-01', estimated1RM: 100)],
                color: AppTheme.accent,
              ),
              PrSparkline(
                points: [
                  PrSparklinePoint(date: '2026-05-01', estimated1RM: 100),
                  PrSparklinePoint(date: '2026-05-02', estimated1RM: 100),
                  PrSparklinePoint(date: '2026-05-03', estimated1RM: double.nan),
                  PrSparklinePoint(date: '2026-05-04', estimated1RM: double.infinity),
                ],
                color: AppTheme.warning,
              ),
            ],
          ),
        ),
      );
      expect(find.byType(PrSparkline), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('ChallengesScreen renders 2-column desktop grid with stable ValueKeys', (tester) async {
      await _pumpApp(
        tester,
        const ChallengesScreen(),
        size: const Size(1280, 800),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          challengesProvider.overrideWith(
            (_) async => [
              Challenge(
                id: 1,
                title: 'Reto Volumen Mayo',
                description: 'Levanta 50 toneladas este mes',
                type: 'MONTHLY',
                scope: 'GLOBAL',
                participantCount: 42,
                joined: true,
                myProgress: 18000,
              ),
              Challenge(
                id: 2,
                title: 'Reto Consistencia',
                description: 'Completa 12 sesiones',
                type: 'MONTHLY',
                scope: 'GLOBAL',
                participantCount: 19,
                joined: false,
              ),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();
      final card1 = find.byKey(const ValueKey('challenge-1'));
      final card2 = find.byKey(const ValueKey('challenge-2'));
      expect(card1, findsOneWidget);
      expect(card2, findsOneWidget);
      // Verify 2-column horizontal arrangement on desktop!
      expect(tester.getTopLeft(card2).dx, greaterThan(tester.getTopLeft(card1).dx + 200));
      expect(tester.takeException(), isNull);
    });
  });

  // =========================================================================
  // 10. Adversarial Review Regression Tests (Wave 9E Deep Verification)
  // =========================================================================
  group('10. Adversarial Review Regressions (Recovery, Coach, Wellness, Chat, Safety, Stats)', () {
    testWidgets(
      'MuscleReadinessCountdownTimeline buckets real RecoveryService hoursUntilFresh & sheet avoids contradiction on 90% muscles',
      (tester) async {
        // Real RecoveryService exponential-decay math:
        // - BICEPS 90% => hoursUntilFresh: 0 (ready now!), hoursUntilFull: 28
        // - CHEST 75%  => hoursUntilFresh: 21 (En 24h), hoursUntilFull: 102
        // - QUADS 55%  => hoursUntilFresh: 44 (En 48h), hoursUntilFull: 125
        // - BACK 25%   => hoursUntilFresh: 65 (En 72h), hoursUntilFull: 145
        final recovery = Recovery(
          overall: 61,
          muscles: [
            MuscleRecovery(
              muscleGroup: 'BICEPS',
              recovery: 90,
              status: 'FRESH',
              hoursUntilFresh: 0,
              hoursUntilFull: 28,
              lastTrainedAt: DateTime.utc(2026, 5, 3, 12),
              recentSets: 4,
            ),
            const MuscleRecovery(
              muscleGroup: 'CHEST',
              recovery: 75,
              status: 'MODERATE',
              hoursUntilFresh: 21,
              hoursUntilFull: 102,
              recentSets: 10,
            ),
            const MuscleRecovery(
              muscleGroup: 'QUADRICEPS',
              recovery: 55,
              status: 'FATIGUED',
              hoursUntilFresh: 44,
              hoursUntilFull: 125,
              recentSets: 14,
            ),
            const MuscleRecovery(
              muscleGroup: 'BACK',
              recovery: 25,
              status: 'EXHAUSTED',
              hoursUntilFresh: 65,
              hoursUntilFull: 145,
              recentSets: 20,
            ),
          ],
          readinessSummary: const RecoverySummary(
            readyMuscles: 1,
            recoveringSoonMuscles: 2,
            fatiguedMuscles: 1,
          ),
        );

        await _pumpApp(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => SingleChildScrollView(
                child: MuscleReadinessCountdownTimeline(
                  recovery: recovery,
                  onMuscleTap: (m) =>
                      showMuscleRecoverySheet(context, m.muscleGroup, m),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // All 3 countdown buckets + Ready-today section MUST be populated on real backend math.
        expect(find.text('Músculos listos hoy'), findsOneWidget);
        expect(find.text('En 24h'), findsOneWidget);
        expect(find.text('En 48h'), findsOneWidget);
        expect(find.text('En 72h'), findsOneWidget);
        expect(find.text('2 recuperando'), findsOneWidget);

        // Tap 90%-recovered BICEPS chip -> sheet must say "Ya está listo" and NOT "Listo estimado: En ~28h".
        await tester.tap(find.textContaining('Bíceps').first);
        await tester.pumpAndSettle();
        expect(find.textContaining('Ya está listo'), findsOneWidget);
        expect(find.text('Recuperación 100% en 28h'), findsOneWidget);
        expect(find.textContaining('Listo estimado'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'CoachRepository.streamAsk decodes application/json directly & falls back on non-Dio pre-payload stream errors',
      () async {
        // Case A: server responds with 200 application/json directly -> decoded as done without calling /coach/messages.
        var askCalls = 0;
        final jsonAdapter = _StaticAdapter((opts) {
          if (opts.path.endsWith('/coach/messages')) {
            askCalls++;
          }
          return ResponseBody.fromString(
            jsonEncode({
              'id': 401,
              'conversationId': 12,
              'role': 'assistant',
              'content': 'Respuesta JSON directa',
              'source': 'LOCAL',
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json; charset=utf-8'],
            },
          );
        });
        final jsonRepo = CoachRepository(
          Dio(BaseOptions(baseUrl: 'https://test.local/api'))
            ..httpClientAdapter = jsonAdapter,
        );
        final directEvents = await jsonRepo.streamAsk('Hola').toList();
        expect(directEvents, hasLength(1));
        expect(directEvents.single.type, CoachStreamEventType.done);
        expect(directEvents.single.message?.content, 'Respuesta JSON directa');
        expect(askCalls, 0);

        // Case B: stream emits non-DioException before first chunk -> falls back to POST /coach/messages.
        final brokenStreamAdapter = _StaticAdapter((opts) {
          if (opts.path.endsWith('/coach/messages/stream')) {
            return ResponseBody(
              Stream<Uint8List>.error(StateError('socket broken mid-handshake')),
              200,
              headers: {
                Headers.contentTypeHeader: ['text/event-stream; charset=utf-8'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'id': 402,
              'conversationId': 13,
              'role': 'assistant',
              'content': 'Fallback tras error de stream',
              'source': 'LOCAL',
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });
        final fallbackRepo = CoachRepository(
          Dio(BaseOptions(baseUrl: 'https://test.local/api'))
            ..httpClientAdapter = brokenStreamAdapter,
        );
        final fbEvents = await fallbackRepo.streamAsk('Plan').toList();
        expect(fbEvents, hasLength(1));
        expect(fbEvents.single.type, CoachStreamEventType.done);
        expect(fbEvents.single.message?.content, 'Fallback tras error de stream');
      },
    );

    test('CoachChatNotifier meta(reset: true) clears stale partial tokens before local fallback', () async {
      final repo = _FakeCoachRepository()
        ..nextStreamEvents = [
          const CoachStreamEvent(
            type: CoachStreamEventType.meta,
            conversationId: 30,
            source: 'GROQ',
          ),
          const CoachStreamEvent(
            type: CoachStreamEventType.delta,
            token: 'Parcial truncado...',
          ),
          const CoachStreamEvent(
            type: CoachStreamEventType.meta,
            conversationId: 30,
            source: 'LOCAL_FALLBACK',
            reset: true,
          ),
          const CoachStreamEvent(
            type: CoachStreamEventType.delta,
            token: 'Respuesta limpia local',
          ),
          CoachStreamEvent(
            type: CoachStreamEventType.done,
            conversationId: 30,
            source: 'LOCAL_FALLBACK',
            message: CoachMessage(
              id: 500,
              conversationId: 30,
              role: 'assistant',
              content: 'Respuesta limpia local',
              source: 'LOCAL_FALLBACK',
              createdAt: DateTime(2026, 5, 4),
            ),
          ),
        ];

      final notifier = CoachChatNotifier(repo, autoLoad: false);
      addTearDown(notifier.dispose);

      await notifier.send('Hola');
      final lastMsg = notifier.state.valueOrNull!.messages.last;
      expect(lastMsg.content, 'Respuesta limpia local');
      expect(lastMsg.content, isNot(contains('Parcial truncado')));
    });

    testWidgets(
      'CoachScreen live Stop button keeps History/New Chat unlocked, START_MESOCYCLE_DAY maps route & animated Rename/ClearAll work without controller crash',
      (tester) async {
        final fakeCoach = _FakeCoachRepository()..holdStreamUntilCancel = true;

        await _pumpApp(
          tester,
          const CoachScreen(),
          size: const Size(390, 844),
          disableAnimations: false,
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            coachRepositoryProvider.overrideWithValue(fakeCoach),
          ],
        );
        // Pump explicit animation frames (Welcome hero runs a repeating glow animation).
        await tester.pump(const Duration(milliseconds: 300));

        // Send a message to trigger live SSE stream with Stop button.
        await tester.enterText(find.byType(TextField), 'Dame una rutina');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
        await tester.pump(const Duration(milliseconds: 80));

        // Stop button visible, AND History + New Chat buttons remain enabled!
        expect(find.byKey(const Key('coach_stop_streaming_btn')), findsOneWidget);
        final historyBtn = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.history_rounded),
        );
        final newChatBtn = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.add_comment_outlined),
        );
        expect(historyBtn.onPressed, isNotNull);
        expect(newChatBtn.onPressed, isNotNull);

        await tester.tap(find.byKey(const Key('coach_stop_streaming_btn')));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 300));
        expect(fakeCoach.streamCancelled, isTrue);

        // Open History sheet WITH animations enabled, rename a conversation -> zero disposed-controller crash!
        await tester.tap(find.byTooltip('Conversaciones guardadas'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.tap(find.byTooltip('Renombrar').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        final renameField = find.byKey(const Key('coach_rename_title_field'));
        await tester.enterText(renameField, 'Fuerza 5x5');
        await tester.tap(find.byKey(const Key('coach_rename_save_btn')));
        // Pump multiple intermediate frames during bottom-sheet exit transition!
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
        expect(fakeCoach.renamedId, 10);
        expect(fakeCoach.renamedTitle, 'Fuerza 5x5');

        // Clear all conversations via confirmation dialog.
        await tester.tap(find.text('Borrar todo'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.text('Borrar todo').last);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
        expect(fakeCoach.clearAllCalled, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CoachScreen START_MESOCYCLE_DAY action card resolves backend /workouts/new?routineId=42 to /routines/42',
      (tester) async {
        final fakeCoach = _FakeCoachRepository()
          ..historyMessages = [
            CoachMessage(
              id: 20,
              conversationId: 10,
              role: 'assistant',
              content: 'Tu sesión de hoy está lista.',
              source: 'LOCAL',
              actions: const [
                CoachActionCard(
                  type: 'START_MESOCYCLE_DAY',
                  title: 'Iniciar Empuje A',
                  description: 'Semana 1 · Día 1',
                  route: '/workouts/new?routineId=42',
                ),
              ],
              createdAt: DateTime(2026, 5, 4),
            ),
          ];

        await _pumpApp(
          tester,
          const CoachScreen(),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            coachRepositoryProvider.overrideWithValue(fakeCoach),
          ],
        );
        await tester.pumpAndSettle();

        final actionCard = find.byKey(
          const ValueKey('coach-action-START_MESOCYCLE_DAY-Iniciar Empuje A'),
        );
        await tester.ensureVisible(actionCard);
        await tester.tap(actionCard);
        await tester.pumpAndSettle();

        expect(find.text('RoutineStub:42'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'WellnessScreen awaits failed meal save with inline error, validates favorite presets, supports delete Undo & TDEE 4-digit birthYear',
      (tester) async {
        final fakeWellness = _FakeWellnessRepository()..failAddMeal = true;

        await _pumpApp(
          tester,
          const WellnessScreen(),
          size: const Size(412, 915),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            wellnessRepositoryProvider.overrideWithValue(fakeWellness),
            bodyMeasurementsProvider.overrideWith(
              (_) async => const BodyMeasurementOverview(history: []),
            ),
          ],
        );
        await tester.pumpAndSettle();

        // 1. Open Add Meal sheet via FAB -> fail server save -> sheet stays open with inline error & preserves input!
        await tester.tap(find.text('Añadir comida'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Nombre de la comida'),
          'Bowl Salmón',
        );
        await tester.tap(find.text('Guardar comida'));
        await tester.pumpAndSettle();

        expect(find.text('Error al guardar comida en el servidor'), findsOneWidget);
        expect(find.text('Bowl Salmón'), findsOneWidget);

        // 2. Toggle "Guardar como favorito" with invalid 1-char name & 0 kcal -> inline preset validation errors!
        fakeWellness.failAddMeal = false;
        final favSwitch = find.byKey(const Key('add_meal_save_favorite_switch'));
        await tester.ensureVisible(favSwitch);
        await tester.tap(favSwitch);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Nombre de la comida'),
          'A',
        );
        await tester.enterText(find.widgetWithText(TextField, 'Kcal'), '0');
        final saveBtn = find.text('Guardar comida');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        expect(find.text('Mínimo 2 caracteres para guardar favorito'), findsOneWidget);
        expect(find.text('Mínimo 1 kcal para guardar favorito'), findsOneWidget);

        // Fix inputs and save -> logs meal AND creates favorite preset!
        await tester.enterText(
          find.widgetWithText(TextField, 'Nombre de la comida'),
          'Avena Proteica',
        );
        await tester.enterText(find.widgetWithText(TextField, 'Kcal'), '380');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        expect(fakeWellness.createdPreset?.name, 'Avena Proteica');
        expect(fakeWellness.addMealCalls, 1);

        // 3. Delete logged meal -> confirm -> tap Undo ("Deshacer") -> re-logs meal!
        final scrollable = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first;
        final deleteBtn = find.byTooltip('Eliminar comida').first;
        await tester.scrollUntilVisible(
          deleteBtn,
          300,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Eliminar'));
        await tester.pumpAndSettle();
        expect(fakeWellness.deletedMealIds, contains(700));
        expect(find.text('Deshacer'), findsOneWidget);
        await tester.tap(find.text('Deshacer'));
        await tester.pumpAndSettle();
        expect(fakeWellness.addMealCalls, 2);

        // 4. TDEE calculator accepts 4-digit birthYear ("1995") and passes birthYear=1995, age=null.
        await tester.tap(find.byKey(const Key('wellness_tdee_appbar_btn')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('tdee_age_field')), '1995');
        final calcBtn = find.byKey(const Key('tdee_calculate_btn'));
        await tester.ensureVisible(calcBtn);
        await tester.tap(calcBtn);
        await tester.pumpAndSettle();
        expect(fakeWellness.lastTdeeBirthYear, 1995);
        expect(fakeWellness.lastTdeeAge, isNull);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DashboardScreen wellness bento tile shows honest "Sin comidas" when water > 0 and calories == 0',
      (tester) async {
        await _pumpApp(
          tester,
          const DashboardScreen(),
          size: const Size(390, 844),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            myProfileProvider.overrideWith(
              (_) async => UserProfile(
                id: 1,
                username: 'carlos',
                displayName: 'Carlos',
                createdAt: '2026-01-01T00:00:00Z',
                weeklyGoal: 4,
                onboardingCompleted: true,
              ),
            ),
            streakProvider.overrideWith(
              (_) async => Streak(currentStreak: 3, longestStreak: 10, multiplier: 1.2),
            ),
            weeklySummaryProvider.overrideWith(
              (_) async => WeeklySummary(
                totalWorkouts: 2,
                totalVolume: 8500,
                newPRs: const [],
                volumeChangePercent: 5.0,
                currentStreak: 3,
              ),
            ),
            myRanksProvider.overrideWith((_) async => const <UserRank>[]),
            personalRecordsProvider.overrideWith((_) async => const []),
            challengesProvider.overrideWith((_) async => const <Challenge>[]),
            progressProvider.overrideWith(
              (_) async => const Progress(
                level: LevelInfo(level: 4, totalXp: 1200, levelXp: 100, levelXpNeeded: 300),
                weekXp: 200,
                league: 'SILVER',
                leaguePosition: 5,
                leagueSize: 20,
              ),
            ),
            recoveryProvider.overrideWith(
              (_) async => const Recovery(overall: 85, muscles: []),
            ),
            currentBossProvider.overrideWith(
              (_) async => const BossFight(
                id: 1,
                weekStart: '2026-05-01',
                name: 'Titán de Hierro',
                title: 'Guardián',
                theme: 'FIRE',
                maxHp: 50000,
                currentHp: 21400,
                hpPercent: 42.8,
                defeated: false,
                rewardXp: 350,
                totalContributors: 8,
                myDamage: 4800,
              ),
            ),
            myOrganizationsProvider.overrideWith((_) async => const <OrganizationSummary>[]),
            activeOrganizationProvider.overrideWith((_) => null),
            activeProgramProvider.overrideWith((_) async => null as TrainingProgram?),
            activeWorkoutProvider.overrideWith(
              (ref) => ActiveWorkoutNotifier(ref, loggedIn: false),
            ),
            wellnessOverviewProvider.overrideWith(
              (_) async => WellnessOverview(
                today: DailyWellness(
                  date: '2026-05-04',
                  waterMl: 500,
                  waterTargetMl: 2500,
                  caloriesConsumed: 0,
                  caloriesTarget: 2400,
                  proteinG: 0,
                  proteinTargetG: 160,
                  carbsG: 0,
                  carbsTargetG: 260,
                  fatG: 0,
                  fatTargetG: 70,
                  sleepHours: 0,
                  energyLevel: 3,
                  stressLevel: 2,
                  steps: 0,
                  readinessScore: 70,
                  readinessLabel: '',
                  wellbeingCheckInLogged: false,
                ),
                meals: const [],
                recentDays: const [],
                coachInsight: '',
              ),
            ),
          ],
        );
        await tester.pumpAndSettle();

        expect(find.text('0.5L agua · Sin comidas'), findsOneWidget);
        expect(find.textContaining('0 kcal'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ChatScreen isolates markAsRead failure, blocks stale history across peer switches & enforces read-receipt contrast on cyan BrandTheme',
      (tester) async {
        final fakeChat = _FakeChatRepository()..failMarkAsRead = true;
        final peerACompleter = Completer<List<ChatMessage>>();
        fakeChat.pendingGetMessages[2] = peerACompleter;
        fakeChat.pages['3:0'] = [
          ChatMessage(
            id: 201,
            senderId: 1,
            senderUsername: 'carlos',
            receiverId: 3,
            content: 'Mensaje de peer B leído',
            isRead: true,
            createdAt: '2026-05-04T10:00:00Z',
          ),
        ];

        final peerIdNotifier = ValueNotifier<int>(2);
        addTearDown(peerIdNotifier.dispose);

        final cyanBrand = BrandTheme.fromColors(
          primary: AppTheme.accent,
          secondary: AppTheme.primary,
          isWhiteLabeled: true,
          clubName: 'CyanClub',
        );

        await _pumpApp(
          tester,
          ValueListenableBuilder<int>(
            valueListenable: peerIdNotifier,
            builder: (_, peerId, __) => ChatScreen(otherUserId: peerId),
          ),
          brandTheme: cyanBrand,
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            chatRepositoryProvider.overrideWithValue(fakeChat),
            userProfileProvider(2).overrideWith(
              (_) async => UserProfile(
                id: 2,
                username: 'peer_a',
                displayName: 'Peer A',
                createdAt: '2026-01-01T00:00:00Z',
              ),
            ),
            userProfileProvider(3).overrideWith(
              (_) async => UserProfile(
                id: 3,
                username: 'peer_b',
                displayName: 'Peer B',
                createdAt: '2026-01-01T00:00:00Z',
              ),
            ),
          ],
        );

        // Switch from Peer A (2) to Peer B (3) BEFORE Peer A's history completes!
        peerIdNotifier.value = 3;
        await tester.pumpAndSettle();

        // Now resolve stale Peer A response -> must NOT bleed into Peer B's chat!
        peerACompleter.complete([
          ChatMessage(
            id: 101,
            senderId: 2,
            senderUsername: 'peer_a',
            receiverId: 1,
            content: 'MENSAJE STALE DE PEER A',
            isRead: false,
            createdAt: '2026-05-04T09:50:00Z',
          ),
        ]);
        await tester.pumpAndSettle();

        // Peer B message renders despite markAsRead throwing!
        expect(find.text('Mensaje de peer B leído'), findsOneWidget);
        expect(find.text('MENSAJE STALE DE PEER A'), findsNothing);
        expect(fakeChat.markAsReadCalls, greaterThanOrEqualTo(1));

        // Read-receipt icon on cyan brand primary bubble MUST NOT use invisible AppTheme.accent!
        final receiptIcon = tester.widget<Icon>(find.byIcon(Icons.done_all_rounded));
        expect(
          contrastRatio(receiptIcon.color!, cyanBrand.primary),
          greaterThanOrEqualTo(3.0),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('showBlockedUsersSheet unblocks user and transitions to empty state', (tester) async {
      final fakeSocial = _FakeSocialRepository();

      await _pumpApp(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showBlockedUsersSheet(context),
                child: const Text('Abrir bloqueados'),
              ),
            ),
          ),
        ),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(fakeSocial),
        ],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Abrir bloqueados'));
      await tester.pumpAndSettle();
      expect(find.text('Spammer Cuenta'), findsOneWidget);

      await tester.tap(find.text('Desbloquear'));
      await tester.pumpAndSettle();
      expect(fakeSocial.lastUnblockedUserId, 8);
      expect(find.text('No tienes ningún usuario bloqueado.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'StatsScreen surfaces honest error when IO PNG export returns null & PrSparkline repaints on same-length value changes',
      (tester) async {
        var exportAttempted = false;
        ReportExporter.pngExporterOverride = (_, __) async {
          exportAttempted = true;
          return null;
        };
        addTearDown(() => ReportExporter.pngExporterOverride = null);

        final prs = [
          PersonalRecord(
            exerciseId: 1,
            exerciseName: 'Press Banca',
            muscleGroup: 'CHEST',
            best1RM: 120.0,
            maxWeight: 110.0,
            maxReps: 3,
            sparkline: const [
              PrSparklinePoint(date: '2026-04-01', estimated1RM: 100.0),
              PrSparklinePoint(date: '2026-05-01', estimated1RM: 120.0),
            ],
          ),
        ];

        await _pumpApp(
          tester,
          const StatsScreen(),
          size: const Size(412, 915),
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            weeklySummaryProvider.overrideWith(
              (_) async => WeeklySummary(
                totalWorkouts: 2,
                totalVolume: 10000,
                newPRs: const ['Press Banca'],
                volumeChangePercent: 5.0,
                currentStreak: 2,
              ),
            ),
            weeklyVolumeProvider.overrideWith(
              (_) async => [VolumeData(weekLabel: 'S1', totalVolume: 10000)],
            ),
            muscleDistributionProvider.overrideWith(
              (_) async => [
                MuscleDistribution(muscleGroup: 'CHEST', volume: 10000, percentage: 100),
              ],
            ),
            trainingHeatmapProvider.overrideWith(
              (_) async => const TrainingHeatmap(
                weeks: 16,
                totalWorkouts: 5,
                activeDays: 5,
                longestStreakInWindow: 3,
                totalVolumeKg: 25000,
                days: [],
              ),
            ),
            strengthStandardsProvider.overrideWith(
              (_) async => const StrengthStandards(
                bodyWeightKg: 80,
                overallScore: 70,
                overallTier: 'INTERMEDIATE',
                powerTotalKg: 400,
                dotsScore: 280,
              ),
            ),
            personalRecordsProvider.overrideWith((_) async => prs),
          ],
        );
        await tester.pumpAndSettle();

        final shareBtn = find.byKey(const Key('pr_share_btn_1'));
        await tester.ensureVisible(shareBtn);
        await tester.pumpAndSettle();
        await tester.tap(shareBtn);
        await tester.pumpAndSettle();

        final exportBtn = find.byKey(const Key('pr_export_png_btn'));
        await tester.ensureVisible(exportBtn);
        await tester.runAsync(() async {
          await tester.tap(exportBtn);
          await waitUntil(() => exportAttempted);
        });
        await tester.pumpAndSettle();

        expect(
          find.text('No se pudo guardar la imagen PNG en este dispositivo'),
          findsOneWidget,
        );
        expect(find.textContaining('exportada correctamente'), findsNothing);

        // Verify PrSparkline CustomPainter repaints when values change with the same list length!
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: PrSparkline(
                points: [
                  PrSparklinePoint(date: '2026-04-01', estimated1RM: 100),
                  PrSparklinePoint(date: '2026-05-01', estimated1RM: 110),
                ],
                color: AppTheme.success,
              ),
            ),
          ),
        );
        final painterBefore = tester
            .widget<CustomPaint>(
              find.descendant(
                of: find.byType(PrSparkline),
                matching: find.byType(CustomPaint),
              ),
            )
            .painter!;

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: PrSparkline(
                points: [
                  PrSparklinePoint(date: '2026-04-01', estimated1RM: 100),
                  PrSparklinePoint(date: '2026-05-01', estimated1RM: 135),
                ],
                color: AppTheme.success,
              ),
            ),
          ),
        );
        final painterAfter = tester
            .widget<CustomPaint>(
              find.descendant(
                of: find.byType(PrSparkline),
                matching: find.byType(CustomPaint),
              ),
            )
            .painter!;
        expect(painterAfter.shouldRepaint(painterBefore), isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
