import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../models/social.dart';
import '../../repositories/social_repository.dart';
import '../common/avatar_widget.dart';
import 'comments_sheet.dart';

class PostCard extends ConsumerStatefulWidget {
  final Post post;
  const PostCard({super.key, required this.post});

  @override
  ConsumerState<PostCard> createState() => _PostCardState();
}

class _PostCardState extends ConsumerState<PostCard> {
  late bool _liked;
  late int _likesCount;
  late int _commentsCount;

  @override
  void initState() {
    super.initState();
    _liked = widget.post.likedByMe;
    _likesCount = widget.post.likesCount;
    _commentsCount = widget.post.commentsCount;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.post;
    final time = DateTime.tryParse(p.createdAt);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
            onTap: () => context.go('/user/${p.authorId}'),
            child: Row(children: [
              AvatarWidget(imageUrl: p.authorProfileImageUrl,
                name: p.authorDisplayName ?? p.authorUsername),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.authorDisplayName ?? p.authorUsername,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
                if (time != null) Text(timeago.format(time, locale: 'es'),
                  style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              ])),
            ]),
          ),
          if (p.content != null && p.content!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(p.content!),
          ],
          if (p.imageUrl != null) ...[
            const SizedBox(height: 12),
            ClipRRect(borderRadius: BorderRadius.circular(12),
              child: Image.network(ApiConfig.resolveImageUrl(p.imageUrl!), fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink())),
          ],
          const SizedBox(height: 12),
          Row(children: [
            InkWell(
              onTap: () async {
                final repo = ref.read(socialRepositoryProvider);
                final wasLiked = _liked;
                setState(() { _liked = !wasLiked; _likesCount += wasLiked ? -1 : 1; });
                try {
                  wasLiked ? await repo.unlikePost(p.id) : await repo.likePost(p.id);
                } catch (_) {
                  if (mounted) setState(() { _liked = wasLiked; _likesCount += wasLiked ? 1 : -1; });
                }
              },
              child: Row(children: [
                Icon(_liked ? Icons.favorite : Icons.favorite_border,
                  color: _liked ? AppTheme.error : AppTheme.textSecondary, size: 20),
                const SizedBox(width: 4),
                Text('$_likesCount', style: const TextStyle(color: AppTheme.textSecondary)),
              ]),
            ),
            const SizedBox(width: 20),
            InkWell(
              onTap: () => showModalBottomSheet(
                context: context, isScrollControlled: true, backgroundColor: AppTheme.card,
                builder: (_) => CommentsSheet(postId: p.id,
                  onCommentAdded: () => setState(() => _commentsCount++)),
              ),
              child: Row(children: [
                const Icon(Icons.chat_bubble_outline, color: AppTheme.textSecondary, size: 20),
                const SizedBox(width: 4),
                Text('$_commentsCount', style: const TextStyle(color: AppTheme.textSecondary)),
              ]),
            ),
          ]),
        ])),
    );
  }
}
