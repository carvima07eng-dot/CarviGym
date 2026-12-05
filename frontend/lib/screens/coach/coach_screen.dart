import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:timeago/timeago.dart' as timeago;
import '../../config/theme.dart';
import '../../features/form_coach/voice_coach.dart';
import '../../models/coach.dart';
import '../../providers/coach_provider.dart';
import '../../providers/program_provider.dart';
import '../../providers/routine_provider.dart';
import '../../providers/wellness_provider.dart';
import '../../repositories/api_client.dart';
import '../../repositories/coach_repository.dart';
import '../../repositories/wellness_repository.dart';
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
  final VoiceCoach _voiceCoach = VoiceCoach();
  SpeechToText? _speech;
  bool _listening = false;
  bool _dismissedCloudBanner = false;
  int? _speakingMessageKey;

  @override
  void dispose() {
    if (_listening) {
      try {
        unawaited(_speech?.stop());
      } catch (_) {}
    }
    unawaited(_voiceCoach.dispose());
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send([String? text, bool haptic = true]) {
    final question = (text ?? _input.text).trim();
    if (question.isEmpty) return;
    if (haptic) AppTheme.tap();
    if (_listening) {
      unawaited(_stopListening());
    }
    _input.clear();
    ref.read(coachChatProvider.notifier).send(question);
    _scrollToEnd();
  }

  void _stopGenerating() {
    AppTheme.tap();
    ref.read(coachChatProvider.notifier).stopGenerating();
  }

  void _scrollToEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        if (MediaQuery.disableAnimationsOf(context)) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        } else {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOut,
          );
        }
      });

  void _newConversation() {
    AppTheme.tap();
    _input.clear();
    ref.read(coachChatProvider.notifier).newConversation();
  }

  Future<void> _showHistory() async {
    final picked = await showObsidianSheet<int>(
      context: context,
      useRootNavigator: true,
      maxWidth: 640,
      builder: (_) => const _HistorySheet(),
    );
    if (!mounted) return;
    if (picked != null) {
      ref.read(coachChatProvider.notifier).load(picked);
    }
  }

  Future<void> _openCloudKeySheet(CoachStatus status) async {
    await showObsidianSheet<void>(
      context: context,
      useRootNavigator: true,
      maxWidth: 560,
      builder: (_) => _CloudKeySheet(
        canWriteLocalKey: status.canWriteLocalKey,
      ),
    );
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _stopListening();
      return;
    }
    AppTheme.tap();
    try {
      await _voiceCoach.pauseForListening();
      if (!mounted) return;
      final speech = _speech ??= SpeechToText();
      final ok = await speech.initialize(
        onStatus: (st) {
          if (!mounted) return;
          if (st == 'notListening' || st == 'done') {
            setState(() => _listening = false);
            _voiceCoach.resumeAfterListening();
          }
        },
        onError: (_) {
          if (!mounted) return;
          setState(() => _listening = false);
          _voiceCoach.resumeAfterListening();
        },
      );
      if (!mounted) return;
      if (!ok) {
        _voiceCoach.resumeAfterListening();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Dictado por voz no disponible en este dispositivo'),
          ),
        );
        return;
      }
      setState(() => _listening = true);
      await speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: 'es_ES',
          listenFor: const Duration(seconds: 25),
          pauseFor: const Duration(seconds: 3),
          partialResults: true,
          cancelOnError: true,
        ),
        onResult: (res) {
          if (!mounted) return;
          final words = res.recognizedWords.trim();
          if (words.isNotEmpty) {
            _input.text = words;
            _input.selection = TextSelection.collapsed(offset: words.length);
          }
          if (res.finalResult && mounted) {
            setState(() => _listening = false);
            _voiceCoach.resumeAfterListening();
          }
        },
      );
    } catch (_) {
      _voiceCoach.resumeAfterListening();
      if (mounted) {
        setState(() => _listening = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo activar el micrófono'),
          ),
        );
      }
    }
  }

  Future<void> _stopListening() async {
    try {
      await _speech?.stop();
    } catch (_) {}
    _voiceCoach.resumeAfterListening();
    if (mounted) {
      setState(() => _listening = false);
    }
  }

  Future<void> _toggleSpeakMessage(int key, String content) async {
    if (_speakingMessageKey == key) {
      await _voiceCoach.pauseForListening();
      _voiceCoach.resumeAfterListening();
      if (mounted) setState(() => _speakingMessageKey = null);
      return;
    }
    AppTheme.tap();
    final plain = _stripMarkdownForTts(content);
    if (plain.isEmpty) return;
    if (mounted) setState(() => _speakingMessageKey = key);
    final spoke = await _voiceCoach.speakReply(plain, waitForCompletion: true);
    if (!mounted) return;
    if (_speakingMessageKey == key) {
      setState(() => _speakingMessageKey = null);
    }
    if (!spoke) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Síntesis de voz no disponible en este dispositivo')),
      );
    }
  }

  static String _stripMarkdownForTts(String raw) {
    return raw
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
        .replaceAll(RegExp(r'`([^`]+)`'), r'$1')
        .replaceAll(RegExp(r'\*\*(.+?)\*\*'), r'$1')
        .replaceAll(RegExp(r'__(.+?)__'), r'$1')
        .replaceAll(RegExp(r'\*(.+?)\*'), r'$1')
        .replaceAll(RegExp(r'\|'), ' ')
        .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^\s*[-*•]\s+', multiLine: true), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(coachStatusProvider);
    final chat = ref.watch(coachChatProvider);
    final chatVal = chat.valueOrNull;
    final thinking = chatVal?.thinking ?? false;
    final streaming = chatVal?.streaming ?? false;

    ref.listen(coachChatProvider, (prev, next) {
      final s = next.valueOrNull;
      if (s?.error != null && s?.error != prev?.valueOrNull?.error) {
        ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(s!.error!));
      }
      final prevMsgs = prev?.valueOrNull?.messages;
      final nextMsgs = s?.messages;
      final prevLen = prevMsgs?.length ?? 0;
      final nextLen = nextMsgs?.length ?? 0;
      final lastGrew = nextLen > 0 &&
          prevLen == nextLen &&
          nextMsgs!.last.content.length != prevMsgs!.last.content.length;
      if (nextLen != prevLen || lastGrew) {
        _scrollToEnd();
      }
    });

    final statusVal = status.valueOrNull;
    final isLocalMode = statusVal?.isLocalMode ?? false;
    final subtitleText = statusVal == null
        ? 'Conectando con tu coach...'
        : isLocalMode
            ? 'Motor LocalAthleteCoach · 100% tus datos reales'
            : 'IA en la nube · Conoce tus entrenos y recuperación';

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            const CoachAvatar(size: 36),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Coach IA',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    subtitleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (statusVal != null) ...[
            IconButton(
              tooltip: 'Crear rutina con IA',
              icon: const Icon(Icons.auto_awesome_rounded),
              onPressed: () => showCoachRoutineSheet(context),
            ),
            IconButton(
              tooltip: 'Conversaciones guardadas',
              icon: const Icon(Icons.history_rounded),
              onPressed: _showHistory,
            ),
            IconButton(
              tooltip: 'Nueva conversación',
              icon: const Icon(Icons.add_comment_outlined),
              onPressed: _newConversation,
            ),
          ],
        ],
      ),
      body: HeroAtmosphere(
        height: 240,
        intensity: 0.72,
        child: status.when(
          loading: () => const ResponsiveContainer(
            maxWidth: 860,
            child: _CoachChatSkeleton(),
          ),
          error: (e, _) => ErrorState(
            apiErrorMessage(e),
            onRetry: () => ref.invalidate(coachStatusProvider),
          ),
          data: (s) => Column(
            children: [
              if (s.isLocalMode && !_dismissedCloudBanner)
                ResponsiveContainer(
                  maxWidth: 860,
                  child: _LocalCoachBanner(
                    canWriteLocalKey: s.canWriteLocalKey,
                    onConfigure: () => _openCloudKeySheet(s),
                    onDismiss: () => setState(() => _dismissedCloudBanner = true),
                  ),
                ),
              Expanded(
                child: chat.when(
                  loading: () => const ResponsiveContainer(
                    maxWidth: 860,
                    child: _CoachChatSkeleton(),
                  ),
                  error: (e, _) => ResponsiveContainer(
                    maxWidth: 860,
                    child: ErrorState(
                      apiErrorMessage(e),
                      onRetry: () => ref.read(coachChatProvider.notifier).load(),
                    ),
                  ),
                  data: (c) => c.messages.isEmpty && !c.thinking
                      ? _Welcome(
                          isLocalMode: s.isLocalMode,
                          onPick: _send,
                        )
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                          itemCount: c.messages.length + (c.thinking && !c.streaming ? 1 : 0),
                          itemBuilder: (_, i) {
                            if (i == c.messages.length) {
                              return const ResponsiveContainer(
                                maxWidth: 860,
                                child: _TypingBubble(),
                              );
                            }
                            final msg = c.messages[i];
                            final msgKey = msg.id ?? -(i + 1);
                            return ResponsiveContainer(
                              maxWidth: 860,
                              child: _Bubble(
                                key: ValueKey('coach-msg-$msgKey'),
                                message: msg,
                                isSpeaking: _speakingMessageKey == msgKey,
                                onRetry: _send,
                                onSpeak: msg.fromUser || msg.streaming
                                    ? null
                                    : () => _toggleSpeakMessage(msgKey, msg.content),
                              ),
                            );
                          },
                        ),
                ),
              ),
              _InputBar(
                controller: _input,
                busy: thinking,
                streaming: streaming,
                listening: _listening,
                onSend: (text, {bool haptic = true}) => _send(text, haptic),
                onStop: _stopGenerating,
                onToggleMic: _toggleMic,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocalCoachBanner extends StatelessWidget {
  final bool canWriteLocalKey;
  final VoidCallback onConfigure;
  final VoidCallback onDismiss;

  const _LocalCoachBanner({
    required this.canWriteLocalKey,
    required this.onConfigure,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Container(
        key: const Key('coach_local_banner'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.card.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: brand.primary.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppTheme.success.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.offline_bolt_rounded,
                size: 18,
                color: AppTheme.success,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Modo LocalAthleteCoach activo',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    canWriteLocalKey
                        ? 'Conectar clave Groq para IA en la nube (opcional)'
                        : 'Responde gratis con tus datos reales · Groq opcional',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              onPressed: onConfigure,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                canWriteLocalKey ? 'Conectar' : 'Info',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: brand.secondary,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Ocultar aviso',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: const Icon(Icons.close_rounded, size: 16, color: AppTheme.textMuted),
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

class _CloudKeySheet extends ConsumerStatefulWidget {
  final bool canWriteLocalKey;

  const _CloudKeySheet({
    required this.canWriteLocalKey,
  });

  @override
  ConsumerState<_CloudKeySheet> createState() => _CloudKeySheetState();
}

class _CloudKeySheetState extends ConsumerState<_CloudKeySheet> {
  final _key = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final val = _key.text.trim();
    if (val.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref.read(coachRepositoryProvider).saveKey(val);
      if (!mounted) return;
      AppTheme.celebrate();
      ref.invalidate(coachStatusProvider);
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('¡Clave Groq conectada! Coach IA en la nube listo')),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = apiErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const CoachAvatar(size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'IA en la nube (opcional)',
                  style: AppTheme.display(28),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Ya puedes chatear gratis con LocalAthleteCoach. Si quieres respuestas generativas de Groq (sin tarjeta), configura tu clave gratuita:',
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 14),
          AppCard(
            margin: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _step(brand, 1, 'Entra en console.groq.com/keys e inicia sesión.'),
                _step(brand, 2, 'Pulsa "Create API Key" y copia la clave (gsk_...).'),
                if (widget.canWriteLocalKey)
                  _step(brand, 3, 'Pégala abajo para activar streaming LLM en la nube.')
                else
                  _step(
                    brand,
                    3,
                    'Configura GROQ_API_KEY en el servidor o desde el PC local y pulsa "Comprobar".',
                  ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(color: AppTheme.error, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 14),
          if (widget.canWriteLocalKey) ...[
            TextField(
              controller: _key,
              obscureText: true,
              enabled: !_saving,
              decoration: const InputDecoration(
                hintText: 'gsk_...',
                prefixIcon: Icon(Icons.key_rounded),
              ),
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 12),
            GradientButton(
              label: 'Conectar clave Groq',
              icon: Icons.auto_awesome_rounded,
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
          ] else
            GradientButton(
              label: 'Comprobar conexión',
              icon: Icons.refresh_rounded,
              onPressed: () {
                ref.invalidate(coachStatusProvider);
                Navigator.of(context).pop();
              },
            ),
        ],
      ),
    );
  }

  Widget _step(BrandTheme brand, int n, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(gradient: brand.brandGradient, shape: BoxShape.circle),
              child: Text(
                '$n',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                  color: brand.onBrandGradient,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text, style: const TextStyle(fontSize: 13, height: 1.35)),
            ),
          ],
        ),
      );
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
  final bool isLocalMode;
  final ValueChanged<String> onPick;
  const _Welcome({required this.onPick, this.isLocalMode = false});

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    const avatar = Center(child: CoachAvatar(size: 96));

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
      children: [
        ResponsiveContainer(
          maxWidth: 860,
          child: Column(
            children: [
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
              const SizedBox(height: 20),
              Text('Tu entrenador personal', textAlign: TextAlign.center, style: AppTheme.display(34)),
              const SizedBox(height: 8),
              Text(
                isLocalMode
                    ? 'Motor inteligente local conectado a tus récords Big-6, mesociclo, macros y recuperación. Pregúntale ahora mismo.'
                    : 'Conoce tus récords, tus rangos y cómo de recuperado está cada músculo. Pregúntale lo que quieras.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppTheme.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 24),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final (i, s) in _suggestions.indexed)
                    if (disableAnimations)
                      ActionChip(label: Text(s), onPressed: () => onPick(s))
                    else
                      ActionChip(label: Text(s), onPressed: () => onPick(s))
                          .animate()
                          .fadeIn(delay: (200 + 80 * i).ms)
                          .slideY(begin: 0.3),
                ],
              ),
              const SizedBox(height: 18),
              Center(
                child: TextButton.icon(
                  onPressed: () => showCoachRoutineSheet(context),
                  icon: const Icon(Icons.auto_awesome_rounded),
                  label: const Text('Crear una rutina con IA'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The saved chats with search, rename, delete, and clear-all controls.
class _HistorySheet extends ConsumerStatefulWidget {
  const _HistorySheet();

  @override
  ConsumerState<_HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends ConsumerState<_HistorySheet> {
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String? _deleteError;
  int? _deletingId;
  bool _clearingAll = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _rename(CoachConversation c) async {
    final newTitle = await showObsidianSheet<String>(
      context: context,
      useRootNavigator: true,
      maxWidth: 460,
      builder: (_) => _RenameConversationSheet(initialTitle: c.title),
    );
    if (!mounted || newTitle == null || newTitle.isEmpty || newTitle == c.title) return;

    final notifier = ref.read(coachChatProvider.notifier);
    final updated = await notifier.renameConversation(c.id, newTitle);
    if (!mounted) return;
    if (updated != null) {
      ref.invalidate(coachConversationsProvider);
      if (_searchQuery.isNotEmpty) {
        ref.invalidate(coachConversationsSearchProvider(_searchQuery));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Conversación renombrada')),
      );
    } else {
      final err = notifier.lastDeleteError ?? 'No se pudo renombrar la conversación.';
      setState(() => _deleteError = err);
      ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(err));
    }
  }

  Future<void> _delete(CoachConversation c) async {
    if (_deletingId != null || _clearingAll) return;
    final ok = await showObsidianConfirmDialog(
      context: context,
      title: 'Borrar conversación',
      message: 'Se borrará "${c.title}" y todos sus mensajes.',
      confirmLabel: 'Borrar',
      cancelLabel: 'Cancelar',
      icon: Icons.delete_outline_rounded,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    setState(() {
      _deletingId = c.id;
      _deleteError = null;
    });
    final notifier = ref.read(coachChatProvider.notifier);
    final deleted = await notifier.deleteConversation(c.id);
    if (!mounted) return;
    if (deleted) {
      setState(() => _deletingId = null);
      ref.invalidate(coachConversationsProvider);
      if (_searchQuery.isNotEmpty) {
        ref.invalidate(coachConversationsSearchProvider(_searchQuery));
      }
    } else {
      final msg = notifier.lastDeleteError ??
          'No se pudo borrar la conversación. Inténtalo de nuevo.';
      setState(() {
        _deletingId = null;
        _deleteError = msg;
      });
      ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(msg));
    }
  }

  Future<void> _clearAll() async {
    if (_clearingAll || _deletingId != null) return;
    final ok = await showObsidianConfirmDialog(
      context: context,
      title: 'Borrar todo el historial',
      message: 'Se eliminarán todas tus conversaciones con el Coach IA de forma permanente.',
      confirmLabel: 'Borrar todo',
      cancelLabel: 'Cancelar',
      icon: Icons.delete_sweep_rounded,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    setState(() {
      _clearingAll = true;
      _deleteError = null;
    });
    final notifier = ref.read(coachChatProvider.notifier);
    final cleared = await notifier.clearAllConversations();
    if (!mounted) return;
    if (cleared) {
      setState(() => _clearingAll = false);
      ref.invalidate(coachConversationsProvider);
      if (_searchQuery.isNotEmpty) {
        ref.invalidate(coachConversationsSearchProvider(_searchQuery));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Historial del Coach borrado')),
      );
    } else {
      final msg = notifier.lastDeleteError ?? 'No se pudo borrar el historial.';
      setState(() {
        _clearingAll = false;
        _deleteError = msg;
      });
      ScaffoldMessenger.of(context).showSnackBar(errorSnackBar(msg));
    }
  }

  @override
  Widget build(BuildContext context) {
    final trimmedQuery = _searchQuery.trim();
    final conversations = trimmedQuery.isEmpty
        ? ref.watch(coachConversationsProvider)
        : ref.watch(coachConversationsSearchProvider(trimmedQuery));
    final current = ref.watch(coachChatProvider).valueOrNull?.conversationId;
    final hasItems = (conversations.valueOrNull ?? const []).isNotEmpty;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.78),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 14, 8),
            child: Row(
              children: [
                Expanded(child: Text('Conversaciones', style: AppTheme.display(28))),
                if (hasItems)
                  TextButton.icon(
                    onPressed: _clearingAll ? null : _clearAll,
                    icon: _clearingAll
                        ? const AppSpinner(size: 14, strokeWidth: 2, color: AppTheme.error)
                        : const Icon(Icons.delete_sweep_rounded, size: 17, color: AppTheme.error),
                    label: const Text(
                      'Borrar todo',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              key: const Key('coach_history_search_field'),
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Buscar conversaciones...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                isDense: true,
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Limpiar búsqueda',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
          ),
          if (_deleteError != null)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.error.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded, color: AppTheme.error, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _deleteError!,
                      style: const TextStyle(
                        color: AppTheme.error,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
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
                ],
              ),
            ),
          Flexible(
            child: conversations.when(
              loading: () => const ListCardsSkeleton(
                count: 4,
                height: 68,
                padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
              ),
              error: (e, _) => ErrorState(
                apiErrorMessage(e),
                onRetry: () {
                  if (trimmedQuery.isEmpty) {
                    ref.invalidate(coachConversationsProvider);
                  } else {
                    ref.invalidate(coachConversationsSearchProvider(trimmedQuery));
                  }
                },
              ),
              data: (rawList) {
                final list = trimmedQuery.isEmpty
                    ? rawList
                    : rawList
                        .where((c) => c.title.toLowerCase().contains(trimmedQuery.toLowerCase()))
                        .toList();
                if (list.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                    child: Text(
                      trimmedQuery.isEmpty
                          ? 'Aún no tienes conversaciones guardadas. Pregunta algo al coach y aparecerá aquí.'
                          : 'No se encontraron conversaciones para "$trimmedQuery".',
                      style: const TextStyle(color: AppTheme.textSecondary, height: 1.4),
                    ),
                  );
                }
                return ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final c = list[i];
                    return ListTile(
                      key: ValueKey('coach-conv-${c.id}'),
                      selected: c.id == current,
                      leading: const Icon(Icons.chat_bubble_outline_rounded),
                      title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: c.updatedAt == null
                          ? null
                          : Text(
                              timeago.format(c.updatedAt!, locale: 'es'),
                              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                            ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Renombrar',
                            icon: const Icon(Icons.edit_outlined, size: 19),
                            onPressed: _deletingId != null ? null : () => _rename(c),
                          ),
                          IconButton(
                            tooltip: 'Borrar',
                            icon: _deletingId == c.id
                                ? const AppSpinner(size: 18, strokeWidth: 2)
                                : const Icon(Icons.delete_outline_rounded, size: 20),
                            onPressed: _deletingId != null ? null : () => _delete(c),
                          ),
                        ],
                      ),
                      onTap: () => Navigator.pop(context, c.id),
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

class _RenameConversationSheet extends StatefulWidget {
  final String initialTitle;
  const _RenameConversationSheet({required this.initialTitle});

  @override
  State<_RenameConversationSheet> createState() => _RenameConversationSheetState();
}

class _RenameConversationSheetState extends State<_RenameConversationSheet> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialTitle);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit([String? value]) {
    Navigator.of(context).pop((value ?? _ctrl.text).trim());
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Renombrar conversación', style: AppTheme.display(26)),
          const SizedBox(height: 12),
          TextField(
            key: const Key('coach_rename_title_field'),
            controller: _ctrl,
            autofocus: true,
            maxLength: 80,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: 'Nuevo título',
              counterText: '',
            ),
            onSubmitted: _submit,
          ),
          const SizedBox(height: 14),
          GradientButton(
            key: const Key('coach_rename_save_btn'),
            label: 'Guardar nombre',
            icon: Icons.check_rounded,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final CoachMessage message;
  final bool isSpeaking;
  final ValueChanged<String> onRetry;
  final VoidCallback? onSpeak;

  const _Bubble({
    super.key,
    required this.message,
    this.isSpeaking = false,
    required this.onRetry,
    this.onSpeak,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final mine = message.fromUser;
    final maxBubbleWidth = math.min(MediaQuery.sizeOf(context).width * 0.84, 620.0);

    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxBubbleWidth),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        gradient: mine ? brand.brandGradient : null,
        color: mine ? null : AppTheme.card,
        border: mine
            ? null
            : Border.all(
                color: message.streaming
                    ? brand.primary.withValues(alpha: 0.55)
                    : AppTheme.border,
              ),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(mine ? 18 : 4),
          bottomRight: Radius.circular(mine ? 4 : 18),
        ),
      ),
      child: mine
          ? Text(
              message.content,
              style: TextStyle(height: 1.35, color: brand.onBrandGradient),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (message.source != null && message.source!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(
                          message.isLocalSource
                              ? Icons.offline_bolt_rounded
                              : Icons.auto_awesome_rounded,
                          size: 12,
                          color: message.isLocalSource ? AppTheme.success : brand.secondary,
                        ),
                        Text(
                          message.isLocalSource ? 'LocalAthleteCoach' : 'Coach IA Cloud',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: message.isLocalSource ? AppTheme.success : brand.secondary,
                          ),
                        ),
                        if (message.streaming)
                          const Text(
                            '· Escribiendo...',
                            style: TextStyle(
                              fontSize: 10,
                              color: AppTheme.textMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                RichMessage(message.content),
              ],
            ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!mine) ...[
                const CoachAvatar(size: 28),
                const SizedBox(width: 8),
              ],
              Flexible(child: bubble),
            ],
          ),
          if (!mine && !message.streaming && message.content.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 36, top: 4),
              child: Wrap(
                spacing: 4,
                children: [
                  _MiniBubbleAction(
                    icon: Icons.copy_rounded,
                    label: 'Copiar',
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: message.content));
                      AppTheme.tap();
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(content: Text('Respuesta copiada')),
                        );
                    },
                  ),
                  if (onSpeak != null)
                    _MiniBubbleAction(
                      icon: isSpeaking ? Icons.stop_rounded : Icons.volume_up_rounded,
                      label: isSpeaking ? 'Silenciar' : 'Escuchar',
                      highlighted: isSpeaking,
                      onTap: onSpeak!,
                    ),
                ],
              ),
            ),
          if (!mine && message.actions.isNotEmpty && !message.streaming)
            Padding(
              padding: const EdgeInsets.only(left: 36, top: 8),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final card in message.actions)
                      _CoachActionCardWidget(card: card),
                  ],
                ),
              ),
            ),
          if (message.failed)
            TextButton.icon(
              onPressed: () => onRetry(message.content),
              icon: const Icon(Icons.refresh_rounded, size: 16, color: AppTheme.error),
              label: const Text(
                'No se envió · reintentar',
                style: TextStyle(color: AppTheme.error, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

class _MiniBubbleAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlighted;
  final VoidCallback onTap;

  const _MiniBubbleAction({
    required this.icon,
    required this.label,
    this.highlighted = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final color = highlighted ? brand.secondary : AppTheme.textMuted;
    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _CoachActionCardWidget extends ConsumerStatefulWidget {
  final CoachActionCard card;

  const _CoachActionCardWidget({required this.card});

  @override
  ConsumerState<_CoachActionCardWidget> createState() => _CoachActionCardWidgetState();
}

class _CoachActionCardWidgetState extends ConsumerState<_CoachActionCardWidget> {
  bool _running = false;
  bool _done = false;
  int? _createdRoutineId;
  String? _error;

  static String? _resolveActionRoute(String? rawRoute, Map<String, dynamic> payload) {
    final route = rawRoute?.trim();
    if (route == null || route.isEmpty) return null;
    if (route == '/recovery') return '/anatomy';
    if (route.startsWith('/workouts/new')) {
      final uri = Uri.tryParse(route);
      final routineId = int.tryParse(uri?.queryParameters['routineId'] ?? '') ??
          (payload['routineId'] as num?)?.toInt();
      if (routineId != null && routineId > 0) {
        return '/routines/$routineId';
      }
      return '/programs';
    }
    return route;
  }

  IconData _iconForType(String type) => switch (type.toUpperCase()) {
        'GENERATE_MESOCYCLE' => Icons.calendar_month_rounded,
        'SAVE_ROUTINE' || 'GENERATE_ROUTINE' => Icons.fitness_center_rounded,
        'APPLY_NUTRITION_TARGETS' || 'APPLY_MACROS' || 'OPEN_TDEE' =>
          Icons.calculate_rounded,
        'LOG_MEAL_PRESET' || 'LOG_WELLNESS' => Icons.restaurant_rounded,
        'OPEN_RECOVERY' => Icons.healing_rounded,
        'VIEW_STRENGTH_STANDARDS' => Icons.emoji_events_rounded,
        'START_MESOCYCLE_DAY' => Icons.play_arrow_rounded,
        _ => Icons.bolt_rounded,
      };

  String _ctaLabelForType(String type) {
    if (_done) return 'Aplicado';
    return switch (type.toUpperCase()) {
      'GENERATE_MESOCYCLE' => 'Generar Mesociclo',
      'SAVE_ROUTINE' || 'GENERATE_ROUTINE' => 'Guardar rutina',
      'APPLY_NUTRITION_TARGETS' || 'APPLY_MACROS' => 'Aplicar objetivos',
      'START_MESOCYCLE_DAY' => 'Iniciar sesión',
      _ => 'Abrir',
    };
  }

  Future<void> _execute() async {
    if (_running) return;
    final card = widget.card;
    final type = card.type.trim().toUpperCase();
    final router = GoRouter.maybeOf(context);
    final messenger = ScaffoldMessenger.of(context);

    if (_done) {
      if (_createdRoutineId != null && _createdRoutineId! > 0) {
        router?.push('/routines/$_createdRoutineId');
        return;
      }
      final resolved = _resolveActionRoute(card.route, card.payload);
      if (resolved != null) {
        router?.push(resolved);
      }
      return;
    }

    if (type == 'GENERATE_MESOCYCLE') {
      setState(() {
        _running = true;
        _error = null;
      });
      try {
        final created = await ref.read(coachRepositoryProvider).generateMesocycle(
              goal: card.payload['goal']?.toString(),
              durationWeeks: (card.payload['durationWeeks'] as num?)?.toInt(),
              daysPerWeek: (card.payload['daysPerWeek'] as num?)?.toInt(),
              name: card.payload['name']?.toString(),
              notes: card.payload['notes']?.toString(),
            );
        if (!mounted) return;
        ref.invalidate(activeProgramProvider);
        ref.invalidate(programsProvider);
        AppTheme.celebrate();
        setState(() {
          _running = false;
          _done = true;
        });
        messenger.showSnackBar(
          SnackBar(content: Text('Mesociclo "${created.name}" generado')),
        );
      } catch (e) {
        if (mounted) {
          setState(() {
            _running = false;
            _error = apiErrorMessage(e);
          });
        }
      }
      return;
    }

    if (type == 'SAVE_ROUTINE' || type == 'GENERATE_ROUTINE') {
      final goal = card.payload['goal']?.toString().trim() ?? card.title.trim();
      if (goal.isEmpty) {
        await showCoachRoutineSheet(context);
        return;
      }
      setState(() {
        _running = true;
        _error = null;
      });
      try {
        final routine = await ref.read(coachRepositoryProvider).generateRoutine(goal);
        if (!mounted) return;
        ref.invalidate(myRoutinesProvider);
        AppTheme.celebrate();
        setState(() {
          _running = false;
          _done = true;
          _createdRoutineId = routine.id;
        });
        messenger.showSnackBar(
          SnackBar(content: Text('Rutina "${routine.name}" guardada en Mis Rutinas')),
        );
      } catch (e) {
        if (mounted) {
          setState(() {
            _running = false;
            _error = apiErrorMessage(e);
          });
        }
      }
      return;
    }

    if (type == 'APPLY_NUTRITION_TARGETS' || type == 'APPLY_MACROS') {
      setState(() {
        _running = true;
        _error = null;
      });
      try {
        await ref.read(wellnessRepositoryProvider).updateMetrics(
              caloriesTarget: (card.payload['caloriesTarget'] as num?)?.toInt(),
              proteinTargetG: (card.payload['proteinTargetG'] as num?)?.toInt(),
              carbsTargetG: (card.payload['carbsTargetG'] as num?)?.toInt(),
              fatTargetG: (card.payload['fatTargetG'] as num?)?.toInt(),
              waterTargetMl: (card.payload['waterTargetMl'] as num?)?.toInt(),
            );
        if (!mounted) return;
        ref.invalidate(wellnessOverviewProvider);
        AppTheme.celebrate();
        setState(() {
          _running = false;
          _done = true;
        });
        messenger.showSnackBar(
          const SnackBar(content: Text('Objetivos nutricionales aplicados')),
        );
      } catch (e) {
        if (mounted) {
          setState(() {
            _running = false;
            _error = apiErrorMessage(e);
          });
        }
      }
      return;
    }

    // Navigation cards
    final resolved = _resolveActionRoute(card.route, card.payload);
    if (resolved != null) {
      AppTheme.tap();
      router?.push(resolved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    final card = widget.card;
    final accent = _done ? AppTheme.success : brand.secondary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Pressable(
        onTap: _running ? null : _execute,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          key: ValueKey('coach-action-${card.type}-${card.title}'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: (_done ? AppTheme.success : brand.primary).withValues(alpha: 0.42),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      _done ? Icons.check_circle_rounded : _iconForType(card.type),
                      size: 18,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          card.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                        if (card.description.isNotEmpty)
                          Text(
                            card.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textSecondary,
                              height: 1.3,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: _done ? AppTheme.successGradient : brand.brandGradient,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: _running
                        ? AppSpinner(
                            size: 15,
                            strokeWidth: 2,
                            color: brand.onBrandGradient,
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_done) ...[
                                Icon(
                                  Icons.check_rounded,
                                  size: 13,
                                  color: pickOnGradient(AppTheme.successGradient.colors),
                                ),
                                const SizedBox(width: 3),
                              ],
                              Text(
                                _ctaLabelForType(card.type),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: _done
                                      ? pickOnGradient(AppTheme.successGradient.colors)
                                      : brand.onBrandGradient,
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Renders rich Markdown for the Coach: **bold**, *italic*, `inline code`,
/// bullet/numbered lists, headings, and Markdown tables inside a [SelectionArea].
class RichMessage extends StatelessWidget {
  final String text;
  const RichMessage(this.text, {super.key});

  static final _bullet = RegExp(r'^\s*[-*•]\s+');
  static final _numbered = RegExp(r'^\s*(\d+)[.)]\s+');
  static final _inlineToken = RegExp(
    r'\*\*(.+?)\*\*|__(.+?)__|`([^`]+)`|\*([^*]+?)\*',
  );
  static final _tableSep = RegExp(r'^\s*\|?(\s*:?-{2,}:?\s*\|)+\s*:?-{2,}:?\s*\|?\s*$');

  static bool _isTableRow(String line) {
    final t = line.trim();
    if (!t.contains('|')) return false;
    final parts = t.split('|');
    if (t.startsWith('|') && t.endsWith('|') && parts.length >= 4) {
      return true;
    }
    return parts.where((s) => s.trim().isNotEmpty).length >= 2;
  }

  static List<String> _splitCells(String line) {
    var s = line.trim();
    if (s.startsWith('|')) s = s.substring(1);
    if (s.endsWith('|')) s = s.substring(0, s.length - 1);
    return s.split('|').map((c) => c.trim()).toList();
  }

  List<InlineSpan> _inline(String line, BrandTheme brand) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in _inlineToken.allMatches(line)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: line.substring(cursor, m.start)));
      }
      final boldText = m.group(1) ?? m.group(2);
      final codeText = m.group(3);
      final italicText = m.group(4);
      if (boldText != null && boldText.isNotEmpty) {
        spans.add(TextSpan(
          text: boldText,
          style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
        ));
      } else if (codeText != null && codeText.isNotEmpty) {
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: brand.primary.withValues(alpha: 0.35)),
            ),
            child: Text(
              codeText,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.5,
                color: brand.secondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ));
      } else if (italicText != null && italicText.isNotEmpty) {
        spans.add(TextSpan(
          text: italicText,
          style: const TextStyle(fontStyle: FontStyle.italic, color: AppTheme.textPrimary),
        ));
      }
      cursor = m.end;
    }
    if (cursor < line.length) {
      spans.add(TextSpan(text: line.substring(cursor)));
    }
    return spans;
  }

  Widget _buildTable(List<String> headers, List<List<String>> rows, BrandTheme brand) {
    final colCount = math.max(
      headers.length,
      rows.fold<int>(0, (m, r) => math.max(m, r.length)),
    );
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder.symmetric(
              inside: BorderSide(color: AppTheme.border.withValues(alpha: 0.6), width: 0.8),
            ),
            children: [
              TableRow(
                decoration: BoxDecoration(color: brand.primary.withValues(alpha: 0.16)),
                children: [
                  for (var c = 0; c < colCount; c++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      child: Text.rich(
                        TextSpan(
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimary,
                          ),
                          children: _inline(c < headers.length ? headers[c] : '', brand),
                        ),
                      ),
                    ),
                ],
              ),
              for (final row in rows)
                TableRow(
                  children: [
                    for (var c = 0; c < colCount; c++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Text.rich(
                          TextSpan(
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                              height: 1.3,
                            ),
                            children: _inline(c < row.length ? row[c] : '', brand),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = BrandTheme.of(context);
    const base = TextStyle(height: 1.4, color: AppTheme.textPrimary, fontSize: 14.5);
    final lines = text.split('\n');
    final children = <Widget>[];

    var idx = 0;
    while (idx < lines.length) {
      final line = lines[idx].trimRight();
      if (line.trim().isEmpty) {
        if (children.isNotEmpty) children.add(const SizedBox(height: 6));
        idx++;
        continue;
      }

      // Markdown table block detection: header row + |---| separator + body rows
      if (_isTableRow(line) &&
          idx + 1 < lines.length &&
          _tableSep.hasMatch(lines[idx + 1])) {
        final headers = _splitCells(line);
        idx += 2;
        final bodyRows = <List<String>>[];
        while (idx < lines.length && _isTableRow(lines[idx])) {
          bodyRows.add(_splitCells(lines[idx]));
          idx++;
        }
        children.add(_buildTable(headers, bodyRows, brand));
        continue;
      }

      final bullet = _bullet.firstMatch(line);
      final numbered = _numbered.firstMatch(line);
      if (bullet != null || numbered != null) {
        final marker = numbered != null ? '${numbered.group(1)}.' : '•';
        final body = line.substring((bullet ?? numbered)!.end).replaceFirst(RegExp(r'^#+\s*'), '');
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 24),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      marker,
                      style: base.copyWith(color: brand.secondary, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                Expanded(
                  child: Text.rich(TextSpan(style: base, children: _inline(body, brand))),
                ),
              ],
            ),
          ),
        );
      } else {
        final heading = line.startsWith('#');
        final body = line.replaceFirst(RegExp(r'^#+\s*'), '');
        children.add(
          Text.rich(
            TextSpan(
              style: heading ? base.copyWith(fontWeight: FontWeight.w800) : base,
              children: _inline(body, brand),
            ),
          ),
        );
      }
      idx++;
    }

    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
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
      child: Row(
        children: [
          const CoachAvatar(size: 28),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: AppTheme.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppTheme.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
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
                        .moveY(
                          begin: 0,
                          end: -6,
                          delay: (150 * i).ms,
                          duration: 350.ms,
                          curve: Curves.easeOut,
                        )
                        .then()
                        .moveY(begin: -6, end: 0, duration: 350.ms, curve: Curves.easeIn),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  final TextEditingController controller;
  final bool busy;
  final bool streaming;
  final bool listening;
  final void Function(String? text, {bool haptic}) onSend;
  final VoidCallback onStop;
  final VoidCallback onToggleMic;

  const _InputBar({
    required this.controller,
    required this.busy,
    required this.streaming,
    required this.listening,
    required this.onSend,
    required this.onStop,
    required this.onToggleMic,
  });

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
          child: Row(
            children: [
              Pressable(
                tooltip: listening ? 'Detener dictado' : 'Dictar por voz',
                semanticLabel: listening ? 'Detener dictado' : 'Dictar por voz',
                borderRadius: BorderRadius.circular(22),
                onTap: busy ? null : onToggleMic,
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: listening ? AppTheme.error.withValues(alpha: 0.18) : AppTheme.card,
                    border: Border.all(
                      color: listening ? AppTheme.error : AppTheme.border,
                    ),
                  ),
                  child: Icon(
                    listening ? Icons.mic_off_rounded : Icons.mic_none_rounded,
                    size: 20,
                    color: listening ? AppTheme.error : AppTheme.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 1000,
                  textInputAction: TextInputAction.send,
                  onSubmitted: busy ? null : (_) => onSend(null, haptic: true),
                  decoration: InputDecoration(
                    hintText: listening ? 'Escuchando...' : 'Pregunta a tu coach...',
                    counterText: '',
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (busy)
                Pressable(
                  key: const Key('coach_stop_streaming_btn'),
                  tooltip: 'Detener',
                  semanticLabel: 'Detener generación',
                  borderRadius: BorderRadius.circular(24),
                  onTap: onStop,
                  child: Container(
                    height: 46,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: AppTheme.error.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppTheme.error.withValues(alpha: 0.6)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!streaming) ...[
                          const AppSpinner(size: 14, strokeWidth: 2, color: AppTheme.error),
                          const SizedBox(width: 6),
                        ] else ...[
                          const Icon(Icons.stop_rounded, size: 18, color: AppTheme.error),
                          const SizedBox(width: 4),
                        ],
                        const Text(
                          'Detener',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.error,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Pressable(
                  haptic: false,
                  tooltip: 'Enviar',
                  semanticLabel: 'Enviar mensaje',
                  borderRadius: BorderRadius.circular(24),
                  onTap: () => onSend(null, haptic: true),
                  child: AnimatedContainer(
                    duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 200),
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: brand.brandGradient,
                    ),
                    child: Icon(Icons.arrow_upward_rounded, color: brand.onBrandGradient),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Routine generator

Future<void> showCoachRoutineSheet(BuildContext context) => showObsidianSheet<void>(
      context: context,
      useRootNavigator: true,
      maxWidth: 580,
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

  static const _ideas = [
    'Pierna completa en 45 min',
    'Torso para ganar fuerza',
    'Full body para principiante',
    'Brazos y hombros',
    'Espalda ancha',
  ];

  @override
  void dispose() {
    _goal.dispose();
    super.dispose();
  }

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
      if (!mounted) return;
      ref.invalidate(myRoutinesProvider);
      AppTheme.celebrate();
      navigator.pop();
      router?.push('/routines/${routine.id}');
      messenger.showSnackBar(
        SnackBar(content: Text('Rutina "${routine.name}" creada por tu coach')),
      );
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
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const CoachAvatar(size: 40),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Rutina a medida', style: AppTheme.display(30))),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Dile qué quieres y la diseñará con tus récords, tu experiencia y tu recuperación de hoy.',
                style: TextStyle(color: AppTheme.textSecondary, height: 1.35),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.error.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline_rounded, color: AppTheme.error, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            color: AppTheme.error,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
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
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _goal,
                enabled: !_loading,
                maxLength: 300,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'Ej.: pierna en 45 minutos, sin sentadilla',
                ),
                onSubmitted: (_) => _generate(),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final idea in _ideas)
                    ActionChip(
                      label: Text(idea),
                      onPressed: _loading ? null : () => setState(() => _goal.text = idea),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              GradientButton(
                label: _loading ? 'Diseñando tu rutina...' : 'Crear rutina',
                icon: Icons.auto_awesome_rounded,
                loading: _loading,
                onPressed: _loading ? null : _generate,
              ),
            ],
          ),
        ),
      );
}
