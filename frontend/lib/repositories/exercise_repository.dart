import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/exercise.dart';
import 'api_client.dart';

final exerciseRepositoryProvider = Provider((ref) =>
    ExerciseRepository(ref.read(dioProvider)));

class ExerciseRepository {
  final Dio _dio;
  ExerciseRepository(this._dio);

  Future<PagedResponse<Exercise>> getExercises({
    String? search, String? muscleGroup, int page = 0, int size = 50,
  }) async {
    final response = await _dio.get('/exercises', queryParameters: {
      'page': page, 'size': size,
      if (search != null) 'search': search,
      if (muscleGroup != null) 'muscleGroup': muscleGroup,
    });
    return PagedResponse.fromJson(response.data, Exercise.fromJson);
  }

  Future<Exercise> getExercise(int id) async {
    final response = await _dio.get('/exercises/$id');
    return Exercise.fromJson(response.data);
  }

  Future<Exercise> createExercise(Map<String, dynamic> data) async {
    final response = await _dio.post('/exercises', data: data);
    return Exercise.fromJson(response.data);
  }
}
