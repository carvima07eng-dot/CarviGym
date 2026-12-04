import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/user.dart';
import '../repositories/user_repository.dart';

final myProfileProvider = FutureProvider<UserProfile>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<UserProfile>().future;
  return ref.read(userRepositoryProvider).getMyProfile();
});

final userProfileProvider = FutureProvider.family<UserProfile, int>((ref, userId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<UserProfile>().future;
  return ref.read(userRepositoryProvider).getUserProfile(userId);
});

final userSearchProvider =
    FutureProvider.autoDispose.family<List<UserSummary>, String>((ref, query) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null || query.trim().length < 2) return const [];
  return ref.read(userRepositoryProvider).searchUsers(query.trim());
});
