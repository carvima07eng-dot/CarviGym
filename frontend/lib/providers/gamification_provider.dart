import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/gamification.dart';
import '../repositories/gamification_repository.dart';

final badgesProvider = FutureProvider<List<Badge>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(gamificationRepositoryProvider).getBadges();
});

final streakProvider = FutureProvider<Streak>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<Streak>().future;
  return ref.read(gamificationRepositoryProvider).getStreak();
});

final challengesProvider = FutureProvider<List<Challenge>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(gamificationRepositoryProvider).getChallenges();
});

final weeklySummaryProvider = FutureProvider<WeeklySummary>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<WeeklySummary>().future;
  return ref.read(gamificationRepositoryProvider).getWeeklySummary();
});
