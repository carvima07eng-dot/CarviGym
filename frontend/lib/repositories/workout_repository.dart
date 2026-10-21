import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/progress.dart';
import '../models/workout.dart';
import '../models/workout_set.dart';
import 'api_client.dart';

final workoutRepositoryProvider = Provider((ref) =>
    WorkoutRepository(ref.read(dioProvider)));

class WorkoutRepository {
  final Dio _dio;
  WorkoutRepository(this._dio);

  Future<Workout> startWorkout({String? notes, bool isLive = false}) async {
    final response = await _dio.post('/workouts', data: {
      if (notes != null) 'notes': notes, 'isLive': isLive,
    });
    return Workout.fromJson(response.data);
  }

  /// The finished workout plus the XP it earned (null if the server predates XP).
  Future<(Workout, XpAward?)> finishWorkout(int id, {String? notes}) async {
    final response = await _dio.put('/workouts/$id/finish',
        data: {if (notes != null) 'notes': notes});
    final xp = response.data['xpAward'];
    return (Workout.fromJson(response.data), xp is Map<String, dynamic> ? XpAward.fromJson(xp) : null);
  }

  Future<WorkoutSet> addSet(int workoutId, WorkoutSetRequest request) async {
    final response = await _dio.post('/workouts/$workoutId/sets', data: request.toJson());
    return WorkoutSet.fromJson(response.data);
  }

  Future<void> discardWorkout(int id) async {
    await _dio.delete('/workouts/$id');
  }

  Future<void> deleteSet(int workoutId, int setId) async {
    await _dio.delete('/workouts/$workoutId/sets/$setId');
  }

  Future<PagedResponse<WorkoutSummary>> getHistory({int page = 0, int size = 20}) async {
    final response = await _dio.get('/workouts', queryParameters: {'page': page, 'size': size});
    return PagedResponse.fromJson(response.data, WorkoutSummary.fromJson);
  }

  Future<Workout> getWorkout(int id) async {
    final response = await _dio.get('/workouts/$id');
    return Workout.fromJson(response.data);
  }

  /// The unfinished workout, if any (the API answers 204 when there is none).
  Future<Workout?> getActiveWorkout() async {
    final response = await _dio.get('/workouts/active');
    if (response.statusCode == 204 || response.data is! Map) return null;
    return Workout.fromJson(response.data);
  }
}
