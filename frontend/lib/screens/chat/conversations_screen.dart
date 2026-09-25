import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../config/theme.dart';
import '../../providers/chat_provider.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/loading_widget.dart';

class ConversationsScreen extends ConsumerWidget {
  const ConversationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conversations = ref.watch(conversationsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Mensajes')),
      body: conversations.when(
        loading: () => const LoadingWidget(),
        error: (e, _) => Center(child: Text('$e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(child: Text('No hay conversaciones',
              style: TextStyle(color: AppTheme.textSecondary)));
          }
          return ListView.builder(
            itemCount: list.length,
            itemBuilder: (_, i) {
              final c = list[i];
              final time = c.lastMessageAt != null
                ? timeago.format(DateTime.parse(c.lastMessageAt!), locale: 'es') : '';
              return ListTile(
                leading: AvatarWidget(imageUrl: c.profileImageUrl, name: c.displayName ?? c.username),
                title: Row(children: [
                  Expanded(child: Text(c.displayName ?? c.username,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
                  Text(time, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                ]),
                subtitle: Text(c.lastMessage ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.textSecondary)),
                trailing: c.unreadCount > 0
                  ? CircleAvatar(radius: 10, backgroundColor: AppTheme.primary,
                      child: Text('${c.unreadCount}', style: const TextStyle(fontSize: 10, color: Colors.white)))
                  : null,
                onTap: () => context.go('/chat/${c.userId}'),
              );
            },
          );
        },
      ),
    );
  }
}
