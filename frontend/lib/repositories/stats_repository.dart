import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/recovery.dart';
import '../models/stats.dart';
import '../models/wrapped.dart';
import 'api_client.dart';

final statsRepositoryProvider = Provider((ref) => StatsRepository(ref.read(dioProvider)));

class StatsRepository {
  final Dio _dio;
  StatsRepository(this._dio);

  Future<List<ProgressionData>> getProgression(int exerciseId) async {
    final response = await _dio.get('/stats/progression/$exerciseId');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => ProgressionData.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<Recovery> getRecovery() async {
    final response = await _dio.get('/stats/recovery');
    return Recovery.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<BiomechanicsReport> activateDeloadShield() async {
    final response = await _dio.post('/stats/deload-shield');
    return BiomechanicsReport.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<Wrapped> getWrapped(int year, int month) async {
    final response = await _dio.get(
      '/stats/wrapped',
      queryParameters: {'year': year, 'month': month},
    );
    return Wrapped.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<List<VolumeData>> getWeeklyVolume() async {
    final response = await _dio.get('/stats/volume/weekly');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => VolumeData.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<MuscleDistribution>> getMuscleDistribution() async {
    final response = await _dio.get('/stats/volume/muscle-distribution');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => MuscleDistribution.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<PersonalRecord>> getPersonalRecords() async {
    final response = await _dio.get('/stats/personal-records');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => PersonalRecord.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<TrainingHeatmap> getTrainingHeatmap({int weeks = 16}) async {
    final response = await _dio.get(
      '/stats/heatmap',
      queryParameters: {'weeks': weeks},
    );
    return TrainingHeatmap.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<StrengthStandards> getStrengthStandards() async {
    final response = await _dio.get('/stats/strength-standards');
    return StrengthStandards.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }
}
