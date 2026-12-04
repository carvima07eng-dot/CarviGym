import 'dart:async';
import 'dart:typed_data';
import 'package:carvigym/config/api_config.dart';
import 'package:carvigym/models/auth.dart';
import 'package:carvigym/models/chat.dart';
import 'package:carvigym/models/coach.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/social.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/models/workout.dart';
import 'package:carvigym/models/workout_set.dart';
import 'package:carvigym/providers/coach_provider.dart';
import 'package:carvigym/providers/workout_provider.dart';
import 'package:carvigym/repositories/api_client.dart';
import 'package:carvigym/repositories/coach_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _DelayedCoachRepository extends CoachRepository {
  final Completer<CoachMessage> askCompleter = Completer<CoachMessage>();
  _DelayedCoachRepository() : super(Dio());

  @override
  Future<List<CoachMessage>> getMessages({int? conversationId}) async => const [];

  @override
  Future<CoachMessage> ask(String content, {int? conversationId}) => askCompleter.future;
}

class _CancelledCoachRepository extends CoachRepository {
  _CancelledCoachRepository() : super(Dio());

  @override
  Future<List<CoachMessage>> getMessages({int? conversationId}) async =>
      throw DioException(requestOptions: RequestOptions(path: '/coach/messages'), type: DioExceptionType.cancel);
}

// JSON payloads mirror the Spring Boot DTOs; keep them in sync with backend/**/dto.
void main() {
  test('LoginRequest sends the field the backend expects', () {
    final json = LoginRequest(usernameOrEmail: 'ana', password: 'x').toJson();
    expect(json, {'username': 'ana', 'password': 'x'});
  });

  test('UserProfile parses UserProfileDTO', () {
    final p = UserProfile.fromJson({
      'id': 1, 'username': 'ana', 'displayName': 'Ana', 'bio': null,
      'profileImageUrl': null, 'isOnline': false, 'lastSeen': null,
      'createdAt': '2026-09-22T23:09:44.215339', 'totalWorkouts': 3,
      'followersCount': 2, 'followingCount': 5,
    });
    expect(p.followersCount, 2);
    expect(p.followingCount, 5);
  });

  test('Workout parses WorkoutDTO with nested sets', () {
    final w = Workout.fromJson({
      'id': 1, 'userId': 1, 'startedAt': '2026-09-22T23:09:55', 'finishedAt': null,
      'notes': null, 'isLive': false, 'durationMinutes': null, 'totalVolume': null,
      'sets': [{
        'id': 1, 'exerciseId': 1, 'exerciseName': 'Press Banca', 'muscleGroup': 'CHEST',
        'setNumber': 1, 'weight': 80.0, 'reps': 10, 'rpe': 7,
        'estimated1RM': 106.67, 'completedAt': '2026-09-22T23:10:10',
      }],
    });
    expect(w.totalVolume, 0);
    expect(w.sets.single.rpe, 7.0);
  });

  test('UserRank and LeaderboardEntry parse ranking DTOs', () {
    final rank = UserRank.fromJson({
      'muscleGroup': 'CHEST', 'currentRank': 'SILVER_3', 'rankPoints': 816,
      'best1RM': 116.6, 'totalVolume': 2020.0, 'nextRankPoints': 1100,
      'progressToNextRank': 0.05,
    });
    final entry = LeaderboardEntry.fromJson({
      'position': 1, 'userId': 4, 'username': 'ana', 'displayName': null,
      'profileImageUrl': null, 'currentRank': 'GOLD_1', 'rankPoints': 1500, 'best1RM': 140,
    });
    expect(rank.nextRankPoints, 1100);
    expect(entry.best1RM, 140.0);
  });

  test('Badge, Challenge and WeeklySummary parse gamification DTOs', () {
    final badge = Badge.fromJson({
      'id': 1, 'code': 'centurion', 'name': 'Centurión', 'description': 'd',
      'iconUrl': null, 'category': 'STRENGTH', 'unlocked': true,
      'unlockedAt': '2026-09-22T10:00:00',
    });
    final challenge = Challenge.fromJson({
      'id': 1, 'title': 't', 'description': 'd', 'type': 'WEEKLY', 'scope': 'GLOBAL',
      'targetMetric': 'total_volume', 'targetMuscleGroup': 'BACK',
      'targetExerciseName': null, 'startDate': '2026-09-21', 'endDate': '2026-09-28',
      'participantCount': 3, 'joined': true, 'myProgress': 1500,
    });
    final summary = WeeklySummary.fromJson({
      'totalWorkouts': 4, 'totalVolume': 12000.5, 'newPRs': ['Press Banca'],
      'muscleDistribution': [], 'volumeChangePercent': -3.2, 'currentStreak': 6,
    });
    expect(badge.unlocked, isTrue);
    expect(challenge.myProgress, 1500.0);
    expect(summary.newPRs, ['Press Banca']);
  });

  test('Stats models parse stats DTOs', () {
    final pr = PersonalRecord.fromJson({
      'exerciseId': 1, 'exerciseName': 'Press Banca', 'muscleGroup': 'CHEST',
      'best1RM': 116.6, 'maxWeight': 100.0, 'maxReps': 10,
    });
    final vol = VolumeData.fromJson({'weekLabel': 'S38', 'totalVolume': 5000});
    final dist = MuscleDistribution.fromJson({'muscleGroup': 'CHEST', 'volume': 900, 'percentage': 45.0});
    expect(pr.maxWeight, 100.0);
    expect(vol.totalVolume, 5000.0);
    expect(dist.volume, 900.0);
  });

  test('Post and Comment parse social DTOs', () {
    final post = Post.fromJson({
      'id': 1, 'authorId': 2, 'authorUsername': 'ana', 'authorDisplayName': 'Ana',
      'authorProfileImageUrl': '/uploads/avatars/a.jpg', 'content': 'Hola',
      'imageUrl': null, 'postType': 'TEXT', 'referenceId': null, 'visibility': 'PUBLIC',
      'likesCount': 1, 'commentsCount': 0, 'likedByMe': true, 'createdAt': '2026-09-22T10:00:00',
    });
    final comment = Comment.fromJson({
      'id': 1, 'authorId': 2, 'authorUsername': 'ana', 'authorDisplayName': null,
      'authorProfileImageUrl': null, 'content': 'Bien!', 'createdAt': '2026-09-22T10:00:00',
    });
    expect(post.authorId, 2);
    expect(comment.authorUsername, 'ana');
  });

  test('Chat models parse chat DTOs', () {
    final msg = ChatMessage.fromJson({
      'id': 1, 'senderId': 1, 'senderUsername': 'ana', 'receiverId': 2,
      'content': 'Hola', 'isRead': false, 'createdAt': '2026-09-22T10:00:00',
    });
    final conv = Conversation.fromJson({
      'userId': 2, 'username': 'pablo', 'displayName': null, 'profileImageUrl': null,
      'lastMessage': 'Hola', 'lastMessageAt': '2026-09-22T10:00:00',
      'unreadCount': 1, 'isOnline': false,
    });
    expect(msg.createdAt, isNotEmpty);
    expect(conv.userId, 2);
  });

  test('Friend parses FriendDTO', () {
    final f = Friend.fromJson({
      'userId': 3, 'username': 'eva', 'displayName': 'Eva',
      'profileImageUrl': null, 'isOnline': true,
    });
    expect(f.userId, 3);
  });

  test('ApiConfig.normalizeHost handles http, https, bare IP and blank input', () {
    expect(ApiConfig.normalizeHost('192.168.1.20'), '192.168.1.20:8080');
    expect(ApiConfig.normalizeHost('http://192.168.1.20:9090/'), '192.168.1.20:9090');
    expect(ApiConfig.normalizeHost('https://gym.example.com/'), 'https://gym.example.com');
    expect(ApiConfig.normalizeHost('   '), '');
    expect(ApiConfig.normalizeHost('http://'), '');
    expect(ApiConfig.normalizeHost('https://'), '');
    expect(ApiConfig.originFor('https://gym.example.com'), 'https://gym.example.com');
    expect(ApiConfig.originFor('192.168.1.20:8080'), 'http://192.168.1.20:8080');
  });

  test('WorkoutSession computes progressive overload suggestions and PRs safely', () {
    final workout = Workout(
      id: 10, userId: 1, startedAt: '2026-10-01T10:00:00', isLive: true, totalVolume: 0,
      sets: [
        WorkoutSet(
          id: 1, exerciseId: 1, exerciseName: 'Press Banca', muscleGroup: 'CHEST',
          setNumber: 1, weight: 100, reps: 5, estimated1RM: 116.7,
        ),
        WorkoutSet(
          id: 2, exerciseId: 1, exerciseName: 'Press Banca', muscleGroup: 'CHEST',
          setNumber: 2, weight: 90, reps: 5, estimated1RM: 105.0,
        ),
      ],
    );
    final session = WorkoutSession(
      workout: workout,
      plan: const [
        PlannedExercise(exerciseId: 1, name: 'Press Banca', muscleGroup: 'CHEST'),
        PlannedExercise(exerciseId: 2, name: 'Curl Bíceps', muscleGroup: 'BICEPS'),
        PlannedExercise(exerciseId: 3, name: 'Sentadilla', muscleGroup: 'QUADRICEPS'),
        PlannedExercise(exerciseId: 4, name: 'Remo', muscleGroup: 'BACK'),
      ],
      history: {
        1: [ProgressionData(date: '2026-09-25T10:00:00', weight: 95, reps: 5, estimated1RM: 110.8)],
        2: [ProgressionData(date: '2026-09-25T10:00:00', weight: 14, reps: 10, estimated1RM: 18.7)],
        3: [ProgressionData(date: '2026-09-25T10:00:00', weight: 100, reps: 6, estimated1RM: 120.0)],
        4: [ProgressionData(date: 'not-a-date', weight: 60, reps: 8, estimated1RM: 76.0)],
      },
      ranksBefore: null,
      badgesBefore: null,
    );

    // Already has sets -> mirrors last set
    expect(session.suggestion(1), (weight: 90.0, reps: 5));
    // weight < 20 & reps >= 8 -> +1.0 kg
    expect(session.suggestion(2), (weight: 15.0, reps: 10));
    // reps < 8 -> +1 rep
    expect(session.suggestion(3), (weight: 100.0, reps: 7));
    // Malformed date in history returns null instead of throwing FormatException
    expect(session.lastPerformance(4), isNull);

    expect(session.isPR(workout.sets[0]), isTrue);
    expect(session.isPR(workout.sets[1]), isFalse);
  });

  test('RestTimerNotifier ignores non-positive durations and supports add/stop', () {
    final timer = RestTimerNotifier();
    addTearDown(timer.dispose);

    timer.start(0);
    expect(timer.state.active, isFalse);
    timer.start(-15);
    expect(timer.state.active, isFalse);

    timer.start(60);
    expect(timer.state.active, isTrue);
    expect(timer.state.total, 60);
    expect(timer.state.remaining, 60);

    timer.add(30);
    expect(timer.state.total, greaterThanOrEqualTo(89));
    expect(timer.state.remaining, greaterThanOrEqualTo(89));

    timer.stop();
    expect(timer.state.active, isFalse);
    expect(timer.state.remaining, 0);
  });

  test('CoachChatNotifier ignores stale send response after switching to a new conversation', () async {
    final repo = _DelayedCoachRepository();
    final notifier = CoachChatNotifier(repo);
    addTearDown(notifier.dispose);

    // Wait for initial load()
    await Future<void>.delayed(Duration.zero);
    expect(notifier.state.valueOrNull?.messages, isEmpty);

    final sendFuture = notifier.send('Pregunta antigua');
    expect(notifier.state.valueOrNull?.thinking, isTrue);

    // User switches to a fresh conversation while previous response is still in flight
    notifier.newConversation();
    expect(notifier.state.valueOrNull?.messages, isEmpty);
    expect(notifier.state.valueOrNull?.thinking, isFalse);

    repo.askCompleter.complete(const CoachMessage(conversationId: 99, role: 'assistant', content: 'Respuesta tardía'));
    await sendFuture;

    // Stale answer must NOT overwrite the new empty conversation
    expect(notifier.state.valueOrNull?.conversationId, isNull);
    expect(notifier.state.valueOrNull?.messages, isEmpty);
  });

  test('CoachChatNotifier stays clean on cancelled unauthenticated load', () async {
    final notifier = CoachChatNotifier(_CancelledCoachRepository());
    addTearDown(notifier.dispose);
    await Future<void>.delayed(Duration.zero);

    expect(notifier.state.hasError, isFalse);
    expect(notifier.state.valueOrNull?.messages, isEmpty);
  });

  test('detectImageMediaType inspects magic bytes even with mismatched filenames', () {
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00]);
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
    final gif = Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]);
    final webp = Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]);

    expect(detectImageMediaType(png, filename: 'photo')?.mimeType, 'image/png');
    expect(detectImageMediaType(jpeg, filename: 'wrong.png')?.mimeType, 'image/jpeg');
    expect(detectImageMediaType(gif)?.mimeType, 'image/gif');
    expect(detectImageMediaType(webp)?.mimeType, 'image/webp');
    expect(detectImageMediaType(Uint8List.fromList([1, 2, 3]), filename: 'noext'), isNull);
  });

  test('Model display name getters fall back to username when displayName is blank', () {
    expect(Conversation(userId: 1, username: 'ana', displayName: '').name, 'ana');
    expect(Friend(userId: 1, username: 'luis', displayName: '   ').name, 'luis');
    expect(UserSummary(id: 1, username: 'eva', displayName: '').name, 'eva');
    expect(LeaderboardEntry(position: 1, userId: 1, username: 'pau', displayName: '',
      currentRank: 'GOLD_1', rankPoints: 1200, best1RM: 100).name, 'pau');
    expect(Post(id: 1, authorId: 1, authorUsername: 'mar', authorDisplayName: '',
      postType: 'GENERAL', visibility: 'PUBLIC', createdAt: '').authorName, 'mar');
    expect(Comment(id: 1, authorId: 1, authorUsername: 'teo', authorDisplayName: '',
      content: 'ok', createdAt: '').authorName, 'teo');
  });
}
