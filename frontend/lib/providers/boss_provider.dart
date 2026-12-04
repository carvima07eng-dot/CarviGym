import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/boss.dart';
import '../repositories/boss_repository.dart';
import 'auth_provider.dart';

final currentBossProvider = FutureProvider<BossFight>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<BossFight>().future;
  return ref.read(bossRepositoryProvider).getCurrentBoss();
});

final bossHistoryProvider = FutureProvider<List<BossFight>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(bossRepositoryProvider).getHistory();
});
