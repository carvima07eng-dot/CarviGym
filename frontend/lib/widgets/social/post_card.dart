import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../config/theme.dart';
import '../../models/social.dart';
import '../../repositories/social_repository.dart';
import '../../providers/social_provider.dart';
import '../common/avatar_widget.dart';

class PostCard extends ConsumerStatefulWidget {
  final Post post;
  const PostCard({super.key, required this.post});

  @override
  ConsumerState<PostCard> createState() => _PostCardState();
}

class _PostCardState extends ConsumerState<PostCard> {
  late bool _liked;
  late int _likesCount;

  @override
  void initState() {
    super.initState();
    _liked = widget.post.likedByMe;
    _likesCount = widget.post.likesCount;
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
            onTap: () => context.go('/user/${p.userId}'),
            child: Row(children: [
              AvatarWidget(imageUrl: p.userProfileImage, name: p.username),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.username, style: const TextStyle(fontWeight: FontWeight.w600)),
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
              child: Image.network(p.imageUrl!, fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink())),
          ],
          const SizedBox(height: 12),
          Row(children: [
            InkWell(
              onTap: () async {
                final repo = ref.read(socialRepositoryProvider);
                if (_liked) {
                  await repo.unlikePost(p.id);
                  setState(() { _liked = false; _likesCount--; });
                } else {
                  await repo.likePost(p.id);
                  setState(() { _liked = true; _likesCount++; });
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
            Row(children: [
              const Icon(Icons.chat_bubble_outline, color: AppTheme.textSecondary, size: 20),
              const SizedBox(width: 4),
              Text('${p.commentsCount}', style: const TextStyle(color: AppTheme.textSecondary)),
            ]),
          ]),
        ])),
    );
  }
}
