import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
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
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/social/post_card.dart'
    show confirmAndBlockUser, showReportContentSheet;
import '../../widgets/ui/ui.dart';

class ChatScreen extends ConsumerStatefulWidget {
  final int otherUserId;
  const ChatScreen({super.key, required this.otherUserId});
  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  static const int _pageSize = 50;

  final _msgCtrl = TextEditingController();
  // Newest first, matching the API order and the reversed ListView.
  final List<ChatMessage> _messages = [];
  VoidCallback? _unsubChat;
  StreamSubscription<void>? _reconnectSub;
  int? _myId;
  int _chatEpoch = 0;
  int _page = 0;
  bool _hasMore = false;
  bool _loadingMore = false;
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
      // Bump epoch & clear draft so in-flight responses or drafts from the previous
      // conversation can NEVER leak into the newly opened chat.
      _chatEpoch++;
      _msgCtrl.clear();
      _messages.clear();
      _page = 0;
      _hasMore = false;
      _loadingMore = false;
      _sending = false;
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
    _chatEpoch++;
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

  Future<void> _safeMarkAsRead(int peerId, int epoch) async {
    try {
      await ref.read(chatRepositoryProvider).markAsRead(peerId);
      if (!mounted || epoch != _chatEpoch) return;
      ref.invalidate(conversationsProvider);
    } catch (_) {
      // Never break already-loaded messages if read-receipt acknowledgement fails.
    }
  }

  Future<void> _init() async {
    final epoch = ++_chatEpoch;
    final peerId = widget.otherUserId;
    setState(() {
      _loading = true;
      _error = null;
      _page = 0;
      _hasMore = false;
    });
    final authRepo = ref.read(authRepositoryProvider);
    final chatRepo = ref.read(chatRepositoryProvider);
    try {
      _myId = ref.read(currentUserIdProvider) ?? await authRepo.getUserId();
      if (!mounted || epoch != _chatEpoch) return;
      final history = await chatRepo.getMessages(peerId, page: 0, size: _pageSize);
      if (!mounted || epoch != _chatEpoch) return;
      setState(() {
        // Merge instead of clearing so real-time STOMP frames received while
        // initial history was in flight are never wiped out.
        _mergeMessages(history);
        _page = 0;
        _hasMore = history.length >= _pageSize;
        _loading = false;
      });
      await _safeMarkAsRead(peerId, epoch);
    } catch (e) {
      if (mounted && epoch == _chatEpoch) {
        setState(() {
          _error = apiErrorMessage(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadOlderMessages() async {
    if (_loadingMore || !_hasMore || _loading) return;
    final epoch = _chatEpoch;
    final peerId = widget.otherUserId;
    final nextPage = _page + 1;
    setState(() => _loadingMore = true);
    try {
      final older = await ref
          .read(chatRepositoryProvider)
          .getMessages(peerId, page: nextPage, size: _pageSize);
      if (!mounted || epoch != _chatEpoch) return;
      setState(() {
        final beforeCount = _messages.length;
        _mergeMessages(older);
        _page = nextPage;
        _hasMore =
            older.length >= _pageSize && (_messages.length - beforeCount) > 0;
        _loadingMore = false;
      });
    } catch (e) {
      if (mounted && epoch == _chatEpoch) {
        setState(() => _loadingMore = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(errorSnackBar(apiErrorMessage(e)));
      }
    }
  }

  Future<void> _syncMissedMessages() async {
    final epoch = _chatEpoch;
    final peerId = widget.otherUserId;
    try {
      final authRepo = ref.read(authRepositoryProvider);
      final chatRepo = ref.read(chatRepositoryProvider);
      _myId ??= ref.read(currentUserIdProvider) ?? await authRepo.getUserId();
      if (!mounted || epoch != _chatEpoch) return;
      final latest = await chatRepo.getMessages(peerId, page: 0, size: _pageSize);
      if (!mounted || epoch != _chatEpoch) return;
      final existingIds = _messages.map((m) => m.id).toSet();
      final hasMissing = latest.any((m) => !existingIds.contains(m.id));
      if (hasMissing || _error != null || _loading) {
        setState(() {
          _mergeMessages(latest);
          _error = null;
          _loading = false;
        });
      }
      await _safeMarkAsRead(peerId, epoch);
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
      unawaited(_safeMarkAsRead(widget.otherUserId, _chatEpoch));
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
    final epoch = _chatEpoch;
    final peerId = widget.otherUserId;
    _msgCtrl.clear();
    setState(() => _sending = true);
    try {
      final sent = await ref.read(chatRepositoryProvider).sendMessage(peerId, text);
      if (!mounted || epoch != _chatEpoch) return;
      _addMessage(sent);
      ref.invalidate(conversationsProvider);
    } catch (e) {
      if (!mounted || epoch != _chatEpoch) return;
      if (_msgCtrl.text.isEmpty) _msgCtrl.text = text;
      ScaffoldMessenger.of(context).showSnackBar(
        errorSnackBar(apiErrorMessage(e)),
      );
    } finally {
      if (mounted && epoch == _chatEpoch) setState(() => _sending = false);
    }
  }

  static String _formatMessageTime(String raw) {
    final dt = DateTime.tryParse(raw);
    if (dt == null) return '';
    final now = DateTime.now();
    final sameDay = dt.year == now.year && dt.month == now.month && dt.day == now.day;
    return sameDay
        ? DateFormat('HH:mm').format(dt)
        : DateFormat('dd/MM HH:mm').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final other = ref.watch(userProfileProvider(widget.otherUserId));
    final peer = other.valueOrNull;
    final title = peer?.name ?? 'Chat';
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
        titleSpacing: 0,
        title: Row(
          children: [
            if (peer != null) ...[
              AvatarWidget(
                imageUrl: peer.profileImageUrl,
                name: peer.name,
                radius: 17,
                isOnline: peer.isOnline,
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (peer != null && peer.isOnline)
                    const Text(
                      'En línea',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.success,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            key: const Key('chat_safety_menu_btn'),
            tooltip: 'Opciones de seguridad',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (action) async {
              if (action == 'report') {
                await showReportContentSheet(
                  context: context,
                  ref: ref,
                  targetType: 'USER',
                  targetId: widget.otherUserId,
                  targetLabel: 'usuario',
                );
              } else if (action == 'block') {
                final blocked = await confirmAndBlockUser(
                  context: context,
                  ref: ref,
                  userId: widget.otherUserId,
                  displayName: title,
                );
                if (blocked && mounted && context.mounted) {
                  if (Navigator.canPop(context)) {
                    Navigator.of(context).pop();
                  } else {
                    context.go('/conversations');
                  }
                }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'report',
                child: Row(
                  children: [
                    Icon(Icons.flag_outlined, size: 18, color: AppTheme.warning),
                    SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Reportar usuario',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'block',
                child: Row(
                  children: [
                    Icon(Icons.block_rounded, size: 18, color: AppTheme.error),
                    SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Bloquear usuario',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppTheme.error),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _buildMessages(brand)),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: AppTheme.surface,
              border: Border(top: BorderSide(color: AppTheme.border)),
            ),
            child: SafeArea(
              top: false,
              child: ResponsiveContainer(
                maxWidth: 820,
                child: Row(
                  children: [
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
                          ? AppSpinner(size: 20, strokeWidth: 2, color: brand.primary)
                          : Icon(Icons.send_rounded, color: brand.primary),
                      tooltip: 'Enviar mensaje',
                      onPressed: _sending ? null : _send,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessages(BrandTheme brand) {
    if (_loading) {
      return const ResponsiveContainer(
        maxWidth: 820,
        child: _ChatMessagesSkeleton(),
      );
    }
    if (_error != null) {
      return ResponsiveContainer(
        maxWidth: 820,
        child: ErrorState(_error!, onRetry: _init),
      );
    }
    if (_messages.isEmpty) {
      return const ResponsiveContainer(
        maxWidth: 820,
        child: EmptyState(
          icon: Icons.chat_bubble_outline_rounded,
          title: 'Sin mensajes',
          message: '¡Envía el primer saludo!',
        ),
      );
    }
    final maxBubbleWidth = math.min(MediaQuery.sizeOf(context).width * 0.78, 560.0);
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.all(16),
      itemCount: _messages.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= _messages.length) {
          return ResponsiveContainer(
            maxWidth: 820,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Center(
                child: _loadingMore
                    ? AppSpinner(size: 20, strokeWidth: 2, color: brand.primary)
                    : OutlinedButton.icon(
                        key: const Key('chat_load_older_btn'),
                        onPressed: _loadOlderMessages,
                        icon: const Icon(Icons.history_rounded, size: 17),
                        label: const Text('Cargar mensajes anteriores'),
                      ),
              ),
            ),
          );
        }

        final m = _messages[i];
        final isMe = m.senderId == _myId;
        final timeStr = _formatMessageTime(m.createdAt);
        final fg = isMe ? brand.onPrimary : AppTheme.textPrimary;

        return ResponsiveContainer(
          maxWidth: 820,
          child: Align(
            alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
            child: GestureDetector(
              onLongPress: isMe
                  ? null
                  : () => showReportContentSheet(
                        context: context,
                        ref: ref,
                        targetType: 'CHAT_MESSAGE',
                        targetId: m.id,
                        targetLabel: 'mensaje',
                      ),
              child: Container(
                key: ValueKey('chat-msg-${m.id}'),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                decoration: BoxDecoration(
                  color: isMe ? brand.primary : AppTheme.cardHigh,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(isMe ? 16 : 4),
                    bottomRight: Radius.circular(isMe ? 4 : 16),
                  ),
                ),
                child: Column(
                  crossAxisAlignment:
                      isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(m.content, style: TextStyle(color: fg, height: 1.35)),
                    if (timeStr.isNotEmpty || isMe) ...[
                      const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (timeStr.isNotEmpty)
                            Text(
                              timeStr,
                              style: TextStyle(
                                fontSize: 10,
                                color: fg.withValues(alpha: 0.72),
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          if (isMe) ...[
                            const SizedBox(width: 4),
                            Icon(
                              m.isRead ? Icons.done_all_rounded : Icons.done_rounded,
                              size: 13,
                              color: m.isRead
                                  ? (contrastRatio(AppTheme.accent, brand.primary) >= 3.0
                                      ? AppTheme.accent
                                      : fg)
                                  : fg.withValues(alpha: 0.72),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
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
