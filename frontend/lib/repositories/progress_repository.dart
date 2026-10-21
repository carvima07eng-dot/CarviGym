import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/progress.dart';
import 'api_client.dart';

final progressRepositoryProvider = Provider((ref) => ProgressRepository(ref.read(dioProvider)));

class ProgressRepository {
  final Dio _dio;
  ProgressRepository(this._dio);

  Future<Progress> getProgress() async {
    final response = await _dio.get('/progress/me');
    return Progress.fromJson(response.data);
  }

  Future<LeagueTable> getLeague() async {
    final response = await _dio.get('/progress/league');
    return LeagueTable.fromJson(response.data);
  }
}
