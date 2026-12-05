import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/routine.dart';
import 'api_client.dart';

final routineRepositoryProvider =
    Provider((ref) => RoutineRepository(ref.read(dioProvider)));

class RoutineRepository {
  final Dio _dio;
  RoutineRepository(this._dio);

  Future<PagedResponse<Routine>> getMyRoutines({
    int page = 0,
    int size = 20,
    String? search,
  }) async {
    final trimmed = search?.trim();
    final response = await _dio.get(
      '/routines',
      queryParameters: {
        'page': page,
        'size': size,
        if (trimmed != null && trimmed.isNotEmpty) 'search': trimmed,
      },
    );
    return PagedResponse.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
      Routine.fromJson,
    );
  }

  Future<Routine> getRoutine(int id) async {
    final response = await _dio.get('/routines/$id');
    return Routine.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<Routine> createRoutine(Map<String, dynamic> data) async {
    final response = await _dio.post('/routines', data: data);
    return Routine.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<Routine> updateRoutine(int id, Map<String, dynamic> data) async {
    final response = await _dio.put('/routines/$id', data: data);
    return Routine.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<void> deleteRoutine(int id) async {
    await _dio.delete('/routines/$id');
  }

  Future<Routine> importRoutine(int id) async {
    final response = await _dio.post('/routines/$id/import');
    return Routine.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<PagedResponse<Routine>> getPublicRoutines({
    String? search,
    int page = 0,
    int size = 20,
  }) async {
    final trimmed = search?.trim();
    final response = await _dio.get(
      '/routines/public',
      queryParameters: {
        'page': page,
        'size': size,
        if (trimmed != null && trimmed.isNotEmpty) 'search': trimmed,
      },
    );
    return PagedResponse.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
      Routine.fromJson,
    );
  }
}
