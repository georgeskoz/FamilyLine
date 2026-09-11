import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../models/chat_message_model.dart';
import '../../models/family_member_model.dart';
import '../../providers/call_provider.dart';
import '../../providers/chat_provider.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../../services/auth_service.dart';
import '../../services/call_permissions.dart';
import '../../services/firestore_service.dart';
import 'widgets/chat_avatar.dart';

class ChatThreadScreen extends ConsumerStatefulWidget {
  const ChatThreadScreen({
    super.key,
    required this.peerUid,
    this.peerName,
    this.peerPhoto,
    this.groupId,
  });

  final String peerUid;
  final String? peerName;
  final String? peerPhoto;
  final String? groupId;

  @override
  ConsumerState<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends ConsumerState<ChatThreadScreen> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  bool _sending = false;
  ProviderSubscription<AsyncValue<List<ChatMessageModel>>>? _messagesSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final uid = ref.read(authStateProvider).valueOrNull?.uid ?? '';
      if (uid.isEmpty) return;
      _messagesSub = ref.listenManual(
        chatMessagesProvider(_conversationIdFor(uid)),
        (_, next) {
          final messages = next.valueOrNull;
          if (messages != null) _markRead(messages);
        },
        fireImmediately: true,
      );
    });
  }

  @override
  void dispose() {
    _messagesSub?.close();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String get _selfUid => ref.read(authStateProvider).valueOrNull?.uid ?? '';

  String _conversationIdFor(String uid) => conversationIdFor(uid, widget.peerUid);

  FamilyMemberModel? _findPeer(List<FamilyMemberModel> members) {
    for (final member in members) {
      if (member.uid == widget.peerUid) return member;
    }
    return null;
  }

  String _peerDisplayName({
    required String uid,
    required FamilyMemberModel? member,
  }) {
    final fromQuery = widget.peerName?.trim();
    if (fromQuery != null && fromQuery.isNotEmpty) return fromQuery;
    if (member != null && member.displayName.isNotEmpty) {
      return member.displayName;
    }
    final conversations = ref.read(conversationsProvider).valueOrNull ?? const [];
    final conversationId = _conversationIdFor(uid);
    for (final conversation in conversations) {
      if (conversation.id == conversationId) {
        return conversation.otherName(uid);
      }
    }
    return 'Family member';
  }

  String _peerDisplayPhoto(FamilyMemberModel? member) {
    final fromQuery = widget.peerPhoto?.trim();
    if (fromQuery != null && fromQuery.isNotEmpty) return fromQuery;
    return member?.photoURL ?? '';
  }

  String? _resolveGroupId(String uid) {
    final fromQuery = widget.groupId?.trim();
    if (fromQuery != null && fromQuery.isNotEmpty) return fromQuery;
    final selected = ref.read(selectedGroupProvider)?.id;
    if (selected != null) return selected;
    final conversations = ref.read(conversationsProvider).valueOrNull ?? const [];
    final conversationId = _conversationIdFor(uid);
    for (final conversation in conversations) {
      if (conversation.id == conversationId) return conversation.groupId;
    }
    return null;
  }

  Future<void> _markRead(List<ChatMessageModel> messages) async {
    final uid = _selfUid;
    if (uid.isEmpty) return;
    try {
      await ref.read(firestoreServiceProvider).markConversationRead(
            conversationId: _conversationIdFor(uid),
            uid: uid,
            messages: messages,
          );
    } catch (_) {
      // Read receipts are best-effort; keep the thread usable if this fails.
    }
  }

  Future<void> _send() async {
    final text = _controller.text;
    if (text.trim().isEmpty || _sending) return;

    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    final groupId = user == null ? null : _resolveGroupId(user.uid);
    if (user == null) return;
    if (groupId == null) {
      _showError('Join a family group to send private messages.');
      return;
    }

    setState(() => _sending = true);
    try {
      await ref.read(firestoreServiceProvider).sendDirectMessage(
            senderUid: user.uid,
            senderName: profile?.displayName.isNotEmpty == true
                ? profile!.displayName
                : (user.displayName ?? 'You'),
            senderPhoto: profile?.photoURL ?? user.photoURL ?? '',
            recipientUid: widget.peerUid,
            recipientName: _peerDisplayName(
              uid: user.uid,
              member: _findPeer(
                ref.read(groupMembersProvider).valueOrNull ?? const [],
              ),
            ),
            recipientPhoto: _peerDisplayPhoto(
              _findPeer(ref.read(groupMembersProvider).valueOrNull ?? const []),
            ),
            groupId: groupId,
            text: text,
          );
      _controller.clear();
      _focusNode.requestFocus();
    } catch (err) {
      _showError(err.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _call(CallType type) async {
    final member = _findPeer(
      ref.read(groupMembersProvider).valueOrNull ?? const [],
    );
    if (member == null) {
      _showError('You can only call people in your current family group.');
      return;
    }
    final granted = await ensureCallMediaPermissions(context);
    if (!granted) return;
    try {
      await ref.read(callQueueProvider.notifier).startDirectCall(
            member: member,
            type: type,
          );
      final active = ref.read(activeCallProvider);
      if (active != null && mounted) {
        context.push('/call/${active.id}');
      }
    } catch (e) {
      if (mounted) showCallErrorDialog(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(authStateProvider).valueOrNull?.uid ?? '';
    final members = ref.watch(groupMembersProvider).valueOrNull ?? const [];
    final peerMember = _findPeer(members);
    final conversationId = _conversationIdFor(uid);
    final messagesAsync = ref.watch(chatMessagesProvider(conversationId));
    final peerName = _peerDisplayName(uid: uid, member: peerMember);
    final peerPhoto = _peerDisplayPhoto(peerMember);
    final canCall = peerMember != null;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            ChatAvatar(name: peerName, photoUrl: peerPhoto, radius: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                peerName,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if (canCall) ...[
            IconButton(
              tooltip: 'Voice call',
              onPressed: () => _call(CallType.voice),
              icon: const Icon(Icons.phone, color: AppColors.voiceCall),
            ),
            IconButton(
              tooltip: 'Video call',
              onPressed: () => _call(CallType.video),
              icon: const Icon(Icons.videocam, color: AppColors.videoCall),
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: messagesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Could not load this conversation.\n$err',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
              ),
              data: (messages) {
                if (messages.isEmpty) {
                  return _EmptyThread(peerName: peerName);
                }
                final items = messages.reversed.toList();
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  itemCount: items.length,
                  itemBuilder: (_, index) {
                    final message = items[index];
                    final previous =
                        index + 1 < items.length ? items[index + 1] : null;
                    final showStamp = previous == null ||
                        message.createdAt - previous.createdAt > 5 * 60 * 1000;
                    return _MessageBubble(
                      message: message,
                      isMine: message.isMine(uid),
                      showStamp: showStamp,
                    );
                  },
                );
              },
            ),
          ),
          _Composer(
            controller: _controller,
            focusNode: _focusNode,
            sending: _sending,
            onSend: _send,
          ),
        ],
      ),
    );
  }
}

class _EmptyThread extends StatelessWidget {
  const _EmptyThread({required this.peerName});

  final String peerName;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.forum_outlined,
              size: 48,
              color: AppColors.primary.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 12),
            Text(
              'Say hello to $peerName',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 6),
            const Text(
              'This conversation is private to the two of you.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.isMine,
    required this.showStamp,
  });

  final ChatMessageModel message;
  final bool isMine;
  final bool showStamp;

  @override
  Widget build(BuildContext context) {
    final time = DateFormat.jm().format(
      DateTime.fromMillisecondsSinceEpoch(message.createdAt),
    );
    final align = isMine ? Alignment.centerRight : Alignment.centerLeft;
    final color = isMine ? AppColors.primary : Colors.white;
    final textColor = isMine ? Colors.white : AppColors.textPrimary;

    return Align(
      alignment: align,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(
            crossAxisAlignment:
                isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (showStamp)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    DateFormat('MMM d, h:mm a').format(
                      DateTime.fromMillisecondsSinceEpoch(message.createdAt),
                    ),
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(isMine ? 16 : 4),
                    bottomRight: Radius.circular(isMine ? 4 : 16),
                  ),
                  border: isMine
                      ? null
                      : Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Text(
                  message.text,
                  style: TextStyle(color: textColor, fontSize: 16, height: 1.3),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isMine ? (message.read ? 'Read · $time' : 'Sent · $time') : time,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: maxChatMessageLength,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  decoration: const InputDecoration(
                    hintText: 'Message',
                    counterText: '',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: sending ? null : onSend,
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 48),
                ),
                icon: sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
