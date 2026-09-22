import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/ranking.dart';
import 'api_client.dart';

final rankingRepositoryProvider = Provider((ref) =>
    RankingRepository(ref.read(dioProvider)));

class RankingRepository {
  final Dio _dio;
  RankingRepository(this._dio);

  Future<List<UserMuscleRank>> getMyRanks() async {
    final response = await _dio.get('/rankings/me');
    return (response.data as List).map((e) => UserMuscleRank.fromJson(e)).toList();
  }

  Future<List<UserMuscleRank>> getLeaderboard(String muscleGroup) async {
    final response = await _dio.get('/rankings/leaderboard/$muscleGroup');
    return (response.data as List).map((e) => UserMuscleRank.fromJson(e)).toList();
  }

  Future<Map<String, dynamic>> compareRanks(int otherUserId) async {
    final response = await _dio.get('/rankings/compare/$otherUserId');
    return response.data;
  }
}
