import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../core/theme.dart';
import '../../models/conversation_model.dart';
import '../../models/family_member_model.dart';
import '../../providers/chat_provider.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../../services/auth_service.dart';
import 'widgets/chat_avatar.dart';

class ChatInboxScreen extends ConsumerWidget {
  const ChatInboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conversationsAsync = ref.watch(conversationsProvider);
    final uid = ref.watch(authStateProvider).valueOrNull?.uid;
    final members = ref.watch(groupMembersProvider).valueOrNull ?? const [];
    final otherMembers = members.where((m) => m.uid != uid).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Messages'),
        actions: [
          IconButton(
            tooltip: 'New message',
            onPressed: otherMembers.isEmpty
                ? null
                : () => _openNewMessageSheet(context, ref, otherMembers),
            icon: const Icon(Icons.edit_square),
          ),
        ],
      ),
      body: conversationsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Could not load messages.\n$err',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.danger),
            ),
          ),
        ),
        data: (conversations) {
          if (conversations.isEmpty) {
            return _EmptyInbox(
              canStart: otherMembers.isNotEmpty,
              onNewMessage: () =>
                  _openNewMessageSheet(context, ref, otherMembers),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount: conversations.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, index) {
              final conversation = conversations[index];
              return _ConversationTile(
                conversation: conversation,
                selfUid: uid ?? '',
                onTap: () => _openThread(
                  context,
                  ref,
                  peerUid: conversation.otherUid(uid ?? ''),
                  peerName: conversation.otherName(uid ?? ''),
                  peerPhoto: conversation.otherPhoto(uid ?? ''),
                  groupId: conversation.groupId,
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: otherMembers.isEmpty
          ? null
          : FloatingActionButton(
              tooltip: 'New message',
              onPressed: () =>
                  _openNewMessageSheet(context, ref, otherMembers),
              child: const Icon(Icons.chat_bubble_outline),
            ),
    );
  }

  Future<void> _openNewMessageSheet(
    BuildContext context,
    WidgetRef ref,
    List<FamilyMemberModel> members,
  ) async {
    final selected = await showModalBottomSheet<FamilyMemberModel>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              Text(
                'New message',
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Choose someone in your family group.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              for (final member in members)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ChatAvatar(
                    name: member.displayName,
                    photoUrl: member.photoURL,
                  ),
                  title: Text(member.displayName),
                  onTap: () => Navigator.of(sheetContext).pop(member),
                ),
            ],
          ),
        );
      },
    );

    if (selected == null || !context.mounted) return;
    _openThread(
      context,
      ref,
      peerUid: selected.uid,
      peerName: selected.displayName,
      peerPhoto: selected.photoURL ?? '',
    );
  }

  void _openThread(
    BuildContext context,
    WidgetRef ref, {
    required String peerUid,
    required String peerName,
    required String peerPhoto,
    String? groupId,
  }) {
    final selectedGroupId = groupId ?? ref.read(selectedGroupProvider)?.id;
    final uri = Uri(
      path: '/conversation/$peerUid',
      queryParameters: {
        'name': peerName,
        if (peerPhoto.isNotEmpty) 'photo': peerPhoto,
        if (selectedGroupId != null) 'groupId': selectedGroupId,
      },
    );
    context.push(uri.toString());
  }
}

class _EmptyInbox extends StatelessWidget {
  const _EmptyInbox({required this.canStart, required this.onNewMessage});

  final bool canStart;
  final VoidCallback onNewMessage;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline,
              size: 56,
              color: AppColors.primary.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 16),
            Text(
              'No private messages yet',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Start a conversation with someone in your family group. Messages stay between the two of you.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
            if (canStart) ...[
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: onNewMessage,
                icon: const Icon(Icons.edit_square),
                label: const Text('New message'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.conversation,
    required this.selfUid,
    required this.onTap,
  });

  final ConversationModel conversation;
  final String selfUid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final unread = conversation.unreadFor(selfUid);
    final name = conversation.otherName(selfUid);
    final preview = conversation.lastMessageText.trim().isEmpty
        ? 'No messages yet'
        : conversation.lastMessageText;
    final when = conversation.lastMessageAt > 0
        ? timeago.format(
            DateTime.fromMillisecondsSinceEpoch(conversation.lastMessageAt),
          )
        : '';
    final isMine = conversation.lastSenderUid == selfUid;

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ChatAvatar(
                name: name,
                photoUrl: conversation.otherPhoto(selfUid),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: TextStyle(
                              fontWeight:
                                  unread > 0 ? FontWeight.w800 : FontWeight.w600,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        if (when.isNotEmpty)
                          Text(
                            when,
                            style: TextStyle(
                              fontSize: 12,
                              color: unread > 0
                                  ? AppColors.primary
                                  : AppColors.textSecondary,
                              fontWeight:
                                  unread > 0 ? FontWeight.w700 : FontWeight.w400,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isMine ? 'You: $preview' : preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: unread > 0
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                        fontWeight:
                            unread > 0 ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              if (unread > 0) ...[
                const SizedBox(width: 8),
                Container(
                  constraints: const BoxConstraints(minWidth: 24),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    unread > 9 ? '9+' : '$unread',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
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
