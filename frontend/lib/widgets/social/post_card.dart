import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../models/social.dart';
import '../../repositories/social_repository.dart';
import '../common/avatar_widget.dart';
import '../ui/ui.dart';
import 'comments_sheet.dart';

class PostCard extends ConsumerStatefulWidget {
  final Post post;
  const PostCard({super.key, required this.post});

  @override
  ConsumerState<PostCard> createState() => _PostCardState();
}

class _PostCardState extends ConsumerState<PostCard> {
  late bool _liked = widget.post.likedByMe;
  late int _likesCount = widget.post.likesCount;
  late int _commentsCount = widget.post.commentsCount;
  int _likeTick = 0;

  Future<void> _toggleLike() async {
    final repo = ref.read(socialRepositoryProvider);
    final wasLiked = _liked;
    AppTheme.tap();
    setState(() { _liked = !wasLiked; _likesCount += wasLiked ? -1 : 1; if (!wasLiked) _likeTick++; });
    try {
      wasLiked ? await repo.unlikePost(widget.post.id) : await repo.likePost(widget.post.id);
    } catch (_) {
      if (mounted) setState(() { _liked = wasLiked; _likesCount += wasLiked ? 1 : -1; });
    }
  }

  void _openComments() => showModalBottomSheet(
    context: context, isScrollControlled: true, useRootNavigator: true,
    builder: (_) => CommentsSheet(postId: widget.post.id,
      onCommentAdded: () => setState(() => _commentsCount++)),
  );

  @override
  Widget build(BuildContext context) {
    final p = widget.post;
    final time = DateTime.tryParse(p.createdAt);
    final isWorkout = p.postType == 'WORKOUT_SUMMARY';
    final name = p.authorDisplayName ?? p.authorUsername;

    return AppCard(
      glow: isWorkout ? AppTheme.success : null,
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: () => context.go('/user/${p.authorId}'),
          borderRadius: BorderRadius.circular(12),
          child: Row(children: [
            AvatarWidget(imageUrl: p.authorProfileImageUrl, name: name, radius: 20),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
              if (time != null) Text(timeago.format(time, locale: 'es'),
                style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
            ])),
            if (isWorkout) Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(gradient: AppTheme.successGradient, borderRadius: BorderRadius.circular(10)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.fitness_center_rounded, size: 12, color: Colors.white),
                SizedBox(width: 4),
                Text('ENTRENO', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
              ]),
            ),
          ]),
        ),
        if (p.content != null && p.content!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(p.content!, style: const TextStyle(height: 1.45)),
        ],
        if (p.imageUrl != null) ...[
          const SizedBox(height: 12),
          ClipRRect(borderRadius: BorderRadius.circular(16),
            child: Image.network(ApiConfig.resolveImageUrl(p.imageUrl!), fit: BoxFit.cover,
              width: double.infinity,
              errorBuilder: (_, __, ___) => const SizedBox.shrink())),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Pressable(onTap: _toggleLike, child: Row(children: [
            Icon(_liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: _liked ? AppTheme.hot : AppTheme.textSecondary, size: 22)
              .animate(key: ValueKey(_likeTick), target: _likeTick > 0 ? 1 : 0)
              .scaleXY(begin: 1, end: 1.35, duration: 150.ms).then().scaleXY(end: 1 / 1.35, duration: 150.ms),
            const SizedBox(width: 6),
            Text('$_likesCount', style: const TextStyle(color: AppTheme.textSecondary, fontWeight: FontWeight.w600)),
          ])),
          const SizedBox(width: 22),
          Pressable(onTap: _openComments, child: Row(children: [
            const Icon(Icons.chat_bubble_outline_rounded, color: AppTheme.textSecondary, size: 20),
            const SizedBox(width: 6),
            Text('$_commentsCount', style: const TextStyle(color: AppTheme.textSecondary, fontWeight: FontWeight.w600)),
          ])),
        ]),
      ]),
    );
  }
}
