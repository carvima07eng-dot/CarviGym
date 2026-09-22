import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/gamification.dart';
import '../repositories/gamification_repository.dart';

final badgesProvider = FutureProvider<List<Badge>>((ref) async {
  return ref.read(gamificationRepositoryProvider).getBadges();
});

final streakProvider = FutureProvider<Streak>((ref) async {
  return ref.read(gamificationRepositoryProvider).getStreak();
});

final challengesProvider = FutureProvider<List<Challenge>>((ref) async {
  return ref.read(gamificationRepositoryProvider).getChallenges();
});

final weeklySummaryProvider = FutureProvider<WeeklySummary>((ref) async {
  return ref.read(gamificationRepositoryProvider).getWeeklySummary();
});
