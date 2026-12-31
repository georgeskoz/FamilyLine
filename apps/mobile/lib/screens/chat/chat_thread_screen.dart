import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/friendly_errors.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
import '../../models/call_session_model.dart';
import '../../models/chat_message_model.dart';
import '../../models/family_member_model.dart';
import '../../models/report_model.dart';
import '../../providers/call_provider.dart';
import '../../providers/chat_provider.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../../providers/safety_provider.dart';
import '../../services/auth_service.dart';
import '../../services/call_permissions.dart';
import '../../services/firestore_service.dart';
import '../../services/storage_service.dart';
import '../../widgets/safety_actions.dart';
import 'widgets/chat_avatar.dart';
import 'widgets/chat_composer.dart';

class ChatThreadScreen extends ConsumerStatefulWidget {
  const ChatThreadScreen({
    super.key,
    required this.peerUid,
    this.peerName,
    this.peerPhoto,
    this.groupId,
    this.highlightMessageId,
  });

  final String peerUid;
  final String? peerName;
  final String? peerPhoto;
  final String? groupId;
  final String? highlightMessageId;

  @override
  ConsumerState<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends ConsumerState<ChatThreadScreen> {
  ProviderSubscription<AsyncValue<List<ChatMessageModel>>>? _messagesSub;
  final _scrollController = ScrollController();
  final Map<String, GlobalKey> _messageKeys = {};
  ChatReplyTo? _replyTo;
  String? _jumpTargetId;

  @override
  void initState() {
    super.initState();
    _jumpTargetId = widget.highlightMessageId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final uid = ref.read(authStateProvider).valueOrNull?.uid ?? '';
      if (uid.isEmpty) return;
      _messagesSub = ref.listenManual(
        chatMessagesProvider(_conversationIdFor(uid)),
        (_, next) {
          final messages = next.valueOrNull;
          if (messages != null) _markRead(messages);
          if (_jumpTargetId != null && messages != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _scrollToMessage(_jumpTargetId!);
              _jumpTargetId = null;
            });
          }
        },
        fireImmediately: true,
      );
    });
  }

  @override
  void dispose() {
    _messagesSub?.close();
    _scrollController.dispose();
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
    return l10n.familyMember;
  }

  String _peerDisplayPhoto(FamilyMemberModel? member) {
    final current = member?.photoURL ?? '';
    return current.isNotEmpty ? current : widget.peerPhoto?.trim() ?? '';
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
    } catch (_) {}
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _sendText(String text, ChatReplyTo? replyTo) async {
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    final groupId = user == null ? null : _resolveGroupId(user.uid);
    if (user == null) return;
    if (groupId == null) {
      _showError(l10n.joinAFamilyFirstThenYou);
      return;
    }
    final members = ref.read(groupMembersProvider).valueOrNull ?? const [];
    final peer = _findPeer(members);
    await ref.read(firestoreServiceProvider).sendDirectMessage(
          senderUid: user.uid,
          senderName: profile?.displayName.isNotEmpty == true
              ? profile!.displayName
              : (user.displayName ?? 'You'),
          senderPhoto: profile?.photoURL ?? user.photoURL ?? '',
          recipientUid: widget.peerUid,
          recipientName: _peerDisplayName(uid: user.uid, member: peer),
          recipientPhoto: _peerDisplayPhoto(peer),
          groupId: groupId,
          text: text,
          replyTo: replyTo,
        );
  }

  Future<void> _sendMedia({
    required ChatMessageType type,
    required File file,
    required String extension,
    required String messageId,
    int duration = 0,
    String? thumbnailUrl,
    ChatReplyTo? replyTo,
  }) async {
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    final groupId = user == null ? null : _resolveGroupId(user.uid);
    if (user == null) return;
    if (groupId == null) {
      _showError(l10n.joinAFamilyFirstThenYou);
      return;
    }
    final conversationId = _conversationIdFor(user.uid);
    final storage = ref.read(storageServiceProvider);
    late final String url;
    if (type == ChatMessageType.voice) {
      url = await storage.uploadChatVoice(
        chatId: conversationId,
        messageId: messageId,
        file: file,
      );
    } else {
      url = await storage.uploadChatMedia(
        chatId: conversationId,
        messageId: messageId,
        file: file,
        extension: extension,
      );
    }
    final members = ref.read(groupMembersProvider).valueOrNull ?? const [];
    final peer = _findPeer(members);
    await ref.read(firestoreServiceProvider).sendDirectMessage(
          senderUid: user.uid,
          senderName: profile?.displayName.isNotEmpty == true
              ? profile!.displayName
              : (user.displayName ?? 'You'),
          senderPhoto: profile?.photoURL ?? user.photoURL ?? '',
          recipientUid: widget.peerUid,
          recipientName: _peerDisplayName(uid: user.uid, member: peer),
          recipientPhoto: _peerDisplayPhoto(peer),
          groupId: groupId,
          type: type,
          url: url,
          thumbnailUrl: thumbnailUrl ?? '',
          duration: duration,
          replyTo: replyTo,
          messageId: messageId,
        );
  }

  void _scrollToMessage(String messageId) {
    final key = _messageKeys[messageId];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 350),
        alignment: 0.4,
      );
    }
  }

  Future<void> _call(CallType type) async {
    final member = _findPeer(
      ref.read(groupMembersProvider).valueOrNull ?? const [],
    );
    if (member == null) {
      _showError(l10n.theyreInAnotherFamilyChooseThatFamily);
      return;
    }

    // ignore: avoid_print
    print('[ChatThread] call tapped type=${type.name}');
    try {
      final granted = await requestCallMediaPermissions(
        video: type == CallType.video,
      );
      // ignore: avoid_print
      print('[ChatThread] media permissions granted=$granted');

      if (!granted) {
        if (mounted) await showCallPermissionDeniedDialog(context);
        return;
      }

      await ref.read(callQueueProvider.notifier).startDirectCall(
            member: member,
            type: type,
          );
      final active = ref.read(activeCallProvider);
      if (active != null && mounted) {
        context.push('/call/${active.id}?role=caller');
      }
    } catch (e, stack) {
      // ignore: avoid_print
      print('Call error: $e');
      // ignore: avoid_print
      print('Stack: $stack');
      if (mounted) {
        showCallErrorDialog(context, e);
      }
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
    final relativePhoto = ref.watch(relativePhotoProvider(widget.peerUid));
    final peerPhoto =
        relativePhoto.isNotEmpty ? relativePhoto : _peerDisplayPhoto(peerMember);
    final isBlocked = ref.watch(blockedUidsProvider).contains(widget.peerUid);
    final canCall = peerMember != null && !isBlocked;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            ChatAvatar(name: peerName, photoUrl: peerPhoto, radius: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(peerName, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        actions: [
          if (canCall) ...[
            IconButton(
              tooltip: l10n.voiceCall,
              onPressed: () => _call(CallType.voice),
              icon: const Icon(Icons.phone, color: AppColors.voiceCall),
            ),
            IconButton(
              tooltip: l10n.videoCall,
              onPressed: () => _call(CallType.video),
              icon: const Icon(Icons.videocam, color: AppColors.videoCall),
            ),
          ],
          SafetyMenu(
            target: ReportTarget.person(
              uid: widget.peerUid,
              name: peerName,
              groupId: _resolveGroupId(uid) ?? '',
            ),
          ),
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
                    l10n.weCouldntLoadTheseMessagesPlease,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
              ),
              data: (messages) {
                if (messages.isEmpty) {
                  return Center(
                    child: Text(
                      l10n.sayHelloTo(peerName),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  );
                }
                final items = messages.reversed.toList();
                return ListView.builder(
                  controller: _scrollController,
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  itemCount: items.length,
                  itemBuilder: (_, index) {
                    final message = items[index];
                    final previous =
                        index + 1 < items.length ? items[index + 1] : null;
                    final showStamp = previous == null ||
                        message.createdAt - previous.createdAt > 5 * 60 * 1000;
                    final key = _messageKeys.putIfAbsent(
                      message.id,
                      () => GlobalKey(),
                    );
                    return KeyedSubtree(
                      key: key,
                      child: ChatMessageBubble(
                        message: message,
                        isMine: message.isMine(uid),
                        showStamp: showStamp,
                        selfUid: uid,
                        onReply: () => setState(() {
                          _replyTo = ChatReplyTo(
                            messageId: message.id,
                            senderName: message.isMine(uid) ? 'You' : peerName,
                            preview: message.previewText,
                          );
                        }),
                        onReact: (emoji) async {
                          await ref
                              .read(firestoreServiceProvider)
                              .toggleMessageReaction(
                                conversationId: conversationId,
                                messageId: message.id,
                                emoji: emoji,
                                uid: uid,
                              );
                        },
                        onJumpToReply: _scrollToMessage,
                        onReport: message.isMine(uid)
                            ? null
                            : () => reportContent(
                                  this.context,
                                  ReportTarget(
                                    type: ReportType.message,
                                    id: message.id,
                                    personUid: widget.peerUid,
                                    personName: peerName,
                                    groupId: _resolveGroupId(uid) ?? '',
                                    text: message.text,
                                    mediaUrl: message.url,
                                    mediaType: message.url.isEmpty ? '' : message.type.name,
                                  ),
                                ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (isBlocked)
            _BlockedBar(
              name: peerName,
              onUnblock: () => unblockPerson(context, widget.peerUid, peerName),
            )
          else ChatComposerBar(
            replyTo: _replyTo,
            onCancelReply: () => setState(() => _replyTo = null),
            onSendText: (text, reply) async {
              try {
                await _sendText(text, reply);
                if (mounted) setState(() => _replyTo = null);
              } catch (err) {
                _showError(friendlyError(err, fallback: l10n.thatDidntSendPleaseTryAgain));
                rethrow;
              }
            },
            onSendMedia: ({
              required type,
              required file,
              required extension,
              required messageId,
              duration = 0,
              thumbnailUrl,
              replyTo,
            }) async {
              try {
                await _sendMedia(
                  type: type,
                  file: file,
                  extension: extension,
                  messageId: messageId,
                  duration: duration,
                  thumbnailUrl: thumbnailUrl,
                  replyTo: replyTo,
                );
                if (mounted) setState(() => _replyTo = null);
              } catch (err) {
                _showError(friendlyError(err, fallback: l10n.thatDidntSendPleaseTryAgain));
                rethrow;
              }
            },
          ),
        ],
      ),
    );
  }
}

/// Takes the place of the message box while the other person is blocked.
class _BlockedBar extends StatelessWidget {
  const _BlockedBar({required this.name, required this.onUnblock});

  final String name;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Expanded(child: Text(l10n.youBlocked(name))),
              TextButton(onPressed: onUnblock, child: Text(l10n.unblock)),
            ],
          ),
        ),
      ),
    );
  }
}
