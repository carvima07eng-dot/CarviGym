import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/ranking.dart';
import 'api_client.dart';

final rankingRepositoryProvider = Provider((ref) =>
    RankingRepository(ref.read(dioProvider)));

class RankingRepository {
  final Dio _dio;
  RankingRepository(this._dio);

  Future<List<UserRank>> getMyRanks() async {
    final response = await _dio.get('/rankings/me');
    return (response.data as List).map((e) => UserRank.fromJson(e)).toList();
  }

  Future<List<LeaderboardEntry>> getLeaderboard(String muscleGroup) async {
    final response = await _dio.get('/rankings/leaderboard/$muscleGroup');
    return (response.data as List).map((e) => LeaderboardEntry.fromJson(e)).toList();
  }

  Future<List<UserRank>> compareRanks(int otherUserId) async {
    final response = await _dio.get('/rankings/compare/$otherUserId');
    return (response.data as List).map((e) => UserRank.fromJson(e)).toList();
  }
}
