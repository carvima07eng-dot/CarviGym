import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/chat.dart';
import '../repositories/chat_repository.dart';

final conversationsProvider = FutureProvider<List<Conversation>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(chatRepositoryProvider).getConversations();
});
