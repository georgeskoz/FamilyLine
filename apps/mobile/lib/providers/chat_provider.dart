import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/chat_message_model.dart';
import '../models/conversation_model.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';

final conversationsProvider = StreamProvider<List<ConversationModel>>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value(const []);
  return ref.watch(firestoreServiceProvider).watchConversations(uid);
});

final unreadChatCountProvider = Provider<int>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  final conversations = ref.watch(conversationsProvider).valueOrNull ?? const [];
  if (uid == null) return 0;
  return conversations
      .where((c) => !c.isArchivedFor(uid))
      .fold<int>(0, (sum, c) => sum + c.unreadFor(uid));
});

final chatMessagesProvider =
    StreamProvider.family<List<ChatMessageModel>, String>((ref, conversationId) {
  if (conversationId.isEmpty) return Stream.value(const []);
  return ref.watch(firestoreServiceProvider).watchMessages(conversationId);
});
