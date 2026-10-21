import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/recovery.dart';
import '../models/stats.dart';
import '../repositories/stats_repository.dart';

final progressionProvider = FutureProvider.family<List<ProgressionData>, int>((ref, exerciseId) async {
  ref.watch(currentUserIdProvider);
  return ref.read(statsRepositoryProvider).getProgression(exerciseId);
});

final recoveryProvider = FutureProvider<Recovery>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(statsRepositoryProvider).getRecovery();
});

final weeklyVolumeProvider = FutureProvider<List<VolumeData>>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(statsRepositoryProvider).getWeeklyVolume();
});

final muscleDistributionProvider = FutureProvider<List<MuscleDistribution>>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(statsRepositoryProvider).getMuscleDistribution();
});

final personalRecordsProvider = FutureProvider<List<PersonalRecord>>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(statsRepositoryProvider).getPersonalRecords();
});
