import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/social.dart';
import '../repositories/api_client.dart';
import '../repositories/social_repository.dart';

final feedProvider = FutureProvider.family<PagedResponse<Post>, int>((ref, page) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) {
    return PagedResponse<Post>(
      content: const [],
      page: page,
      size: 20,
      totalElements: 0,
      totalPages: 0,
      last: true,
    );
  }
  return ref.read(socialRepositoryProvider).getFeed(page: page);
});

final commentsProvider =
    FutureProvider.autoDispose.family<List<Comment>, int>((ref, postId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(socialRepositoryProvider).getComments(postId);
});
