import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/gamification.dart';
import 'api_client.dart';

final gamificationRepositoryProvider =
    Provider((ref) => GamificationRepository(ref.read(dioProvider)));

class GamificationRepository {
  final Dio _dio;
  GamificationRepository(this._dio);

  void _guardVoidResponse(Response<dynamic> response) {
    final data = response.data;
    if (data is String && data.trim().isNotEmpty) {
      expectJsonMap(data, requestOptions: response.requestOptions);
    }
  }

  Future<List<Badge>> getBadges() async {
    final response = await _dio.get('/gamification/badges');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => Badge.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<Streak> getStreak() async {
    final response = await _dio.get('/gamification/streak');
    return Streak.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<List<Challenge>> getChallenges() async {
    final response = await _dio.get('/gamification/challenges');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => Challenge.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> joinChallenge(int id) async {
    final response = await _dio.post('/gamification/challenges/$id/join');
    _guardVoidResponse(response);
  }

  Future<List<Map<String, dynamic>>> getChallengeLeaderboardRaw(int id) async {
    final response = await _dio.get('/gamification/challenges/$id/leaderboard');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> createChallenge({
    required String title,
    required String description,
    required String type,
    required String targetMetric,
    int? targetExerciseId,
    String? targetMuscleGroup,
  }) async {
    final response = await _dio.post('/gamification/challenges', data: {
      'title': title,
      'description': description,
      'type': type,
      'targetMetric': targetMetric,
      if (targetExerciseId != null) 'targetExerciseId': targetExerciseId,
      if (targetMuscleGroup != null) 'targetMuscleGroup': targetMuscleGroup,
    });
    if (response.data != null) {
      expectJsonMap(response.data, requestOptions: response.requestOptions);
    }
  }

  Future<WeeklySummary> getWeeklySummary() async {
    final response = await _dio.get('/gamification/weekly-summary');
    return WeeklySummary.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }
}
