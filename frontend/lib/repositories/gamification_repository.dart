import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/gamification.dart';
import 'api_client.dart';

final gamificationRepositoryProvider = Provider((ref) =>
    GamificationRepository(ref.read(dioProvider)));

class GamificationRepository {
  final Dio _dio;
  GamificationRepository(this._dio);

  Future<List<Badge>> getBadges() async {
    final response = await _dio.get('/gamification/badges');
    return (response.data as List).map((e) => Badge.fromJson(e)).toList();
  }

  Future<Streak> getStreak() async {
    final response = await _dio.get('/gamification/streak');
    return Streak.fromJson(response.data);
  }

  Future<List<Challenge>> getChallenges() async {
    final response = await _dio.get('/gamification/challenges');
    return (response.data as List).map((e) => Challenge.fromJson(e)).toList();
  }

  Future<void> joinChallenge(int id) async {
    await _dio.post('/gamification/challenges/$id/join');
  }

  Future<WeeklySummary> getWeeklySummary() async {
    final response = await _dio.get('/gamification/weekly-summary');
    return WeeklySummary.fromJson(response.data);
  }
}
