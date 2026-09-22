import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/ranking.dart';
import '../repositories/ranking_repository.dart';

final myRanksProvider = FutureProvider<List<UserMuscleRank>>((ref) async {
  return ref.read(rankingRepositoryProvider).getMyRanks();
});

final leaderboardProvider = FutureProvider.family<List<UserMuscleRank>, String>((ref, muscleGroup) async {
  return ref.read(rankingRepositoryProvider).getLeaderboard(muscleGroup);
});
