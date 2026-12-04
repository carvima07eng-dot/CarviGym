import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/coach.dart';
import '../repositories/api_client.dart';
import '../repositories/coach_repository.dart';
import 'auth_provider.dart';

final coachStatusProvider = FutureProvider<CoachStatus>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Completer<CoachStatus>().future;
  return ref.read(coachRepositoryProvider).getStatus();
});

/// Saved chats, fetched again each time the history is opened.
final coachConversationsProvider =
    FutureProvider.autoDispose<List<CoachConversation>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(coachRepositoryProvider).getConversations();
});

class CoachChatState {
  /// The saved chat on screen; null until the first answer of a new chat.
  final int? conversationId;
  final List<CoachMessage> messages;
  final bool thinking;
  final String? error;
  const CoachChatState({
    this.conversationId,
    this.messages = const [],
    this.thinking = false,
    this.error,
  });

  CoachChatState copyWith({
    List<CoachMessage>? messages,
    bool? thinking,
    String? error,
  }) =>
      CoachChatState(
        conversationId: conversationId,
        messages: messages ?? this.messages,
        thinking: thinking ?? this.thinking,
        error: error,
      );
}

final coachChatProvider =
    StateNotifierProvider<CoachChatNotifier, AsyncValue<CoachChatState>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  return CoachChatNotifier(ref.read(coachRepositoryProvider), autoLoad: uid != null);
});

class CoachChatNotifier extends StateNotifier<AsyncValue<CoachChatState>> {
  final CoachRepository _repo;
  int _epoch = 0;
  String? _lastDeleteError;

  CoachChatNotifier(this._repo, {bool autoLoad = true})
      : super(autoLoad ? const AsyncValue.loading() : const AsyncValue.data(CoachChatState())) {
    if (autoLoad) load();
  }

  /// Most recent error message produced by [deleteConversation], if any.
  String? get lastDeleteError => _lastDeleteError;

  /// Opens a saved chat, or the most recent one when no id is given.
  Future<void> load([int? conversationId]) async {
    final op = ++_epoch;
    state = const AsyncValue.loading();
    try {
      final messages = await _repo.getMessages(conversationId: conversationId);
      if (!mounted || op != _epoch) return;
      state = AsyncValue.data(CoachChatState(
        conversationId: conversationId ?? (messages.isEmpty ? null : messages.first.conversationId),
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
    state = const AsyncValue.data(CoachChatState());
  }

  /// Shows the question at once, then the answer; a failed question stays marked so it can be resent.
  Future<void> send(String question) async {
    final text = question.trim();
    final current = state.valueOrNull;
    if (text.isEmpty || current == null || current.thinking) return;
    final op = ++_epoch;
    final id = current.conversationId;
    final pending = [
      ...current.messages.where((m) => !m.failed),
      CoachMessage(role: 'user', content: text),
    ];
    state = AsyncValue.data(CoachChatState(conversationId: id, messages: pending, thinking: true));
    try {
      final answer = await _repo.ask(text, conversationId: id);
      if (!mounted || op != _epoch) return;
      state = AsyncValue.data(CoachChatState(
        conversationId: answer.conversationId ?? id,
        messages: [...pending, answer],
      ));
    } catch (e) {
      if (!mounted || op != _epoch) return;
      final failed = [
        ...pending.take(pending.length - 1),
        CoachMessage(role: 'user', content: text, failed: true),
      ];
      state = AsyncValue.data(
          CoachChatState(conversationId: id, messages: failed, error: apiErrorMessage(e)));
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
}
