import 'package:carvigym/models/auth.dart';
import 'package:carvigym/models/chat.dart';
import 'package:carvigym/models/gamification.dart';
import 'package:carvigym/models/ranking.dart';
import 'package:carvigym/models/social.dart';
import 'package:carvigym/models/stats.dart';
import 'package:carvigym/models/user.dart';
import 'package:carvigym/models/workout.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
