import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/recovery.dart';
import '../models/stats.dart';
import '../models/wrapped.dart';
import 'api_client.dart';

final statsRepositoryProvider = Provider((ref) =>
    StatsRepository(ref.read(dioProvider)));

class StatsRepository {
  final Dio _dio;
  StatsRepository(this._dio);

  Map<String, dynamic> _asMap(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : const <String, dynamic>{};

  Future<List<ProgressionData>> getProgression(int exerciseId) async {
    final response = await _dio.get('/stats/progression/$exerciseId');
    return (response.data as List).map((e) => ProgressionData.fromJson(e)).toList();
  }

  Future<Recovery> getRecovery() async {
    final response = await _dio.get('/stats/recovery');
    return Recovery.fromJson(response.data);
  }

  Future<BiomechanicsReport> activateDeloadShield() async {
    final response = await _dio.post('/stats/deload-shield');
    return BiomechanicsReport.fromJson(response.data);
  }

  Future<Wrapped> getWrapped(int year, int month) async {
    final response = await _dio.get('/stats/wrapped', queryParameters: {'year': year, 'month': month});
    return Wrapped.fromJson(response.data);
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

  Future<TrainingHeatmap> getTrainingHeatmap({int weeks = 16}) async {
    final response = await _dio.get(
      '/stats/heatmap',
      queryParameters: {'weeks': weeks},
    );
    return TrainingHeatmap.fromJson(_asMap(response.data));
  }

  Future<StrengthStandards> getStrengthStandards() async {
    final response = await _dio.get('/stats/strength-standards');
    return StrengthStandards.fromJson(_asMap(response.data));
  }
}
