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

  void _guardVoidResponse(Response<dynamic> response) {
    final data = response.data;
    if (data is String && data.trim().isNotEmpty) {
      expectJsonMap(data, requestOptions: response.requestOptions);
    }
  }

  Future<WellnessOverview> getToday({String? date}) async {
    final effectiveDate = date ?? localToday();
    final res = await _dio.get(
      '/wellness/today',
      queryParameters: {'date': effectiveDate},
    );
    return WellnessOverview.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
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
    return WellnessOverview.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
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
    return WellnessOverview.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<WellnessOverview> deleteMeal(int mealId) async {
    final res = await _dio.delete('/wellness/meals/$mealId');
    return WellnessOverview.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ Meal Presets

  Future<List<MealPreset>> listMealPresets() async {
    final res = await _dio.get('/wellness/meal-presets');
    final list = expectJsonList(res.data, requestOptions: res.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => MealPreset.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<MealPreset> createMealPreset({
    required String name,
    required String mealType,
    required int calories,
    int proteinG = 0,
    int carbsG = 0,
    int fatG = 0,
  }) async {
    final res = await _dio.post('/wellness/meal-presets', data: {
      'name': name.trim(),
      'mealType': mealType,
      'calories': calories.clamp(1, 5000),
      'proteinG': proteinG.clamp(0, 400),
      'carbsG': carbsG.clamp(0, 800),
      'fatG': fatG.clamp(0, 300),
    });
    return MealPreset.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<void> deleteMealPreset(int id) async {
    final res = await _dio.delete('/wellness/meal-presets/$id');
    _guardVoidResponse(res);
  }

  Future<WellnessOverview> logMealPreset(int id, {String? date}) async {
    final effectiveDate = date ?? localToday();
    final res = await _dio.post(
      '/wellness/meal-presets/$id/log',
      queryParameters: {'date': effectiveDate},
    );
    return WellnessOverview.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ Mifflin-St Jeor TDEE Calculator

  Future<TdeeCalculation> calculateTdee({
    required String biologicalSex,
    int? age,
    int? birthYear,
    required double heightCm,
    required double weightKg,
    required String activityLevel,
    String? goal,
    bool applyToProfile = false,
  }) async {
    final res = await _dio.post('/wellness/tdee-calculator', data: {
      'biologicalSex': biologicalSex,
      if (age != null) 'age': age,
      if (birthYear != null) 'birthYear': birthYear,
      'heightCm': heightCm,
      'weightKg': weightKg,
      'activityLevel': activityLevel,
      if (goal != null && goal.trim().isNotEmpty) 'goal': goal.trim(),
      'applyToProfile': applyToProfile,
    });
    return TdeeCalculation.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  // ------------------------------------------------------------------ Body Measurements

  Future<BodyMeasurementOverview> getMeasurements() async {
    final res = await _dio.get('/wellness/measurements');
    return BodyMeasurementOverview.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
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
    return BodyMeasurementOverview.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }

  Future<BodyMeasurementOverview> deleteMeasurement(int id) async {
    final res = await _dio.delete('/wellness/measurements/$id');
    return BodyMeasurementOverview.fromJson(
      expectJsonMap(res.data, requestOptions: res.requestOptions),
    );
  }
}
