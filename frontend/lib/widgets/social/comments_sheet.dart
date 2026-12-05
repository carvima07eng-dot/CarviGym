import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/social_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/social_repository.dart';
import '../common/avatar_widget.dart';
import '../ui/ui.dart';
import 'post_card.dart';

class CommentsSheet extends ConsumerStatefulWidget {
  final int postId;
  final VoidCallback onCommentAdded;
  final VoidCallback? onCommentDeleted;
  const CommentsSheet({
    super.key,
    required this.postId,
    required this.onCommentAdded,
    this.onCommentDeleted,
  });

  @override
  ConsumerState<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<CommentsSheet> {
  final _ctrl = TextEditingController();
  bool _sending = false;
  String? _actionError;
  final Set<int> _deletingIds = {};

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _actionError = null;
    });
    try {
      final created = await ref.read(socialRepositoryProvider).addComment(widget.postId, text);
      if (!mounted) return;
      _ctrl.clear();
      final notifier = ref.read(paginatedCommentsProvider(widget.postId).notifier);
      if (created.id > 0) {
        notifier.appendComment(created);
      } else {
        await notifier.refresh();
        if (!mounted) return;
      }
      ref.invalidate(commentsProvider(widget.postId));
      widget.onCommentAdded();
    } catch (e) {
      if (mounted) {
        final msg = apiErrorMessage(e);
        setState(() => _actionError = msg);
        ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(msg));
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _deleteComment(int commentId) async {
    if (_deletingIds.contains(commentId)) return;
    setState(() {
      _deletingIds.add(commentId);
      _actionError = null;
    });
    try {
      await ref.read(paginatedCommentsProvider(widget.postId).notifier).deleteComment(commentId);
      if (!mounted) return;
      widget.onCommentDeleted?.call();
    } catch (e) {
      if (mounted) {
        final msg = apiErrorMessage(e);
        setState(() => _actionError = msg);
        ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(msg));
      }
    } finally {
      if (mounted) setState(() => _deletingIds.remove(commentId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final comments = ref.watch(paginatedCommentsProvider(widget.postId));
    final myId = ref.watch(currentUserIdProvider);

    final screenH = MediaQuery.sizeOf(context).height;
    final topPad = MediaQuery.paddingOf(context).top;
    final maxSheetH = math.max(160.0, math.min(620.0, screenH - topPad - 80));
    final showFooterRow = comments.hasMore || (comments.hasError && comments.items.isNotEmpty);

    return LayoutBuilder(
      builder: (context, constraints) {
        final effectiveMaxH = constraints.maxHeight.isFinite
            ? math.min(maxSheetH, math.max(0.0, constraints.maxHeight))
            : maxSheetH;
        final isCramped = effectiveMaxH < 180;

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: effectiveMaxH),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, isCramped ? 0 : 2, 16, isCramped ? 4 : 8),
                child: const Text(
                  'Comentarios',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
              if (_actionError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppTheme.error.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.error.withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, size: 15, color: AppTheme.error),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _actionError!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, color: AppTheme.textPrimary),
                          ),
                        ),
                        Tooltip(
                          message: 'Cerrar aviso',
                          child: InkWell(
                            onTap: () => setState(() => _actionError = null),
                            child: const Padding(
                              padding: EdgeInsets.all(2),
                              child: Icon(
                                Icons.close_rounded,
                                size: 15,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: comments.isLoading && comments.items.isEmpty
                    ? const ListCardsSkeleton(
                        count: 3,
                        height: 60,
                        shrinkWrap: false,
                        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      )
                    : comments.hasError && comments.items.isEmpty
                        ? ErrorState(
                            apiErrorMessage(comments.error!),
                            onRetry: () => ref
                                .read(paginatedCommentsProvider(widget.postId).notifier)
                                .refresh(),
                          )
                        : comments.isEmpty
                            ? const Center(
                                child: Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 20),
                                  child: Text(
                                    'Sé el primero en comentar',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: AppTheme.textSecondary),
                                  ),
                                ),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                itemCount: comments.items.length + (showFooterRow ? 1 : 0),
                                itemBuilder: (_, i) {
                                  if (i >= comments.items.length) {
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                        horizontal: 16,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (comments.hasError)
                                            Padding(
                                              padding: const EdgeInsets.only(bottom: 4),
                                              child: Text(
                                                apiErrorMessage(comments.error!),
                                                textAlign: TextAlign.center,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  color: AppTheme.error,
                                                ),
                                              ),
                                            ),
                                          Center(
                                            child: comments.loadingMore
                                                ? AppSpinner(
                                                    size: 20,
                                                    strokeWidth: 2,
                                                    color: brand.primary,
                                                  )
                                                : TextButton.icon(
                                                    onPressed: () {
                                                      final notifier = ref.read(
                                                        paginatedCommentsProvider(widget.postId)
                                                            .notifier,
                                                      );
                                                      if (comments.hasMore) {
                                                        notifier.loadMore();
                                                      } else {
                                                        notifier.refresh();
                                                      }
                                                    },
                                                    icon: Icon(
                                                      comments.hasMore
                                                          ? Icons.expand_more_rounded
                                                          : Icons.refresh_rounded,
                                                      size: 18,
                                                      color: brand.primary,
                                                    ),
                                                    label: Text(
                                                      comments.hasMore
                                                          ? 'Cargar más'
                                                          : 'Reintentar',
                                                    ),
                                                  ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }

                                  final c = comments.items[i];
                                  final time = DateTime.tryParse(c.createdAt);
                                  final isMine = myId != null && c.authorId == myId;
                                  final deleting = _deletingIds.contains(c.id);

                                  return Padding(
                                    key: ValueKey('comment-${c.id}'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 7,
                                    ),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        AvatarWidget(
                                          imageUrl: c.authorProfileImageUrl,
                                          name: c.authorName,
                                          radius: 16,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      c.authorName,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontWeight: FontWeight.w700,
                                                        fontSize: 13,
                                                      ),
                                                    ),
                                                  ),
                                                  if (time != null) ...[
                                                    const SizedBox(width: 6),
                                                    Flexible(
                                                      child: Text(
                                                        '· ${timeago.format(time, locale: 'es')}',
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 11,
                                                          color: AppTheme.textSecondary,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                c.content,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  height: 1.35,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (isMine) ...[
                                          const SizedBox(width: 4),
                                          SizedBox(
                                            width: 34,
                                            height: 34,
                                            child: IconButton(
                                              padding: EdgeInsets.zero,
                                              tooltip: 'Eliminar comentario',
                                              icon: deleting
                                                  ? AppSpinner(
                                                      size: 16,
                                                      strokeWidth: 2,
                                                      color: brand.primary,
                                                    )
                                                  : const Icon(
                                                      Icons.delete_outline_rounded,
                                                      size: 18,
                                                      color: AppTheme.textSecondary,
                                                    ),
                                              onPressed: deleting
                                                  ? null
                                                  : () => _deleteComment(c.id),
                                            ),
                                          ),
                                        ] else ...[
                                          const SizedBox(width: 2),
                                          PopupMenuButton<String>(
                                            tooltip: 'Opciones de seguridad',
                                            padding: EdgeInsets.zero,
                                            icon: const Icon(
                                              Icons.more_vert_rounded,
                                              size: 17,
                                              color: AppTheme.textMuted,
                                            ),
                                            onSelected: (action) async {
                                              if (action == 'report') {
                                                await showReportContentSheet(
                                                  context: context,
                                                  ref: ref,
                                                  targetType: 'COMMENT',
                                                  targetId: c.id,
                                                  targetLabel: 'comentario',
                                                );
                                              } else if (action == 'block') {
                                                final blocked = await confirmAndBlockUser(
                                                  context: context,
                                                  ref: ref,
                                                  userId: c.authorId,
                                                  displayName: c.authorName,
                                                );
                                                if (blocked && mounted) {
                                                  await ref
                                                      .read(
                                                        paginatedCommentsProvider(widget.postId)
                                                            .notifier,
                                                      )
                                                      .refresh();
                                                }
                                              }
                                            },
                                            itemBuilder: (_) => const [
                                              PopupMenuItem(
                                                value: 'report',
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      Icons.flag_outlined,
                                                      size: 17,
                                                      color: AppTheme.warning,
                                                    ),
                                                    SizedBox(width: 8),
                                                    Flexible(
                                                      child: Text(
                                                        'Reportar comentario',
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
                                                    Icon(
                                                      Icons.block_rounded,
                                                      size: 17,
                                                      color: AppTheme.error,
                                                    ),
                                                    SizedBox(width: 8),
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
                                      ],
                                    ),
                                  );
                                },
                              ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(12, isCramped ? 2 : 6, 8, isCramped ? 4 : 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        maxLength: 500,
                        decoration: const InputDecoration(
                          hintText: 'Escribe un comentario...',
                          counterText: '',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        ),
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Enviar comentario',
                      icon: _sending
                          ? AppSpinner(size: 20, strokeWidth: 2, color: brand.primary)
                          : Icon(Icons.send_rounded, color: brand.primary),
                      onPressed: _sending ? null : _send,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
