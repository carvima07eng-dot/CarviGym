import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/exercise.dart';
import '../repositories/exercise_repository.dart';

final allExercisesProvider = FutureProvider<List<Exercise>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(exerciseRepositoryProvider).getExercises();
});
