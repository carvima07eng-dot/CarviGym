import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/boss.dart';
import '../models/progress.dart';
import '../models/workout.dart';
import '../models/workout_set.dart';
import 'api_client.dart';

final workoutRepositoryProvider =
    Provider((ref) => WorkoutRepository(ref.read(dioProvider)));

class WorkoutRepository {
  final Dio _dio;
  WorkoutRepository(this._dio);

  Map<String, dynamic> _asMap(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : const <String, dynamic>{};

  Future<Workout> startWorkout({String? notes, bool isLive = false, int? routineId}) async {
    final response = await _dio.post('/workouts', data: {
      if (notes != null) 'notes': notes,
      'isLive': isLive,
      if (routineId != null) 'routineId': routineId,
    });
    return Workout.fromJson(_asMap(response.data));
  }

  /// The finished workout plus the XP and Boss Fight hit it earned.
  Future<(Workout, XpAward?, BossHit?)> finishWorkout(int id, {String? notes}) async {
    final response = await _dio.put(
      '/workouts/$id/finish',
      data: {if (notes != null) 'notes': notes},
    );
    final data = _asMap(response.data);
    final xp = data['xpAward'];
    final bossHit = data['bossHit'];
    return (
      Workout.fromJson(data),
      xp is Map ? XpAward.fromJson(Map<String, dynamic>.from(xp)) : null,
      bossHit is Map ? BossHit.fromJson(Map<String, dynamic>.from(bossHit)) : null,
    );
  }

  Future<WorkoutSet> addSet(int workoutId, WorkoutSetRequest request) async {
    final response = await _dio.post('/workouts/$workoutId/sets', data: request.toJson());
    return WorkoutSet.fromJson(_asMap(response.data));
  }

  Future<void> discardWorkout(int id) async {
    await _dio.delete('/workouts/$id');
  }

  Future<void> deleteSet(int workoutId, int setId) async {
    await _dio.delete('/workouts/$workoutId/sets/$setId');
  }

  Future<PagedResponse<WorkoutSummary>> getHistory({int page = 0, int size = 20}) async {
    final response =
        await _dio.get('/workouts', queryParameters: {'page': page, 'size': size});
    return PagedResponse.fromJson(_asMap(response.data), WorkoutSummary.fromJson);
  }

  Future<Workout> getWorkout(int id) async {
    final response = await _dio.get('/workouts/$id');
    return Workout.fromJson(_asMap(response.data));
  }

  /// The unfinished workout, if any (the API answers 204 when there is none).
  Future<Workout?> getActiveWorkout() async {
    final response = await _dio.get('/workouts/active');
    if (response.statusCode == 204 || response.data is! Map) return null;
    return Workout.fromJson(Map<String, dynamic>.from(response.data as Map));
  }
}
