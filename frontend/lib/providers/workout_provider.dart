import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/workout.dart';
import '../models/workout_set.dart';
import '../repositories/workout_repository.dart';

final activeWorkoutProvider = StateNotifierProvider<ActiveWorkoutNotifier, AsyncValue<Workout?>>((ref) {
  return ActiveWorkoutNotifier(ref.read(workoutRepositoryProvider));
});

class ActiveWorkoutNotifier extends StateNotifier<AsyncValue<Workout?>> {
  final WorkoutRepository _repo;
  ActiveWorkoutNotifier(this._repo) : super(const AsyncValue.data(null)) {
    _loadToday();
  }

  Future<void> _loadToday() async {
    state = const AsyncValue.loading();
    try {
      final workout = await _repo.getTodayWorkout();
      state = AsyncValue.data(workout);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> startWorkout({String? notes, bool isLive = false}) async {
    state = const AsyncValue.loading();
    try {
      final workout = await _repo.startWorkout(notes: notes, isLive: isLive);
      state = AsyncValue.data(workout);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> addSet(WorkoutSetRequest request) async {
    final workout = state.value;
    if (workout == null) return;
    try {
      final newSet = await _repo.addSet(workout.id, request);
      final updatedSets = [...workout.sets, newSet];
      final totalVolume = updatedSets.fold(0.0, (sum, s) => sum + s.weight * s.reps);
      state = AsyncValue.data(Workout(
        id: workout.id, userId: workout.userId, startedAt: workout.startedAt,
        notes: workout.notes, isLive: workout.isLive, totalVolume: totalVolume,
        sets: updatedSets,
      ));
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> deleteSet(int setId) async {
    final workout = state.value;
    if (workout == null) return;
    try {
      await _repo.deleteSet(workout.id, setId);
      final updatedSets = workout.sets.where((s) => s.id != setId).toList();
      final totalVolume = updatedSets.fold(0.0, (sum, s) => sum + s.weight * s.reps);
      state = AsyncValue.data(Workout(
        id: workout.id, userId: workout.userId, startedAt: workout.startedAt,
        notes: workout.notes, isLive: workout.isLive, totalVolume: totalVolume,
        sets: updatedSets,
      ));
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<Workout?> finishWorkout({String? notes}) async {
    final workout = state.value;
    if (workout == null) return null;
    try {
      final finished = await _repo.finishWorkout(workout.id, notes: notes);
      state = const AsyncValue.data(null);
      return finished;
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      return null;
    }
  }

  void refresh() => _loadToday();
}

final workoutHistoryProvider = FutureProvider.family<List<WorkoutSummary>, int>((ref, page) async {
  final result = await ref.read(workoutRepositoryProvider).getHistory(page: page);
  return result.content;
});
