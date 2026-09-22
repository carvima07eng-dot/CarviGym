import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../config/theme.dart';
import '../../providers/chat_provider.dart';
import '../../repositories/chat_repository.dart';
import '../../widgets/common/loading_widget.dart';

class ChatScreen extends ConsumerStatefulWidget {
  final int otherUserId;
  const ChatScreen({super.key, required this.otherUserId});
  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _msgCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  @override
  void dispose() { _msgCtrl.dispose(); _scrollCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final messages = ref.watch(messagesProvider(widget.otherUserId));

    return Scaffold(
      appBar: AppBar(title: const Text('Chat')),
      body: Column(children: [
        Expanded(child: messages.when(
          loading: () => const LoadingWidget(),
          error: (e, _) => Center(child: Text('$e')),
          data: (list) {
            if (list.isEmpty) {
              return const Center(child: Text('Sin mensajes',
                style: TextStyle(color: AppTheme.textSecondary)));
            }
            return ListView.builder(
              controller: _scrollCtrl, reverse: true,
              padding: const EdgeInsets.all(16), itemCount: list.length,
              itemBuilder: (_, i) {
                final m = list[list.length - 1 - i];
                final isMe = m.senderId != widget.otherUserId;
                return Align(
                  alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.7),
                    decoration: BoxDecoration(
                      color: isMe ? AppTheme.primary : AppTheme.surface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(m.content),
                  ),
                );
              },
            );
          },
        )),
        Container(
          padding: const EdgeInsets.all(12), color: AppTheme.surface,
          child: Row(children: [
            Expanded(child: TextField(controller: _msgCtrl,
              decoration: const InputDecoration(hintText: 'Escribe un mensaje...'),
              onSubmitted: (_) => _send())),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.send, color: AppTheme.primary),
              onPressed: _send,
            ),
          ]),
        ),
      ]),
    );
  }

  Future<void> _send() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    _msgCtrl.clear();
    await ref.read(chatRepositoryProvider).sendMessage(widget.otherUserId, text);
    ref.invalidate(messagesProvider(widget.otherUserId));
  }
}
