import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/progress.dart';
import '../repositories/progress_repository.dart';
import 'auth_provider.dart';

final progressProvider = FutureProvider<Progress>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(progressRepositoryProvider).getProgress();
});

final leagueProvider = FutureProvider<LeagueTable>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(progressRepositoryProvider).getLeague();
});
