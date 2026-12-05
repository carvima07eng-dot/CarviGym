import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/exercise.dart';
import '../models/workout.dart';
import '../repositories/exercise_repository.dart';
import '../repositories/workout_repository.dart';

final allExercisesProvider = FutureProvider<List<Exercise>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) {
    ref.read(exerciseRepositoryProvider).clearCache();
    return const [];
  }
  return ref.read(exerciseRepositoryProvider).getExercises();
});

/// Last 3 completed workout sessions for a specific exercise (used by TechniqueSheet).
final exerciseHistoryProvider = FutureProvider.autoDispose
    .family<List<ExerciseSessionHistory>, int>((ref, exerciseId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref
      .read(workoutRepositoryProvider)
      .getExerciseHistory(exerciseId, sessions: 3);
});
