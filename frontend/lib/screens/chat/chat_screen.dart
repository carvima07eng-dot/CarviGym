import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../models/chat.dart';
import '../../providers/chat_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/auth_repository.dart';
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
  // Newest first, matching the API order and the reversed ListView.
  final List<ChatMessage> _messages = [];
  StompClient? _stomp;
  int? _myId;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _stomp?.deactivate();
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final authRepo = ref.read(authRepositoryProvider);
    final chatRepo = ref.read(chatRepositoryProvider);
    try {
      _myId = await authRepo.getUserId();
      final history = await chatRepo.getMessages(widget.otherUserId);
      if (!mounted) return;
      setState(() {
        _messages.addAll(history);
        _loading = false;
      });
      await chatRepo.markAsRead(widget.otherUserId);
      ref.invalidate(conversationsProvider);
      _connect(await authRepo.getToken());
    } catch (e) {
      if (mounted) setState(() { _error = apiErrorMessage(e); _loading = false; });
    }
  }

  void _connect(String? token) {
    if (token == null) return;
    _stomp = StompClient(config: StompConfig(
      url: ApiConfig.wsUrl,
      stompConnectHeaders: {'Authorization': 'Bearer $token'},
      reconnectDelay: const Duration(seconds: 5),
      onConnect: (_) => _stomp?.subscribe(
        destination: '/user/queue/messages',
        callback: (frame) {
          if (frame.body == null) return;
          _onIncoming(ChatMessage.fromJson(jsonDecode(frame.body!)));
        },
      ),
    ));
    _stomp!.activate();
  }

  bool _belongsToThisChat(ChatMessage m) =>
      (m.senderId == widget.otherUserId && m.receiverId == _myId) ||
      (m.senderId == _myId && m.receiverId == widget.otherUserId);

  void _onIncoming(ChatMessage m) {
    if (!mounted || !_belongsToThisChat(m)) return;
    _addMessage(m);
    if (m.senderId == widget.otherUserId) {
      ref.read(chatRepositoryProvider).markAsRead(widget.otherUserId);
    }
  }

  void _addMessage(ChatMessage m) {
    if (_messages.any((x) => x.id == m.id)) return;
    setState(() => _messages.insert(0, m));
  }

  Future<void> _send() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    _msgCtrl.clear();
    try {
      final sent = await ref.read(chatRepositoryProvider).sendMessage(widget.otherUserId, text);
      if (mounted) _addMessage(sent);
      ref.invalidate(conversationsProvider);
    } catch (e) {
      if (!mounted) return;
      _msgCtrl.text = text;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(apiErrorMessage(e)), backgroundColor: AppTheme.error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final other = ref.watch(userProfileProvider(widget.otherUserId));
    final title = other.maybeWhen(
      data: (u) => u.displayName ?? u.username, orElse: () => 'Chat');

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Column(children: [
        Expanded(child: _buildMessages()),
        Container(
          padding: const EdgeInsets.all(12), color: AppTheme.surface,
          child: SafeArea(top: false, child: Row(children: [
            Expanded(child: TextField(controller: _msgCtrl,
              decoration: const InputDecoration(hintText: 'Escribe un mensaje...'),
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send())),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.send, color: AppTheme.primary),
              onPressed: _send,
            ),
          ])),
        ),
      ]),
    );
  }

  Widget _buildMessages() {
    if (_loading) return const LoadingWidget();
    if (_error != null) return Center(child: Text(_error!));
    if (_messages.isEmpty) {
      return const Center(child: Text('Sin mensajes. ¡Saluda!',
        style: TextStyle(color: AppTheme.textSecondary)));
    }
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.all(16), itemCount: _messages.length,
      itemBuilder: (context, i) {
        final m = _messages[i];
        final isMe = m.senderId == _myId;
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
  }
}
