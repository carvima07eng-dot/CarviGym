import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/social_provider.dart';
import '../../widgets/common/loading_widget.dart';
import '../../widgets/social/post_card.dart';

class FeedScreen extends ConsumerWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(feedProvider(0));

    return Scaffold(
      appBar: AppBar(
        title: const Text('CarviGym'),
        actions: [
          IconButton(icon: const Icon(Icons.chat_outlined),
            onPressed: () => context.go('/conversations')),
          IconButton(icon: const Icon(Icons.people_outline),
            onPressed: () => context.go('/friends')),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: AppTheme.primary,
        onPressed: () => context.go('/post/create'),
        child: const Icon(Icons.add),
      ),
      body: feed.when(
        loading: () => const LoadingWidget(),
        error: (e, _) => Center(child: Text('$e')),
        data: (result) {
          if (result.content.isEmpty) {
            return const Center(child: Text('No hay publicaciones aún',
              style: TextStyle(color: AppTheme.textSecondary)));
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(feedProvider(0)),
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: result.content.length,
              itemBuilder: (_, i) => PostCard(post: result.content[i]),
            ),
          );
        },
      ),
    );
  }
}
