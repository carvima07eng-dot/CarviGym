import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/stats.dart';
import '../repositories/stats_repository.dart';

final progressionProvider = FutureProvider.family<List<ProgressionData>, int>((ref, exerciseId) async {
  return ref.read(statsRepositoryProvider).getProgression(exerciseId);
});

final weeklyVolumeProvider = FutureProvider<List<VolumeData>>((ref) async {
  return ref.read(statsRepositoryProvider).getWeeklyVolume();
});

final muscleDistributionProvider = FutureProvider<List<MuscleDistribution>>((ref) async {
  return ref.read(statsRepositoryProvider).getMuscleDistribution();
});

final personalRecordsProvider = FutureProvider<List<PersonalRecord>>((ref) async {
  return ref.read(statsRepositoryProvider).getPersonalRecords();
});
