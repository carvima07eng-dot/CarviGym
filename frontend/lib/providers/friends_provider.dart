import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/user.dart';
import '../repositories/friends_repository.dart';

final friendsListProvider = FutureProvider<List<Friend>>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(friendsRepositoryProvider).getFriends();
});

final pendingRequestsProvider = FutureProvider<List<FriendRequest>>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(friendsRepositoryProvider).getPendingRequests();
});
