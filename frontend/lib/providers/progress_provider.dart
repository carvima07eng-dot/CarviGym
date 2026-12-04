import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/progress.dart';
import '../repositories/progress_repository.dart';
import 'auth_provider.dart';

final progressProvider = FutureProvider<Progress>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<Progress>().future;
  return ref.read(progressRepositoryProvider).getProgress();
});

final leagueProvider = FutureProvider<LeagueTable>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<LeagueTable>().future;
  return ref.read(progressRepositoryProvider).getLeague();
});
