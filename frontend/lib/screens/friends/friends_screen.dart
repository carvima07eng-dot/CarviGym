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

  @override
  void initState() { super.initState(); _tabCtrl = TabController(length: 3, vsync: this); }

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
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e)), backgroundColor: AppTheme.error));
    } finally {
      if (mounted) setState(() => _busyRequests.remove(requestId));
    }
  }

  Future<void> _removeFriend(Friend friend) async {
    final name = friend.name;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar amigo'),
        content: Text('¿Quitar a $name de tu lista de amigos?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(friendsRepositoryProvider).removeFriend(friend.userId);
      if (!mounted) return;
      ref.invalidate(friendsListProvider);
      messenger.showSnackBar(SnackBar(content: Text('$name eliminado de tus amigos')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e)), backgroundColor: AppTheme.error));
    }
  }

  Future<void> _sendRequest(int userId) async {
    if (_busyUsers.contains(userId)) return;
    setState(() => _busyUsers.add(userId));
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(friendsRepositoryProvider).sendFriendRequest(userId);
      if (!mounted) return;
      AppTheme.impact();
      messenger.showSnackBar(const SnackBar(content: Text('Solicitud enviada')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e)), backgroundColor: AppTheme.error));
    } finally {
      if (mounted) setState(() => _busyUsers.remove(userId));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Amigos'),
      bottom: TabBar(controller: _tabCtrl, tabs: const [
        Tab(text: 'Amigos'), Tab(text: 'Solicitudes'), Tab(text: 'Buscar'),
      ]),
    ),
    body: TabBarView(controller: _tabCtrl, children: [
      _friendsList(), _requestsList(), _searchTab(),
    ]),
  );

  Widget _friendsList() {
    final friends = ref.watch(friendsListProvider);
    return friends.when(
      loading: () => const SkeletonList(),
      error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(friendsListProvider)),
      data: (list) {
        if (list.isEmpty) {
          return EmptyState(
            icon: Icons.people_outline_rounded,
            title: 'Aún no tienes amigos',
            message: 'Busca atletas por nombre o usuario para entrenar juntos y comparar rangos.',
            actionLabel: 'Buscar gente',
            onAction: () => _tabCtrl.animateTo(2),
          );
        }
        return RefreshIndicator(
          onRefresh: () => ref.refresh(friendsListProvider.future),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final f = list[i];
              return AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                margin: const EdgeInsets.only(bottom: 10),
                onTap: () => context.push('/user/${f.userId}'),
                child: Row(children: [
                  AvatarWidget(imageUrl: f.profileImageUrl, name: f.name),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(f.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('@${f.username}', style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                  ])),
                  IconButton(
                    tooltip: 'Enviar mensaje',
                    icon: const Icon(Icons.chat_bubble_outline_rounded),
                    onPressed: () => context.push('/chat/${f.userId}'),
                  ),
                  IconButton(
                    tooltip: 'Eliminar amigo',
                    icon: const Icon(Icons.person_remove_outlined, color: AppTheme.textMuted),
                    onPressed: () => _removeFriend(f),
                  ),
                ]),
              );
            },
          ),
        );
      },
    );
  }

  Widget _requestsList() {
    final requests = ref.watch(pendingRequestsProvider);
    return requests.when(
      loading: () => const SkeletonList(),
      error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(pendingRequestsProvider)),
      data: (list) {
        if (list.isEmpty) {
          return const EmptyState(
            icon: Icons.mark_email_read_outlined,
            title: 'Sin solicitudes pendientes',
            message: 'Cuando alguien quiera añadirte como amigo aparecerá aquí.',
          );
        }
        return RefreshIndicator(
          onRefresh: () => ref.refresh(pendingRequestsProvider.future),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final r = list[i];
              final busy = _busyRequests.contains(r.id);
              return AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                margin: const EdgeInsets.only(bottom: 10),
                onTap: () => context.push('/user/${r.senderId}'),
                child: Row(children: [
                  AvatarWidget(imageUrl: r.senderProfileImageUrl, name: r.senderName),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.senderName, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('@${r.senderUsername}', style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                  ])),
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.all(10),
                      child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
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
                ]),
              );
            },
          ),
        );
      },
    );
  }

  Widget _searchTab() {
    final myId = ref.watch(currentUserIdProvider);
    final results = _query.length >= 2 ? ref.watch(userSearchProvider(_query)) : null;

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: TextField(
          controller: _searchCtrl,
          decoration: InputDecoration(
            hintText: 'Buscar usuarios (mín. 2 letras)...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _searchCtrl.text.isNotEmpty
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
      if (results == null)
        const Expanded(child: EmptyState(
          icon: Icons.person_search_rounded,
          title: 'Encuentra a tus compañeros',
          message: 'Escribe al menos 2 caracteres para buscar por nombre o usuario.',
        ))
      else
        Expanded(
          child: results.when(
            loading: () => const SkeletonList(),
            error: (e, _) => ErrorState(apiErrorMessage(e),
              onRetry: () => ref.invalidate(userSearchProvider(_query))),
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
                  return AppCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    margin: const EdgeInsets.only(bottom: 10),
                    onTap: () => context.push('/user/${u.id}'),
                    child: Row(children: [
                      AvatarWidget(imageUrl: u.profileImageUrl, name: u.name),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(u.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('@${u.username}', style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                      ])),
                      IconButton(
                        tooltip: 'Enviar solicitud de amistad',
                        icon: busy
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.person_add_alt_1_rounded, color: AppTheme.primary),
                        onPressed: busy ? null : () => _sendRequest(u.id),
                      ),
                    ]),
                  );
                },
              );
            },
          ),
        ),
    ]);
  }
}
