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

  Future<Workout> startWorkout({
    String? notes,
    bool isLive = false,
    int? routineId,
  }) async {
    final response = await _dio.post('/workouts', data: {
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      'isLive': isLive,
      if (routineId != null) 'routineId': routineId,
    });
    return Workout.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  /// The finished workout plus the XP and Boss Fight hit it earned.
  Future<(Workout, XpAward?, BossHit?)> finishWorkout(
    int id, {
    String? notes,
  }) async {
    final response = await _dio.put(
      '/workouts/$id/finish',
      data: notes != null
          ? {'notes': notes.trim()}
          : const <String, dynamic>{},
    );
    final data =
        expectJsonMap(response.data, requestOptions: response.requestOptions);
    final xp = data['xpAward'];
    final bossHit = data['bossHit'];
    return (
      Workout.fromJson(data),
      xp is Map ? XpAward.fromJson(Map<String, dynamic>.from(xp)) : null,
      bossHit is Map
          ? BossHit.fromJson(Map<String, dynamic>.from(bossHit))
          : null,
    );
  }

  Future<WorkoutSet> addSet(int workoutId, WorkoutSetRequest request) async {
    final response =
        await _dio.post('/workouts/$workoutId/sets', data: request.toJson());
    return WorkoutSet.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<WorkoutSet> updateSet(
    int workoutId,
    int setId,
    WorkoutSetUpdateRequest request,
  ) async {
    final response = await _dio.put(
      '/workouts/$workoutId/sets/$setId',
      data: request.toJson(),
    );
    return WorkoutSet.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<void> discardWorkout(int id) async {
    await _dio.delete('/workouts/$id');
  }

  Future<void> deleteSet(int workoutId, int setId) async {
    await _dio.delete('/workouts/$workoutId/sets/$setId');
  }

  Future<PagedResponse<WorkoutSummary>> getHistory({
    int page = 0,
    int size = 20,
  }) async {
    final response = await _dio.get(
      '/workouts',
      queryParameters: {'page': page, 'size': size},
    );
    return PagedResponse.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
      WorkoutSummary.fromJson,
    );
  }

  Future<Workout> getWorkout(int id) async {
    final response = await _dio.get('/workouts/$id');
    return Workout.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  /// Fetches recent sessions in batches of up to 50 exercises (server limit).
  Future<Map<int, List<ExerciseSessionHistory>>> getBatchExerciseHistory(
    List<int> exerciseIds, {
    int sessions = 3,
  }) async {
    final unique = exerciseIds.toSet().toList();
    if (unique.isEmpty) return const {};
    if (unique.length > 50) {
      final batches = <int, List<ExerciseSessionHistory>>{};
      for (var start = 0; start < unique.length; start += 50) {
        batches.addAll(await getBatchExerciseHistory(
          unique.skip(start).take(50).toList(),
          sessions: sessions,
        ));
      }
      return batches;
    }
    final response = await _dio.get(
      '/workouts/exercises/history',
      queryParameters: {
        'exerciseIds': unique.join(','),
        'sessions': sessions.clamp(1, 10),
      },
    );
    final rawMap =
        expectJsonMap(response.data, requestOptions: response.requestOptions);
    final result = <int, List<ExerciseSessionHistory>>{};
    for (final entry in rawMap.entries) {
      final exId = int.tryParse(entry.key);
      if (exId == null) continue;
      final list = entry.value as List;
      result[exId] = list
          .cast<Map>()
          .map((item) =>
              ExerciseSessionHistory.fromJson(Map<String, dynamic>.from(item)))
          .toList();
    }
    if (!unique.every(result.containsKey)) {
      throw const FormatException('Historial de ejercicios incompleto');
    }
    return result;
  }

  /// Fetches the last [sessions] completed sessions for a single exercise.
  Future<List<ExerciseSessionHistory>> getExerciseHistory(
    int exerciseId, {
    int sessions = 3,
  }) async {
    final response = await _dio.get(
      '/workouts/exercises/$exerciseId/history',
      queryParameters: {'sessions': sessions.clamp(1, 10)},
    );
    final rawList =
        expectJsonList(response.data, requestOptions: response.requestOptions);
    return rawList
        .whereType<Map>()
        .map((item) =>
            ExerciseSessionHistory.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  /// The unfinished workout, if any (the API answers 204 when there is none).
  Future<Workout?> getActiveWorkout() async {
    final response = await _dio.get('/workouts/active');
    if (response.statusCode == 204 || response.data == null) return null;
    if (response.data is String && (response.data as String).trim().isEmpty) {
      return null;
    }
    return Workout.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }
}
