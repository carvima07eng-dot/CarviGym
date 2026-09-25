import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/exercise.dart';
import 'api_client.dart';

final exerciseRepositoryProvider = Provider((ref) =>
    ExerciseRepository(ref.read(dioProvider)));

class ExerciseRepository {
  final Dio _dio;
  ExerciseRepository(this._dio);

  Future<List<Exercise>> getExercises({String? search, String? muscleGroup}) async {
    final response = await _dio.get('/exercises', queryParameters: {
      if (search != null && search.isNotEmpty) 'search': search,
      if (muscleGroup != null) 'muscleGroup': muscleGroup,
    });
    return (response.data as List).map((e) => Exercise.fromJson(e)).toList();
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
