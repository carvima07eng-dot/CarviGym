import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/coach.dart';
import '../repositories/api_client.dart';
import '../repositories/coach_repository.dart';
import 'auth_provider.dart';

final coachStatusProvider = FutureProvider<CoachStatus>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(coachRepositoryProvider).getStatus();
});

/// Saved chats, fetched again each time the history is opened.
final coachConversationsProvider = FutureProvider.autoDispose<List<CoachConversation>>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(coachRepositoryProvider).getConversations();
});

class CoachChatState {
  /// The saved chat on screen; null until the first answer of a new chat.
  final int? conversationId;
  final List<CoachMessage> messages;
  final bool thinking;
  final String? error;
  const CoachChatState({this.conversationId, this.messages = const [], this.thinking = false, this.error});

  CoachChatState copyWith({List<CoachMessage>? messages, bool? thinking, String? error}) => CoachChatState(
    conversationId: conversationId, messages: messages ?? this.messages, thinking: thinking ?? this.thinking,
    error: error);
}

final coachChatProvider = StateNotifierProvider<CoachChatNotifier, AsyncValue<CoachChatState>>((ref) {
  ref.watch(currentUserIdProvider);
  return CoachChatNotifier(ref.read(coachRepositoryProvider));
});

class CoachChatNotifier extends StateNotifier<AsyncValue<CoachChatState>> {
  final CoachRepository _repo;
  CoachChatNotifier(this._repo) : super(const AsyncValue.loading()) { load(); }

  /// Opens a saved chat, or the most recent one when no id is given.
  Future<void> load([int? conversationId]) async {
    state = const AsyncValue.loading();
    try {
      final messages = await _repo.getMessages(conversationId: conversationId);
      state = AsyncValue.data(CoachChatState(
        conversationId: conversationId ?? (messages.isEmpty ? null : messages.first.conversationId),
        messages: messages));
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// Starts an empty chat; the previous one stays saved.
  void newConversation() => state = const AsyncValue.data(CoachChatState());

  /// Shows the question at once, then the answer; a failed question stays marked so it can be resent.
  Future<void> send(String question) async {
    final text = question.trim();
    final current = state.valueOrNull;
    if (text.isEmpty || current == null || current.thinking) return;
    final id = current.conversationId;
    final pending = [...current.messages.where((m) => !m.failed), CoachMessage(role: 'user', content: text)];
    state = AsyncValue.data(CoachChatState(conversationId: id, messages: pending, thinking: true));
    try {
      final answer = await _repo.ask(text, conversationId: id);
      state = AsyncValue.data(CoachChatState(conversationId: answer.conversationId ?? id, messages: [...pending, answer]));
    } catch (e) {
      final failed = [...pending.take(pending.length - 1), CoachMessage(role: 'user', content: text, failed: true)];
      state = AsyncValue.data(CoachChatState(conversationId: id, messages: failed, error: apiErrorMessage(e)));
    }
  }

  /// Deletes a saved chat; returns false when the server could not.
  Future<bool> deleteConversation(int id) async {
    try {
      await _repo.deleteConversation(id);
    } catch (_) {
      return false;
    }
    if (state.valueOrNull?.conversationId == id) newConversation();
    return true;
  }
}
