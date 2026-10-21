import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/coach.dart';
import '../repositories/api_client.dart';
import '../repositories/coach_repository.dart';
import 'auth_provider.dart';

final coachStatusProvider = FutureProvider<CoachStatus>((ref) async {
  ref.watch(currentUserIdProvider);
  return ref.read(coachRepositoryProvider).getStatus();
});

class CoachChatState {
  final List<CoachMessage> messages;
  final bool thinking;
  final String? error;
  const CoachChatState({this.messages = const [], this.thinking = false, this.error});

  CoachChatState copyWith({List<CoachMessage>? messages, bool? thinking, String? error}) =>
      CoachChatState(messages: messages ?? this.messages, thinking: thinking ?? this.thinking, error: error);
}

final coachChatProvider = StateNotifierProvider<CoachChatNotifier, AsyncValue<CoachChatState>>((ref) {
  ref.watch(currentUserIdProvider);
  return CoachChatNotifier(ref.read(coachRepositoryProvider));
});

class CoachChatNotifier extends StateNotifier<AsyncValue<CoachChatState>> {
  final CoachRepository _repo;
  CoachChatNotifier(this._repo) : super(const AsyncValue.loading()) { load(); }

  Future<void> load() async {
    try {
      state = AsyncValue.data(CoachChatState(messages: await _repo.getMessages()));
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// Shows the question at once, then the answer; a failed question stays marked so it can be resent.
  Future<void> send(String question) async {
    final text = question.trim();
    final current = state.valueOrNull;
    if (text.isEmpty || current == null || current.thinking) return;
    final pending = [...current.messages.where((m) => !m.failed), CoachMessage(role: 'user', content: text)];
    state = AsyncValue.data(CoachChatState(messages: pending, thinking: true));
    try {
      final answer = await _repo.ask(text);
      state = AsyncValue.data(CoachChatState(messages: [...pending, answer]));
    } catch (e) {
      final failed = [...pending.take(pending.length - 1), CoachMessage(role: 'user', content: text, failed: true)];
      state = AsyncValue.data(CoachChatState(messages: failed, error: apiErrorMessage(e)));
    }
  }

  Future<void> clear() async {
    final current = state.valueOrNull;
    if (current != null) state = AsyncValue.data(current.copyWith(error: null));
    try {
      await _repo.clear();
      state = const AsyncValue.data(CoachChatState());
    } catch (e) {
      final now = state.valueOrNull;
      if (now != null) state = AsyncValue.data(now.copyWith(error: apiErrorMessage(e)));
    }
  }
}
