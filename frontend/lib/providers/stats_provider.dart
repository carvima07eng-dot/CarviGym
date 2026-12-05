import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/recovery.dart';
import '../models/stats.dart';
import '../models/wrapped.dart';
import '../repositories/stats_repository.dart';

final progressionProvider =
    FutureProvider.autoDispose.family<List<ProgressionData>, int>((ref, exerciseId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(statsRepositoryProvider).getProgression(exerciseId);
});

final recoveryProvider = FutureProvider<Recovery>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const Recovery(overall: 100, muscles: []);
  return ref.read(statsRepositoryProvider).getRecovery();
});

final wrappedProvider =
    FutureProvider.autoDispose.family<Wrapped, ({int year, int month})>((ref, period) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) {
    return Wrapped(
      year: period.year,
      month: period.month,
      monthLabel: '',
      workouts: 0,
      activeDays: 0,
      minutes: 0,
      volume: 0,
      sets: 0,
      reps: 0,
      longestWorkoutMinutes: 0,
      previousWorkouts: 0,
      previousVolume: 0,
      topExerciseSets: 0,
      topExerciseVolume: 0,
      topMuscles: const [],
      records: const [],
      longestStreak: 0,
      xpEarned: 0,
      level: 1,
      volumePercentile: 0,
      archetype: '',
      archetypeDescription: '',
    );
  }
  return ref.read(statsRepositoryProvider).getWrapped(period.year, period.month);
});

/// The month worth recapping: the one that just ended during the first week, else the current one.
({int year, int month}) wrappedPeriod([DateTime? now]) {
  final d = now ?? DateTime.now();
  final m = d.day <= 7 ? DateTime(d.year, d.month - 1) : d;
  return (year: m.year, month: m.month);
}

final weeklyVolumeProvider = FutureProvider<List<VolumeData>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(statsRepositoryProvider).getWeeklyVolume();
});

final muscleDistributionProvider = FutureProvider<List<MuscleDistribution>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(statsRepositoryProvider).getMuscleDistribution();
});

final personalRecordsProvider = FutureProvider<List<PersonalRecord>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(statsRepositoryProvider).getPersonalRecords();
});

final trainingHeatmapProvider =
    FutureProvider.autoDispose<TrainingHeatmap>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const TrainingHeatmap();
  return ref.read(statsRepositoryProvider).getTrainingHeatmap(weeks: 16);
});

final trainingHeatmapForWeeksProvider =
    FutureProvider.autoDispose.family<TrainingHeatmap, int>((ref, weeks) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return TrainingHeatmap(weeks: weeks);
  return ref.read(statsRepositoryProvider).getTrainingHeatmap(weeks: weeks);
});

final strengthStandardsProvider =
    FutureProvider.autoDispose<StrengthStandards>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const StrengthStandards();
  return ref.read(statsRepositoryProvider).getStrengthStandards();
});
