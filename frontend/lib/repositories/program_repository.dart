import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/program.dart';
import 'api_client.dart';

final programRepositoryProvider =
    Provider((ref) => ProgramRepository(ref.read(dioProvider)));

Map<String, dynamic> _asMap(dynamic data) =>
    data is Map ? Map<String, dynamic>.from(data) : const <String, dynamic>{};

List<Map<String, dynamic>> _asMapList(dynamic data) => data is List
    ? data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const [];

class ProgramRepository {
  final Dio _dio;
  ProgramRepository(this._dio);

  Future<TrainingProgram> generateProgram({
    required String goal,
    String? name,
    String? description,
    int durationWeeks = 6,
    int daysPerWeek = 4,
    String? experienceLevel,
    bool includeDeloadWeek = true,
    String? coachNote,
  }) async {
    final res = await _dio.post('/programs/generate', data: {
      'goal': goal.trim().toUpperCase(),
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (description != null && description.trim().isNotEmpty)
        'description': description.trim(),
      'durationWeeks': durationWeeks,
      'daysPerWeek': daysPerWeek,
      if (experienceLevel != null && experienceLevel.trim().isNotEmpty)
        'experienceLevel': experienceLevel.trim(),
      'includeDeloadWeek': includeDeloadWeek,
      if (coachNote != null && coachNote.trim().isNotEmpty)
        'coachNote': coachNote.trim(),
    });
    return TrainingProgram.fromJson(_asMap(res.data));
  }

  Future<List<TrainingProgram>> getPrograms() async {
    final res = await _dio.get('/programs');
    return _asMapList(res.data).map(TrainingProgram.fromJson).toList();
  }

  /// Returns the user's active mesocycle program, or `null` when the API responds `204 No Content`.
  Future<TrainingProgram?> getActiveProgram() async {
    final res = await _dio.get('/programs/active');
    if (res.statusCode == 204 || res.data is! Map) return null;
    return TrainingProgram.fromJson(Map<String, dynamic>.from(res.data as Map));
  }

  Future<TrainingProgram> getProgram(int id) async {
    final res = await _dio.get('/programs/$id');
    return TrainingProgram.fromJson(_asMap(res.data));
  }

  Future<TrainingProgram> completeDay(
    int programId,
    int dayId, {
    int? workoutId,
  }) async {
    final res = await _dio.post(
      '/programs/$programId/days/$dayId/complete',
      data: {
        if (workoutId != null) 'workoutId': workoutId,
      },
    );
    return TrainingProgram.fromJson(_asMap(res.data));
  }

  Future<void> deleteProgram(int id) async {
    await _dio.delete('/programs/$id');
  }
}
