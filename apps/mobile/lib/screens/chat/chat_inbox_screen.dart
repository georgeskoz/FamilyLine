import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../core/friendly_errors.dart';
import '../../core/profile_image.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
import '../../models/chat_message_model.dart';
import '../../models/conversation_model.dart';
import '../../models/family_member_model.dart';
import '../../providers/chat_provider.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import 'widgets/chat_avatar.dart';

class ChatInboxScreen extends ConsumerStatefulWidget {
  const ChatInboxScreen({super.key});

  @override
  ConsumerState<ChatInboxScreen> createState() => _ChatInboxScreenState();
}

class _ChatInboxScreenState extends ConsumerState<ChatInboxScreen> {
  bool _archivedExpanded = false;

  @override
  Widget build(BuildContext context) {
    final conversationsAsync = ref.watch(conversationsProvider);
    final uid = ref.watch(authStateProvider).valueOrNull?.uid ?? '';
    final members = ref.watch(groupMembersProvider).valueOrNull ?? const [];
    final otherMembers = members.where((m) => m.uid != uid).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.messages),
        actions: [
          IconButton(
            tooltip: l10n.search,
            onPressed: uid.isEmpty
                ? null
                : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ChatSearchScreen(selfUid: uid),
                      ),
                    ),
            icon: const Icon(Icons.search),
          ),
        ],
      ),
      body: conversationsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              friendlyError(
                err,
                fallback: l10n.weCouldntLoadYourMessagesPlease,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (conversations) {
          final active = conversations
              .where((c) => !c.isArchivedFor(uid))
              .toList();
          final archived = conversations
              .where((c) => c.isArchivedFor(uid))
              .toList();

          if (conversations.isEmpty) {
            return _EmptyInbox(
              canStart: otherMembers.isNotEmpty,
              onNewMessage: () =>
                  _openNewMessageSheet(context, ref, otherMembers),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              for (final conversation in active) ...[
                _SwipeConversationTile(
                  conversation: conversation,
                  selfUid: uid,
                  archived: false,
                  onTap: () => _openThread(
                    context,
                    ref,
                    peerUid: conversation.otherUid(uid),
                    peerName: conversation.otherName(uid),
                    peerPhoto: conversation.otherPhoto(uid),
                    groupId: conversation.groupId,
                  ),
                  onArchiveChanged: (value) async {
                    await ref.read(firestoreServiceProvider).setConversationArchived(
                          conversationId: conversation.id,
                          uid: uid,
                          archived: value,
                        );
                  },
                ),
                const SizedBox(height: 8),
              ],
              if (archived.isNotEmpty) ...[
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.archive_outlined, color: AppColors.primary),
                  title: Text(
                    l10n.archivedChats(archived.length),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  trailing: Icon(
                    _archivedExpanded
                        ? Icons.expand_less
                        : Icons.expand_more,
                  ),
                  onTap: () =>
                      setState(() => _archivedExpanded = !_archivedExpanded),
                ),
                if (_archivedExpanded)
                  for (final conversation in archived) ...[
                    _SwipeConversationTile(
                      conversation: conversation,
                      selfUid: uid,
                      archived: true,
                      onTap: () => _openThread(
                        context,
                        ref,
                        peerUid: conversation.otherUid(uid),
                        peerName: conversation.otherName(uid),
                        peerPhoto: conversation.otherPhoto(uid),
                        groupId: conversation.groupId,
                      ),
                      onArchiveChanged: (value) async {
                        await ref
                            .read(firestoreServiceProvider)
                            .setConversationArchived(
                              conversationId: conversation.id,
                              uid: uid,
                              archived: value,
                            );
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
              ],
            ],
          );
        },
      ),
      floatingActionButton:
          otherMembers.isEmpty || (conversationsAsync.valueOrNull ?? const []).isEmpty
              ? null
              : FloatingActionButton.extended(
                  onPressed: () =>
                      _openNewMessageSheet(context, ref, otherMembers),
                  icon: const Icon(Icons.edit),
                  label: Text(l10n.newMessage),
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
                l10n.whoDoYouWantToMessage,
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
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
    String? messageId,
  }) {
    final selectedGroupId = groupId ?? ref.read(selectedGroupProvider)?.id;
    final uri = Uri(
      path: '/conversation/$peerUid',
      queryParameters: {
        'name': peerName,
        if (linkablePhoto(peerPhoto).isNotEmpty) 'photo': peerPhoto,
        if (selectedGroupId != null) 'groupId': selectedGroupId,
        if (messageId != null) 'messageId': messageId,
      },
    );
    context.push(uri.toString());
  }
}

class _SwipeConversationTile extends StatelessWidget {
  const _SwipeConversationTile({
    required this.conversation,
    required this.selfUid,
    required this.archived,
    required this.onTap,
    required this.onArchiveChanged,
  });

  final ConversationModel conversation;
  final String selfUid;
  final bool archived;
  final VoidCallback onTap;
  final Future<void> Function(bool archived) onArchiveChanged;

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: ValueKey('conv-${conversation.id}-$archived'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          archived ? l10n.unarchive : l10n.archive,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      confirmDismiss: (_) async {
        await onArchiveChanged(!archived);
        return false;
      },
      child: _ConversationTile(
        conversation: conversation,
        selfUid: selfUid,
        archived: archived,
        onTap: onTap,
        onArchiveChanged: onArchiveChanged,
      ),
    );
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
              l10n.noMessagesYet,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              canStart
                  ? l10n.sendAPrivateNoteToSomeone
                  : l10n.whenSomeoneJoinsYourFamilyYou,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            if (canStart) ...[
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: onNewMessage,
                icon: const Icon(Icons.edit_square),
                label: Text(l10n.sendAMessage),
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
    required this.archived,
    required this.onTap,
    required this.onArchiveChanged,
  });

  final ConversationModel conversation;
  final String selfUid;
  final bool archived;
  final VoidCallback onTap;
  final Future<void> Function(bool archived) onArchiveChanged;

  @override
  Widget build(BuildContext context) {
    final unread = conversation.unreadFor(selfUid);
    final name = conversation.otherName(selfUid);
    final preview = conversation.lastMessageText.trim().isEmpty
        ? l10n.noMessagesYet
        : savedChatText(conversation.lastMessageText);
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
          padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
          child: Row(
            children: [
              _PeerAvatar(conversation: conversation, selfUid: selfUid),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isMine ? l10n.youWrote(preview) : preview,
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
                    if (when.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        when,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (unread > 0) ...[
                const SizedBox(width: 8),
                Container(
                  constraints: const BoxConstraints(minWidth: 24),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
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
              PopupMenuButton<void>(
                tooltip: l10n.moreChoicesFor(name),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    onTap: () => onArchiveChanged(!archived),
                    child: Text(archived ? l10n.moveBackToMessages : l10n.archiveThisChat),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChatSearchHit {
  const ChatSearchHit({
    required this.conversation,
    required this.message,
  });

  final ConversationModel conversation;
  final ChatMessageModel message;
}

class ChatSearchScreen extends ConsumerStatefulWidget {
  const ChatSearchScreen({super.key, required this.selfUid});

  final String selfUid;

  @override
  ConsumerState<ChatSearchScreen> createState() => _ChatSearchScreenState();
}

class _ChatSearchScreenState extends ConsumerState<ChatSearchScreen> {
  final _controller = TextEditingController();
  bool _loading = false;
  List<ChatSearchHit> _hits = const [];
  List<ConversationModel> _nameMatches = const [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final q = query.trim().toLowerCase();
    final conversations =
        ref.read(conversationsProvider).valueOrNull ?? const [];
    if (q.isEmpty) {
      setState(() {
        _hits = const [];
        _nameMatches = const [];
      });
      return;
    }

    final nameMatches = conversations
        .where((c) => c.otherName(widget.selfUid).toLowerCase().contains(q))
        .toList();

    setState(() {
      _loading = true;
      _nameMatches = nameMatches;
    });

    final hits = <ChatSearchHit>[];
    for (final conversation in conversations) {
      final messages = await ref
          .read(firestoreServiceProvider)
          .searchMessagesInConversation(conversation.id);
      for (final message in messages) {
        if (message.text.toLowerCase().contains(q) ||
            message.previewText.toLowerCase().contains(q)) {
          hits.add(ChatSearchHit(conversation: conversation, message: message));
        }
      }
    }
    hits.sort((a, b) => b.message.createdAt.compareTo(a.message.createdAt));
    if (!mounted) return;
    setState(() {
      _hits = hits.take(40).toList();
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: l10n.searchChats,
            border: InputBorder.none,
          ),
          onChanged: (value) {
            // Debounce lightly via microtask chain.
            Future<void>.delayed(const Duration(milliseconds: 250), () {
              if (_controller.text == value) _search(value);
            });
          },
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_nameMatches.isNotEmpty) ...[
                  Text(
                    l10n.people,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  for (final c in _nameMatches)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: _PeerAvatar(conversation: c, selfUid: widget.selfUid),
                      title: Text(c.otherName(widget.selfUid)),
                      onTap: () {
                        final uri = Uri(
                          path: '/conversation/${c.otherUid(widget.selfUid)}',
                          queryParameters: {
                            'name': c.otherName(widget.selfUid),
                            if (linkablePhoto(c.otherPhoto(widget.selfUid)).isNotEmpty)
                              'photo': c.otherPhoto(widget.selfUid),
                            'groupId': c.groupId,
                          },
                        );
                        context.push(uri.toString());
                      },
                    ),
                  const SizedBox(height: 16),
                ],
                if (_hits.isNotEmpty) ...[
                  Text(
                    l10n.messages,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  for (final hit in _hits)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(hit.conversation.otherName(widget.selfUid)),
                      subtitle: Text(
                        savedChatText(hit.message.previewText),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () {
                        final c = hit.conversation;
                        final uri = Uri(
                          path: '/conversation/${c.otherUid(widget.selfUid)}',
                          queryParameters: {
                            'name': c.otherName(widget.selfUid),
                            if (linkablePhoto(c.otherPhoto(widget.selfUid)).isNotEmpty)
                              'photo': c.otherPhoto(widget.selfUid),
                            'groupId': c.groupId,
                            'messageId': hit.message.id,
                          },
                        );
                        context.push(uri.toString());
                      },
                    ),
                ],
                if (!_loading &&
                    _controller.text.trim().isNotEmpty &&
                    _nameMatches.isEmpty &&
                    _hits.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 40),
                    child: Center(
                      child: Text(
                        l10n.nothingFoundTryADifferentWord,
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// The other person's current picture, or the one saved with the chat when
/// they are no longer in one of this person's families.
class _PeerAvatar extends ConsumerWidget {
  const _PeerAvatar({required this.conversation, required this.selfUid});

  final ConversationModel conversation;
  final String selfUid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(relativePhotoProvider(conversation.otherUid(selfUid)));
    return ChatAvatar(
      name: conversation.otherName(selfUid),
      photoUrl: current.isNotEmpty ? current : conversation.otherPhoto(selfUid),
    );
  }
}
