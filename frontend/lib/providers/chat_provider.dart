import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/chat.dart';
import '../repositories/chat_repository.dart';

final conversationsProvider = FutureProvider<List<Conversation>>((ref) async {
  return ref.read(chatRepositoryProvider).getConversations();
});

final messagesProvider = FutureProvider.family<List<ChatMessage>, int>((ref, otherUserId) async {
  return ref.read(chatRepositoryProvider).getMessages(otherUserId);
});
