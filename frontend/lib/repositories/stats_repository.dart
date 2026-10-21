import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/recovery.dart';
import '../models/stats.dart';
import 'api_client.dart';

final statsRepositoryProvider = Provider((ref) =>
    StatsRepository(ref.read(dioProvider)));

class StatsRepository {
  final Dio _dio;
  StatsRepository(this._dio);

  Future<List<ProgressionData>> getProgression(int exerciseId) async {
    final response = await _dio.get('/stats/progression/$exerciseId');
    return (response.data as List).map((e) => ProgressionData.fromJson(e)).toList();
  }

  Future<Recovery> getRecovery() async {
    final response = await _dio.get('/stats/recovery');
    return Recovery.fromJson(response.data);
  }

  Future<List<VolumeData>> getWeeklyVolume() async {
    final response = await _dio.get('/stats/volume/weekly');
    return (response.data as List).map((e) => VolumeData.fromJson(e)).toList();
  }

  Future<List<MuscleDistribution>> getMuscleDistribution() async {
    final response = await _dio.get('/stats/volume/muscle-distribution');
    return (response.data as List).map((e) => MuscleDistribution.fromJson(e)).toList();
  }

  Future<List<PersonalRecord>> getPersonalRecords() async {
    final response = await _dio.get('/stats/personal-records');
    return (response.data as List).map((e) => PersonalRecord.fromJson(e)).toList();
  }
}
