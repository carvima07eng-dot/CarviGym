import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/social_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/social/post_card.dart';
import '../../widgets/ui/ui.dart';

class FeedScreen extends ConsumerWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(feedProvider(0));
    final me = ref.watch(myProfileProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Comunidad'),
        actions: [
          IconButton(icon: const Icon(Icons.people_alt_outlined), tooltip: 'Amigos',
            onPressed: () => context.push('/friends')),
          IconButton(icon: const Icon(Icons.chat_bubble_outline_rounded), tooltip: 'Mensajes',
            onPressed: () => context.push('/conversations')),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(feedProvider(0).future),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 120), children: [
          AppCard(
            onTap: () => context.push('/post/create'),
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              AvatarWidget(imageUrl: me?.profileImageUrl, name: me?.name ?? '?', radius: 20),
              const SizedBox(width: 12),
              const Expanded(child: Text('¿Qué has entrenado hoy?',
                style: TextStyle(color: AppTheme.textMuted))),
              const IconBadge(Icons.add_photo_alternate_rounded, size: 36),
            ]),
          ),
          ...feed.when(
            loading: () => const [Skeleton(height: 160, radius: 22), SizedBox(height: 12),
              Skeleton(height: 160, radius: 22)],
            error: (e, _) => [SizedBox(height: 400, child: ErrorState(apiErrorMessage(e),
              onRetry: () => ref.invalidate(feedProvider(0))))],
            data: (result) => result.content.isEmpty
              ? [SizedBox(height: 420, child: EmptyState(
                  icon: Icons.forum_rounded, title: 'Tu feed está vacío',
                  message: 'Sigue a otros atletas o comparte tu primer entreno.',
                  actionLabel: 'Buscar gente', onAction: () => context.push('/friends')))]
              : [
                  for (final (i, p) in result.content.indexed)
                    PostCard(key: ValueKey(p.id), post: p)
                      .animate().fadeIn(delay: (50 * i.clamp(0, 8)).ms, duration: 300.ms).slideY(begin: 0.08),
                ],
          ),
        ]),
      ),
    );
  }
}
