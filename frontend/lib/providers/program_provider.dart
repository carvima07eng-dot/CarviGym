import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/program.dart';
import '../repositories/program_repository.dart';
import 'auth_provider.dart';

final programsProvider =
    FutureProvider.autoDispose<List<TrainingProgram>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(programRepositoryProvider).getPrograms();
});

final activeProgramProvider =
    FutureProvider.autoDispose<TrainingProgram?>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return null;
  return ref.read(programRepositoryProvider).getActiveProgram();
});

final programDetailProvider =
    FutureProvider.autoDispose.family<TrainingProgram, int>((ref, id) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<TrainingProgram>().future;
  return ref.read(programRepositoryProvider).getProgram(id);
});
