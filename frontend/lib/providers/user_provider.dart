import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/user.dart';
import '../repositories/user_repository.dart';

final myProfileProvider = FutureProvider<UserProfile>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(userRepositoryProvider).getMyProfile();
});

final userProfileProvider = FutureProvider.family<UserProfile, int>((ref, userId) async {
  ref.watch(currentUserIdProvider);
  return ref.read(userRepositoryProvider).getUserProfile(userId);
});

final userSearchProvider = FutureProvider.family<List<UserSummary>, String>((ref, query) async {
  ref.watch(currentUserIdProvider);
  if (query.length < 2) return [];
  return ref.read(userRepositoryProvider).searchUsers(query);
});
