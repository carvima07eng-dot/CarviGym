import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/user.dart';
import '../repositories/user_repository.dart';

final myProfileProvider = FutureProvider<UserProfile>((ref) async {
  return ref.read(userRepositoryProvider).getMyProfile();
});

final userProfileProvider = FutureProvider.family<UserProfile, int>((ref, userId) async {
  return ref.read(userRepositoryProvider).getUserProfile(userId);
});

final userSearchProvider = FutureProvider.family<List<UserSummary>, String>((ref, query) async {
  if (query.length < 2) return [];
  return ref.read(userRepositoryProvider).searchUsers(query);
});
