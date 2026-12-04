import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../models/user.dart';
import '../../providers/auth_provider.dart';
import '../../providers/friends_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/friends_repository.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/ui/ui.dart';

class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key});
  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  String _query = '';
  final Set<int> _busyRequests = {};
  final Set<int> _busyUsers = {};
  final Set<int> _sentUsers = {};

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() => _query = '');
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _query = trimmed);
    });
  }

  Future<void> _handleRequest(int requestId, {required bool accept}) async {
    if (_busyRequests.contains(requestId)) return;
    setState(() => _busyRequests.add(requestId));
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repo = ref.read(friendsRepositoryProvider);
      if (accept) {
        await repo.acceptRequest(requestId);
      } else {
        await repo.rejectRequest(requestId);
      }
      if (!mounted) return;
      ref.invalidate(pendingRequestsProvider);
      if (accept) ref.invalidate(friendsListProvider);
    } catch (e) {
      messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
    } finally {
      if (mounted) setState(() => _busyRequests.remove(requestId));
    }
  }

  Future<void> _removeFriend(Friend friend) async {
    if (_busyUsers.contains(friend.userId)) return;
    final name = friend.name;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar amigo'),
        content: Text('¿Quitar a $name de tu lista de amigos?'),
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
    setState(() => _busyUsers.add(friend.userId));
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(friendsRepositoryProvider).removeFriend(friend.userId);
      if (!mounted) return;
      _sentUsers.remove(friend.userId);
      ref.invalidate(friendsListProvider);
      messenger.showSnackBar(SnackBar(content: Text('$name eliminado de tus amigos')));
    } catch (e) {
      messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
    } finally {
      if (mounted) setState(() => _busyUsers.remove(friend.userId));
    }
  }

  Future<void> _sendRequest(int userId) async {
    if (_busyUsers.contains(userId) || _sentUsers.contains(userId)) return;
    setState(() => _busyUsers.add(userId));
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(friendsRepositoryProvider).sendFriendRequest(userId);
      if (!mounted) return;
      AppTheme.impact();
      setState(() => _sentUsers.add(userId));
      messenger.showSnackBar(const SnackBar(content: Text('Solicitud enviada')));
    } catch (e) {
      messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
    } finally {
      if (mounted) setState(() => _busyUsers.remove(userId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final pendingCount = ref.watch(pendingRequestsProvider).valueOrNull?.length ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Amigos', maxLines: 1, overflow: TextOverflow.ellipsis),
        bottom: TabBar(
          controller: _tabCtrl,
          labelPadding: const EdgeInsets.symmetric(horizontal: 6),
          tabs: [
            const Tab(
              child: Text('Amigos', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Tab(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Solicitudes'),
                    if (pendingCount > 0) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: brand.primary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          pendingCount > 99 ? '99+' : '$pendingCount',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: brand.onPrimary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Tab(
              child: Text('Buscar', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [_friendsList(brand), _requestsList(brand), _searchTab(brand)],
      ),
    );
  }

  Widget _friendsList(BrandTheme brand) {
    final friends = ref.watch(friendsListProvider);
    return ResponsiveContainer.narrow(
      child: friends.when(
        loading: () => const ListCardsSkeleton(count: 5, height: 74),
        error: (e, _) => ErrorState(
          apiErrorMessage(e),
          onRetry: () => ref.invalidate(friendsListProvider),
        ),
        data: (list) {
          if (list.isEmpty) {
            return RefreshIndicator(
              color: brand.primary,
              backgroundColor: AppTheme.card,
              onRefresh: () => ref.refresh(friendsListProvider.future),
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: Icons.people_outline_rounded,
                      title: 'Aún no tienes amigos',
                      message: 'Busca atletas por nombre o usuario para entrenar juntos y comparar rangos.',
                      actionLabel: 'Buscar gente',
                      onAction: () => _tabCtrl.animateTo(2),
                    ),
                  ),
                ],
              ),
            );
          }
          return RefreshIndicator(
            color: brand.primary,
            backgroundColor: AppTheme.card,
            onRefresh: () => ref.refresh(friendsListProvider.future),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final f = list[i];
                return AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  margin: const EdgeInsets.only(bottom: 10),
                  onTap: () => context.push('/user/${f.userId}'),
                  child: Row(
                    children: [
                      AvatarWidget(imageUrl: f.profileImageUrl, name: f.name),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              f.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '@${f.username}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Duelo 3D',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                        padding: const EdgeInsets.all(6),
                        icon: const Icon(Icons.sports_mma_rounded, color: AppTheme.hot, size: 21),
                        onPressed: () => context.push('/compare/${f.userId}'),
                      ),
                      IconButton(
                        tooltip: 'Enviar mensaje',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                        padding: const EdgeInsets.all(6),
                        icon: Icon(Icons.chat_bubble_outline_rounded, color: brand.primary, size: 20),
                        onPressed: () => context.push('/chat/${f.userId}'),
                      ),
                      IconButton(
                        tooltip: 'Eliminar amigo',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                        padding: const EdgeInsets.all(6),
                        icon: const Icon(
                          Icons.person_remove_outlined,
                          color: AppTheme.textSecondary,
                          size: 20,
                        ),
                        onPressed: () => _removeFriend(f),
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _requestsList(BrandTheme brand) {
    final requests = ref.watch(pendingRequestsProvider);
    return ResponsiveContainer.narrow(
      child: requests.when(
        loading: () => const ListCardsSkeleton(count: 4, height: 74),
        error: (e, _) => ErrorState(
          apiErrorMessage(e),
          onRetry: () => ref.invalidate(pendingRequestsProvider),
        ),
        data: (list) {
          if (list.isEmpty) {
            return RefreshIndicator(
              color: brand.primary,
              backgroundColor: AppTheme.card,
              onRefresh: () => ref.refresh(pendingRequestsProvider.future),
              child: const CustomScrollView(
                physics: AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: Icons.mark_email_read_outlined,
                      title: 'Sin solicitudes pendientes',
                      message: 'Cuando alguien quiera añadirte como amigo aparecerá aquí.',
                    ),
                  ),
                ],
              ),
            );
          }
          return RefreshIndicator(
            color: brand.primary,
            backgroundColor: AppTheme.card,
            onRefresh: () => ref.refresh(pendingRequestsProvider.future),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final r = list[i];
                final busy = _busyRequests.contains(r.id);
                return AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  margin: const EdgeInsets.only(bottom: 10),
                  onTap: () => context.push('/user/${r.senderId}'),
                  child: Row(
                    children: [
                      AvatarWidget(imageUrl: r.senderProfileImageUrl, name: r.senderName),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.senderName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '@${r.senderUsername}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      if (busy)
                        Padding(
                          padding: const EdgeInsets.all(10),
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: brand.primary),
                          ),
                        )
                      else ...[
                        IconButton(
                          tooltip: 'Aceptar solicitud',
                          icon: const Icon(Icons.check_circle_outline_rounded, color: AppTheme.success),
                          onPressed: () => _handleRequest(r.id, accept: true),
                        ),
                        IconButton(
                          tooltip: 'Rechazar solicitud',
                          icon: const Icon(Icons.cancel_outlined, color: AppTheme.error),
                          onPressed: () => _handleRequest(r.id, accept: false),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _searchTab(BrandTheme brand) {
    final myId = ref.watch(currentUserIdProvider);
    final friendIds = {
      for (final f in ref.watch(friendsListProvider).valueOrNull ?? const <Friend>[]) f.userId,
    };
    final results = _query.length >= 2 ? ref.watch(userSearchProvider(_query)) : null;

    return ResponsiveContainer.narrow(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _searchCtrl,
              builder: (_, value, __) => TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: 'Buscar usuarios (mín. 2 letras)...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: value.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Limpiar búsqueda',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _debounce?.cancel();
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                ),
                onChanged: _onSearchChanged,
              ),
            ),
          ),
          if (results == null)
            const Expanded(
              child: EmptyState(
                icon: Icons.person_search_rounded,
                title: 'Encuentra a tus compañeros',
                message: 'Escribe al menos 2 caracteres para buscar por nombre o usuario.',
              ),
            )
          else
            Expanded(
              child: results.when(
                loading: () => const ListCardsSkeleton(count: 5, height: 74),
                error: (e, _) => ErrorState(
                  apiErrorMessage(e),
                  onRetry: () => ref.invalidate(userSearchProvider(_query)),
                ),
                data: (raw) {
                  final list = raw.where((u) => u.id != myId).toList();
                  if (list.isEmpty) {
                    return const EmptyState(icon: Icons.search_off_rounded, title: 'Sin resultados');
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final u = list[i];
                      final busy = _busyUsers.contains(u.id);
                      final isFriend = friendIds.contains(u.id);
                      final sent = _sentUsers.contains(u.id);

                      return AppCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        margin: const EdgeInsets.only(bottom: 10),
                        onTap: () => context.push('/user/${u.id}'),
                        child: Row(
                          children: [
                            AvatarWidget(imageUrl: u.profileImageUrl, name: u.name),
                            const SizedBox(width: 12),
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
                                      color: AppTheme.textSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (isFriend)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: AppTheme.success.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: AppTheme.success.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: const Text(
                                  'Amigo',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.success,
                                  ),
                                ),
                              )
                            else if (sent)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: brand.primary.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: brand.primary.withValues(alpha: 0.45)),
                                ),
                                child: Text(
                                  'Enviada',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: ensureDarkSurfaceLegibility(
                                      brand.primary,
                                      surface: AppTheme.cardHigh,
                                      minContrast: 4.8,
                                    ),
                                  ),
                                ),
                              )
                            else
                              IconButton(
                                tooltip: 'Enviar solicitud de amistad',
                                icon: busy
                                    ? SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: brand.primary,
                                        ),
                                      )
                                    : Icon(Icons.person_add_alt_1_rounded, color: brand.primary),
                                onPressed: busy ? null : () => _sendRequest(u.id),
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
