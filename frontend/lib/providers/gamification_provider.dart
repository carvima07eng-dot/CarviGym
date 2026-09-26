import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/gamification.dart';
import '../repositories/gamification_repository.dart';

final badgesProvider = FutureProvider<List<Badge>>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(gamificationRepositoryProvider).getBadges();
});

final streakProvider = FutureProvider<Streak>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(gamificationRepositoryProvider).getStreak();
});

final challengesProvider = FutureProvider<List<Challenge>>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(gamificationRepositoryProvider).getChallenges();
});

final weeklySummaryProvider = FutureProvider<WeeklySummary>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(gamificationRepositoryProvider).getWeeklySummary();
});
