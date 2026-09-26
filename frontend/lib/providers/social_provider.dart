import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/social.dart';
import '../repositories/api_client.dart';
import '../repositories/social_repository.dart';

final feedProvider = FutureProvider.family<PagedResponse<Post>, int>((ref, page) async {
  ref.watch(currentUserIdProvider);
  return ref.read(socialRepositoryProvider).getFeed(page: page);
});

final commentsProvider = FutureProvider.family<List<Comment>, int>((ref, postId) async {
  ref.watch(currentUserIdProvider);
  return ref.read(socialRepositoryProvider).getComments(postId);
});
