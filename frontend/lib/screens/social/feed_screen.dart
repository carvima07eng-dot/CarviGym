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

class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  String _scope = 'all';
  bool _lastOpWasLoadMore = false;

  void _setScope(String scope) {
    if (_scope == scope) return;
    AppTheme.tap();
    setState(() {
      _scope = scope;
      _lastOpWasLoadMore = false;
    });
  }

  Future<void> _refresh() async {
    _lastOpWasLoadMore = false;
    try {
      await ref.read(paginatedFeedProvider(_scope).notifier).refresh();
    } catch (_) {}
  }

  Future<void> _loadMore() async {
    _lastOpWasLoadMore = true;
    try {
      await ref.read(paginatedFeedProvider(_scope).notifier).loadMore();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final feed = ref.watch(paginatedFeedProvider(_scope));
    final me = ref.watch(myProfileProvider).valueOrNull;

    final hasBodyPosts = feed.items.isNotEmpty;
    final showInlineError = feed.hasError && hasBodyPosts;
    final showLoadMore = feed.hasMore && hasBodyPosts;
    // Header slots: [0] scope switcher, [1] composer card; then either 1 state slot OR posts + optional footer slots
    final itemCount = hasBodyPosts
        ? 2 + feed.items.length + (showInlineError ? 1 : 0) + (showLoadMore ? 1 : 0)
        : 3;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Comunidad', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            icon: const Icon(Icons.shield_outlined),
            tooltip: 'Usuarios bloqueados',
            onPressed: () => showBlockedUsersSheet(context),
          ),
          IconButton(
            icon: const Icon(Icons.people_alt_outlined),
            tooltip: 'Amigos',
            onPressed: () => context.push('/friends'),
          ),
          IconButton(
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            tooltip: 'Mensajes',
            onPressed: () => context.push('/conversations'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: HeroAtmosphere(
        height: 220,
        intensity: 0.65,
        child: RefreshIndicator(
          color: brand.primary,
          backgroundColor: AppTheme.card,
          onRefresh: _refresh,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
            itemCount: itemCount,
            itemBuilder: (_, index) {
              Widget child;

              if (index == 0) {
                child = Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    children: [
                      _ScopeSegment(
                        label: 'Todos',
                        selected: _scope == 'all',
                        brand: brand,
                        onTap: () => _setScope('all'),
                      ),
                      const SizedBox(width: 4),
                      _ScopeSegment(
                        label: 'Amigos',
                        selected: _scope == 'friends',
                        brand: brand,
                        onTap: () => _setScope('friends'),
                      ),
                    ],
                  ),
                );
              } else if (index == 1) {
                child = AppCard(
                  onTap: () => context.push('/post/create'),
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      AvatarWidget(
                        imageUrl: me?.profileImageUrl,
                        name: me?.name ?? '?',
                        radius: 20,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          '¿Qué has entrenado hoy?',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppTheme.textSecondary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const IconBadge(Icons.add_photo_alternate_rounded, size: 36),
                    ],
                  ),
                );
              } else if (!hasBodyPosts) {
                if (feed.isLoading) {
                  child = const ListCardsSkeleton(
                    count: 3,
                    height: 148,
                    padding: EdgeInsets.only(top: 4),
                  );
                } else if (feed.hasError) {
                  child = SizedBox(
                    height: 380,
                    child: ErrorState(
                      apiErrorMessage(feed.error!),
                      onRetry: _refresh,
                    ),
                  );
                } else {
                  child = SizedBox(
                    height: 400,
                    child: EmptyState(
                      icon: Icons.forum_rounded,
                      title: 'Tu comunidad está vacía',
                      message: _scope == 'friends'
                          ? 'Añade amigos para ver sus entrenos y logros aquí.'
                          : 'Sigue a otros atletas o comparte tu primer entreno.',
                      actionLabel: 'Buscar gente',
                      onAction: () => context.push('/friends'),
                    ),
                  );
                }
              } else {
                final postIdx = index - 2;
                if (postIdx < feed.items.length) {
                  final p = feed.items[postIdx];
                  final card = PostCard(key: ValueKey(p.id), post: p);
                  child = disableAnimations
                      ? card
                      : card
                          .animate(key: ValueKey(p.id))
                          .fadeIn(delay: (45 * postIdx.clamp(0, 6)).ms, duration: 280.ms)
                          .slideY(begin: 0.06);
                } else if (showInlineError && postIdx == feed.items.length) {
                  child = Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 8),
                    child: AppCard(
                      variant: AppCardVariant.subtle,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      borderColor: AppTheme.error.withValues(alpha: 0.45),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: AppTheme.error,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              apiErrorMessage(feed.error!),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              if (_lastOpWasLoadMore && feed.hasMore) {
                                _loadMore();
                              } else {
                                _refresh();
                              }
                            },
                            child: const Text('Reintentar'),
                          ),
                        ],
                      ),
                    ),
                  );
                } else {
                  child = Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 12),
                    child: Center(
                      child: feed.loadingMore
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: AppSpinner(
                                size: 22,
                                strokeWidth: 2.4,
                                color: brand.primary,
                              ),
                            )
                          : OutlinedButton.icon(
                              onPressed: _loadMore,
                              icon: Icon(Icons.expand_more_rounded, color: brand.primary),
                              label: const Text(
                                'Cargar más',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                    ),
                  );
                }
              }

              return ResponsiveContainer.narrow(child: child);
            },
          ),
        ),
      ),
    );
  }
}

class _ScopeSegment extends StatelessWidget {
  final String label;
  final bool selected;
  final BrandTheme brand;
  final VoidCallback onTap;

  const _ScopeSegment({
    required this.label,
    required this.selected,
    required this.brand,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Expanded(
      child: Pressable(
        onTap: onTap,
        pressedScale: 0.98,
        child: AnimatedContainer(
          duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            gradient: selected ? brand.brandGradient : null,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? brand.onBrandGradient : AppTheme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
