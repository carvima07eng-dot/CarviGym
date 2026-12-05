import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';
import '../../config/theme.dart';
import '../../models/chat.dart';
import '../../providers/auth_provider.dart';
import '../../providers/chat_provider.dart';
import '../../providers/user_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/auth_repository.dart';
import '../../repositories/chat_repository.dart';
import '../../services/websocket_service.dart';
import '../../widgets/ui/ui.dart';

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
  VoidCallback? _unsubChat;
  StreamSubscription<void>? _reconnectSub;
  int? _myId;
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _myId = ref.read(currentUserIdProvider);
    _subscribeRealtime();
    _init();
  }

  @override
  void didUpdateWidget(covariant ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.otherUserId != widget.otherUserId) {
      _messages.clear();
      _init();
    }
  }

  void _subscribeRealtime() {
    final ws = ref.read(webSocketServiceProvider);
    _unsubChat = ws.subscribe('/user/queue/messages', _onStompFrame);
    _reconnectSub = ws.onReconnect.listen((_) {
      if (mounted) {
        unawaited(_syncMissedMessages());
      }
    });
  }

  void _onStompFrame(StompFrame frame) {
    if (!mounted || frame.body == null) return;
    try {
      final decoded = jsonDecode(frame.body!);
      if (decoded is Map) {
        _onIncoming(ChatMessage.fromJson(Map<String, dynamic>.from(decoded)));
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _reconnectSub?.cancel();
    _reconnectSub = null;
    _unsubChat?.call();
    _unsubChat = null;
    _msgCtrl.dispose();
    super.dispose();
  }

  void _mergeMessages(List<ChatMessage> fetched) {
    final byId = <int, ChatMessage>{
      for (final m in _messages) m.id: m,
      for (final m in fetched) m.id: m,
    };
    final merged = byId.values.toList()..sort((a, b) => b.id.compareTo(a.id));
    _messages
      ..clear()
      ..addAll(merged);
  }

  Future<void> _init() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final authRepo = ref.read(authRepositoryProvider);
    final chatRepo = ref.read(chatRepositoryProvider);
    try {
      _myId = ref.read(currentUserIdProvider) ?? await authRepo.getUserId();
      final history = await chatRepo.getMessages(widget.otherUserId);
      if (!mounted) return;
      setState(() {
        // Merge instead of clearing so real-time STOMP frames received while
        // initial history was in flight are never wiped out.
        _mergeMessages(history);
        _loading = false;
      });
      await chatRepo.markAsRead(widget.otherUserId);
      if (!mounted) return;
      ref.invalidate(conversationsProvider);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = apiErrorMessage(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _syncMissedMessages() async {
    try {
      final authRepo = ref.read(authRepositoryProvider);
      final chatRepo = ref.read(chatRepositoryProvider);
      _myId ??= ref.read(currentUserIdProvider) ?? await authRepo.getUserId();
      final latest = await chatRepo.getMessages(widget.otherUserId);
      if (!mounted) return;
      final existingIds = _messages.map((m) => m.id).toSet();
      final hasMissing = latest.any((m) => !existingIds.contains(m.id));
      if (hasMissing || _error != null || _loading) {
        setState(() {
          _mergeMessages(latest);
          _error = null;
          _loading = false;
        });
      }
      await chatRepo.markAsRead(widget.otherUserId);
      if (mounted) {
        ref.invalidate(conversationsProvider);
      }
    } catch (_) {}
  }

  bool _belongsToThisChat(ChatMessage m) {
    final myId = _myId ?? ref.read(currentUserIdProvider);
    if (myId == null) return false;
    return (m.senderId == widget.otherUserId && m.receiverId == myId) ||
        (m.senderId == myId && m.receiverId == widget.otherUserId);
  }

  void _onIncoming(ChatMessage m) {
    if (!mounted) return;
    _myId ??= ref.read(currentUserIdProvider);
    if (!_belongsToThisChat(m)) {
      // Keep unread counts & conversation previews live when another user messages us.
      ref.invalidate(conversationsProvider);
      return;
    }
    _addMessage(m);
    if (m.senderId == widget.otherUserId) {
      ref.read(chatRepositoryProvider).markAsRead(widget.otherUserId).then(
        (_) {
          if (mounted) ref.invalidate(conversationsProvider);
        },
        onError: (_) {
          if (mounted) ref.invalidate(conversationsProvider);
        },
      );
    } else {
      ref.invalidate(conversationsProvider);
    }
  }

  void _addMessage(ChatMessage m) {
    if (!mounted || _messages.any((x) => x.id == m.id)) return;
    setState(() => _messages.insert(0, m));
  }

  Future<void> _send() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    _msgCtrl.clear();
    setState(() => _sending = true);
    try {
      final sent = await ref.read(chatRepositoryProvider).sendMessage(widget.otherUserId, text);
      if (!mounted) return;
      _addMessage(sent);
      ref.invalidate(conversationsProvider);
    } catch (e) {
      if (!mounted) return;
      if (_msgCtrl.text.isEmpty) _msgCtrl.text = text;
      ScaffoldMessenger.of(context).showSnackBar(
        errorSnackBar(apiErrorMessage(e)),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final other = ref.watch(userProfileProvider(widget.otherUserId));
    final title = other.maybeWhen(
      data: (u) => u.name,
      orElse: () => 'Chat',
    );
    final canPop = Navigator.canPop(context);

    return Scaffold(
      appBar: AppBar(
        leading: canPop
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: 'Volver',
                onPressed: () => context.go('/conversations'),
              ),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Column(children: [
        Expanded(
          child: ResponsiveContainer(
            maxWidth: 820,
            child: _buildMessages(brand),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(12),
          color: AppTheme.surface,
          child: SafeArea(
            top: false,
            child: ResponsiveContainer(
              maxWidth: 820,
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _msgCtrl,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                      hintText: 'Escribe un mensaje...',
                      counterText: '',
                    ),
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: _sending
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: brand.primary,
                          ),
                        )
                      : Icon(Icons.send_rounded, color: brand.primary),
                  tooltip: 'Enviar mensaje',
                  onPressed: _sending ? null : _send,
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _buildMessages(BrandTheme brand) {
    if (_loading) return const _ChatMessagesSkeleton();
    if (_error != null) return ErrorState(_error!, onRetry: _init);
    if (_messages.isEmpty) {
      return const EmptyState(
        icon: Icons.chat_bubble_outline_rounded,
        title: 'Sin mensajes',
        message: '¡Envía el primer saludo!',
      );
    }
    final maxBubbleWidth = math.min(MediaQuery.of(context).size.width * 0.78, 560.0);
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.all(16),
      itemCount: _messages.length,
      itemBuilder: (context, i) {
        final m = _messages[i];
        final isMe = m.senderId == _myId;
        return Align(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            constraints: BoxConstraints(maxWidth: maxBubbleWidth),
            decoration: BoxDecoration(
              color: isMe ? brand.primary : AppTheme.cardHigh,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              m.content,
              style: TextStyle(color: isMe ? brand.onPrimary : AppTheme.textPrimary),
            ),
          ),
        );
      },
    );
  }
}

class _ChatMessagesSkeleton extends StatelessWidget {
  const _ChatMessagesSkeleton();

  @override
  Widget build(BuildContext context) {
    final maxBubbleWidth = math.max(120.0, MediaQuery.sizeOf(context).width * 0.72);
    const bubbles = [
      (false, 210.0, 44.0),
      (true, 170.0, 40.0),
      (false, 250.0, 56.0),
      (true, 220.0, 44.0),
      (false, 160.0, 38.0),
      (true, 190.0, 46.0),
    ];

    return Semantics(
      label: 'Cargando mensajes',
      child: ExcludeSemantics(
        child: ListView(
          reverse: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            for (final (isMe, width, height) in bubbles)
              Align(
                alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ShimmerBox(
                    width: math.min(width, maxBubbleWidth),
                    height: height,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(16),
                      topRight: const Radius.circular(16),
                      bottomLeft: Radius.circular(isMe ? 16 : 4),
                      bottomRight: Radius.circular(isMe ? 4 : 16),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
