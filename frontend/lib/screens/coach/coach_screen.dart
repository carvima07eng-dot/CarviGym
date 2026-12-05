import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../config/theme.dart';
import '../../models/coach.dart';
import '../../providers/coach_provider.dart';
import '../../providers/routine_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/coach_repository.dart';
import '../../widgets/ui/ui.dart';

const _suggestions = [
  '¿Qué entreno hoy?',
  '¿Cómo subo mi press banca?',
  'Analiza mi última semana',
  '¿Qué como antes de entrenar?',
  'Tengo agujetas, ¿entreno?',
];

class CoachScreen extends ConsumerStatefulWidget {
  const CoachScreen({super.key});

  @override
  ConsumerState<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends ConsumerState<CoachScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() { _input.dispose(); _scroll.dispose(); super.dispose(); }

  void _send([String? text, bool haptic = true]) {
    final question = (text ?? _input.text).trim();
    if (question.isEmpty) return;
    if (haptic) AppTheme.tap();
    _input.clear();
    ref.read(coachChatProvider.notifier).send(question);
    _scrollToEnd();
  }

  void _scrollToEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    } else {
      _scroll.animateTo(_scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    }
  });

  void _newConversation() {
    AppTheme.tap();
    _input.clear();
    ref.read(coachChatProvider.notifier).newConversation();
  }

  Future<void> _showHistory() async {
    final picked = await showModalBottomSheet<int>(
      context: context, isScrollControlled: true, useRootNavigator: true,
      builder: (_) => const _HistorySheet(),
    );
    if (!mounted) return;
    if (picked != null) ref.read(coachChatProvider.notifier).load(picked);
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(coachStatusProvider);
    final chat = ref.watch(coachChatProvider);
    final thinking = chat.valueOrNull?.thinking ?? false;
    ref.listen(coachChatProvider, (prev, next) {
      final s = next.valueOrNull;
      if (s?.error != null && s?.error != prev?.valueOrNull?.error) {
        ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(s!.error!));
      }
      if ((s?.messages.length ?? 0) != (prev?.valueOrNull?.messages.length ?? 0)) _scrollToEnd();
    });
    final configured = status.valueOrNull?.configured ?? false;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          const CoachAvatar(size: 36),
          const SizedBox(width: 10),
          Flexible(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
              'Coach IA',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(configured ? 'Conoce tus entrenos y tu recuperación' : 'Sin configurar',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
          ])),
        ]),
        actions: [
          if (configured) IconButton(
            tooltip: 'Crear rutina con IA',
            icon: const Icon(Icons.auto_awesome_rounded),
            onPressed: () => showCoachRoutineSheet(context)),
          if (configured) IconButton(
            tooltip: 'Conversaciones guardadas',
            icon: const Icon(Icons.history_rounded),
            onPressed: thinking ? null : _showHistory),
          if (configured) IconButton(
            tooltip: 'Nueva conversación',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: thinking ? null : _newConversation),
        ],
      ),
      body: status.when(
        loading: () => const ResponsiveContainer(
          maxWidth: 860,
          child: _CoachChatSkeleton(),
        ),
        error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(coachStatusProvider)),
        data: (s) => !s.configured
          ? ResponsiveContainer(
              maxWidth: 860,
              child: _NotConfigured(onRetry: () => ref.invalidate(coachStatusProvider)),
            )
          : Column(children: [
              Expanded(
                child: ResponsiveContainer(
                  maxWidth: 860,
                  child: chat.when(
                    loading: () => const _CoachChatSkeleton(),
                    error: (e, _) => ErrorState(apiErrorMessage(e),
                      onRetry: () => ref.read(coachChatProvider.notifier).load()),
                    data: (c) => c.messages.isEmpty && !c.thinking
                      ? _Welcome(onPick: _send)
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                          itemCount: c.messages.length + (c.thinking ? 1 : 0),
                          itemBuilder: (_, i) => i == c.messages.length
                            ? const _TypingBubble()
                            : _Bubble(message: c.messages[i], onRetry: _send),
                        ),
                  ),
                ),
              ),
              _InputBar(
                controller: _input,
                busy: chat.valueOrNull?.thinking ?? false,
                onSend: (text, {bool haptic = true}) => _send(text, haptic),
              ),
            ]),
      ),
    );
  }
}

class CoachAvatar extends StatelessWidget {
  final double size;
  const CoachAvatar({super.key, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: brand.brandGradient,
        boxShadow: [
          BoxShadow(
            color: brand.primary.withValues(alpha: 0.4),
            blurRadius: size * 0.4,
          ),
        ],
      ),
      child: Icon(
        Icons.auto_awesome_rounded,
        size: size * 0.5,
        color: brand.onBrandGradient,
      ),
    );
  }
}

class _CoachChatSkeleton extends StatelessWidget {
  const _CoachChatSkeleton();

  @override
  Widget build(BuildContext context) {
    const bubbles = [
      (false, 220.0, 56.0),
      (true, 175.0, 42.0),
      (false, 260.0, 74.0),
      (true, 195.0, 44.0),
    ];

    return Semantics(
      label: 'Cargando conversación con Coach IA',
      child: ExcludeSemantics(
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          children: [
            for (final (mine, width, height) in bubbles)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(
                  mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (!mine) ...[
                      const ShimmerBox.circle(size: 28),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: ShimmerBox(
                        width: width,
                        height: height,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(18),
                          topRight: const Radius.circular(18),
                          bottomLeft: Radius.circular(mine ? 18 : 4),
                          bottomRight: Radius.circular(mine ? 4 : 18),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  final ValueChanged<String> onPick;
  const _Welcome({required this.onPick});

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    const avatar = Center(child: CoachAvatar(size: 96));

    return ListView(padding: const EdgeInsets.fromLTRB(24, 40, 24, 24), children: [
      if (disableAnimations)
        avatar
      else
        avatar
            .animate(onPlay: (c) => c.repeat(reverse: true))
            .scale(
              begin: const Offset(0.94, 0.94),
              end: const Offset(1.04, 1.04),
              duration: 1800.ms,
              curve: Curves.easeInOut,
            ),
      const SizedBox(height: 22),
      Text('Tu entrenador personal', textAlign: TextAlign.center, style: AppTheme.display(34)),
      const SizedBox(height: 8),
      const Text(
        'Conoce tus récords, tus rangos y cómo de recuperado está cada músculo. Pregúntale lo que quieras.',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppTheme.textSecondary, height: 1.4),
      ),
      const SizedBox(height: 26),
      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
        for (final (i, s) in _suggestions.indexed)
          if (disableAnimations)
            ActionChip(label: Text(s), onPressed: () => onPick(s))
          else
            ActionChip(label: Text(s), onPressed: () => onPick(s))
                .animate()
                .fadeIn(delay: (200 + 80 * i).ms)
                .slideY(begin: 0.3),
      ]),
      const SizedBox(height: 18),
      Center(
        child: TextButton.icon(
          onPressed: () => showCoachRoutineSheet(context),
          icon: const Icon(Icons.auto_awesome_rounded),
          label: const Text('Crear una rutina con IA'),
        ),
      ),
    ]);
  }
}

/// The saved chats; tapping one returns its id, and each can be deleted.
class _HistorySheet extends ConsumerStatefulWidget {
  const _HistorySheet();

  @override
  ConsumerState<_HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends ConsumerState<_HistorySheet> {
  String? _deleteError;
  int? _deletingId;

  Future<void> _delete(CoachConversation c) async {
    if (_deletingId != null) return;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Borrar conversación'),
      content: Text('Se borrará "${c.title}" y sus mensajes.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.error,
            foregroundColor: pickOnColor(AppTheme.error),
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Borrar'),
        ),
      ],
    ));
    if (ok != true || !mounted) return;
    setState(() {
      _deletingId = c.id;
      _deleteError = null;
    });
    final deleted = await ref.read(coachChatProvider.notifier).deleteConversation(c.id);
    if (!mounted) return;
    if (deleted) {
      setState(() => _deletingId = null);
      ref.invalidate(coachConversationsProvider);
    } else {
      setState(() {
        _deletingId = null;
        _deleteError = 'No se pudo borrar la conversación. Inténtalo de nuevo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final conversations = ref.watch(coachConversationsProvider);
    final current = ref.watch(coachChatProvider).valueOrNull?.conversationId;
    return SafeArea(child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Text('Conversaciones', style: AppTheme.display(30))),
        if (_deleteError != null)
          Container(
            margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.error.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.error.withValues(alpha: 0.5)),
            ),
            child: Row(children: [
              const Icon(Icons.error_outline_rounded, color: AppTheme.error, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _deleteError!,
                  style: const TextStyle(color: AppTheme.error, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'Cerrar aviso',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.close_rounded, color: AppTheme.error, size: 16),
                onPressed: () => setState(() => _deleteError = null),
              ),
            ]),
          ),
        Flexible(child: conversations.when(
          loading: () => const ListCardsSkeleton(
            count: 4,
            height: 68,
            padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
          ),
          error: (e, _) => ErrorState(apiErrorMessage(e), onRetry: () => ref.invalidate(coachConversationsProvider)),
          data: (list) => list.isEmpty
            ? const Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 32),
                child: Text('Aún no tienes conversaciones guardadas. Pregunta algo al coach y aparecerá aquí.',
                  style: TextStyle(color: AppTheme.textSecondary, height: 1.4)))
            : ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 12),
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final c = list[i];
                  return ListTile(
                    selected: c.id == current,
                    leading: const Icon(Icons.chat_bubble_outline_rounded),
                    title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: c.updatedAt == null ? null
                      : Text(timeago.format(c.updatedAt!, locale: 'es'),
                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                    trailing: IconButton(
                      tooltip: 'Borrar',
                      icon: _deletingId == c.id
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.delete_outline_rounded),
                      onPressed: _deletingId != null ? null : () => _delete(c)),
                    onTap: () => Navigator.pop(context, c.id),
                  );
                },
              ),
        )),
      ]),
    ));
  }
}

class _NotConfigured extends ConsumerStatefulWidget {
  final VoidCallback onRetry;
  const _NotConfigured({required this.onRetry});

  @override
  ConsumerState<_NotConfigured> createState() => _NotConfiguredState();
}

class _NotConfiguredState extends ConsumerState<_NotConfigured> {
  final _key = TextEditingController();
  bool _saving = false;

  /// Desktop clients running on the same PC as the server can store the key directly.
  bool get _onServerPc => !kIsWeb && (defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux || defaultTargetPlatform == TargetPlatform.macOS);

  @override
  void dispose() { _key.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_key.text.trim().isEmpty) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(coachRepositoryProvider).saveKey(_key.text.trim());
      if (!mounted) return;
      AppTheme.celebrate();
      messenger.showSnackBar(const SnackBar(content: Text('¡Coach IA activado!')));
      ref.invalidate(coachStatusProvider);
    } catch (e) {
      messenger.showSnackBar(errorSnackBar(apiErrorMessage(e)));
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return ListView(padding: const EdgeInsets.all(24), children: [
      const Center(child: CoachAvatar(size: 84)),
      const SizedBox(height: 20),
      Text('Activa tu Coach IA', textAlign: TextAlign.center, style: AppTheme.display(32)),
      const SizedBox(height: 8),
      const Text('Funciona con una API key gratuita de Groq: sin tarjeta y sin pagar nada. Solo hay que hacerlo una vez.',
        textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary, height: 1.4)),
      const SizedBox(height: 20),
      AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _step(brand, 1, 'Entra en console.groq.com/keys e inicia sesión (por ejemplo con tu cuenta de Google).'),
        _step(brand, 2, 'Pulsa "Create API Key" y copia la clave (empieza por gsk_).'),
        if (_onServerPc)
          _step(brand, 3, 'Pégala aquí debajo y pulsa "Activar coach".')
        else ...[
          _step(brand, 3, 'Abre CarviGym en el PC donde está el servidor, entra en Coach IA y pégala allí.'),
          _step(brand, 4, 'Vuelve aquí y pulsa "Comprobar".'),
        ],
      ])),
      const SizedBox(height: 16),
      if (_onServerPc) ...[
        TextField(
          controller: _key, obscureText: true, enabled: !_saving,
          decoration: const InputDecoration(hintText: 'gsk_...', prefixIcon: Icon(Icons.key_rounded)),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 12),
        GradientButton(label: 'Activar coach', icon: Icons.auto_awesome_rounded, loading: _saving,
          onPressed: _saving ? null : _save),
      ] else
        GradientButton(label: 'Comprobar', icon: Icons.refresh_rounded, onPressed: widget.onRetry),
    ]);
  }

  Widget _step(BrandTheme brand, int n, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(width: 24, height: 24, alignment: Alignment.center,
        decoration: BoxDecoration(gradient: brand.brandGradient, shape: BoxShape.circle),
        child: Text(
          '$n',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 12,
            color: brand.onBrandGradient,
          ),
        )),
      const SizedBox(width: 12),
      Expanded(child: Padding(padding: const EdgeInsets.only(top: 2),
        child: Text(text, style: const TextStyle(height: 1.35)))),
    ]),
  );
}

class _Bubble extends StatelessWidget {
  final CoachMessage message;
  final ValueChanged<String> onRetry;
  const _Bubble({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final mine = message.fromUser;
    final maxBubbleWidth = math.min(MediaQuery.of(context).size.width * 0.82, 620.0);
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxBubbleWidth),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        gradient: mine ? brand.brandGradient : null,
        color: mine ? null : AppTheme.card,
        border: mine ? null : Border.all(color: AppTheme.border),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18), topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(mine ? 18 : 4), bottomRight: Radius.circular(mine ? 4 : 18)),
      ),
      child: mine
        ? Text(message.content, style: TextStyle(height: 1.35, color: brand.onBrandGradient))
        : RichMessage(message.content),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (!mine) ...[const CoachAvatar(size: 28), const SizedBox(width: 8)],
            Flexible(child: bubble),
          ]),
        if (message.failed) TextButton.icon(
          onPressed: () => onRetry(message.content),
          icon: const Icon(Icons.refresh_rounded, size: 16, color: AppTheme.error),
          label: const Text('No se envió · reintentar', style: TextStyle(color: AppTheme.error, fontSize: 12))),
      ]),
    );
  }
}

/// Renders the small Markdown subset the coach uses: **bold**, "- " bullets and "1." lists.
class RichMessage extends StatelessWidget {
  final String text;
  const RichMessage(this.text, {super.key});

  static final _bullet = RegExp(r'^\s*[-*•]\s+');
  static final _numbered = RegExp(r'^\s*(\d+)[.)]\s+');
  static final _bold = RegExp(r'\*\*(.+?)\*\*|__(.+?)__');

  List<TextSpan> _inline(String line) {
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final m in _bold.allMatches(line)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: line.substring(cursor, m.start)));
      }
      final boldText = m.group(1) ?? m.group(2) ?? '';
      if (boldText.isNotEmpty) {
        spans.add(TextSpan(
          text: boldText,
          style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white),
        ));
      }
      cursor = m.end;
    }
    if (cursor < line.length) {
      spans.add(TextSpan(text: line.substring(cursor)));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    const base = TextStyle(height: 1.4, color: AppTheme.textPrimary, fontSize: 14.5);
    final children = <Widget>[];
    for (final raw in text.split('\n')) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        if (children.isNotEmpty) children.add(const SizedBox(height: 6));
        continue;
      }
      final bullet = _bullet.firstMatch(line);
      final numbered = _numbered.firstMatch(line);
      if (bullet != null || numbered != null) {
        final marker = numbered != null ? '${numbered.group(1)}.' : '•';
        final body = line.substring((bullet ?? numbered)!.end).replaceFirst(RegExp(r'^#+\s*'), '');
        children.add(Padding(padding: const EdgeInsets.only(top: 3), child: Row(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 24),
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Text(marker, style: base.copyWith(color: brand.secondary, fontWeight: FontWeight.w800)),
              ),
            ),
            Expanded(child: Text.rich(TextSpan(style: base, children: _inline(body)))),
          ])));
      } else {
        final heading = line.startsWith('#');
        final body = line.replaceFirst(RegExp(r'^#+\s*'), '');
        children.add(Text.rich(TextSpan(style: heading ? base.copyWith(fontWeight: FontWeight.w800) : base,
          children: _inline(body))));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children);
  }
}

class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        const CoachAvatar(size: 28),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(color: AppTheme.card, borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.border)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < 3; i++)
              if (disableAnimations)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(color: brand.secondary, shape: BoxShape.circle),
                )
              else
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(color: brand.secondary, shape: BoxShape.circle),
                )
                    .animate(onPlay: (c) => c.repeat())
                    .moveY(begin: 0, end: -6, delay: (150 * i).ms, duration: 350.ms, curve: Curves.easeOut)
                    .then()
                    .moveY(begin: -6, end: 0, duration: 350.ms, curve: Curves.easeIn),
          ]),
        ),
      ]),
    );
  }
}

class _InputBar extends StatelessWidget {
  final TextEditingController controller;
  final bool busy;
  final void Function(String? text, {bool haptic}) onSend;
  const _InputBar({required this.controller, required this.busy, required this.onSend});

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: const BoxDecoration(
          color: AppTheme.surface,
          border: Border(top: BorderSide(color: AppTheme.border)),
        ),
        child: ResponsiveContainer(
          maxWidth: 860,
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 4,
                maxLength: 1000,
                textInputAction: TextInputAction.send,
                onSubmitted: busy ? null : (_) => onSend(null, haptic: true),
                decoration: const InputDecoration(
                  hintText: 'Pregunta a tu coach...',
                  counterText: '',
                  contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Pressable(
              haptic: false,
              tooltip: 'Enviar',
              semanticLabel: 'Enviar mensaje',
              borderRadius: BorderRadius.circular(24),
              onTap: busy ? null : () => onSend(null, haptic: true),
              child: AnimatedContainer(
                duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 200),
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: busy ? null : brand.brandGradient,
                  color: busy ? AppTheme.cardHigh : null,
                ),
                child: busy
                    ? Padding(
                        padding: const EdgeInsets.all(14),
                        child: CircularProgressIndicator(
                          value: disableAnimations ? 0.72 : null,
                          strokeWidth: 2,
                          color: brand.primary,
                        ),
                      )
                    : Icon(Icons.arrow_upward_rounded, color: brand.onBrandGradient),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Routine generator

Future<void> showCoachRoutineSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context, isScrollControlled: true, useRootNavigator: true,
  builder: (_) => const _RoutineSheet(),
);

class _RoutineSheet extends ConsumerStatefulWidget {
  const _RoutineSheet();

  @override
  ConsumerState<_RoutineSheet> createState() => _RoutineSheetState();
}

class _RoutineSheetState extends ConsumerState<_RoutineSheet> {
  final _goal = TextEditingController();
  bool _loading = false;
  String? _error;

  static const _ideas = ['Pierna completa en 45 min', 'Torso para ganar fuerza', 'Full body para principiante',
    'Brazos y hombros', 'Espalda ancha'];

  @override
  void dispose() { _goal.dispose(); super.dispose(); }

  Future<void> _generate() async {
    final goal = _goal.text.trim();
    if (goal.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.maybeOf(context);
    final navigator = Navigator.of(context);
    try {
      final routine = await ref.read(coachRepositoryProvider).generateRoutine(goal);
      if (mounted) {
        ref.invalidate(myRoutinesProvider);
        AppTheme.celebrate();
        navigator.pop();
        router?.push('/routines/${routine.id}');
      }
      messenger.showSnackBar(SnackBar(content: Text('Rutina "${routine.name}" creada por tu coach')));
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = apiErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_loading,
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const CoachAvatar(size: 40),
          const SizedBox(width: 12),
          Expanded(child: Text('Rutina a medida', style: AppTheme.display(30))),
        ]),
        const SizedBox(height: 8),
        const Text('Dile qué quieres y la diseñará con tus récords, tu experiencia y tu recuperación de hoy.',
          style: TextStyle(color: AppTheme.textSecondary, height: 1.35)),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.error.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.error.withValues(alpha: 0.5)),
            ),
            child: Row(children: [
              const Icon(Icons.error_outline_rounded, color: AppTheme.error, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _error!,
                  style: const TextStyle(color: AppTheme.error, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'Cerrar aviso',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.close_rounded, color: AppTheme.error, size: 16),
                onPressed: () => setState(() => _error = null),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: _goal, enabled: !_loading, maxLength: 300, minLines: 1, maxLines: 3,
          decoration: const InputDecoration(hintText: 'Ej.: pierna en 45 minutos, sin sentadilla'),
          onSubmitted: (_) => _generate(),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final idea in _ideas)
            ActionChip(label: Text(idea), onPressed: _loading ? null : () => setState(() => _goal.text = idea)),
        ]),
        const SizedBox(height: 18),
        GradientButton(
          label: _loading ? 'Diseñando tu rutina...' : 'Crear rutina',
          icon: Icons.auto_awesome_rounded,
          loading: _loading,
          onPressed: _loading ? null : _generate),
        ]),
      ),
    ),
  );
}
