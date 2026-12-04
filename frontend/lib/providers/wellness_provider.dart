import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/wellness.dart';
import '../repositories/wellness_repository.dart';
import 'auth_provider.dart';

final wellnessOverviewProvider = FutureProvider<WellnessOverview>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<WellnessOverview>().future;
  return ref.read(wellnessRepositoryProvider).getToday();
});
