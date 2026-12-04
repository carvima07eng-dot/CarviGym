import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/ranking.dart';
import '../repositories/ranking_repository.dart';

final myRanksProvider = FutureProvider<List<UserRank>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(rankingRepositoryProvider).getMyRanks();
});

final leaderboardProvider =
    FutureProvider.family<List<LeaderboardEntry>, String>((ref, muscleGroup) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(rankingRepositoryProvider).getLeaderboard(muscleGroup);
});
