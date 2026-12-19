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
import '../../providers/chat_provider.dart';
import '../../providers/friends_provider.dart';
import '../../providers/social_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/social_repository.dart';
import '../common/avatar_widget.dart';
import '../ui/ui.dart';
import 'comments_sheet.dart';

const List<(String code, String label)> _reportReasons = [
  ('SPAM', 'Spam o publicidad'),
  ('HARASSMENT', 'Acoso o intimidación'),
  ('INAPPROPRIATE', 'Contenido inapropiado'),
  ('HATE_SPEECH', 'Discurso de odio'),
  ('MISINFORMATION', 'Consejo peligroso o falso'),
  ('OTHER', 'Otro motivo'),
];

/// Opens an obsidian safety sheet to report a POST, COMMENT, USER, or CHAT_MESSAGE.
Future<bool> showReportContentSheet({
  required BuildContext context,
  required WidgetRef ref,
  required String targetType,
  required int targetId,
  required String targetLabel,
}) async {
  final submitted = await showObsidianSheet<bool>(
    context: context,
    useRootNavigator: true,
    maxWidth: 520,
    builder: (_) => _ReportContentSheet(
      targetType: targetType,
      targetId: targetId,
      targetLabel: targetLabel,
    ),
  );
  return submitted == true;
}

/// Confirms and blocks a user via `POST /api/safety/blocks/{userId}`, invalidating
/// social feeds, friends, blocked users, and conversations cleanly.
Future<bool> confirmAndBlockUser({
  required BuildContext context,
  required WidgetRef ref,
  required int userId,
  required String displayName,
}) async {
  final ok = await showObsidianConfirmDialog(
    context: context,
    title: 'Bloquear usuario',
    message:
        'Dejarás de ver las publicaciones, comentarios y mensajes de $displayName, y se eliminará vuestra amistad o seguimiento.',
    confirmLabel: 'Bloquear',
    cancelLabel: 'Cancelar',
    icon: Icons.block_rounded,
    destructive: true,
  );
  if (ok != true || !context.mounted) return false;

  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(socialRepositoryProvider).blockUser(userId);
    if (!context.mounted) return true;
    invalidateAllFeeds(ref);
    ref.invalidate(blockedUsersProvider);
    ref.invalidate(friendsListProvider);
    ref.invalidate(pendingRequestsProvider);
    ref.invalidate(conversationsProvider);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$displayName bloqueado')));
    return true;
  } catch (e) {
    if (context.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(errorSnackBar(apiErrorMessage(e)));
    }
    return false;
  }
}

/// Opens the Obsidian sheet displaying blocked users with 1-tap unblock.
Future<void> showBlockedUsersSheet(BuildContext context) => showObsidianSheet<void>(
      context: context,
      useRootNavigator: true,
      maxWidth: 540,
      builder: (_) => const _BlockedUsersSheet(),
    );

class _ReportContentSheet extends ConsumerStatefulWidget {
  final String targetType;
  final int targetId;
  final String targetLabel;

  const _ReportContentSheet({
    required this.targetType,
    required this.targetId,
    required this.targetLabel,
  });

  @override
  ConsumerState<_ReportContentSheet> createState() => _ReportContentSheetState();
}

class _ReportContentSheetState extends ConsumerState<_ReportContentSheet> {
  String _reason = 'INAPPROPRIATE';
  final _detailsCtrl = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(socialRepositoryProvider).reportContent(
            targetType: widget.targetType,
            targetId: widget.targetId,
            reason: _reason,
            details: _detailsCtrl.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop(true);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Reporte enviado. Gracias por ayudar a cuidar la comunidad.'),
          ),
        );
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = apiErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.flag_outlined, color: AppTheme.warning, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Reportar ${widget.targetLabel}',
                  style: AppTheme.display(26),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Selecciona el motivo del reporte. Revisaremos este contenido de forma confidencial.',
            style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary, height: 1.35),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (code, label) in _reportReasons)
                ChoiceChip(
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  selected: _reason == code,
                  onSelected: _submitting ? null : (_) => setState(() => _reason = code),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _detailsCtrl,
            enabled: !_submitting,
            maxLines: 3,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Detalles adicionales (opcional)',
              hintText: 'Cuéntanos qué ha ocurrido...',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(
              _error!,
              style: const TextStyle(
                color: AppTheme.error,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          GradientButton(
            key: const Key('safety_submit_report_btn'),
            label: 'Enviar reporte',
            icon: Icons.send_rounded,
            loading: _submitting,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
    );
  }
}

class _BlockedUsersSheet extends ConsumerStatefulWidget {
  const _BlockedUsersSheet();

  @override
  ConsumerState<_BlockedUsersSheet> createState() => _BlockedUsersSheetState();
}

class _BlockedUsersSheetState extends ConsumerState<_BlockedUsersSheet> {
  final Set<int> _unblockingIds = {};

  Future<void> _unblock(BlockedUser u) async {
    if (_unblockingIds.contains(u.userId)) return;
    setState(() => _unblockingIds.add(u.userId));
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(socialRepositoryProvider).unblockUser(u.userId);
      if (!mounted) return;
      ref.invalidate(blockedUsersProvider);
      invalidateAllFeeds(ref);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('${u.name} desbloqueado')));
    } catch (e) {
      if (mounted) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    } finally {
      if (mounted) setState(() => _unblockingIds.remove(u.userId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final blockedAsync = ref.watch(blockedUsersProvider);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: Text('Usuarios bloqueados', style: AppTheme.display(26)),
          ),
          Flexible(
            child: blockedAsync.when(
              loading: () => const ListCardsSkeleton(
                count: 3,
                height: 62,
                padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
              ),
              error: (e, _) => ErrorState(
                apiErrorMessage(e),
                onRetry: () => ref.invalidate(blockedUsersProvider),
              ),
              data: (list) {
                if (list.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.fromLTRB(20, 12, 20, 32),
                    child: Text(
                      'No tienes ningún usuario bloqueado.',
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 13.5),
                    ),
                  );
                }
                return ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final u = list[i];
                    final busy = _unblockingIds.contains(u.userId);
                    return AppCard(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        children: [
                          AvatarWidget(
                            imageUrl: u.profileImageUrl,
                            name: u.name,
                            radius: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  u.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  '@${u.username}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: busy ? null : () => _unblock(u),
                            child: busy
                                ? const AppSpinner(size: 16, strokeWidth: 2)
                                : const Text('Desbloquear'),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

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
  late String? _myReaction = widget.post.myReaction;
  late Map<String, int> _reactionCounts = Map<String, int>.from(widget.post.reactionCounts);
  int _likeTick = 0;
  bool _liking = false;
  bool _deleting = false;
  bool _showReactionTray = false;

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id ||
        (!_liking &&
            (oldWidget.post.likedByMe != widget.post.likedByMe ||
                oldWidget.post.likesCount != widget.post.likesCount ||
                oldWidget.post.myReaction != widget.post.myReaction ||
                oldWidget.post.reactionCounts != widget.post.reactionCounts))) {
      _liked = widget.post.likedByMe;
      _likesCount = widget.post.likesCount;
      _myReaction = widget.post.myReaction;
      _reactionCounts = Map<String, int>.from(widget.post.reactionCounts);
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
    final prevReaction = _myReaction;
    final prevCounts = Map<String, int>.from(_reactionCounts);
    setState(() {
      _liked = !wasLiked;
      _likesCount = (_likesCount + (wasLiked ? -1 : 1)).clamp(0, 1 << 30);
      if (!wasLiked) {
        _likeTick++;
      } else if (_myReaction != null) {
        final cur = (_reactionCounts[_myReaction!] ?? 1) - 1;
        if (cur <= 0) {
          _reactionCounts.remove(_myReaction!);
        } else {
          _reactionCounts[_myReaction!] = cur;
        }
        _myReaction = null;
      }
    });
    try {
      wasLiked ? await repo.unlikePost(widget.post.id) : await repo.likePost(widget.post.id);
    } catch (_) {
      if (mounted) {
        setState(() {
          _liked = wasLiked;
          _likesCount = (_likesCount + (wasLiked ? 1 : -1)).clamp(0, 1 << 30);
          _myReaction = prevReaction;
          _reactionCounts = prevCounts;
        });
      }
    } finally {
      _liking = false;
    }
  }

  Future<void> _react(String reactionType) async {
    if (_liking) return;
    final type = reactionType.trim().toUpperCase();
    _liking = true;
    AppTheme.tap();

    final prevLiked = _liked;
    final prevCount = _likesCount;
    final prevReaction = _myReaction;
    final prevCounts = Map<String, int>.from(_reactionCounts);

    // Optimistic toggle / switch matching backend PostService.reactToPost
    final nextCounts = Map<String, int>.from(_reactionCounts);
    String? nextReaction;
    bool nextLiked;
    int nextLikesCount;

    if (_myReaction == type) {
      // Removing active reaction
      final c = (nextCounts[type] ?? 1) - 1;
      if (c <= 0) {
        nextCounts.remove(type);
      } else {
        nextCounts[type] = c;
      }
      nextReaction = null;
      nextLiked = false;
      nextLikesCount = (_likesCount - 1).clamp(0, 1 << 30);
    } else {
      if (_myReaction != null) {
        final oldC = (nextCounts[_myReaction!] ?? 1) - 1;
        if (oldC <= 0) {
          nextCounts.remove(_myReaction!);
        } else {
          nextCounts[_myReaction!] = oldC;
        }
      }
      nextCounts[type] = (nextCounts[type] ?? 0) + 1;
      nextReaction = type;
      nextLiked = true;
      nextLikesCount = _liked ? _likesCount : _likesCount + 1;
    }

    setState(() {
      _showReactionTray = false;
      _liked = nextLiked;
      _likesCount = nextLikesCount;
      _myReaction = nextReaction;
      _reactionCounts = nextCounts;
      if (nextLiked) _likeTick++;
    });

    try {
      final updated = await ref.read(socialRepositoryProvider).reactToPost(widget.post.id, type);
      if (!mounted) return;
      setState(() {
        _liked = updated.likedByMe;
        _likesCount = updated.likesCount;
        _myReaction = updated.myReaction;
        _reactionCounts = Map<String, int>.from(updated.reactionCounts);
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _liked = prevLiked;
          _likesCount = prevCount;
          _myReaction = prevReaction;
          _reactionCounts = prevCounts;
        });
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    } finally {
      _liking = false;
    }
  }

  Future<void> _deletePost() async {
    if (_deleting) return;
    final ok = await showObsidianConfirmDialog(
      context: context,
      title: 'Eliminar publicación',
      message: 'Esta publicación se borrará de forma permanente.',
      confirmLabel: 'Eliminar',
      cancelLabel: 'Cancelar',
      icon: Icons.delete_outline_rounded,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    setState(() => _deleting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(socialRepositoryProvider).deletePost(widget.post.id);
      if (!mounted) return;
      invalidateAllFeeds(ref);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
    }
  }

  void _openComments() {
    final postId = widget.post.id;
    showObsidianSheet<void>(
      context: context,
      useRootNavigator: true,
      maxWidth: 620,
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
    final brand = BrandTheme.of(context);
    final myId = ref.watch(currentUserIdProvider);
    final isMine = myId != null && p.authorId == myId;
    final time = DateTime.tryParse(p.createdAt);
    final normalizedType = p.postType.toUpperCase();
    final isWorkout = normalizedType == 'WORKOUT_SUMMARY';
    final isAchievement = normalizedType == 'ACHIEVEMENT';
    final isFriendsOnly = p.visibility.toUpperCase() == 'FRIENDS_ONLY';
    final name = p.authorName;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    const achievementBadgeGradient = LinearGradient(
      colors: [Color(0xFFFFE27A), Color(0xFFFF9F1C), Color(0xFFFF4D8D)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
    final onAchievementBadge = pickOnGradient(achievementBadgeGradient.colors);
    final onSuccessBadge = pickOnGradient(AppTheme.successGradient.colors);

    final heartIcon = _myReaction != null && _myReaction != 'HEART'
        ? Text(
            PostReactionMeta.emojiFor(_myReaction),
            style: const TextStyle(fontSize: 18),
          )
        : Icon(
            _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: _liked ? AppTheme.hot : AppTheme.textSecondary,
            size: 22,
          );

    final activeReactionEntries = _reactionCounts.entries
        .where((e) => e.value > 0)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));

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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => isMine ? context.go('/profile') : context.push('/user/${p.authorId}'),
                  borderRadius: BorderRadius.circular(12),
                  child: Row(
                    children: [
                      AvatarWidget(imageUrl: p.authorProfileImageUrl, name: name, radius: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Row(
                              children: [
                                if (time != null)
                                  Flexible(
                                    child: Text(
                                      timeago.format(time, locale: 'es'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textMuted,
                                      ),
                                    ),
                                  ),
                                if (isFriendsOnly) ...[
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.people_alt_rounded,
                                    size: 12,
                                    color: AppTheme.textMuted,
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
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
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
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
                    ],
                  ),
                )
              else if (isWorkout)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    gradient: AppTheme.successGradient,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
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
                    ],
                  ),
                ),
              if (isMine)
                IconButton(
                  tooltip: 'Eliminar publicación',
                  icon: _deleting
                      ? const AppSpinner(size: 16, strokeWidth: 2)
                      : const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: AppTheme.textMuted,
                        ),
                  onPressed: _deleting ? null : _deletePost,
                )
              else
                PopupMenuButton<String>(
                  key: ValueKey('post-safety-menu-${p.id}'),
                  tooltip: 'Opciones de seguridad',
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    size: 20,
                    color: AppTheme.textMuted,
                  ),
                  onSelected: (action) {
                    if (action == 'report') {
                      showReportContentSheet(
                        context: context,
                        ref: ref,
                        targetType: 'POST',
                        targetId: p.id,
                        targetLabel: 'publicación',
                      );
                    } else if (action == 'block') {
                      confirmAndBlockUser(
                        context: context,
                        ref: ref,
                        userId: p.authorId,
                        displayName: name,
                      );
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'report',
                      child: Row(
                        children: [
                          Icon(Icons.flag_outlined, size: 18, color: AppTheme.warning),
                          SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              'Reportar contenido',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'block',
                      child: Row(
                        children: [
                          Icon(Icons.block_rounded, size: 18, color: AppTheme.error),
                          SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              'Bloquear usuario',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: AppTheme.error),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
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
                child: () {
                  final imageUrl = ApiConfig.resolveImageUrl(p.imageUrl!);
                  if (imageUrl.isEmpty) return const SizedBox.shrink();
                  return CachedNetworkImage(
                    imageUrl: imageUrl,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    errorWidget: (_, __, ___) => const SizedBox.shrink(),
                  );
                }(),
              ),
            ),
          ],
          if (activeReactionEntries.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in activeReactionEntries)
                  Pressable(
                    key: ValueKey('post-reaction-pill-${p.id}-${entry.key}'),
                    onTap: () => _react(entry.key),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: _myReaction == entry.key
                            ? brand.primary.withValues(alpha: 0.22)
                            : AppTheme.surface.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _myReaction == entry.key
                              ? brand.primary.withValues(alpha: 0.65)
                              : AppTheme.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            PostReactionMeta.emojiFor(entry.key),
                            style: const TextStyle(fontSize: 13),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${entry.value}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: _myReaction == entry.key
                                  ? AppTheme.textPrimary
                                  : AppTheme.textSecondary,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (_showReactionTray) ...[
            const SizedBox(height: 8),
            Container(
              key: ValueKey('post-reaction-tray-${p.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.cardHigh,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: brand.primary.withValues(alpha: 0.4)),
              ),
              child: Wrap(
                spacing: 4,
                children: [
                  for (final meta in PostReactionMeta.all)
                    Pressable(
                      key: ValueKey('post-react-btn-${p.id}-${meta.type}'),
                      tooltip: meta.label,
                      semanticLabel: 'Reaccionar con ${meta.label}',
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => _react(meta.type),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: _myReaction == meta.type
                              ? brand.primary.withValues(alpha: 0.25)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(meta.emoji, style: const TextStyle(fontSize: 18)),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              GestureDetector(
                onLongPress: () {
                  AppTheme.tap();
                  setState(() => _showReactionTray = !_showReactionTray);
                },
                child: Pressable(
                  onTap: _toggleLike,
                  semanticLabel: _liked ? 'Quitar me gusta' : 'Dar me gusta',
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Row(
                      children: [
                        if (disableAnimations)
                          heartIcon
                        else
                          heartIcon
                              .animate(
                                key: ValueKey(_likeTick),
                                target: _likeTick > 0 ? 1 : 0,
                              )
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
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Pressable(
                key: ValueKey('post-react-picker-trigger-${p.id}'),
                tooltip: 'Reaccionar con emoji',
                semanticLabel: 'Elegir reacción emoji',
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _showReactionTray = !_showReactionTray),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Icon(
                    Icons.add_reaction_outlined,
                    size: 19,
                    color: _showReactionTray ? brand.secondary : AppTheme.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Pressable(
                onTap: _openComments,
                semanticLabel: 'Ver comentarios',
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.chat_bubble_outline_rounded,
                        color: AppTheme.textSecondary,
                        size: 20,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '$_commentsCount',
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
