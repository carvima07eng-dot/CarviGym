import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:carvigym/config/theme.dart';
import 'package:carvigym/features/anatomy3d/anatomy3d.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/models/exercise.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/progress.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/recovery.dart';
import 'package:carvigym/models/routine.dart';
import 'package:carvigym/models/social.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/models/wrapped.dart';
import 'package:carvigym/providers/auth_provider.dart';
import 'package:carvigym/providers/exercise_provider.dart';
import 'package:carvigym/providers/friends_provider.dart';
import 'package:carvigym/providers/gamification_provider.dart';
import 'package:carvigym/providers/progress_provider.dart';
import 'package:carvigym/providers/ranking_provider.dart';
import 'package:carvigym/providers/routine_provider.dart';
import 'package:carvigym/providers/social_provider.dart';
import 'package:carvigym/providers/stats_provider.dart';
import 'package:carvigym/providers/user_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/auth_repository.dart';
import 'package:carvigym/repositories/friends_repository.dart';
import 'package:carvigym/repositories/ranking_repository.dart';
import 'package:carvigym/repositories/routine_repository.dart';
import 'package:carvigym/repositories/social_repository.dart';
import 'package:carvigym/screens/auth/login_screen.dart';
import 'package:carvigym/screens/exercise/exercise_list_screen.dart';
import 'package:carvigym/screens/friends/friends_screen.dart';
import 'package:carvigym/screens/profile/athlete_card_screen.dart';
import 'package:carvigym/screens/profile/user_profile_screen.dart';
import 'package:carvigym/screens/ranking/ranking_screen.dart';
import 'package:carvigym/screens/routine/create_routine_screen.dart';
import 'package:carvigym/screens/routine/routines_screen.dart';
import 'package:carvigym/screens/social/compare_screen.dart';
import 'package:carvigym/screens/social/create_post_screen.dart';
import 'package:carvigym/screens/social/feed_screen.dart';
import 'package:carvigym/screens/wrapped/wrapped_screen.dart';
import 'package:carvigym/widgets/body_map.dart';
import 'package:carvigym/widgets/social/comments_sheet.dart';
import 'package:carvigym/widgets/symmetry_radar.dart';
import 'package:carvigym/widgets/ui/ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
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

Future<void> _pumpViewport(
  WidgetTester tester,
  Widget child, {
  List<Override> overrides = const [],
  Size logicalSize = const Size(360, 640),
  double textScale = 1.25,
  bool disableAnimations = false,
  EdgeInsets viewInsets = EdgeInsets.zero,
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
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
            viewInsets: viewInsets,
          ),
          child: w!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

Future<void> _pumpRouterViewport(
  WidgetTester tester,
  GoRouter router, {
  List<Override> overrides = const [],
  Size logicalSize = const Size(360, 640),
  double textScale = 1.25,
  bool disableAnimations = false,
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
  await tester.pump(const Duration(milliseconds: 800));
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
}

// ---------------------------------------------------------------------------
// Fakes

class _FakeSocialRepo extends SocialRepository {
  int feedCalls = 0;
  int friendsFeedCalls = 0;
  int createPostCalls = 0;
  int commentsCalls = 0;
  final List<int> deletedCommentIds = [];
  Completer<Post>? createPostCompleter;
  Completer<PagedResponse<Comment>>? nextCommentsRefreshCompleter;
  bool failNextFeedCall = false;
  bool failNextCommentsPage1 = false;
  bool failNextCommentsRefresh = false;
  bool failDeleteComment = false;

  final Map<int, List<Post>> allFeedPages;
  final Map<int, List<Post>> friendsFeedPages;
  final Map<int, List<Comment>> commentPages;

  _FakeSocialRepo({
    this.allFeedPages = const {},
    this.friendsFeedPages = const {},
    this.commentPages = const {},
  }) : super(Dio());

  @override
  Future<PagedResponse<Post>> getFeed({int page = 0, int size = 20}) async {
    feedCalls++;
    if (failNextFeedCall) {
      failNextFeedCall = false;
      throw DioException(
        requestOptions: RequestOptions(path: '/social/feed'),
        type: DioExceptionType.connectionError,
      );
    }
    final items = allFeedPages[page] ?? const <Post>[];
    final hasNext = allFeedPages.containsKey(page + 1);
    return PagedResponse<Post>(
      content: items,
      page: page,
      size: size,
      totalElements: allFeedPages.values.fold(0, (s, l) => s + l.length),
      totalPages: allFeedPages.length,
      last: !hasNext,
    );
  }

  @override
  Future<PagedResponse<Post>> getFriendsFeed({int page = 0, int size = 20}) async {
    friendsFeedCalls++;
    final items = friendsFeedPages[page] ?? const <Post>[];
    final hasNext = friendsFeedPages.containsKey(page + 1);
    return PagedResponse<Post>(
      content: items,
      page: page,
      size: size,
      totalElements: friendsFeedPages.values.fold(0, (s, l) => s + l.length),
      totalPages: friendsFeedPages.length,
      last: !hasNext,
    );
  }

  @override
  Future<Post> createPost({
    required String content,
    XFile? image,
    int? referenceId,
    String postType = 'GENERAL',
    String visibility = 'PUBLIC',
  }) async {
    createPostCalls++;
    if (createPostCompleter != null) {
      return createPostCompleter!.future;
    }
    return Post(
      id: 999,
      authorId: 1,
      authorUsername: 'ana',
      postType: postType,
      content: content,
      visibility: visibility,
      createdAt: DateTime.now().toIso8601String(),
    );
  }

  @override
  Future<Comment> addComment(int postId, String content) async => Comment(
        id: 500,
        authorId: 1,
        authorUsername: 'ana',
        authorDisplayName: 'Ana',
        content: content,
        createdAt: DateTime.now().toIso8601String(),
      );

  @override
  Future<PagedResponse<Comment>> getCommentsPaged(
    int postId, {
    int page = 0,
    int size = 20,
  }) async {
    commentsCalls++;
    if (page == 0 && nextCommentsRefreshCompleter != null && commentsCalls > 1) {
      final c = nextCommentsRefreshCompleter!;
      nextCommentsRefreshCompleter = null;
      return c.future;
    }
    if (page == 0 && failNextCommentsRefresh) {
      failNextCommentsRefresh = false;
      throw DioException(
        requestOptions: RequestOptions(path: '/social/posts/$postId/comments'),
        type: DioExceptionType.connectionError,
      );
    }
    if (page == 1 && failNextCommentsPage1) {
      failNextCommentsPage1 = false;
      throw DioException(
        requestOptions: RequestOptions(path: '/social/posts/$postId/comments'),
        type: DioExceptionType.connectionError,
      );
    }
    final items = commentPages[page] ?? const <Comment>[];
    final hasNext = commentPages.containsKey(page + 1);
    return PagedResponse<Comment>(
      content: items,
      page: page,
      size: size,
      totalElements: commentPages.values.fold(0, (s, l) => s + l.length),
      totalPages: commentPages.length,
      last: !hasNext,
    );
  }

  @override
  Future<void> deleteComment(int commentId) async {
    if (failDeleteComment) {
      failDeleteComment = false;
      throw DioException(
        requestOptions: RequestOptions(path: '/social/comments/$commentId'),
        type: DioExceptionType.connectionError,
      );
    }
    deletedCommentIds.add(commentId);
  }
}

class _FakeRankingRepo extends RankingRepository {
  final List<UserRank> comparedRanks;
  final bool failCompare;
  int compareCalls = 0;
  _FakeRankingRepo(this.comparedRanks, {this.failCompare = false}) : super(Dio());

  @override
  Future<List<UserRank>> compareRanks(int otherUserId) async {
    compareCalls++;
    if (failCompare) {
      throw DioException(
        requestOptions: RequestOptions(path: '/ranking/compare/$otherUserId'),
        type: DioExceptionType.connectionError,
      );
    }
    return comparedRanks;
  }
}

class _FakeFriendsRepo extends FriendsRepository {
  final List<int> sentToUserIds = [];
  final List<int> removedUserIds = [];
  _FakeFriendsRepo() : super(Dio());

  @override
  Future<void> sendFriendRequest(int receiverId) async {
    sentToUserIds.add(receiverId);
  }

  @override
  Future<void> removeFriend(int friendId) async {
    removedUserIds.add(friendId);
  }
}

class _FakeImagePicker extends ImagePicker {
  final XFile? picked;
  final Object? error;
  _FakeImagePicker({this.picked, this.error});

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    if (error != null) throw error!;
    return picked;
  }
}

/// Minimal valid 1x1 transparent PNG bytes for testing Image.memory cleanly.
final Uint8List _tinyPngBytes = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

class _SlowAuthRepo extends AuthRepository {
  int loginCalls = 0;
  final Completer<AuthResponse> completer;
  _SlowAuthRepo(this.completer) : super(Dio(), const FlutterSecureStorage());

  @override
  Future<String?> getToken() async => null;

  @override
  Future<AuthResponse> login(LoginRequest request) {
    loginCalls++;
    return completer.future;
  }
}

class _FakeRoutineRepo extends RoutineRepository {
  int createCalls = 0;
  Map<String, dynamic>? lastPayload;
  _FakeRoutineRepo() : super(Dio());

  @override
  Future<Routine> createRoutine(Map<String, dynamic> data) async {
    createCalls++;
    lastPayload = data;
    return Routine(
      id: 50,
      name: data['name']?.toString() ?? '',
      creatorId: 1,
      creatorUsername: 'ana',
      exercises: const [],
    );
  }
}

Post _samplePost(int id, String content, {String author = 'Ana Strong'}) => Post(
      id: id,
      authorId: id,
      authorUsername: 'user$id',
      authorDisplayName: author,
      postType: 'GENERAL',
      content: content,
      visibility: 'PUBLIC',
      likesCount: id,
      commentsCount: 1,
      createdAt: DateTime.now().subtract(Duration(minutes: id * 5)).toIso8601String(),
    );

Wrapped _sampleWrapped() => Wrapped.fromJson({
      'year': 2026,
      'month': 10,
      'monthLabel': 'octubre 2026',
      'workouts': 11,
      'activeDays': 10,
      'minutes': 620,
      'volume': 22400.0,
      'sets': 168,
      'reps': 1420,
      'longestWorkoutMinutes': 84,
      'previousWorkouts': 8,
      'previousVolume': 17000.0,
      'volumeChangePct': 32,
      'topExerciseId': 1,
      'topExercise': 'Press de banca con barra',
      'topExerciseSets': 32,
      'topExerciseVolume': 6100.0,
      'topMuscles': [
        {'muscleGroup': 'CHEST', 'sets': 44},
        {'muscleGroup': 'QUADRICEPS', 'sets': 36},
        {'muscleGroup': 'BACK', 'sets': 28},
      ],
      'favoriteDay': 'WEDNESDAY',
      'favoriteTime': 'EVENING',
      'records': [
        {'exerciseId': 1, 'exerciseName': 'Press de banca con barra', 'oneRM': 108.5, 'previous': 100.0},
      ],
      'longestStreak': 6,
      'xpEarned': 2900,
      'level': 9,
      'volumePercentile': 88,
      'archetype': 'Atleta completo',
      'archetypeDescription': 'Equilibrio total en cada grupo muscular.',
    });

void main() {
  setUpAll(() async {
    await _loadFonts();
    timeago.setLocaleMessages('es', timeago.EsMessages());
  });

  group('1. ExerciseListScreen: Mapa 3D toggle, Spanish category search & 360x640 @ 1.25x', () {
    testWidgets('toggles Mapa 3D, shows 3D badges, matches Compuesto in Spanish with zero overflow',
        (tester) async {
      final catalog = [
        Exercise(id: 1, name: 'Press de banca', muscleGroup: 'CHEST', category: 'COMPOUND'),
        Exercise(id: 2, name: 'Curl concentrado', muscleGroup: 'BICEPS', category: 'ISOLATION'),
        Exercise(id: 3, name: 'Sentadilla frontal', muscleGroup: 'QUADRICEPS', category: 'COMPOUND'),
      ];

      await _pumpViewport(
        tester,
        const ExerciseListScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          allExercisesProvider.overrideWith((ref) async => catalog),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(ResponsiveContainer), findsOneWidget);
      expect(find.text('3D'), findsNWidgets(3));
      expect(find.byType(AnatomyViewer3D), findsNothing);

      // Toggle Mapa 3D in AppBar
      await tester.tap(find.text('Mapa 3D'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Collapse Mapa 3D and verify Spanish category search ("Compuesto")
      await tester.tap(find.text('Mapa 3D'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Compuesto');
      await tester.pump();

      expect(find.text('Press de banca'), findsOneWidget);
      expect(find.text('Sentadilla frontal'), findsOneWidget);
      expect(find.text('Curl concentrado'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('renders responsive shimmer GridView while loading', (tester) async {
      final completer = Completer<List<Exercise>>();
      await _pumpViewport(
        tester,
        const ExerciseListScreen(),
        disableAnimations: true,
        overrides: [
          allExercisesProvider.overrideWith((ref) => completer.future),
        ],
      );

      expect(find.byType(GridView), findsOneWidget);
      expect(find.byType(ShimmerBox), findsWidgets);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('2. FeedScreen & CreatePostScreen: Todos | Amigos, pagination & dual invalidation', () {
    testWidgets('FeedScreen toggles Todos | Amigos and loads next page via Cargar más',
        (tester) async {
      final repo = _FakeSocialRepo(
        allFeedPages: {
          0: [_samplePost(1, 'Post global página 1')],
          1: [_samplePost(2, 'Post global página 2')],
        },
        friendsFeedPages: {
          0: [_samplePost(10, 'Solo amigos entreno brutal')],
        },
      );

      await _pumpViewport(
        tester,
        const FeedScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(repo),
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(id: 1, username: 'ana', displayName: 'Ana', createdAt: ''),
          ),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Post global página 1'), findsOneWidget);
      expect(find.text('Cargar más'), findsOneWidget);

      await tester.tap(find.text('Cargar más'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Post global página 2'), findsOneWidget);
      expect(repo.feedCalls, greaterThanOrEqualTo(2));

      // Switch to Amigos tab
      await tester.tap(find.text('Amigos'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Solo amigos entreno brutal'), findsOneWidget);
      expect(repo.friendsFeedCalls, greaterThanOrEqualTo(1));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('FeedScreen displays updated empty state "Tu comunidad está vacía"', (tester) async {
      final repo = _FakeSocialRepo(allFeedPages: {0: const []});
      await _pumpViewport(
        tester,
        const FeedScreen(),
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(repo),
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(id: 1, username: 'ana', displayName: 'Ana', createdAt: ''),
          ),
        ],
      );

      expect(find.text('Tu comunidad está vacía'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('CreatePostScreen guards double-submit and uses bottom GradientButton',
        (tester) async {
      final completer = Completer<Post>();
      final repo = _FakeSocialRepo()..createPostCompleter = completer;

      final router = GoRouter(
        initialLocation: '/post/create',
        routes: [
          GoRoute(path: '/post/create', builder: (_, __) => const CreatePostScreen()),
          GoRoute(path: '/feed', builder: (_, __) => const Scaffold(body: Text('FeedDone'))),
        ],
      );

      await _pumpRouterViewport(
        tester,
        router,
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(repo),
        ],
      );

      expect(find.widgetWithText(GradientButton, 'Publicar'), findsOneWidget);
      final container = ProviderScope.containerOf(tester.element(find.byType(CreatePostScreen)));
      final subFriends = container.listen(paginatedFeedProvider('friends'), (_, __) {});
      addTearDown(subFriends.close);
      await container.read(feedProvider(0).future);
      await tester.pump();
      final feedBefore = repo.feedCalls;
      final friendsBefore = repo.friendsFeedCalls;

      await tester.enterText(find.byType(TextField), 'Nuevo PR en peso muerto!');
      await tester.tap(find.widgetWithText(GradientButton, 'Publicar'));
      await tester.pump();
      // Second tap while loading must be ignored
      await tester.tap(find.byType(GradientButton));
      await tester.pump();
      expect(repo.createPostCalls, 1);

      completer.complete(_samplePost(77, 'Nuevo PR en peso muerto!'));
      await tester.pumpAndSettle();
      await container.read(feedProvider(0).future);
      expect(repo.feedCalls, greaterThan(feedBefore));
      expect(repo.friendsFeedCalls, greaterThan(friendsBefore));
      expect(find.text('FeedDone'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('3. CompareScreen: 3D Duel map & SymmetryRadar at 360x640 @ 1.25x & 1440x900', () {
    final myRanks = [
      UserRank(muscleGroup: 'CHEST', currentRank: 'PLATINUM_2', rankPoints: 2650, best1RM: 120, totalVolume: 20000),
      UserRank(muscleGroup: 'QUADRICEPS', currentRank: 'GOLD_1', rankPoints: 1150, best1RM: 140, totalVolume: 25000),
      UserRank(muscleGroup: 'BACK', currentRank: 'SILVER_3', rankPoints: 800, best1RM: 110, totalVolume: 18000),
    ];
    final theirRanks = [
      UserRank(muscleGroup: 'CHEST', currentRank: 'GOLD_2', rankPoints: 1450, best1RM: 100, totalVolume: 15000),
      UserRank(muscleGroup: 'QUADRICEPS', currentRank: 'DIAMOND', rankPoints: 4200, best1RM: 190, totalVolume: 42000),
      UserRank(muscleGroup: 'BACK', currentRank: 'SILVER_3', rankPoints: 800, best1RM: 110, totalVolume: 18000),
    ];

    List<Override> compareOverrides() => [
          currentUserIdProvider.overrideWithValue(1),
          rankingRepositoryProvider.overrideWithValue(_FakeRankingRepo(theirRanks)),
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(id: 1, username: 'ana', displayName: 'Ana Strong', createdAt: ''),
          ),
          userProfileProvider(2).overrideWith(
            (ref) async => UserProfile(
              id: 2,
              username: 'carlos_titan',
              displayName: 'Carlos Nombre Super Largo',
              createdAt: '',
            ),
          ),
          myRanksProvider.overrideWith((ref) async => myRanks),
        ];

    testWidgets('renders 3D Duel map with zero overflow at 360x640 @ 1.25x', (tester) async {
      await _pumpViewport(
        tester,
        const CompareScreen(userId: 2),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: compareOverrides(),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Mapa 3D del Duelo'), findsOneWidget);
      expect(find.byType(AnatomyViewer3D), findsOneWidget);

      // Scroll through SymmetryRadar and muscle rows to ensure zero overflow anywhere
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pump();
      expect(find.byType(SymmetryRadar), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pump();
      expect(find.text('Pecho'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('places 3D Duel map and SymmetryRadar side-by-side on 1440x900 desktop',
        (tester) async {
      await _pumpViewport(
        tester,
        const CompareScreen(userId: 2),
        logicalSize: const Size(1440, 900),
        textScale: 1.0,
        disableAnimations: true,
        overrides: compareOverrides(),
      );

      expect(tester.takeException(), isNull);
      final duelRect = tester.getRect(find.byType(AnatomyViewer3D));
      final radarRect = tester.getRect(find.byType(SymmetryRadar));
      // Side-by-side: SymmetryRadar sits to the right of AnatomyViewer3D on desktop
      expect(radarRect.left, greaterThan(duelRect.right - 20));
      await _unmount(tester);
    });
  });

  group('4. FriendsScreen: Solicitudes badge, Duelo 3D button & existing friend hidden +', () {
    testWidgets('shows Solicitudes badge, Duelo 3D route, instant clear & hides + for existing friend',
        (tester) async {
      String? pushedCompare;
      final friendsRepo = _FakeFriendsRepo();
      final router = GoRouter(
        initialLocation: '/friends',
        routes: [
          GoRoute(path: '/friends', builder: (_, __) => const FriendsScreen()),
          GoRoute(
            path: '/compare/:id',
            builder: (_, state) {
              pushedCompare = '/compare/${state.pathParameters['id']}';
              return Scaffold(body: Text('Duel ${state.pathParameters['id']}'));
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
          currentUserIdProvider.overrideWithValue(1),
          friendsRepositoryProvider.overrideWithValue(friendsRepo),
          friendsListProvider.overrideWith(
            (ref) async => [
              Friend(userId: 2, username: 'luis', displayName: 'Luis Nombre Muy Largo Atleta'),
            ],
          ),
          pendingRequestsProvider.overrideWith(
            (ref) async => [
              FriendRequest(
                id: 9,
                senderId: 3,
                senderUsername: 'marta',
                senderDisplayName: 'Marta',
                status: 'PENDING',
                createdAt: '2026-10-01T10:00:00',
              ),
              FriendRequest(
                id: 10,
                senderId: 4,
                senderUsername: 'diego',
                senderDisplayName: 'Diego',
                status: 'PENDING',
                createdAt: '2026-10-02T10:00:00',
              ),
            ],
          ),
          userSearchProvider('lu').overrideWith(
            (ref) async => [
              UserSummary(id: 2, username: 'luis', displayName: 'Luis Nombre Muy Largo Atleta'),
              UserSummary(id: 5, username: 'lucas', displayName: 'Lucas Nuevo'),
            ],
          ),
        ],
      );

      expect(tester.takeException(), isNull);
      // Pending count badge "2" on Solicitudes tab
      expect(find.text('Solicitudes'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      // Duelo 3D quick button beside Mensaje
      expect(find.byTooltip('Duelo 3D'), findsOneWidget);

      // Switch to Buscar tab, type "lu" -> instant clear button appears, friend #2 has NO + icon, user #5 has + icon
      await tester.tap(find.text('Buscar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'lu');
      await tester.pump();
      expect(find.byTooltip('Limpiar búsqueda'), findsOneWidget);

      // Wait for 350ms search debounce
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();

      expect(find.text('Amigo'), findsOneWidget); // Luis is already a friend -> badge, no '+'
      expect(find.byIcon(Icons.person_add_alt_1_rounded), findsOneWidget); // Only Lucas

      // Send friend request to Lucas -> flips to "Enviada"
      await tester.tap(find.byIcon(Icons.person_add_alt_1_rounded));
      await tester.pump();
      expect(friendsRepo.sentToUserIds, [5]);
      expect(find.text('Enviada'), findsOneWidget);

      // Go back to Amigos tab and tap Duelo 3D
      await tester.tap(find.widgetWithText(Tab, 'Amigos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Duelo 3D'));
      await tester.pumpAndSettle();
      expect(pushedCompare, '/compare/2');
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('5. WrappedScreen: 3D slides, ShimmerBox skeleton, reduced motion, 360x640 & 1440x900', () {
    testWidgets('shows ShimmerBox story skeleton (no spinner) while loading', (tester) async {
      final completer = Completer<Wrapped>();
      await _pumpViewport(
        tester,
        const WrappedScreen(year: 2026, month: 10),
        disableAnimations: true,
        overrides: [
          wrappedProvider.overrideWith((ref, _) => completer.future),
        ],
      );

      expect(find.byType(ShimmerBox), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('renders ExerciseDemo3D & AnatomyViewer3D without overflow at 360x640 @ 1.25x and respects reduced motion',
        (tester) async {
      await _pumpViewport(
        tester,
        const WrappedScreen(year: 2026, month: 10),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          wrappedProvider.overrideWith((ref, _) async => _sampleWrapped()),
        ],
      );

      // Under reduced motion, waiting 8s must NOT auto-advance past slide 0 (OCTUBRE)!
      await tester.pump(const Duration(seconds: 8));
      expect(find.text('OCTUBRE'), findsOneWidget);
      expect(tester.takeException(), isNull);

      var sawDemo3d = false;
      var sawAnatomy3d = false;
      for (var i = 0; i < 9; i++) {
        await tester.tapAt(const Offset(300, 320));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        if (find.byType(ExerciseDemo3D).evaluate().isNotEmpty) sawDemo3d = true;
        if (find.byType(AnatomyViewer3D).evaluate().isNotEmpty) sawAnatomy3d = true;
      }

      expect(sawDemo3d, isTrue);
      expect(sawAnatomy3d, isTrue);
      expect(find.text('Compartir en el feed'), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('frames desktop 1440x900 story to 520px with flanking Anterior / Siguiente controls',
        (tester) async {
      await _pumpViewport(
        tester,
        const WrappedScreen(year: 2026, month: 10),
        logicalSize: const Size(1440, 900),
        textScale: 1.0,
        disableAnimations: true,
        overrides: [
          wrappedProvider.overrideWith((ref, _) async => _sampleWrapped()),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Anterior'), findsOneWidget);
      expect(find.byTooltip('Siguiente'), findsOneWidget);
      expect(find.text('OCTUBRE'), findsOneWidget);

      await tester.tap(find.byTooltip('Siguiente'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('VECES'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('6. UserProfileScreen: read-only AnatomyViewer3D.ranks & friend request state', () {
    testWidgets('renders AnatomyViewer3D above Duel card and marks Enviada after friend request',
        (tester) async {
      final friendsRepo = _FakeFriendsRepo();
      await _pumpViewport(
        tester,
        const UserProfileScreen(userId: 2),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          friendsRepositoryProvider.overrideWithValue(friendsRepo),
          rankingRepositoryProvider.overrideWithValue(
            _FakeRankingRepo([
              UserRank(muscleGroup: 'CHEST', currentRank: 'GOLD_2', rankPoints: 1450, best1RM: 110, totalVolume: 14000),
            ]),
          ),
          userProfileProvider(2).overrideWith(
            (ref) async => UserProfile(
              id: 2,
              username: 'carlos',
              displayName: 'Carlos Strong',
              createdAt: '2026-01-01',
              totalWorkouts: 54,
              followersCount: 120,
              followingCount: 88,
              fitnessGoal: 'STRENGTH',
              experienceLevel: 'ADVANCED',
            ),
          ),
        ],
      );

      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView).first, const Offset(0, -280));
      await tester.pump();

      expect(find.text('Mapa Muscular 3D'), findsOneWidget);
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      expect(find.text('Duelo con Carlos Strong'), findsOneWidget);

      await tester.drag(find.byType(ListView).first, const Offset(0, 200));
      await tester.pump();
      await tester.tap(find.text('Amigo'));
      await tester.pump();
      expect(friendsRepo.sentToUserIds, [2]);
      expect(find.text('Enviada'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('7. CreateRoutineScreen & RoutinesScreen: live 3D muscles, 3-field inputs & Mesociclo IA CTA', () {
    testWidgets('CreateRoutineScreen renders live 3D muscles & compact 3-field inputs at 360x640 @ 1.25x',
        (tester) async {
      var openedPrograms = false;
      final routineRepo = _FakeRoutineRepo();
      final router = GoRouter(
        initialLocation: '/routines/create',
        routes: [
          GoRoute(path: '/routines/create', builder: (_, __) => const CreateRoutineScreen()),
          GoRoute(
            path: '/programs',
            builder: (_, __) {
              openedPrograms = true;
              return const Scaffold(body: Text('ProgramsScreen'));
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
          routineRepositoryProvider.overrideWithValue(routineRepo),
          allExercisesProvider.overrideWith(
            (ref) async => [
              Exercise(id: 1, name: 'Press de banca con barra', muscleGroup: 'CHEST', category: 'COMPOUND'),
            ],
          ),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Generar Mesociclo IA'), findsOneWidget);
      expect(find.text('Músculos trabajados (3D)'), findsOneWidget);
      expect(find.byType(AnatomyViewer3D), findsOneWidget);

      // Add an exercise from picker and verify 3-field inputs render without overflow at 360x640 @ 1.25x
      await tester.scrollUntilVisible(
        find.byTooltip('Añadir ejercicio'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Añadir ejercicio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Press de banca con barra'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Series'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Series'), findsOneWidget);
      expect(find.text('Reps'), findsOneWidget);
      expect(find.text('Desc.(s)'), findsOneWidget);

      // Update Series to 5 and confirm the live 3D worked-muscles chip updates immediately
      final seriesField = find.ancestor(
        of: find.text('Series'),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(seriesField, '5');
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Scroll back up and verify live 3D summary reflects 5 series and Mesociclo IA banner pushes /programs
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(find.textContaining('5 series'), findsOneWidget);
      await tester.tap(find.textContaining('Generar Mesociclo IA'));
      await tester.pumpAndSettle();
      expect(openedPrograms, isTrue);
      await _unmount(tester);
    });

    testWidgets('RoutinesScreen displays Planificador de Mesociclos IA banner linking to /programs',
        (tester) async {
      var openedPrograms = false;
      final router = GoRouter(
        initialLocation: '/routines',
        routes: [
          GoRoute(path: '/routines', builder: (_, __) => const RoutinesScreen()),
          GoRoute(
            path: '/programs',
            builder: (_, __) {
              openedPrograms = true;
              return const Scaffold(body: Text('ProgramsPlanner'));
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
          myRoutinesProvider.overrideWith((ref) async => const []),
          publicRoutinesProvider(null).overrideWith(
            (ref) async => PagedResponse<Routine>(
              content: const [],
              page: 0,
              size: 20,
              totalElements: 0,
              totalPages: 0,
              last: true,
            ),
          ),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Planificador de Mesociclos IA'), findsOneWidget);
      await tester.tap(find.text('Planificador de Mesociclos IA'));
      await tester.pumpAndSettle();
      expect(openedPrograms, isTrue);
      await _unmount(tester);
    });
  });

  group('8. LoginScreen: desktop 1440x900 3D split-screen & double-Enter guard', () {
    testWidgets('renders X-Ray AnatomyViewer3D split-screen on 1440x900 and blocks duplicate submit',
        (tester) async {
      final loginCompleter = Completer<AuthResponse>();
      final authRepo = _SlowAuthRepo(loginCompleter);

      await _pumpViewport(
        tester,
        const LoginScreen(),
        logicalSize: const Size(1440, 900),
        textScale: 1.0,
        disableAnimations: true,
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      expect(find.byType(AutofillGroup), findsOneWidget);
      final viewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
      expect(viewer.initialXray, isTrue);
      expect(viewer.autoRotate, isTrue);
      expect(viewer.interactive, isFalse);

      // Enter credentials and press Done/Enter twice rapidly
      await tester.enterText(find.byType(TextFormField).at(0), 'ana');
      await tester.enterText(find.byType(TextFormField).at(1), 'secret123');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(authRepo.loginCalls, 1);

      loginCompleter.complete(
        AuthResponse(accessToken: 'a', refreshToken: 'r', userId: 1, username: 'ana'),
      );
      await tester.pump();
      await _unmount(tester);
    });

    testWidgets('renders mobile login cleanly at 360x640 @ 1.25x without desktop 3D panel or overflow',
        (tester) async {
      await _pumpViewport(
        tester,
        const LoginScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          authRepositoryProvider.overrideWithValue(_SlowAuthRepo(Completer<AuthResponse>())),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('CARVIGYM'), findsOneWidget);
      expect(find.byType(AnatomyViewer3D), findsNothing);
      expect(find.byType(AutofillGroup), findsOneWidget);
      await _unmount(tester);
    });
  });

  group('9. CommentsSheet: pagination, own-comment delete & keyboard viewInsets: 280 zero overflow', () {
    testWidgets('loads page 2 via Cargar más, deletes own comment & handles keyboard 280px cleanly',
        (tester) async {
      final repo = _FakeSocialRepo(
        commentPages: {
          0: [
            Comment(
              id: 101,
              authorId: 1,
              authorUsername: 'ana',
              authorDisplayName: 'Ana Nombre Muy Largo',
              content: 'Mi propio comentario',
              createdAt: DateTime.now().subtract(const Duration(minutes: 10)).toIso8601String(),
            ),
            Comment(
              id: 102,
              authorId: 2,
              authorUsername: 'luis',
              authorDisplayName: 'Luis Amigo',
              content: 'Comentario de otro usuario',
              createdAt: DateTime.now().subtract(const Duration(minutes: 35)).toIso8601String(),
            ),
          ],
          1: [
            Comment(
              id: 103,
              authorId: 3,
              authorUsername: 'marta',
              authorDisplayName: 'Marta',
              content: 'Comentario página 2',
              createdAt: DateTime.now().subtract(const Duration(hours: 2)).toIso8601String(),
            ),
          ],
        },
      );

      var deletedCallbackCount = 0;
      await _pumpViewport(
        tester,
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: CommentsSheet(
              postId: 55,
              onCommentAdded: () {},
              onCommentDeleted: () => deletedCallbackCount++,
            ),
          ),
        ),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        viewInsets: const EdgeInsets.only(bottom: 280),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(repo),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Mi propio comentario'), findsOneWidget);
      // Only own comment (id 101) shows delete icon
      expect(find.byTooltip('Eliminar comentario'), findsOneWidget);

      // Load page 2
      await tester.scrollUntilVisible(
        find.text('Cargar más'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Cargar más'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Comentario página 2'), findsOneWidget);

      // Scroll back up and delete own comment
      await tester.scrollUntilVisible(
        find.byTooltip('Eliminar comentario'),
        -120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Eliminar comentario'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(repo.deletedCommentIds, [101]);
      expect(deletedCallbackCount, 1);
      expect(find.text('Mi propio comentario'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('10. RankingScreen 3D/2D toggle & AthleteCardScreen 3D Avatar toggle', () {
    testWidgets('RankingScreen defaults to AnatomyViewer3D and toggles cleanly to 2D BodyMap',
        (tester) async {
      await _pumpViewport(
        tester,
        const RankingScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          myRanksProvider.overrideWith(
            (ref) async => [
              UserRank(muscleGroup: 'CHEST', currentRank: 'GOLD_2', rankPoints: 1450, best1RM: 110, totalVolume: 12000),
            ],
          ),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      expect(find.byType(BodyMap), findsNothing);

      // Toggle to 2D BodyMap
      await tester.scrollUntilVisible(
        find.text('2D'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('2D'));
      await tester.pump();
      expect(find.byType(BodyMap), findsOneWidget);
      expect(find.byType(AnatomyViewer3D), findsNothing);

      // Toggle back to 3D
      await tester.tap(find.text('3D'));
      await tester.pump();
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('AthleteCardScreen toggles between Carta and Avatar 3D with zero overflow at 360x640 @ 1.25x',
        (tester) async {
      await _pumpViewport(
        tester,
        const AthleteCardScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(
              id: 1,
              username: 'ana',
              displayName: 'Ana Strong',
              createdAt: '2026-01-01',
              totalWorkouts: 42,
              fitnessGoal: 'STRENGTH',
            ),
          ),
          myRanksProvider.overrideWith(
            (ref) async => [
              UserRank(muscleGroup: 'CHEST', currentRank: 'PLATINUM_2', rankPoints: 2600, best1RM: 120, totalVolume: 20000),
              UserRank(muscleGroup: 'QUADRICEPS', currentRank: 'GOLD_3', rankPoints: 1750, best1RM: 155, totalVolume: 30000),
            ],
          ),
          personalRecordsProvider.overrideWith((ref) async => const []),
          progressProvider.overrideWith(
            (ref) async => Progress.fromJson({
              'level': {'level': 8, 'totalXp': 5200, 'levelXp': 400, 'levelXpNeeded': 900},
              'weekXp': 720,
              'league': 'GOLD',
              'leaguePosition': 2,
              'leagueSize': 8,
            }),
          ),
          streakProvider.overrideWith((ref) async => Streak(currentStreak: 5, longestStreak: 12, multiplier: 1.1)),
          recoveryProvider.overrideWith((ref) async => const Recovery(overall: 85, muscles: [])),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Carta'), findsOneWidget);
      expect(find.text('Avatar 3D'), findsOneWidget);
      expect(find.byType(AnatomyViewer3D), findsNothing);

      await tester.tap(find.text('Avatar 3D'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      expect(find.textContaining('2 MÚSCULOS RANQUEADOS'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Carta'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(AnatomyViewer3D), findsNothing);
      expect(find.text('TITÁN DE FUERZA'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });

  group('11. Adversarial Break Tests (3D Hit-Tests, Crashes, Overflows, WCAG & Edge Cases)', () {
    testWidgets('ExerciseListScreen 3D polygon tap maps QUADS -> QUADRICEPS, auto-flips posterior & survives keyboard + Mapa 3D',
        (tester) async {
      final catalog = [
        Exercise(id: 1, name: 'Press de banca', muscleGroup: 'CHEST', category: 'COMPOUND'),
        Exercise(id: 2, name: 'Sentadilla frontal', muscleGroup: 'QUADRICEPS', category: 'COMPOUND'),
        Exercise(id: 3, name: 'Curl de bíceps', muscleGroup: 'BICEPS', category: 'ISOLATION'),
        Exercise(id: 4, name: 'Remo con barra', muscleGroup: 'BACK', category: 'COMPOUND'),
      ];

      // 1. Open Mapa 3D with soft keyboard open at 360x640 @ 1.25x -> zero overflow
      await _pumpViewport(
        tester,
        const ExerciseListScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        viewInsets: const EdgeInsets.only(bottom: 280),
        disableAnimations: true,
        overrides: [
          allExercisesProvider.overrideWith((ref) async => catalog),
        ],
      );
      await tester.tap(find.text('Mapa 3D'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      await _unmount(tester);

      // 2. Tap projected 3D QUADS polygon directly -> maps QUADS -> QUADRICEPS and filters exercises!
      await _pumpViewport(
        tester,
        const ExerciseListScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          allExercisesProvider.overrideWith((ref) async => catalog),
        ],
      );
      await tester.tap(find.text('Mapa 3D'));
      await tester.pump();
      expect(tester.takeException(), isNull);

      final viewerFinder = find.byType(AnatomyViewer3D);
      final viewerRect = tester.getRect(viewerFinder);
      const renderer = Renderer3D();
      final faces = MuscleMeshBuilder.build();
      final prepared = renderer.prepareFaces(
        faces: faces,
        camera: Camera3D(yaw: 0.0, pitch: 0.08, distance: 4.25),
        viewport: viewerRect.size,
      );
      final quadFace = prepared.lastWhere((f) => f.face.muscleGroup == 'QUADS');
      final quadCenterLocal = Offset(
        quadFace.screenPoints.map((p) => p.dx).reduce((a, b) => a + b) / quadFace.screenPoints.length,
        quadFace.screenPoints.map((p) => p.dy).reduce((a, b) => a + b) / quadFace.screenPoints.length,
      );

      await tester.tapAt(viewerRect.topLeft + quadCenterLocal);
      await tester.pump();

      expect(find.text('Filtro 3D: Cuádriceps'), findsOneWidget);
      expect(find.text('Sentadilla frontal'), findsOneWidget);
      expect(find.text('Press de banca'), findsNothing);

      // Selecting posterior chip 'Espalda' auto-orients 3D viewer to back (yaw == pi)
      await tester.tap(find.widgetWithText(ChoiceChip, 'Espalda'));
      await tester.pump();
      final viewer = tester.widget<AnatomyViewer3D>(viewerFinder);
      expect(viewer.initialYaw, closeTo(math.pi, 0.01));

      // Clear muscle filter and test accent-insensitive Spanish search ('biceps' -> 'Bíceps')
      await tester.tap(find.widgetWithText(ChoiceChip, 'Todos'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'biceps');
      await tester.pump();
      expect(find.text('Curl de bíceps'), findsOneWidget);
      expect(find.text('Press de banca'), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('FeedScreen inline Reintentar retries refresh (not dead loadMore) when refresh fails on last page',
        (tester) async {
      final repo = _FakeSocialRepo(
        allFeedPages: {
          0: [_samplePost(1, 'Post único página 0')],
        },
      );

      await _pumpViewport(
        tester,
        const FeedScreen(),
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(repo),
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(id: 1, username: 'ana', displayName: 'Ana', createdAt: ''),
          ),
        ],
      );

      expect(find.text('Post único página 0'), findsOneWidget);
      expect(find.text('Cargar más'), findsNothing); // last page -> hasMore == false

      // Trigger refresh while offline -> inline error card appears with Reintentar
      repo.failNextFeedCall = true;
      final container = ProviderScope.containerOf(tester.element(find.byType(FeedScreen)));
      await container.read(paginatedFeedProvider('all').notifier).refresh();
      await tester.pump();
      expect(find.text('Reintentar'), findsOneWidget);

      // Tap Reintentar -> must invoke refresh() and clear the error banner!
      final callsBeforeRetry = repo.feedCalls;
      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(repo.feedCalls, greaterThan(callsBeforeRetry));
      expect(find.text('Reintentar'), findsNothing);
      expect(find.text('Post único página 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('CreatePostScreen handles empty validation, image preview maxHeight:340 + 0.72 close scrim & picker failure errorSnackBar',
        (tester) async {
      // 1. Successful image pick + preview + close scrim + empty submit validation
      final picker = _FakeImagePicker(
        picked: XFile.fromData(_tinyPngBytes, name: 'gym.png', mimeType: 'image/png'),
      );
      await _pumpViewport(
        tester,
        CreatePostScreen(imagePicker: picker),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(_FakeSocialRepo()),
        ],
      );

      // Empty submit shows errorSnackBar
      await tester.tap(find.widgetWithText(GradientButton, 'Publicar'));
      await tester.pump();
      expect(find.text('Escribe algo para publicar'), findsOneWidget);

      // Attach image -> renders Image.memory inside ConstrainedBox(maxHeight: 340) + close scrim button
      await tester.tap(find.text('Añadir foto'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(Image), findsOneWidget);
      expect(find.byTooltip('Quitar imagen'), findsOneWidget);
      final constrained = tester.widget<ConstrainedBox>(
        find.ancestor(of: find.byType(Image), matching: find.byType(ConstrainedBox)).first,
      );
      expect(constrained.constraints.maxHeight, 340);

      // Remove attached image
      await tester.tap(find.byTooltip('Quitar imagen'));
      await tester.pump();
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);
      await _unmount(tester);

      // 2. Picker failure shows errorSnackBar cleanly
      final failingPicker = _FakeImagePicker(error: PlatformException(code: 'photo_access_denied'));
      await _pumpViewport(
        tester,
        CreatePostScreen(imagePicker: failingPicker),
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          socialRepositoryProvider.overrideWithValue(_FakeSocialRepo()),
        ],
      );
      await tester.tap(find.text('Añadir foto'));
      await tester.pump();
      expect(find.textContaining('No se pudo cargar la imagen'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('FriendsScreen Eliminar dialog has WCAG contrast under yellow white-label brand & clears _sentUsers after removeFriend',
        (tester) async {
      final whiteLabelYellow = BrandTheme.fromColors(
        primary: const Color(0xFFFFD600),
        secondary: const Color(0xFFFF6B00),
        isWhiteLabeled: true,
        clubName: 'Solar Gym',
      );
      final friendsRepo = _FakeFriendsRepo();
      var friends = [
        Friend(userId: 5, username: 'lucas', displayName: 'Lucas Amigo'),
      ];

      await _pumpViewport(
        tester,
        const FriendsScreen(),
        brand: whiteLabelYellow,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          friendsRepositoryProvider.overrideWithValue(friendsRepo),
          friendsListProvider.overrideWith((ref) async => List<Friend>.of(friends)),
          pendingRequestsProvider.overrideWith((ref) async => const []),
          userSearchProvider('lu').overrideWith(
            (ref) async => [
              UserSummary(id: 5, username: 'lucas', displayName: 'Lucas Amigo'),
            ],
          ),
        ],
      );

      // Open Safety menu -> Eliminar amigo -> verify destructive Obsidian confirm button uses pickOnColor(AppTheme.error) with >= 4.5:1 contrast
      await tester.tap(find.byTooltip('Más opciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar amigo'));
      await tester.pumpAndSettle();
      final deleteLabelFinder = find.descendant(
        of: find.byKey(const Key('obsidian_confirm_dialog_card')),
        matching: find.text('Eliminar'),
      );
      final deleteLabel = tester.widget<Text>(deleteLabelFinder);
      final fg = deleteLabel.style?.color;
      expect(fg, pickOnColor(AppTheme.error));
      expect(contrastRatio(fg!, AppTheme.error), greaterThanOrEqualTo(4.5));

      // Confirm deletion -> removes friend and invalidates list
      friends = [];
      await tester.tap(deleteLabelFinder);
      await tester.pumpAndSettle();
      expect(friendsRepo.removedUserIds, [5]);
      expect(find.text('Aún no tienes amigos'), findsOneWidget);

      // Search for Lucas again -> '+' button must be shown cleanly
      await tester.tap(find.text('Buscar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'lu');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(find.byIcon(Icons.person_add_alt_1_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('WrappedScreen handles unsorted topMuscles max, short 800x360 landscape & error state without overflow',
        (tester) async {
      final unsortedWrapped = Wrapped.fromJson({
        'year': 2026,
        'month': 10,
        'monthLabel': 'octubre 2026',
        'workouts': 8,
        'activeDays': 8,
        'minutes': 420,
        'volume': 12500.0,
        'sets': 90,
        'reps': 800,
        'longestWorkoutMinutes': 70,
        'previousWorkouts': 6,
        'previousVolume': 10000.0,
        'volumeChangePct': 25,
        'topExerciseId': 1,
        'topExercise': 'Sentadilla',
        'topExerciseSets': 20,
        'topExerciseVolume': 4000.0,
        'topMuscles': [
          {'muscleGroup': 'CHEST', 'sets': 10},
          {'muscleGroup': 'QUADRICEPS', 'sets': 40},
        ],
        'favoriteDay': 'MONDAY',
        'favoriteTime': 'MORNING',
        'records': const [],
        'longestStreak': 4,
        'xpEarned': 1500,
        'level': 5,
        'volumePercentile': 75,
        'archetype': 'Atleta completo',
        'archetypeDescription': 'Equilibrio total.',
      });

      await _pumpViewport(
        tester,
        const WrappedScreen(year: 2026, month: 10),
        logicalSize: const Size(800, 360),
        textScale: 1.0,
        disableAnimations: true,
        overrides: [
          wrappedProvider.overrideWith((ref, _) async => unsortedWrapped),
        ],
      );

      // Navigate to _muscles slide (slide 4: intro -> workouts -> volume -> topExercise -> muscles)
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byTooltip('Siguiente'));
        await tester.pump();
      }
      expect(find.text('1. Pecho'), findsOneWidget);
      expect(find.text('2. Cuádriceps'), findsOneWidget);

      // Verify CHEST (10/40 = 0.25) and QUADRICEPS (40/40 = 1.0) FractionallySizedBox widthFactors!
      final bars = tester.widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox)).toList();
      expect(bars.length, 2);
      expect(bars[0].widthFactor, closeTo(0.25, 0.01));
      expect(bars[1].widthFactor, closeTo(1.0, 0.01));
      expect(tester.takeException(), isNull);
      await _unmount(tester);

      // Verify WrappedScreen error state renders cleanly with styled Cerrar button
      await _pumpViewport(
        tester,
        const WrappedScreen(year: 2026, month: 10),
        disableAnimations: true,
        overrides: [
          wrappedProvider.overrideWith((ref, _) => Future<Wrapped>.error('offline')),
        ],
      );
      expect(find.text('Cerrar'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('UserProfileScreen falls back silently on compareRanks DioException & skips compareRanks for self',
        (tester) async {
      final failingRanking = _FakeRankingRepo(const [], failCompare: true);
      await _pumpViewport(
        tester,
        const UserProfileScreen(userId: 2),
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          rankingRepositoryProvider.overrideWithValue(failingRanking),
          userProfileProvider(2).overrideWith(
            (ref) async => UserProfile(
              id: 2,
              username: 'carlos',
              displayName: 'Carlos',
              createdAt: '',
              fitnessGoal: 'UNKNOWN_FUTURE_GOAL',
            ),
          ),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(failingRanking.compareCalls, 1);
      await tester.drag(find.byType(ListView).first, const Offset(0, -280));
      await tester.pump();
      expect(find.byType(AnatomyViewer3D), findsOneWidget);
      await _unmount(tester);

      // Viewing own profile (userId == currentUserId == 1) must NOT call compareRanks
      final selfRanking = _FakeRankingRepo(const []);
      await _pumpViewport(
        tester,
        const UserProfileScreen(userId: 1),
        disableAnimations: true,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          rankingRepositoryProvider.overrideWithValue(selfRanking),
          userProfileProvider(1).overrideWith(
            (ref) async => UserProfile(id: 1, username: 'ana', displayName: 'Ana', createdAt: ''),
          ),
        ],
      );
      expect(selfRanking.compareCalls, 0);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('LoginScreen handles 960x700 @ 1.5x without overflow & survives unmount mid-login without StateError',
        (tester) async {
      final completer = Completer<AuthResponse>();
      final authRepo = _SlowAuthRepo(completer);

      await _pumpViewport(
        tester,
        const LoginScreen(),
        logicalSize: const Size(960, 700),
        textScale: 1.5,
        disableAnimations: true,
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
        ],
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(AnatomyViewer3D), findsOneWidget);

      // Start login, then unmount LoginScreen BEFORE login resolves (simulating GoRouter redirect)
      await tester.enterText(find.byType(TextFormField).at(0), 'ana');
      await tester.enterText(find.byType(TextFormField).at(1), 'secret123');
      await tester.tap(find.widgetWithText(GradientButton, 'Iniciar sesión'));
      await tester.pump();

      await tester.pumpWidget(const SizedBox());
      completer.complete(
        AuthResponse(accessToken: 'a', refreshToken: 'r', userId: 1, username: 'ana'),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('CommentsSheet inside real showModalBottomSheet survives 360x560 + topPad:44 + keyboard:320, errors & mid-refresh unmount',
        (tester) async {
      final repo = _FakeSocialRepo(
        commentPages: {
          0: [
            Comment(
              id: 101,
              authorId: 1,
              authorUsername: 'ana',
              authorDisplayName: 'Ana',
              content: 'Primer comentario',
              createdAt: DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
            ),
          ],
          1: [
            Comment(
              id: 102,
              authorId: 2,
              authorUsername: 'luis',
              authorDisplayName: 'Luis',
              content: 'Segundo comentario',
              createdAt: DateTime.now().subtract(const Duration(minutes: 10)).toIso8601String(),
            ),
          ],
        },
      );

      tester.view.physicalSize = const Size(360 * 2, 560 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserIdProvider.overrideWithValue(1),
            socialRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (context, w) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.25),
                padding: const EdgeInsets.only(top: 44),
                viewInsets: const EdgeInsets.only(bottom: 320),
              ),
              child: w!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () => showModalBottomSheet(
                      context: ctx,
                      isScrollControlled: true,
                      builder: (_) => CommentsSheet(postId: 77, onCommentAdded: () {}),
                    ),
                    child: const Text('Abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Primer comentario'), findsOneWidget);

      // Fail page-2 loadMore -> shows inline error cleanly without overflow
      repo.failNextCommentsPage1 = true;
      await tester.scrollUntilVisible(
        find.text('Cargar más'),
        60,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Cargar más'));
      await tester.pump();
      await tester.tap(find.text('Cargar más'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Sin conexión'), findsOneWidget);

      // Fail own-comment delete -> shows inline error banner inside open modal sheet
      repo.failDeleteComment = true;
      await tester.scrollUntilVisible(
        find.byTooltip('Eliminar comentario'),
        -60,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byTooltip('Eliminar comentario'));
      await tester.pump();
      await tester.tap(find.byTooltip('Eliminar comentario'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Sin conexión'), findsWidgets);

      // Send comment and close sheet BEFORE post-send refresh completes -> ZERO StateError!
      final pendingRefresh = Completer<PagedResponse<Comment>>();
      repo.nextCommentsRefreshCompleter = pendingRefresh;
      await tester.enterText(find.byType(TextField), 'Nuevo comentario');
      await tester.tap(find.byTooltip('Enviar comentario'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      pendingRefresh.complete(
        PagedResponse<Comment>(
          content: const [],
          page: 0,
          size: 20,
          totalElements: 0,
          totalPages: 1,
          last: true,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('RankingScreen 3D polygon tap maps QUADS -> QUADRICEPS -> opens MuscleRankSheet & podium settles under reduced motion',
        (tester) async {
      await _pumpViewport(
        tester,
        const RankingScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          myRanksProvider.overrideWith(
            (ref) async => [
              UserRank(muscleGroup: 'QUADRICEPS', currentRank: 'PLATINUM_2', rankPoints: 2650, best1RM: 170, totalVolume: 32000),
            ],
          ),
          leaderboardProvider('QUADRICEPS').overrideWith(
            (ref) async => [
              LeaderboardEntry(position: 1, userId: 1, username: 'ana', displayName: 'Ana Top', currentRank: 'ELITE', rankPoints: 5800, best1RM: 190),
            ],
          ),
        ],
      );

      await tester.scrollUntilVisible(
        find.byType(AnatomyViewer3D),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();

      final viewerFinder = find.byType(AnatomyViewer3D);
      final viewerRect = tester.getRect(viewerFinder);
      const renderer = Renderer3D();
      final prepared = renderer.prepareFaces(
        faces: MuscleMeshBuilder.build(),
        camera: Camera3D(yaw: 0.0, pitch: 0.08, distance: 4.25),
        viewport: viewerRect.size,
      );
      final quadFace = prepared.lastWhere((f) => f.face.muscleGroup == 'QUADS');
      final quadCenterLocal = Offset(
        quadFace.screenPoints.map((p) => p.dx).reduce((a, b) => a + b) / quadFace.screenPoints.length,
        quadFace.screenPoints.map((p) => p.dy).reduce((a, b) => a + b) / quadFace.screenPoints.length,
      );

      await tester.tapAt(viewerRect.topLeft + quadCenterLocal);
      await tester.pumpAndSettle();

      // MuscleRankSheet opened for QUADRICEPS ('Cuádriceps')
      expect(find.text('Cuádriceps'), findsWidgets);
      expect(find.text('Platino II'), findsWidgets);

      // Navigate to Clasificación tab -> pumpAndSettle must NOT hang on podium place-1 trophy under disableAnimations!
      await tester.ensureVisible(find.text('Ver clasificación'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver clasificación'));
      await tester.pumpAndSettle();
      expect(find.text('Ana Top'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('AthleteCardScreen Avatar 3D preserves vertical ListView scroll at 360x640 @ 1.25x & propagates white-label BrandTheme',
        (tester) async {
      final whiteLabelBrand = BrandTheme.fromColors(
        primary: const Color(0xFFFF6B00),
        secondary: const Color(0xFF22D39B),
        isWhiteLabeled: true,
        clubName: 'Nitro Club',
      );
      await _pumpViewport(
        tester,
        const AthleteCardScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        brand: whiteLabelBrand,
        overrides: [
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(
              id: 1,
              username: 'ana',
              displayName: 'Ana Strong',
              createdAt: '',
              totalWorkouts: 42,
              fitnessGoal: 'STRENGTH',
            ),
          ),
          myRanksProvider.overrideWith(
            (ref) async => [
              UserRank(muscleGroup: 'CHEST', currentRank: 'GOLD_2', rankPoints: 1450, best1RM: 110, totalVolume: 14000),
            ],
          ),
          personalRecordsProvider.overrideWith((ref) async => const []),
        ],
      );

      // Verify white-label brand.secondary propagated to archetype text (no leaked AppTheme.accent!)
      final archetypeText = tester.widget<Text>(find.text('TITÁN DE FUERZA'));
      expect(archetypeText.style?.color, whiteLabelBrand.secondary);

      // Switch to Avatar 3D and verify vertical drag directly over AnatomyViewer3D still scrolls ListView!
      await tester.tap(find.text('Avatar 3D'));
      await tester.pump();
      expect(find.byType(AnatomyViewer3D), findsOneWidget);

      final beforeAvatarY = tester.getTopLeft(find.byType(AnatomyViewer3D)).dy;
      await tester.drag(find.byType(AnatomyViewer3D), const Offset(0, -240));
      await tester.pump();
      final afterAvatarY = tester.getTopLeft(find.byType(AnatomyViewer3D)).dy;
      expect(afterAvatarY, lessThan(beforeAvatarY - 60));
      expect(find.byType(GradientButton), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('CreateRoutineScreen auto-flips 3D preview for posterior muscle, limits digits & shows empty errorSnackBar',
        (tester) async {
      await _pumpViewport(
        tester,
        const CreateRoutineScreen(),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        overrides: [
          routineRepositoryProvider.overrideWithValue(_FakeRoutineRepo()),
          allExercisesProvider.overrideWith(
            (ref) async => [
              Exercise(id: 9, name: 'Dominadas pronas', muscleGroup: 'LATS', category: 'COMPOUND'),
            ],
          ),
        ],
      );

      // Empty save -> errorSnackBar
      await tester.scrollUntilVisible(
        find.widgetWithText(GradientButton, 'Guardar rutina'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.widgetWithText(GradientButton, 'Guardar rutina'));
      await tester.pump();
      expect(find.text('Nombre y al menos un ejercicio requeridos'), findsOneWidget);

      // Add posterior exercise (LATS) -> 3D preview auto-orients to back view (initialYaw == pi)
      await tester.scrollUntilVisible(
        find.byTooltip('Añadir ejercicio'),
        -220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Añadir ejercicio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dominadas pronas'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byType(AnatomyViewer3D),
        -220,
        scrollable: find.byType(Scrollable).first,
      );
      final viewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
      expect(viewer.initialYaw, closeTo(math.pi, 0.01));
      expect(viewer.muscleColors.containsKey('LATS'), isTrue);

      // Digit limiters on Series (max 2) and Desc.(s) (max 3)
      await tester.scrollUntilVisible(
        find.text('Series'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      final seriesField = find.ancestor(of: find.text('Series'), matching: find.byType(TextFormField));
      final restField = find.ancestor(of: find.text('Desc.(s)'), matching: find.byType(TextFormField));
      await tester.enterText(seriesField, '12345');
      await tester.enterText(restField, '98765');
      await tester.pump();
      expect(find.text('12'), findsOneWidget);
      expect(find.text('987'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('CompareScreen applies duel win/loss/tie colors & lead-scaled intensity cleanly under yellow white-label brand',
        (tester) async {
      final whiteLabelYellow = BrandTheme.fromColors(
        primary: const Color(0xFFFFD600),
        secondary: const Color(0xFF00D9FF),
        isWhiteLabeled: true,
        clubName: 'Gold Gym',
      );
      await _pumpViewport(
        tester,
        const CompareScreen(userId: 2),
        logicalSize: const Size(360, 640),
        textScale: 1.25,
        disableAnimations: true,
        brand: whiteLabelYellow,
        overrides: [
          currentUserIdProvider.overrideWithValue(1),
          myProfileProvider.overrideWith(
            (ref) async => UserProfile(id: 1, username: 'ana', displayName: 'Ana', createdAt: ''),
          ),
          userProfileProvider(2).overrideWith(
            (ref) async => UserProfile(id: 2, username: 'bob', displayName: 'Bob', createdAt: ''),
          ),
          myRanksProvider.overrideWith(
            (ref) async => [
              UserRank(muscleGroup: 'CHEST', currentRank: 'PLATINUM_2', rankPoints: 2600, best1RM: 120, totalVolume: 20000),
              UserRank(muscleGroup: 'QUADRICEPS', currentRank: 'BRONZE_2', rankPoints: 150, best1RM: 80, totalVolume: 5000),
              UserRank(muscleGroup: 'BACK', currentRank: 'SILVER_3', rankPoints: 800, best1RM: 110, totalVolume: 12000),
            ],
          ),
          rankingRepositoryProvider.overrideWithValue(
            _FakeRankingRepo([
              UserRank(muscleGroup: 'CHEST', currentRank: 'BRONZE_3', rankPoints: 260, best1RM: 70, totalVolume: 4000),
              UserRank(muscleGroup: 'QUADRICEPS', currentRank: 'DIAMOND', rankPoints: 4200, best1RM: 190, totalVolume: 40000),
              UserRank(muscleGroup: 'BACK', currentRank: 'SILVER_3', rankPoints: 800, best1RM: 110, totalVolume: 12000),
            ]),
          ),
        ],
      );

      final viewer = tester.widget<AnatomyViewer3D>(find.byType(AnatomyViewer3D));
      expect(viewer.muscleColors['CHEST'], whiteLabelYellow.primary);
      expect(viewer.muscleColors['QUADS'], AppTheme.hot);
      expect(viewer.muscleColors['BACK'], const Color(0xFF525673));
      // Large lead (CHEST: 2600 vs 260 -> 90% lead) glows significantly brighter than tie (BACK)
      expect(viewer.muscleIntensity['CHEST']!, greaterThan(0.85));
      expect(viewer.muscleIntensity['QUADS']!, greaterThan(0.85));
      expect(viewer.muscleIntensity['BACK']!, lessThan(0.45));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });
}
