import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme.dart';
import '../../providers/friends_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/friends_repository.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/loading_widget.dart';

class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key});
  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  final _searchCtrl = TextEditingController();

  @override
  void initState() { super.initState(); _tabCtrl = TabController(length: 3, vsync: this); }
  @override
  void dispose() { _tabCtrl.dispose(); _searchCtrl.dispose(); super.dispose(); }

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
      loading: () => const LoadingWidget(),
      error: (e, _) => Center(child: Text('$e')),
      data: (list) {
        if (list.isEmpty) return const Center(child: Text('Aún no tienes amigos'));
        return ListView.builder(itemCount: list.length,
          itemBuilder: (_, i) {
            final f = list[i];
            return ListTile(
              leading: AvatarWidget(imageUrl: f.profileImageUrl, name: f.displayName ?? f.username),
              title: Text(f.displayName ?? f.username),
              subtitle: Text('@${f.username}', style: const TextStyle(color: AppTheme.textSecondary)),
              trailing: IconButton(icon: const Icon(Icons.chat_bubble_outline),
                onPressed: () => context.go('/chat/${f.userId}')),
              onTap: () => context.go('/user/${f.userId}'),
            );
          });
      },
    );
  }

  Widget _requestsList() {
    final requests = ref.watch(pendingRequestsProvider);
    return requests.when(
      loading: () => const LoadingWidget(),
      error: (e, _) => Center(child: Text('$e')),
      data: (list) {
        if (list.isEmpty) return const Center(child: Text('Sin solicitudes pendientes'));
        return ListView.builder(itemCount: list.length,
          itemBuilder: (_, i) {
            final r = list[i];
            return ListTile(
              leading: AvatarWidget(imageUrl: r.senderProfileImageUrl,
                name: r.senderDisplayName ?? r.senderUsername),
              title: Text(r.senderDisplayName ?? r.senderUsername),
              subtitle: Text('@${r.senderUsername}', style: const TextStyle(color: AppTheme.textSecondary)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(icon: const Icon(Icons.check, color: AppTheme.success),
                  onPressed: () async {
                    await ref.read(friendsRepositoryProvider).acceptRequest(r.id);
                    ref.invalidate(pendingRequestsProvider);
                    ref.invalidate(friendsListProvider);
                  }),
                IconButton(icon: const Icon(Icons.close, color: AppTheme.error),
                  onPressed: () async {
                    await ref.read(friendsRepositoryProvider).rejectRequest(r.id);
                    ref.invalidate(pendingRequestsProvider);
                  }),
              ]),
            );
          });
      },
    );
  }

  Widget _searchTab() {
    final query = _searchCtrl.text;
    final results = query.length >= 2 ? ref.watch(userSearchProvider(query)) : null;

    return Column(children: [
      Padding(padding: const EdgeInsets.all(16),
        child: TextField(controller: _searchCtrl,
          decoration: const InputDecoration(hintText: 'Buscar usuarios...', prefixIcon: Icon(Icons.search)),
          onChanged: (_) => setState(() {}))),
      if (results != null) Expanded(
        child: results.when(
          loading: () => const LoadingWidget(),
          error: (e, _) => Center(child: Text('$e')),
          data: (list) => ListView.builder(itemCount: list.length,
            itemBuilder: (_, i) {
              final u = list[i];
              return ListTile(
                leading: AvatarWidget(imageUrl: u.profileImageUrl, name: u.displayName ?? u.username),
                title: Text(u.displayName ?? u.username),
                subtitle: Text('@${u.username}'),
                trailing: IconButton(icon: const Icon(Icons.person_add),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      await ref.read(friendsRepositoryProvider).sendFriendRequest(u.id);
                      messenger.showSnackBar(const SnackBar(content: Text('Solicitud enviada')));
                    } catch (e) {
                      messenger.showSnackBar(SnackBar(
                        content: Text(apiErrorMessage(e)), backgroundColor: AppTheme.error));
                    }
                  }),
                onTap: () => context.go('/user/${u.id}'),
              );
            }),
        ),
      ),
    ]);
  }
}
