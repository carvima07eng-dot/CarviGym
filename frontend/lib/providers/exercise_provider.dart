import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/exercise.dart';
import '../repositories/api_client.dart';
import '../repositories/exercise_repository.dart';

final exercisesProvider = FutureProvider.family<PagedResponse<Exercise>, Map<String, dynamic>>((ref, params) async {
  return ref.read(exerciseRepositoryProvider).getExercises(
    search: params['search'],
    muscleGroup: params['muscleGroup'],
    page: params['page'] ?? 0,
  );
});

final allExercisesProvider = FutureProvider<List<Exercise>>((ref) async {
  final result = await ref.read(exerciseRepositoryProvider).getExercises(size: 200);
  return result.content;
});
