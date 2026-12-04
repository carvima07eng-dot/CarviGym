import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/body_measurement.dart';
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

  Future<BodyMeasurementOverview> getMeasurements() async {
    final res = await _dio.get('/wellness/measurements');
    return BodyMeasurementOverview.fromJson(_asMap(res.data));
  }

  Future<BodyMeasurementOverview> upsertMeasurement({
    String? measuredOn,
    double? weightKg,
    double? bodyFatPct,
    double? neckCm,
    double? shouldersCm,
    double? chestCm,
    double? waistCm,
    double? hipsCm,
    double? leftBicepCm,
    double? rightBicepCm,
    double? leftThighCm,
    double? rightThighCm,
    double? leftCalfCm,
    double? rightCalfCm,
    String? notes,
  }) async {
    final res = await _dio.post('/wellness/measurements', data: {
      if (measuredOn != null && measuredOn.trim().isNotEmpty)
        'measuredOn': measuredOn.trim(),
      if (weightKg != null) 'weightKg': weightKg,
      if (bodyFatPct != null) 'bodyFatPct': bodyFatPct,
      if (neckCm != null) 'neckCm': neckCm,
      if (shouldersCm != null) 'shouldersCm': shouldersCm,
      if (chestCm != null) 'chestCm': chestCm,
      if (waistCm != null) 'waistCm': waistCm,
      if (hipsCm != null) 'hipsCm': hipsCm,
      if (leftBicepCm != null) 'leftBicepCm': leftBicepCm,
      if (rightBicepCm != null) 'rightBicepCm': rightBicepCm,
      if (leftThighCm != null) 'leftThighCm': leftThighCm,
      if (rightThighCm != null) 'rightThighCm': rightThighCm,
      if (leftCalfCm != null) 'leftCalfCm': leftCalfCm,
      if (rightCalfCm != null) 'rightCalfCm': rightCalfCm,
      if (notes != null) 'notes': notes.trim(),
    });
    return BodyMeasurementOverview.fromJson(_asMap(res.data));
  }

  Future<BodyMeasurementOverview> deleteMeasurement(int id) async {
    final res = await _dio.delete('/wellness/measurements/$id');
    return BodyMeasurementOverview.fromJson(_asMap(res.data));
  }
}
