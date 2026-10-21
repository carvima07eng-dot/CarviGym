import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/recovery.dart';
import '../models/stats.dart';
import '../models/wrapped.dart';
import '../repositories/stats_repository.dart';

final progressionProvider = FutureProvider.family<List<ProgressionData>, int>((ref, exerciseId) async {
  ref.watch(currentUserIdProvider);
  return ref.read(statsRepositoryProvider).getProgression(exerciseId);
});

final recoveryProvider = FutureProvider<Recovery>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(statsRepositoryProvider).getRecovery();
});

final wrappedProvider = FutureProvider.family<Wrapped, ({int year, int month})>((ref, period) async {
  ref.watch(currentUserIdProvider);
  return ref.read(statsRepositoryProvider).getWrapped(period.year, period.month);
});

/// The month worth recapping: the one that just ended during the first week, else the current one.
({int year, int month}) wrappedPeriod([DateTime? now]) {
  final d = now ?? DateTime.now();
  final m = d.day <= 7 ? DateTime(d.year, d.month - 1) : d;
  return (year: m.year, month: m.month);
}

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
