import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/chat_message_model.dart';
import '../models/conversation_model.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import 'safety_provider.dart';

final conversationsProvider = StreamProvider<List<ConversationModel>>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value(const []);
  final blocked = ref.watch(blockedUidsProvider);
  return ref.watch(firestoreServiceProvider).watchConversations(uid).map(
        (all) => [
          for (final c in all)
            if (!c.participantUids.any(blocked.contains)) c,
        ],
      );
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
  final hidden = ref.watch(hiddenContentProvider);
  return ref.watch(firestoreServiceProvider).watchMessages(conversationId).map(
        (all) => [
          for (final m in all)
            if (!hidden.contains(m.id)) m,
        ],
      );
});
