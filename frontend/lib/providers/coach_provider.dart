import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/coach.dart';
import '../repositories/api_client.dart';
import '../repositories/coach_repository.dart';
import 'auth_provider.dart';

final coachStatusProvider = FutureProvider<CoachStatus>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) {
    return const CoachStatus(
      configured: false,
      provider: 'LOCAL',
      model: 'LOCAL_ATHLETE_ENGINE',
      canWriteLocalKey: false,
    );
  }
  return ref.read(coachRepositoryProvider).getStatus();
});

/// Saved chats, fetched again each time the history is opened.
final coachConversationsProvider =
    FutureProvider.autoDispose<List<CoachConversation>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(coachRepositoryProvider).getConversations();
});

/// Searchable saved chats (`GET /api/coach/conversations?q=...`).
final coachConversationsSearchProvider =
    FutureProvider.autoDispose.family<List<CoachConversation>, String>((ref, query) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  final trimmed = query.trim();
  if (trimmed.isEmpty) {
    return ref.read(coachRepositoryProvider).getConversations();
  }
  return ref.read(coachRepositoryProvider).searchConversations(query: trimmed);
});

class CoachChatState {
  /// The saved chat on screen; null until the first answer of a new chat.
  final int? conversationId;
  final List<CoachMessage> messages;
  final bool thinking;
  final bool streaming;
  final String? activeSource;
  final String? error;

  const CoachChatState({
    this.conversationId,
    this.messages = const [],
    this.thinking = false,
    this.streaming = false,
    this.activeSource,
    this.error,
  });

  CoachChatState copyWith({
    int? conversationId,
    bool clearConversationId = false,
    List<CoachMessage>? messages,
    bool? thinking,
    bool? streaming,
    String? activeSource,
    String? error,
  }) =>
      CoachChatState(
        conversationId: clearConversationId ? null : (conversationId ?? this.conversationId),
        messages: messages ?? this.messages,
        thinking: thinking ?? this.thinking,
        streaming: streaming ?? this.streaming,
        activeSource: activeSource ?? this.activeSource,
        error: error,
      );
}

final coachChatProvider =
    StateNotifierProvider.autoDispose<CoachChatNotifier, AsyncValue<CoachChatState>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  return CoachChatNotifier(ref.read(coachRepositoryProvider), autoLoad: uid != null);
});

class CoachChatNotifier extends StateNotifier<AsyncValue<CoachChatState>> {
  final CoachRepository _repo;
  int _epoch = 0;
  String? _lastDeleteError;
  CancelToken? _activeCancelToken;

  CoachChatNotifier(this._repo, {bool autoLoad = true})
      : super(autoLoad ? const AsyncValue.loading() : const AsyncValue.data(CoachChatState())) {
    if (autoLoad) load();
  }

  /// Most recent error message produced by [deleteConversation], [clearAllConversations],
  /// or [renameConversation], if any.
  String? get lastDeleteError => _lastDeleteError;

  void _cancelActiveRequest([String reason = 'Cancelado']) {
    final token = _activeCancelToken;
    _activeCancelToken = null;
    if (token != null && !token.isCancelled) {
      token.cancel(reason);
    }
  }

  /// Stops an in-flight SSE response immediately via [CancelToken], preserving
  /// any streamed tokens already shown on screen.
  void stopGenerating() {
    final current = state.valueOrNull;
    _epoch++;
    _cancelActiveRequest('Generación detenida');
    if (!mounted || current == null) return;
    final finalized = [
      for (final m in current.messages)
        if (m.streaming) m.copyWith(streaming: false) else m,
    ];
    state = AsyncValue.data(
      CoachChatState(
        conversationId: current.conversationId,
        messages: finalized,
        thinking: false,
        streaming: false,
        activeSource: current.activeSource,
      ),
    );
  }

  /// Opens a saved chat, or the most recent one when no id is given.
  Future<void> load([int? conversationId]) async {
    _cancelActiveRequest('Cambiando de conversación');
    final op = ++_epoch;
    state = const AsyncValue.loading();
    try {
      final messages = await _repo.getMessages(conversationId: conversationId);
      if (!mounted || op != _epoch) return;
      state = AsyncValue.data(CoachChatState(
        conversationId:
            conversationId ?? (messages.isEmpty ? null : messages.first.conversationId),
        messages: messages,
      ));
    } catch (e, st) {
      if (!mounted || op != _epoch) return;
      if (e is DioException && e.type == DioExceptionType.cancel) {
        state = const AsyncValue.data(CoachChatState());
      } else {
        state = AsyncValue.error(e, st);
      }
    }
  }

  /// Starts an empty chat; the previous one stays saved.
  void newConversation() {
    _epoch++;
    _cancelActiveRequest('Nueva conversación');
    if (!mounted) return;
    state = const AsyncValue.data(CoachChatState());
  }

  /// Streams the coach's answer live via SSE (`POST /api/coach/messages/stream`)
  /// with incremental token updates and graceful fallback to non-streaming `ask`.
  Future<void> send(String question) async {
    final text = question.trim();
    final current = state.valueOrNull;
    if (text.isEmpty || current == null || current.thinking) return;

    _cancelActiveRequest('Nueva pregunta');
    final op = ++_epoch;
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    int? activeConvId = current.conversationId;
    String? activeSource = current.activeSource;
    final pending = [
      ...current.messages.where((m) => !m.failed),
      CoachMessage(role: 'user', content: text),
    ];

    state = AsyncValue.data(
      CoachChatState(
        conversationId: activeConvId,
        messages: pending,
        thinking: true,
        streaming: false,
        activeSource: activeSource,
      ),
    );

    final buffer = StringBuffer();
    CoachMessage? doneMessage;

    try {
      await for (final event in _repo.streamAsk(
        text,
        conversationId: activeConvId,
        cancelToken: cancelToken,
      )) {
        if (!mounted || op != _epoch) return;
        switch (event.type) {
          case CoachStreamEventType.meta:
            if (event.conversationId != null && event.conversationId! > 0) {
              activeConvId = event.conversationId;
            }
            if (event.source != null && event.source!.isNotEmpty) {
              activeSource = event.source;
            }
            if (event.reset) {
              buffer.clear();
            }
            state = AsyncValue.data(
              CoachChatState(
                conversationId: activeConvId,
                messages: buffer.isEmpty
                    ? pending
                    : [
                        ...pending,
                        CoachMessage(
                          conversationId: activeConvId,
                          role: 'assistant',
                          content: buffer.toString(),
                          source: activeSource,
                          streaming: true,
                        ),
                      ],
                thinking: true,
                streaming: buffer.isNotEmpty,
                activeSource: activeSource,
              ),
            );
          case CoachStreamEventType.delta:
            final token = event.token ?? '';
            if (token.isEmpty) continue;
            buffer.write(token);
            state = AsyncValue.data(
              CoachChatState(
                conversationId: activeConvId,
                messages: [
                  ...pending,
                  CoachMessage(
                    conversationId: activeConvId,
                    role: 'assistant',
                    content: buffer.toString(),
                    source: activeSource,
                    streaming: true,
                  ),
                ],
                thinking: true,
                streaming: true,
                activeSource: activeSource,
              ),
            );
          case CoachStreamEventType.done:
            if (event.message != null) {
              doneMessage = event.message;
              activeConvId = doneMessage!.conversationId ?? activeConvId;
              activeSource = doneMessage.source ?? activeSource;
            }
          case CoachStreamEventType.error:
            throw DioException(
              requestOptions: RequestOptions(path: '/coach/messages/stream'),
              type: DioExceptionType.badResponse,
              response: Response<Map<String, dynamic>>(
                requestOptions: RequestOptions(path: '/coach/messages/stream'),
                statusCode: 500,
                data: {'error': event.errorMessage ?? 'Error al recibir respuesta del Coach'},
              ),
              error: event.errorMessage,
              message: event.errorMessage,
            );
        }
      }

      if (!mounted || op != _epoch) return;

      if (doneMessage != null) {
        state = AsyncValue.data(
          CoachChatState(
            conversationId: doneMessage.conversationId ?? activeConvId,
            messages: [...pending, doneMessage.copyWith(streaming: false)],
            thinking: false,
            streaming: false,
            activeSource: doneMessage.source ?? activeSource,
          ),
        );
      } else if (buffer.isNotEmpty) {
        state = AsyncValue.data(
          CoachChatState(
            conversationId: activeConvId,
            messages: [
              ...pending,
              CoachMessage(
                conversationId: activeConvId,
                role: 'assistant',
                content: buffer.toString(),
                source: activeSource,
                streaming: false,
              ),
            ],
            thinking: false,
            streaming: false,
            activeSource: activeSource,
          ),
        );
      } else if (cancelToken.isCancelled) {
        state = AsyncValue.data(
          CoachChatState(
            conversationId: activeConvId,
            messages: pending,
            thinking: false,
            streaming: false,
            activeSource: activeSource,
          ),
        );
      } else {
        final failed = [
          ...pending.take(pending.length - 1),
          CoachMessage(role: 'user', content: text, failed: true),
        ];
        state = AsyncValue.data(
          CoachChatState(
            conversationId: activeConvId,
            messages: failed,
            error: 'El Coach no devolvió respuesta. Inténtalo de nuevo.',
          ),
        );
      }
    } catch (e) {
      if (!mounted || op != _epoch) return;
      if (cancelToken.isCancelled ||
          (e is DioException && e.type == DioExceptionType.cancel)) {
        final partial = buffer.toString();
        state = AsyncValue.data(
          CoachChatState(
            conversationId: activeConvId,
            messages: partial.isEmpty
                ? pending
                : [
                    ...pending,
                    CoachMessage(
                      conversationId: activeConvId,
                      role: 'assistant',
                      content: partial,
                      source: activeSource,
                      streaming: false,
                    ),
                  ],
            thinking: false,
            streaming: false,
            activeSource: activeSource,
          ),
        );
        return;
      }

      final partial = buffer.toString();
      if (partial.isNotEmpty) {
        state = AsyncValue.data(
          CoachChatState(
            conversationId: activeConvId,
            messages: [
              ...pending,
              CoachMessage(
                conversationId: activeConvId,
                role: 'assistant',
                content: partial,
                source: activeSource,
                streaming: false,
              ),
            ],
            thinking: false,
            streaming: false,
            activeSource: activeSource,
            error: apiErrorMessage(e),
          ),
        );
      } else {
        final failed = [
          ...pending.take(pending.length - 1),
          CoachMessage(role: 'user', content: text, failed: true),
        ];
        state = AsyncValue.data(
          CoachChatState(
            conversationId: activeConvId,
            messages: failed,
            thinking: false,
            streaming: false,
            error: apiErrorMessage(e),
          ),
        );
      }
    } finally {
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
    }
  }

  /// Renames a saved chat; records [lastDeleteError] on failure.
  Future<CoachConversation?> renameConversation(int id, String newTitle) async {
    _lastDeleteError = null;
    try {
      return await _repo.renameConversation(id, newTitle);
    } catch (e) {
      _lastDeleteError = apiErrorMessage(e);
      return null;
    }
  }

  /// Deletes a saved chat; records [lastDeleteError] and returns false when the server fails.
  Future<bool> deleteConversation(int id) async {
    _lastDeleteError = null;
    try {
      await _repo.deleteConversation(id);
    } catch (e) {
      _lastDeleteError = apiErrorMessage(e);
      return false;
    }
    if (mounted && state.valueOrNull?.conversationId == id) newConversation();
    return true;
  }

  /// Deletes every saved chat for this user; records [lastDeleteError] on failure.
  Future<bool> clearAllConversations() async {
    _lastDeleteError = null;
    try {
      await _repo.clearConversations();
    } catch (e) {
      _lastDeleteError = apiErrorMessage(e);
      return false;
    }
    if (mounted) newConversation();
    return true;
  }

  @override
  void dispose() {
    _cancelActiveRequest('Disposed');
    super.dispose();
  }
}
