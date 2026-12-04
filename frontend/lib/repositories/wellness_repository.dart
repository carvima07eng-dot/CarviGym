import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/wellness.dart';
import 'api_client.dart';

final wellnessRepositoryProvider = Provider((ref) => WellnessRepository(ref.read(dioProvider)));

class WellnessRepository {
  final Dio _dio;
  WellnessRepository(this._dio);

  static String localToday() => DateFormat('yyyy-MM-dd', 'en_US').format(DateTime.now());

  Map<String, dynamic> _asMap(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : const <String, dynamic>{};

  Future<WellnessOverview> getToday({String? date}) async {
    final effectiveDate = date ?? localToday();
    final res = await _dio.get(
      '/wellness/today',
      queryParameters: {'date': effectiveDate},
    );
    return WellnessOverview.fromJson(_asMap(res.data));
  }

  Future<WellnessOverview> updateMetrics({
    String? date,
    int? waterMl,
    int? addWaterMl,
    int? waterTargetMl,
    int? caloriesTarget,
    int? proteinTargetG,
    int? carbsTargetG,
    int? fatTargetG,
    double? sleepHours,
    int? energyLevel,
    int? stressLevel,
    int? sorenessLevel,
    double? bodyWeightKg,
    int? steps,
    String? notes,
  }) async {
    final effectiveDate = date ?? localToday();
    final res = await _dio.put('/wellness/metrics', data: {
      'date': effectiveDate,
      if (waterMl != null) 'waterMl': waterMl,
      if (addWaterMl != null) 'addWaterMl': addWaterMl,
      if (waterTargetMl != null) 'waterTargetMl': waterTargetMl,
      if (caloriesTarget != null) 'caloriesTarget': caloriesTarget,
      if (proteinTargetG != null) 'proteinTargetG': proteinTargetG,
      if (carbsTargetG != null) 'carbsTargetG': carbsTargetG,
      if (fatTargetG != null) 'fatTargetG': fatTargetG,
      if (sleepHours != null) 'sleepHours': sleepHours,
      if (energyLevel != null) 'energyLevel': energyLevel,
      if (stressLevel != null) 'stressLevel': stressLevel,
      if (sorenessLevel != null) 'sorenessLevel': sorenessLevel,
      if (bodyWeightKg != null) 'bodyWeightKg': bodyWeightKg,
      if (steps != null) 'steps': steps,
      if (notes != null) 'notes': notes,
    });
    return WellnessOverview.fromJson(_asMap(res.data));
  }

  Future<WellnessOverview> addMeal({
    String? date,
    required String mealType,
    required String name,
    required int calories,
    int proteinG = 0,
    int carbsG = 0,
    int fatG = 0,
  }) async {
    final effectiveDate = date ?? localToday();
    final res = await _dio.post('/wellness/meals', data: {
      'date': effectiveDate,
      'mealType': mealType,
      'name': name,
      'calories': calories,
      'proteinG': proteinG,
      'carbsG': carbsG,
      'fatG': fatG,
    });
    return WellnessOverview.fromJson(_asMap(res.data));
  }

  Future<WellnessOverview> deleteMeal(int mealId) async {
    final res = await _dio.delete('/wellness/meals/$mealId');
    return WellnessOverview.fromJson(_asMap(res.data));
  }
}
