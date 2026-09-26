import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/exercise.dart';
import '../repositories/exercise_repository.dart';

typedef ExerciseFilter = ({String? search, String? muscleGroup});

final exercisesProvider = FutureProvider.family<List<Exercise>, ExerciseFilter>((ref, filter) async {
  ref.watch(currentUserIdProvider);
  return ref.read(exerciseRepositoryProvider).getExercises(
    search: filter.search, muscleGroup: filter.muscleGroup,
  );
});

final allExercisesProvider = FutureProvider<List<Exercise>>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(exerciseRepositoryProvider).getExercises();
});
