import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/routine.dart';
import '../repositories/api_client.dart';
import '../repositories/routine_repository.dart';

final myRoutinesProvider = FutureProvider<List<Routine>>((ref) async {
  ref.watch(currentUserIdProvider);
  final result = await ref.read(routineRepositoryProvider).getMyRoutines();
  return result.content;
});

final routineDetailProvider = FutureProvider.family<Routine, int>((ref, id) async {
  ref.watch(currentUserIdProvider);
  return ref.read(routineRepositoryProvider).getRoutine(id);
});

final publicRoutinesProvider = FutureProvider.family<PagedResponse<Routine>, String?>((ref, search) async {
  ref.watch(currentUserIdProvider);
  return ref.read(routineRepositoryProvider).getPublicRoutines(search: search);
});
