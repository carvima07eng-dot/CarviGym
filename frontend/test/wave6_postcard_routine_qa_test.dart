import 'dart:io';

import 'package:carvigym/config/theme.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/models/program.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/models/social.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/program_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/repositories/routine_repository.dart';
import 'package:carvigym/repositories/social_repository.dart';
import 'package:carvigym/screens/program/mesocycle_planner_screen.dart';
import 'package:carvigym/screens/routine/routine_detail_screen.dart';
import 'package:carvigym/widgets/social/post_card.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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

class _FakeAuthRepo extends AuthRepository {
  final int myId;
  _FakeAuthRepo(this.myId) : super(Dio(), const FlutterSecureStorage());

  @override
  Future<int?> getUserId() async => myId;

  @override
  Future<String?> getToken() async => 'fake.jwt.token';

  @override
  Future<String?> getUsername() async => 'user_$myId';

  @override
  Future<String?> getRefreshToken() async => 'fake.refresh.token';
}

class _FixedAuthNotifier extends AuthNotifier {
  _FixedAuthNotifier(Ref ref, int userId, {String username = 'user'})
      : super(ref, _FakeAuthRepo(userId)) {
    state = AsyncValue.data(
      AuthResponse(
        accessToken: 'fake.access',
        refreshToken: 'fake.refresh',
        userId: userId,
        username: username,
      ),
    );
  }
}

class _IdleWorkoutNotifier extends ActiveWorkoutNotifier {
  int startCalls = 0;
  int? lastRoutineId;

  _IdleWorkoutNotifier(super.ref) : super(loggedIn: false) {
    state = const AsyncValue.data(null);
  }

  @override
  Future<void> start({Routine? routine, List<PlannedExercise>? plan, int? routineId}) async {
    startCalls++;
    lastRoutineId = routineId;
  }
}

class _FakeSocialRepo extends SocialRepository {
  final List<Comment> comments;
  final List<int> deletedIds = [];
  bool failNextDelete = false;
  int _nextId = 900;

  _FakeSocialRepo(List<Comment> initialComments)
      : comments = List<Comment>.from(initialComments),
        super(Dio());

  @override
  Future<PagedResponse<Comment>> getCommentsPaged(
    int postId, {
    int page = 0,
    int size = 20,
  }) async =>
      PagedResponse<Comment>(
        content: List<Comment>.unmodifiable(comments),
        page: page,
        size: size,
        totalElements: comments.length,
        totalPages: 1,
        last: true,
      );

  @override
  Future<List<Comment>> getComments(int postId) async =>
      List<Comment>.unmodifiable(comments);

  @override
  Future<Comment> addComment(int postId, String content) async {
    final created = Comment(
      id: _nextId++,
      authorId: 1,
      authorUsername: 'carlos',
      authorDisplayName: 'Carlos Rivera',
      content: content,
      createdAt: DateTime.now().toIso8601String(),
    );
    comments.add(created);
    return created;
  }

  @override
  Future<void> deleteComment(int commentId) async {
    if (failNextDelete) {
      failNextDelete = false;
      throw DioException(
        requestOptions: RequestOptions(path: '/social/comments/$commentId'),
        response: Response(
          requestOptions: RequestOptions(path: '/social/comments/$commentId'),
          statusCode: 500,
          data: {'message': 'No se pudo eliminar el comentario'},
        ),
        type: DioExceptionType.badResponse,
      );
    }
    deletedIds.add(commentId);
    comments.removeWhere((c) => c.id == commentId);
  }
}

class _FakeRoutineRepo extends RoutineRepository {
  final List<int> deletedRoutineIds = [];
  bool failNextDelete = false;

  _FakeRoutineRepo() : super(Dio());

  @override
  Future<void> deleteRoutine(int id) async {
    if (failNextDelete) {
      failNextDelete = false;
      throw DioException(
        requestOptions: RequestOptions(path: '/routines/$id'),
        response: Response(
          requestOptions: RequestOptions(path: '/routines/$id'),
          statusCode: 500,
          data: {'message': 'Error al eliminar la rutina'},
        ),
        type: DioExceptionType.badResponse,
      );
    }
    deletedRoutineIds.add(id);
  }
}

Routine _coachAssignedRoutine({
  int id = 2,
  int creatorId = 1,
  String creatorUsername = 'carlos',
  int assignedByUserId = 99,
  String? assignedByName = 'Coach Marta',
  String? assignedByOrgName = 'Titan Club',
}) =>
    Routine(
      id: id,
      creatorId: creatorId,
      creatorUsername: creatorUsername,
      name: 'Fuerza Base Fase 1',
      description: 'Bloque de fuerza principal con foco en sentadilla.',
      assignedByUserId: assignedByUserId,
      assignedByName: assignedByName,
      assignedByOrgId: 10,
      assignedByOrgName: assignedByOrgName,
      coachNote: 'Controla 3 segundos la bajada en sentadilla.',
      targetDaysPerWeek: 4,
      exercises: [
        RoutineExercise(
          id: 1,
          exerciseId: 13,
          exerciseName: 'Sentadilla con barra',
          muscleGroup: 'QUADRICEPS',
          orderIndex: 0,
          targetSets: 4,
          targetReps: '6',
          targetWeight: 90,
          restSeconds: 150,
        ),
      ],
    );

Post _samplePost({int id = 42, int commentsCount = 2}) => Post(
      id: id,
      authorId: 2,
      authorUsername: 'mario',
      authorDisplayName: 'Mario López',
      content: 'Buena sesión de empujes hoy.',
      postType: 'WORKOUT_SUMMARY',
      visibility: 'PUBLIC',
      likesCount: 5,
      commentsCount: commentsCount,
      likedByMe: false,
      createdAt: DateTime.now().toIso8601String(),
    );

Comment _sampleComment({required int id, int authorId = 1, String content = 'Gran trabajo!'}) =>
    Comment(
      id: id,
      authorId: authorId,
      authorUsername: authorId == 1 ? 'carlos' : 'mario',
      authorDisplayName: authorId == 1 ? 'Carlos Rivera' : 'Mario López',
      content: content,
      createdAt: DateTime.now().toIso8601String(),
    );

Future<void> _pumpViewport(
  WidgetTester tester,
  Widget child, {
  List<Override> overrides = const [],
  Size logicalSize = const Size(390, 844),
  double textScale = 1.0,
  BrandTheme? brand,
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
            disableAnimations: true,
          ),
          child: w!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpRouterViewport(
  WidgetTester tester,
  GoRouter router, {
  List<Override> overrides = const [],
  Size logicalSize = const Size(390, 844),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = Size(logicalSize.width * 2, logicalSize.height * 2);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(
        theme: AppTheme.darkTheme,
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: w!,
        ),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    timeago.setLocaleMessages('es', timeago.EsMessages());
  });

  group('H8 — PostCard syncs _commentsCount on comment deletion', () {
    testWidgets('decrements displayed comments count when CommentsSheet deletes a comment',
        (tester) async {
      final fakeSocial = _FakeSocialRepo([
        _sampleComment(id: 101, authorId: 1, content: 'Mi comentario propio'),
        _sampleComment(id: 102, authorId: 2, content: 'Comentario de otro usuario'),
      ]);

      await _pumpViewport(
        tester,
        Scaffold(body: SingleChildScrollView(child: PostCard(post: _samplePost(commentsCount: 2)))),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(fakeSocial),
        ],
      );

      expect(find.text('2'), findsOneWidget);
      final countText = tester.widget<Text>(find.text('2'));
      expect(countText.style?.fontFeatures, contains(const FontFeature.tabularFigures()));

      // Verify preserved Wave 6D-1 Pressable semantics & radius, then open CommentsSheet
      final commentsBtn = find.byWidgetPredicate(
        (w) =>
            w is Pressable &&
            w.semanticLabel == 'Ver comentarios' &&
            w.borderRadius == BorderRadius.circular(10),
      );
      expect(commentsBtn, findsOneWidget);
      await tester.tap(commentsBtn);
      await tester.pumpAndSettle();

      expect(find.text('Mi comentario propio'), findsOneWidget);
      expect(find.byTooltip('Eliminar comentario'), findsOneWidget);

      // Delete own comment -> CommentsSheet invokes onCommentDeleted -> PostCard decrements 2 -> 1
      await tester.tap(find.byTooltip('Eliminar comentario'));
      await tester.pumpAndSettle();

      expect(fakeSocial.deletedIds, [101]);
      expect(find.text('Mi comentario propio'), findsNothing);

      // Dismiss bottom sheet and confirm updated count on PostCard
      Navigator.of(tester.element(find.text('Comentarios'))).pop();
      await tester.pumpAndSettle();

      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('clamps comments count at 0 (never negative) and does not decrement on delete failure',
        (tester) async {
      final fakeSocial = _FakeSocialRepo([
        _sampleComment(id: 201, authorId: 1, content: 'Comentario con contador desfasado'),
      ])
        ..failNextDelete = true;

      // Simulate stale post.commentsCount == 0 while server actually has 1 deletable comment
      await _pumpViewport(
        tester,
        Scaffold(body: SingleChildScrollView(child: PostCard(post: _samplePost(commentsCount: 0)))),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(fakeSocial),
        ],
      );

      expect(find.text('0'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chat_bubble_outline_rounded));
      await tester.pumpAndSettle();

      // First delete fails -> count stays 0, comment stays visible
      await tester.tap(find.byTooltip('Eliminar comentario'));
      await tester.pumpAndSettle();
      expect(fakeSocial.deletedIds, isEmpty);
      expect(find.text('Comentario con contador desfasado'), findsOneWidget);

      // Second delete succeeds -> onCommentDeleted fires, clamped to 0 (never -1)
      await tester.tap(find.byTooltip('Eliminar comentario'));
      await tester.pumpAndSettle();
      expect(fakeSocial.deletedIds, [201]);

      Navigator.of(tester.element(find.text('Comentarios'))).pop();
      await tester.pumpAndSettle();

      expect(find.text('0'), findsOneWidget);
      expect(find.text('-1'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets(
        'safely ignores onCommentDeleted if PostCard unmounts while root-navigator CommentsSheet is open',
        (tester) async {
      final fakeSocial = _FakeSocialRepo([
        _sampleComment(id: 301, authorId: 1, content: 'Comentario huérfano'),
      ]);
      final showCard = ValueNotifier<bool>(true);
      addTearDown(showCard.dispose);

      await _pumpViewport(
        tester,
        Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: showCard,
            builder: (_, visible, __) => visible
                ? SingleChildScrollView(child: PostCard(post: _samplePost(commentsCount: 1)))
                : const SizedBox.shrink(),
          ),
        ),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(fakeSocial),
        ],
      );

      await tester.tap(find.byIcon(Icons.chat_bubble_outline_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Comentario huérfano'), findsOneWidget);

      // Unmount PostCard underneath while CommentsSheet stays open on root navigator
      showCard.value = false;
      await tester.pumpAndSettle();
      expect(find.byType(PostCard), findsNothing);

      // Deleting comment fires onCommentDeleted -> mounted guard prevents setState-after-dispose
      await tester.tap(find.byTooltip('Eliminar comentario'));
      await tester.pumpAndSettle();

      expect(fakeSocial.deletedIds, [301]);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets(
        'ignores stale Post A comment add/delete callbacks if PostCard state is reused for Post B',
        (tester) async {
      final fakeSocial = _FakeSocialRepo([
        _sampleComment(id: 401, authorId: 1, content: 'Comentario en Post A'),
      ]);
      final activePost = ValueNotifier<Post>(_samplePost(id: 42, commentsCount: 2));
      addTearDown(activePost.dispose);

      await _pumpViewport(
        tester,
        Scaffold(
          body: ValueListenableBuilder<Post>(
            valueListenable: activePost,
            // Intentionally unkeyed PostCard to exercise State reuse across post IDs
            builder: (_, post, __) => SingleChildScrollView(child: PostCard(post: post)),
          ),
        ),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(fakeSocial),
        ],
      );

      expect(find.text('2'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.chat_bubble_outline_rounded));
      await tester.pumpAndSettle();

      // Swap widget.post in-place to Post B (id: 99, commentsCount: 7) while Post A sheet is open
      activePost.value = _samplePost(id: 99, commentsCount: 7);
      await tester.pumpAndSettle();

      final commentsBtn = find.byWidgetPredicate(
        (w) => w is Pressable && w.semanticLabel == 'Ver comentarios',
      );

      // 1. Delete comment on Post A -> Post B's count MUST stay 7 (NOT decrement to 6)
      await tester.tap(find.byTooltip('Eliminar comentario'));
      await tester.pumpAndSettle();
      expect(fakeSocial.deletedIds, [401]);
      expect(find.descendant(of: commentsBtn, matching: find.text('7')), findsOneWidget);

      // 2. Add comment on Post A -> Post B's count MUST still stay 7 (NOT increment to 8)
      await tester.enterText(find.byType(TextField), 'Nuevo comentario en Post A');
      await tester.tap(find.byTooltip('Enviar comentario'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: commentsBtn, matching: find.text('7')), findsOneWidget);

      Navigator.of(tester.element(find.text('Comentarios'))).pop();
      await tester.pumpAndSettle();

      expect(find.descendant(of: commentsBtn, matching: find.text('7')), findsOneWidget);
      expect(find.descendant(of: commentsBtn, matching: find.text('6')), findsNothing);
      expect(find.descendant(of: commentsBtn, matching: find.text('8')), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('H6 — RoutineDetailScreen coach preview vs client view', () {
    testWidgets(
        'coach viewing client assigned routine hides Start & self-chat and shows preview banner without overflow',
        (tester) async {
      final routine = _coachAssignedRoutine(
        id: 2,
        creatorId: 1,
        creatorUsername: 'carlos',
        assignedByUserId: 99,
        assignedByName: 'Coach Marta',
        assignedByOrgName: 'Titan Club',
      );

      await _pumpViewport(
        tester,
        const RoutineDetailScreen(routineId: 2),
        logicalSize: const Size(320, 568),
        textScale: 1.25,
        overrides: [
          authStateProvider.overrideWith((ref) => _FixedAuthNotifier(ref, 99, username: 'coach_marta')),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          routineDetailProvider(2).overrideWith((ref) async => routine),
        ],
      );

      // Coach sees personalized attribution for self and NO self-chat button
      expect(find.text('Asignada por ti como entrenador (Titan Club)'), findsOneWidget);
      expect(find.textContaining('Chatear con'), findsNothing);
      expect(find.byTooltip('Eliminar rutina'), findsNothing);

      // Scroll to bottom CTA area -> preview banner shown, Start & Import both hidden
      final previewFinder = find.text('Vista previa de rutina asignada al cliente');
      await tester.scrollUntilVisible(previewFinder, 200, scrollable: find.byType(Scrollable).first);
      expect(previewFinder, findsOneWidget);
      expect(find.textContaining('@carlos'), findsOneWidget);
      expect(find.text('Empezar esta rutina'), findsNothing);
      expect(find.text('Importar a mis rutinas'), findsNothing);
      expect(tester.takeException(), isNull);

      await _unmount(tester);
    });

    testWidgets(
        'coach preview without org shows clean attribution and peer coach does not see Start/Import',
        (tester) async {
      final noOrgRoutine = _coachAssignedRoutine(
        id: 3,
        creatorId: 1,
        creatorUsername: 'carlos',
        assignedByUserId: 99,
        assignedByName: 'Coach Marta',
        assignedByOrgName: null,
      );

      // 1. Assigning coach without org
      await _pumpViewport(
        tester,
        const RoutineDetailScreen(routineId: 3),
        overrides: [
          currentUserIdProvider.overrideWithValue(99),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          routineDetailProvider(3).overrideWith((ref) async => noOrgRoutine),
        ],
      );
      expect(find.text('Asignada por ti como entrenador'), findsOneWidget);
      expect(find.textContaining('Chatear con'), findsNothing);
      await _unmount(tester);

      // 2. Peer coach / org admin (id 50) viewing client's routine assigned by Coach Marta (id 99)
      await _pumpViewport(
        tester,
        const RoutineDetailScreen(routineId: 3),
        overrides: [
          currentUserIdProvider.overrideWithValue(50),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          routineDetailProvider(3).overrideWith((ref) async => noOrgRoutine),
        ],
      );
      expect(find.text('Asignada por el entrenador · Coach Marta'), findsOneWidget);
      expect(find.text('Vista previa de rutina asignada al cliente'), findsOneWidget);
      expect(find.text('Empezar esta rutina'), findsNothing);
      expect(find.text('Importar a mis rutinas'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets(
        'client viewing their coach-assigned routine still sees Start CTA and coach chat navigation',
        (tester) async {
      final routine = _coachAssignedRoutine(
        id: 2,
        creatorId: 1,
        creatorUsername: 'carlos',
        assignedByUserId: 99,
        assignedByName: 'Coach Marta',
        assignedByOrgName: 'Titan Club',
      );
      late _IdleWorkoutNotifier workoutNotifier;
      String? pushedRoute;

      final router = GoRouter(
        initialLocation: '/routines/2',
        routes: [
          GoRoute(
            path: '/routines/2',
            builder: (_, __) => const RoutineDetailScreen(routineId: 2),
          ),
          GoRoute(
            path: '/chat/:userId',
            builder: (_, state) {
              pushedRoute = '/chat/${state.pathParameters['userId']}';
              return const Scaffold(body: Text('CHAT_SCREEN'));
            },
          ),
          GoRoute(
            path: '/workout',
            builder: (_, __) {
              pushedRoute = '/workout';
              return const Scaffold(body: Text('WORKOUT_SCREEN'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await _pumpRouterViewport(
        tester,
        router,
        overrides: [
          authStateProvider.overrideWith((ref) => _FixedAuthNotifier(ref, 1, username: 'carlos')),
          activeWorkoutProvider.overrideWith((ref) => workoutNotifier = _IdleWorkoutNotifier(ref)),
          routineDetailProvider(2).overrideWith((ref) async => routine),
        ],
      );

      expect(find.text('Asignada por tu entrenador · Coach Marta (Titan Club)'), findsOneWidget);
      expect(find.text('Chatear con Coach Marta'), findsOneWidget);
      expect(find.text('Vista previa de rutina asignada al cliente'), findsNothing);
      expect(find.text('Importar a mis rutinas'), findsNothing);

      // Tap chat CTA -> navigates to coach chat
      await tester.tap(find.text('Chatear con Coach Marta'));
      await tester.pumpAndSettle();
      expect(pushedRoute, '/chat/99');

      // Pop back and start the routine
      router.pop();
      await tester.pumpAndSettle();

      final startFinder = find.text('Empezar esta rutina');
      await tester.scrollUntilVisible(startFinder, 200, scrollable: find.byType(Scrollable).first);
      expect(startFinder, findsOneWidget);
      await tester.tap(startFinder);
      await tester.pumpAndSettle();

      expect(workoutNotifier.startCalls, 1);
      expect(workoutNotifier.lastRoutineId, 2);
      expect(pushedRoute, '/workout');
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('public non-assigned routine by another user still renders Import CTA',
        (tester) async {
      final publicRoutine = Routine(
        id: 55,
        creatorId: 7,
        creatorUsername: 'atleta_pro',
        name: 'Torso Pierna Público',
        isPublic: true,
        exercises: [
          RoutineExercise(
            exerciseId: 1,
            exerciseName: 'Press de Banca',
            muscleGroup: 'CHEST',
            orderIndex: 0,
            targetSets: 4,
            targetReps: '8',
          ),
        ],
      );

      await _pumpViewport(
        tester,
        const RoutineDetailScreen(routineId: 55),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          routineDetailProvider(55).overrideWith((ref) async => publicRoutine),
        ],
      );

      final importFinder = find.text('Importar a mis rutinas');
      await tester.scrollUntilVisible(importFinder, 200, scrollable: find.byType(Scrollable).first);
      expect(importFinder, findsOneWidget);
      expect(find.text('Empezar esta rutina'), findsNothing);
      expect(find.text('Vista previa de rutina asignada al cliente'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets(
        'degenerate self-assigned routine allows Start while hiding self-chat and preview banner',
        (tester) async {
      final selfAssigned = _coachAssignedRoutine(
        id: 4,
        creatorId: 99,
        creatorUsername: 'coach_marta',
        assignedByUserId: 99,
        assignedByName: 'Coach Marta',
        assignedByOrgName: 'Titan Club',
      );

      await _pumpViewport(
        tester,
        const RoutineDetailScreen(routineId: 4),
        overrides: [
          currentUserIdProvider.overrideWithValue(99),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          routineDetailProvider(4).overrideWith((ref) async => selfAssigned),
        ],
      );

      expect(find.text('Asignada por ti como entrenador (Titan Club)'), findsOneWidget);
      expect(find.textContaining('Chatear con'), findsNothing);
      expect(find.byTooltip('Eliminar rutina'), findsOneWidget);

      final startFinder = find.text('Empezar esta rutina');
      await tester.scrollUntilVisible(startFinder, 200, scrollable: find.byType(Scrollable).first);
      expect(startFinder, findsOneWidget);
      expect(find.text('Vista previa de rutina asignada al cliente'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets(
        'null currentUserId renders consistent neutral attribution without chat CTA or Start',
        (tester) async {
      final routine = _coachAssignedRoutine(
        id: 5,
        creatorId: 1,
        creatorUsername: 'carlos',
        assignedByUserId: 99,
        assignedByName: 'Coach Marta',
        assignedByOrgName: 'Titan Club',
      );

      await _pumpViewport(
        tester,
        const RoutineDetailScreen(routineId: 5),
        overrides: [
          currentUserIdProvider.overrideWithValue(null),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          routineDetailProvider(5).overrideWith((ref) async => routine),
        ],
      );

      expect(find.text('Asignada por el entrenador · Coach Marta (Titan Club)'), findsOneWidget);
      expect(find.textContaining('Asignada por tu entrenador'), findsNothing);
      expect(find.textContaining('Chatear con'), findsNothing);
      expect(find.byTooltip('Eliminar rutina'), findsNothing);

      final previewFinder = find.text('Vista previa de rutina asignada al cliente');
      await tester.scrollUntilVisible(previewFinder, 200, scrollable: find.byType(Scrollable).first);
      expect(previewFinder, findsOneWidget);
      expect(find.text('Empezar esta rutina'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets(
        'preview banner lifts low-luminance white-label secondary contrast and handles empty username',
        (tester) async {
      final blankUserRoutine = _coachAssignedRoutine(
        id: 6,
        creatorId: 1,
        creatorUsername: '   ',
        assignedByUserId: 99,
        assignedByName: 'Coach Marta',
        assignedByOrgName: 'Dark Club',
      );
      // Direct BrandTheme with intentionally dark secondary to verify contrast lift on AppTheme.surface
      const rawDarkBrand = BrandTheme(
        primary: Color(0xFF7C5CFF),
        secondary: Color(0xFF1A1A2E),
        onPrimary: Colors.white,
        onBrandGradient: Colors.white,
        brandGradient: AppTheme.brandGradient,
        heroGradient: LinearGradient(colors: [AppTheme.cardHigh, AppTheme.surface]),
        isWhiteLabeled: true,
        clubName: 'Dark Club',
      );

      await _pumpViewport(
        tester,
        const RoutineDetailScreen(routineId: 6),
        brand: rawDarkBrand,
        overrides: [
          currentUserIdProvider.overrideWithValue(99),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          routineDetailProvider(6).overrideWith((ref) async => blankUserRoutine),
        ],
      );

      final bannerFinder = find.byKey(const Key('coach_routine_preview_banner'));
      await tester.scrollUntilVisible(bannerFinder, 200, scrollable: find.byType(Scrollable).first);
      expect(bannerFinder, findsOneWidget);
      expect(find.text('Solo el cliente puede iniciar esta sesión'), findsOneWidget);
      expect(find.textContaining('@'), findsNothing);

      final previewIcon = tester.widget<Icon>(
        find.descendant(of: bannerFinder, matching: find.byIcon(Icons.visibility_rounded)),
      );
      expect(
        contrastRatio(previewIcon.color!, AppTheme.surface),
        greaterThanOrEqualTo(3.2),
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('M2 — RoutineDetailScreen._delete invalidates mesocycle program providers', () {
    testWidgets(
        'deleting an owned routine invalidates activeProgramProvider, programsProvider & programDetailProvider',
        (tester) async {
      final fakeRoutineRepo = _FakeRoutineRepo();
      var activeProgramFetches = 0;
      var programsFetches = 0;
      var programDetailFetches = 0;
      var myRoutinesFetches = 0;

      final ownedRoutine = Routine(
        id: 10,
        creatorId: 1,
        creatorUsername: 'carlos',
        name: 'Día 1 Empuje Mesociclo',
        exercises: [
          RoutineExercise(
            exerciseId: 1,
            exerciseName: 'Press de Banca',
            muscleGroup: 'CHEST',
            orderIndex: 0,
            targetSets: 4,
            targetReps: '8',
          ),
        ],
      );
      const sampleProgram = TrainingProgram(id: 7, userId: 1, name: 'Bloque Hipertrofia');

      final router = GoRouter(
        initialLocation: '/programs',
        routes: [
          GoRoute(
            path: '/programs',
            builder: (_, __) => Consumer(
              builder: (context, ref, _) {
                // Keep all program providers watched just like MesocyclePlannerScreen underneath
                ref.watch(activeProgramProvider);
                ref.watch(programsProvider);
                ref.watch(programDetailProvider(7));
                ref.watch(myRoutinesProvider);
                return Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () => context.push('/routines/10'),
                      child: const Text('Abrir rutina'),
                    ),
                  ),
                );
              },
            ),
          ),
          GoRoute(
            path: '/routines/10',
            builder: (_, __) => const RoutineDetailScreen(routineId: 10),
          ),
        ],
      );
      addTearDown(router.dispose);

      await _pumpRouterViewport(
        tester,
        router,
        overrides: [
          authStateProvider.overrideWith((ref) => _FixedAuthNotifier(ref, 1, username: 'carlos')),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          routineRepositoryProvider.overrideWithValue(fakeRoutineRepo),
          routineDetailProvider(10).overrideWith((ref) async => ownedRoutine),
          myRoutinesProvider.overrideWith((ref) async {
            myRoutinesFetches++;
            return const [];
          }),
          activeProgramProvider.overrideWith((ref) async {
            activeProgramFetches++;
            return sampleProgram;
          }),
          programsProvider.overrideWith((ref) async {
            programsFetches++;
            return const [sampleProgram];
          }),
          programDetailProvider(7).overrideWith((ref) async {
            programDetailFetches++;
            return sampleProgram;
          }),
        ],
      );

      expect(activeProgramFetches, 1);
      expect(programsFetches, 1);
      expect(programDetailFetches, 1);
      expect(myRoutinesFetches, 1);

      // Push RoutineDetailScreen from Mesocycle screen
      await tester.tap(find.text('Abrir rutina'));
      await tester.pumpAndSettle();

      // Tap Delete -> confirm in AlertDialog
      await tester.tap(find.byTooltip('Eliminar rutina'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Eliminar'));
      await tester.pumpAndSettle();

      expect(fakeRoutineRepo.deletedRoutineIds, [10]);
      expect(activeProgramFetches, greaterThanOrEqualTo(2));
      expect(programsFetches, greaterThanOrEqualTo(2));
      expect(programDetailFetches, greaterThanOrEqualTo(2));
      expect(myRoutinesFetches, greaterThanOrEqualTo(2));
      // Popped back to /programs with confirmation snackbar
      expect(find.text('Abrir rutina'), findsOneWidget);
      expect(find.text('Rutina eliminada'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _unmount(tester);
    });

    testWidgets('failed routine deletion does NOT invalidate program providers and shows error snackbar',
        (tester) async {
      final fakeRoutineRepo = _FakeRoutineRepo()..failNextDelete = true;
      var activeProgramFetches = 0;
      var programsFetches = 0;
      var programDetailFetches = 0;

      final ownedRoutine = Routine(
        id: 11,
        creatorId: 1,
        creatorUsername: 'carlos',
        name: 'Rutina con error al borrar',
        exercises: const [],
      );
      const sampleProgram = TrainingProgram(id: 8, userId: 1, name: 'Bloque Fuerza');

      await _pumpViewport(
        tester,
        Consumer(
          builder: (context, ref, _) {
            ref.watch(activeProgramProvider);
            ref.watch(programsProvider);
            ref.watch(programDetailProvider(8));
            return const RoutineDetailScreen(routineId: 11);
          },
        ),
        overrides: [
          authStateProvider.overrideWith((ref) => _FixedAuthNotifier(ref, 1, username: 'carlos')),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          routineRepositoryProvider.overrideWithValue(fakeRoutineRepo),
          routineDetailProvider(11).overrideWith((ref) async => ownedRoutine),
          activeProgramProvider.overrideWith((ref) async {
            activeProgramFetches++;
            return sampleProgram;
          }),
          programsProvider.overrideWith((ref) async {
            programsFetches++;
            return const [sampleProgram];
          }),
          programDetailProvider(8).overrideWith((ref) async {
            programDetailFetches++;
            return sampleProgram;
          }),
        ],
      );

      expect(activeProgramFetches, 1);
      expect(programsFetches, 1);
      expect(programDetailFetches, 1);

      await tester.tap(find.byTooltip('Eliminar rutina'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Eliminar'));
      await tester.pumpAndSettle();

      expect(fakeRoutineRepo.deletedRoutineIds, isEmpty);
      expect(activeProgramFetches, 1);
      expect(programsFetches, 1);
      expect(programDetailFetches, 1);
      expect(find.text('Error al eliminar la rutina'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _unmount(tester);
    });

    testWidgets(
        'integrated MesocyclePlannerScreen -> RoutineDetailScreen delete clears stale day.routineId and routes next start to /workout',
        (tester) async {
      final fakeRoutineRepo = _FakeRoutineRepo();
      var activeProgramFetches = 0;
      var programsFetches = 0;
      var programDetail7Fetches = 0;
      var programDetail8Fetches = 0;
      var publicFilteredFetches = 0;
      var routineDeleted = false;
      final navigatedRoutes = <String>[];

      TrainingProgram buildProgram() {
        final day1 = ProgramDay(
          id: 101,
          weekNumber: 1,
          dayNumber: 1,
          title: 'Upper A · Fuerza Torso',
          focusMuscles: 'CHEST, BACK',
          intensityRpeTarget: 7.5,
          volumeMultiplier: 1.0,
          routineId: routineDeleted ? null : 10,
          routineName: routineDeleted ? null : 'Día 1 Empuje Mesociclo',
        );
        return TrainingProgram(
          id: 7,
          userId: 1,
          name: 'Bloque Hipertrofia',
          goal: 'HYPERTROPHY',
          durationWeeks: 4,
          daysPerWeek: 4,
          currentWeek: 1,
          totalDays: 1,
          completedDays: 0,
          nextDay: day1,
          days: [day1],
        );
      }

      final ownedRoutine = Routine(
        id: 10,
        creatorId: 1,
        creatorUsername: 'carlos',
        name: 'Día 1 Empuje Mesociclo',
        exercises: [
          RoutineExercise(
            exerciseId: 1,
            exerciseName: 'Press de Banca',
            muscleGroup: 'CHEST',
            orderIndex: 0,
            targetSets: 4,
            targetReps: '8',
          ),
        ],
      );

      final router = GoRouter(
        initialLocation: '/programs',
        routes: [
          GoRoute(
            path: '/programs',
            builder: (_, __) => Consumer(
              builder: (context, ref, _) {
                // Watch multiple family instances alongside real MesocyclePlannerScreen
                ref.watch(programDetailProvider(7));
                ref.watch(programDetailProvider(8));
                ref.watch(publicRoutinesProvider('empuje'));
                return const MesocyclePlannerScreen();
              },
            ),
          ),
          GoRoute(
            path: '/routines/:id',
            builder: (_, state) {
              final id = int.parse(state.pathParameters['id']!);
              navigatedRoutes.add('/routines/$id');
              return RoutineDetailScreen(routineId: id);
            },
          ),
          GoRoute(
            path: '/workout',
            builder: (_, __) {
              navigatedRoutes.add('/workout');
              return const Scaffold(body: Text('WORKOUT_FALLBACK'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await _pumpRouterViewport(
        tester,
        router,
        overrides: [
          authStateProvider.overrideWith((ref) => _FixedAuthNotifier(ref, 1, username: 'carlos')),
          activeWorkoutProvider.overrideWith((ref) => _IdleWorkoutNotifier(ref)),
          routineRepositoryProvider.overrideWithValue(fakeRoutineRepo),
          routineDetailProvider(10).overrideWith((ref) async => ownedRoutine),
          publicRoutinesProvider('empuje').overrideWith((ref) async {
            publicFilteredFetches++;
            return PagedResponse<Routine>(
              content: const [],
              page: 0,
              size: 20,
              totalElements: 0,
              totalPages: 0,
              last: true,
            );
          }),
          activeProgramProvider.overrideWith((ref) async {
            activeProgramFetches++;
            return buildProgram();
          }),
          programsProvider.overrideWith((ref) async {
            programsFetches++;
            return [buildProgram()];
          }),
          programDetailProvider(7).overrideWith((ref) async {
            programDetail7Fetches++;
            return buildProgram();
          }),
          programDetailProvider(8).overrideWith((ref) async {
            programDetail8Fetches++;
            return const TrainingProgram(id: 8, userId: 1, name: 'Programa Secundario');
          }),
        ],
      );

      expect(activeProgramFetches, 1);
      expect(programsFetches, 1);
      expect(programDetail7Fetches, 1);
      expect(programDetail8Fetches, 1);
      expect(publicFilteredFetches, 1);

      // Tap 'Iniciar entreno' on real MesocyclePlannerScreen -> pushes /routines/10
      final startNextBtn = find.byKey(const Key('mesocycle_start_next_btn'));
      await tester.scrollUntilVisible(startNextBtn, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(startNextBtn);
      await tester.pumpAndSettle();
      expect(navigatedRoutes, ['/routines/10']);

      // Simulate backend ON DELETE SET NULL clearing program_days.routine_id on routine delete
      routineDeleted = true;
      await tester.tap(find.byTooltip('Eliminar rutina'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Eliminar'));
      await tester.pumpAndSettle();

      expect(fakeRoutineRepo.deletedRoutineIds, [10]);
      expect(activeProgramFetches, greaterThanOrEqualTo(2));
      expect(programsFetches, greaterThanOrEqualTo(2));
      expect(programDetail7Fetches, greaterThanOrEqualTo(2));
      expect(programDetail8Fetches, greaterThanOrEqualTo(2));
      expect(publicFilteredFetches, greaterThanOrEqualTo(2));

      // Returned to MesocyclePlannerScreen: tapping 'Iniciar entreno' again must go to /workout,
      // NOT stale deleted /routines/10!
      expect(find.byType(MesocyclePlannerScreen), findsOneWidget);
      await tester.tap(startNextBtn);
      await tester.pumpAndSettle();

      expect(navigatedRoutes, ['/routines/10', '/workout']);
      expect(find.text('WORKOUT_FALLBACK'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });
}
