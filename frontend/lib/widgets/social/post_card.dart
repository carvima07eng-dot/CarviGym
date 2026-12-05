import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../models/social.dart';
import '../../providers/auth_provider.dart';
import '../../providers/social_provider.dart';
import '../../repositories/api_client.dart';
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
  bool _liking = false;
  bool _deleting = false;

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id ||
        (!_liking && (oldWidget.post.likedByMe != widget.post.likedByMe ||
            oldWidget.post.likesCount != widget.post.likesCount))) {
      _liked = widget.post.likedByMe;
      _likesCount = widget.post.likesCount;
    }
    if (oldWidget.post.id != widget.post.id ||
        oldWidget.post.commentsCount != widget.post.commentsCount) {
      _commentsCount = widget.post.commentsCount;
    }
  }

  Future<void> _toggleLike() async {
    if (_liking) return;
    _liking = true;
    final repo = ref.read(socialRepositoryProvider);
    final wasLiked = _liked;
    setState(() { _liked = !wasLiked; _likesCount += wasLiked ? -1 : 1; if (!wasLiked) _likeTick++; });
    try {
      wasLiked ? await repo.unlikePost(widget.post.id) : await repo.likePost(widget.post.id);
    } catch (_) {
      if (mounted) setState(() { _liked = wasLiked; _likesCount += wasLiked ? 1 : -1; });
    } finally {
      _liking = false;
    }
  }

  Future<void> _deletePost() async {
    if (_deleting) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar publicación'),
        content: const Text('Esta publicación se borrará de forma permanente.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: pickOnColor(AppTheme.error),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _deleting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(socialRepositoryProvider).deletePost(widget.post.id);
      if (!mounted) return;
      ref.invalidate(feedProvider(0));
    } catch (e) {
      if (mounted) setState(() => _deleting = false);
      messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
    }
  }

  void _openComments() {
    final postId = widget.post.id;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (_) => CommentsSheet(
        postId: postId,
        onCommentAdded: () {
          if (mounted && widget.post.id == postId) {
            setState(() => _commentsCount++);
          }
        },
        onCommentDeleted: () {
          if (mounted && widget.post.id == postId) {
            setState(() => _commentsCount = (_commentsCount - 1).clamp(0, 1 << 30));
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.post;
    final myId = ref.watch(currentUserIdProvider);
    final isMine = myId != null && p.authorId == myId;
    final time = DateTime.tryParse(p.createdAt);
    final normalizedType = p.postType.toUpperCase();
    final isWorkout = normalizedType == 'WORKOUT_SUMMARY';
    final isAchievement = normalizedType == 'ACHIEVEMENT';
    final name = p.authorName;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    const achievementBadgeGradient = LinearGradient(
      colors: [Color(0xFFFFE27A), Color(0xFFFF9F1C), Color(0xFFFF4D8D)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
    final onAchievementBadge = pickOnGradient(achievementBadgeGradient.colors);
    final onSuccessBadge = pickOnGradient(AppTheme.successGradient.colors);

    final heartIcon = Icon(
      _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      color: _liked ? AppTheme.hot : AppTheme.textSecondary,
      size: 22,
    );

    return AppCard(
      glow: isAchievement ? AppTheme.warning : (isWorkout ? AppTheme.success : null),
      gradient: isAchievement
          ? const LinearGradient(
              colors: [Color(0xFF281F44), Color(0xFF1A192C), Color(0xFF2B2118)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            )
          : null,
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: () => isMine ? context.go('/profile') : context.push('/user/${p.authorId}'),
          borderRadius: BorderRadius.circular(12),
          child: Row(children: [
            AvatarWidget(imageUrl: p.authorProfileImageUrl, name: name, radius: 20),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (time != null) Text(
                timeago.format(time, locale: 'es'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
              ),
            ])),
            if (isAchievement || isWorkout) const SizedBox(width: 8),
            if (isAchievement)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  gradient: achievementBadgeGradient,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.warning.withValues(alpha: 0.35),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.auto_awesome_rounded, size: 12, color: onAchievementBadge),
                  const SizedBox(width: 4),
                  Text(
                    'LOGRO',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: onAchievementBadge,
                      letterSpacing: 0.5,
                    ),
                  ),
                ]),
              )
            else if (isWorkout)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  gradient: AppTheme.successGradient,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.fitness_center_rounded, size: 12, color: onSuccessBadge),
                  const SizedBox(width: 4),
                  Text(
                    'ENTRENO',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: onSuccessBadge,
                      letterSpacing: 0.5,
                    ),
                  ),
                ]),
              ),
            if (isMine) IconButton(
              tooltip: 'Eliminar publicación',
              icon: _deleting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.delete_outline_rounded, size: 18, color: AppTheme.textMuted),
              onPressed: _deleting ? null : _deletePost,
            ),
          ]),
        ),
        if (p.content != null && p.content!.isNotEmpty) ...[
          const SizedBox(height: 12),
          if (isAchievement)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.warning.withValues(alpha: 0.45)),
              ),
              child: Text(
                p.content!,
                style: const TextStyle(height: 1.48, fontWeight: FontWeight.w500),
              ),
            )
          else
            Text(p.content!, style: const TextStyle(height: 1.45)),
        ],
        if (p.imageUrl != null && p.imageUrl!.isNotEmpty) ...[
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 520),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: CachedNetworkImage(
                imageUrl: ApiConfig.resolveImageUrl(p.imageUrl!),
                fit: BoxFit.cover,
                width: double.infinity,
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Pressable(
            onTap: _toggleLike,
            semanticLabel: _liked ? 'Quitar me gusta' : 'Dar me gusta',
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(children: [
                if (disableAnimations)
                  heartIcon
                else
                  heartIcon
                      .animate(key: ValueKey(_likeTick), target: _likeTick > 0 ? 1 : 0)
                      .scaleXY(begin: 1, end: 1.35, duration: 150.ms)
                      .then()
                      .scaleXY(end: 1 / 1.35, duration: 150.ms),
                const SizedBox(width: 6),
                Text(
                  '$_likesCount',
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(width: 14),
          Pressable(
            onTap: _openComments,
            semanticLabel: 'Ver comentarios',
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(children: [
                const Icon(Icons.chat_bubble_outline_rounded, color: AppTheme.textSecondary, size: 20),
                const SizedBox(width: 6),
                Text(
                  '$_commentsCount',
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ]),
    );
  }
}
