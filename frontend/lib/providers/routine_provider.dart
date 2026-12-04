import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/routine.dart';
import '../repositories/api_client.dart';
import '../repositories/routine_repository.dart';

final myRoutinesProvider = FutureProvider<List<Routine>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  final result = await ref.read(routineRepositoryProvider).getMyRoutines();
  return result.content;
});

final routineDetailProvider =
    FutureProvider.autoDispose.family<Routine, int>((ref, id) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<Routine>().future;
  return ref.read(routineRepositoryProvider).getRoutine(id);
});

final publicRoutinesProvider =
    FutureProvider.family<PagedResponse<Routine>, String?>((ref, search) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) {
    return PagedResponse<Routine>(
      content: const [],
      page: 0,
      size: 20,
      totalElements: 0,
      totalPages: 0,
      last: true,
    );
  }
  return ref.read(routineRepositoryProvider).getPublicRoutines(search: search);
});
