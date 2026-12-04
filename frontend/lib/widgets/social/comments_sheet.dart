import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../config/theme.dart';
import '../../providers/social_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/social_repository.dart';
import '../common/avatar_widget.dart';
import '../ui/ui.dart';

class CommentsSheet extends ConsumerStatefulWidget {
  final int postId;
  final VoidCallback onCommentAdded;
  const CommentsSheet({super.key, required this.postId, required this.onCommentAdded});

  @override
  ConsumerState<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<CommentsSheet> {
  final _ctrl = TextEditingController();
  bool _sending = false;

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref.read(socialRepositoryProvider).addComment(widget.postId, text);
      if (!mounted) return;
      _ctrl.clear();
      ref.invalidate(commentsProvider(widget.postId));
      widget.onCommentAdded();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(apiErrorMessage(e)), backgroundColor: AppTheme.error));
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final comments = ref.watch(commentsProvider(widget.postId));
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final available = (MediaQuery.sizeOf(context).height - insets) * 0.72;

    return Padding(
      padding: EdgeInsets.only(bottom: insets),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: available.clamp(220.0, 620.0)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text('Comentarios', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
          Expanded(child: comments.when(
            loading: () => const SkeletonList(count: 3),
            error: (e, _) => ErrorState(apiErrorMessage(e),
              onRetry: () => ref.invalidate(commentsProvider(widget.postId))),
            data: (list) => list.isEmpty
              ? const Center(child: Text('Sé el primero en comentar',
                  style: TextStyle(color: AppTheme.textSecondary)))
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final c = list[i];
                    final time = DateTime.tryParse(c.createdAt);
                    return ListTile(
                      leading: AvatarWidget(imageUrl: c.authorProfileImageUrl,
                        name: c.authorName, radius: 16),
                      title: Text(c.authorName,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      subtitle: Text(c.content),
                      trailing: time != null
                        ? Text(timeago.format(time, locale: 'es'),
                            style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary))
                        : null,
                    );
                  }),
          )),
          SafeArea(top: false, child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(child: TextField(
                controller: _ctrl,
                maxLength: 500,
                decoration: const InputDecoration(hintText: 'Escribe un comentario...', counterText: ''),
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
              )),
              IconButton(
                tooltip: 'Enviar comentario',
                icon: _sending
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send_rounded, color: AppTheme.primary),
                onPressed: _sending ? null : _send,
              ),
            ]),
          )),
        ]),
      ),
    );
  }
}
