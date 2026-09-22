import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/user.dart';
import '../repositories/friends_repository.dart';

final friendsListProvider = FutureProvider<List<UserSummary>>((ref) async {
  return ref.read(friendsRepositoryProvider).getFriends();
});

final pendingRequestsProvider = FutureProvider<List<FriendRequest>>((ref) async {
  return ref.read(friendsRepositoryProvider).getPendingRequests();
});
