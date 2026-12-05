import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/routine.dart';
import '../repositories/api_client.dart';
import '../repositories/routine_repository.dart';

/// Fetches all user routines across pages (so athletes with >20 routines never lose access).
final myRoutinesProvider = FutureProvider<List<Routine>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  final repo = ref.read(routineRepositoryProvider);
  final all = <Routine>[];
  final seen = <int>{};
  var page = 0;
  const maxPages = 10;
  while (page < maxPages) {
    final res = await repo.getMyRoutines(page: page, size: 50);
    for (final r in res.content) {
      if (seen.add(r.id)) all.add(r);
    }
    if (res.last || res.content.isEmpty) break;
    page++;
  }
  return all;
});

final routineDetailProvider =
    FutureProvider.autoDispose.family<Routine, int>((ref, id) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) throw const UnauthenticatedException();
  return ref.read(routineRepositoryProvider).getRoutine(id);
});

final publicRoutinesProvider = FutureProvider.autoDispose
    .family<PagedResponse<Routine>, String?>((ref, search) async {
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
