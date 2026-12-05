import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/ranking.dart';
import '../repositories/ranking_repository.dart';
import 'auth_provider.dart';

final myRanksProvider = FutureProvider<List<UserRank>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(rankingRepositoryProvider).getMyRanks();
});

final leaderboardProvider = FutureProvider.autoDispose
    .family<List<LeaderboardEntry>, String>((ref, muscleGroup) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(rankingRepositoryProvider).getLeaderboard(muscleGroup);
});
