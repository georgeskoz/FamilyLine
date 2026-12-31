import 'package:flutter/material.dart';

import '../../../core/constants.dart';
import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import '../../../models/call_session_model.dart';
import '../../../models/family_member_model.dart';
import 'member_actions.dart';
import 'member_photo.dart';

/// How a person is related, as Home shows it. Empty for someone new.
String _relationLabel(FamilyMemberModel member) {
  if (member.relationshipPending == true) return '';
  return member.relationship == Relationship.admin
      ? l10n.groupAdmin
      : relationshipChoiceLabels[member.relationship] ?? '';
}

/// The photo wall: everyone in rows, as many across as fit.
class MemberWall extends StatelessWidget {
  const MemberWall({super.key, required this.members, required this.unread});

  final List<FamilyMemberModel> members;

  /// New messages from each person, by uid.
  final Map<String, int> unread;

  static const _gap = 14.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final across = (box.maxWidth / 240).floor().clamp(2, 5);
        return Column(
          children: [
            for (var start = 0; start < members.length; start += across)
              Padding(
                padding: const EdgeInsets.only(bottom: _gap),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = start; i < start + across; i++) ...[
                        if (i > start) const SizedBox(width: _gap),
                        Expanded(
                          child: i < members.length
                              ? MemberTile(
                                  member: members[i],
                                  unread: unread[members[i].uid] ?? 0,
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A big photo of one person. The green button calls them; a tap anywhere else
/// opens every way to reach them.
class MemberTile extends StatelessWidget {
  const MemberTile({super.key, required this.member, this.unread = 0});

  final FamilyMemberModel member;
  final int unread;

  static const _photoHeight = 158.0;

  @override
  Widget build(BuildContext context) {
    final relation = _relationLabel(member);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.10),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showMemberSheet(context, member),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: _photoHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MemberPhoto(member: member, initialsSize: 52),
                    if (unread > 0)
                      Positioned(
                        top: 10,
                        left: 10,
                        right: 10,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _NewMessages(count: unread),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            member.displayName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (relation.isNotEmpty)
                            Text(
                              relation,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                height: 1.25,
                                color: AppColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: () => callMember(context, member, CallType.voice),
                      tooltip: l10n.callName(member.displayName),
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.softGreen,
                        foregroundColor: AppColors.voiceCallText,
                        fixedSize: const Size(48, 48),
                      ),
                      icon: const Icon(Icons.phone, size: 24),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NewMessages extends StatelessWidget {
  const _NewMessages({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(14),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          l10n.newMessagesCount(count),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
        ),
      ),
    );
  }
}

/// Every way to reach one person.
Future<void> showMemberSheet(BuildContext context, FamilyMemberModel member) {
  return showSheetThenAct(context, (_) => _MemberSheet(member: member));
}

class _MemberSheet extends StatelessWidget {
  const _MemberSheet({required this.member});

  final FamilyMemberModel member;

  @override
  Widget build(BuildContext context) {
    void finish(SheetAction action) => Navigator.pop(context, action);
    final relation = _relationLabel(member);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 28, 16, 28 + MediaQuery.viewPaddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipOval(
            child: SizedBox.square(
              dimension: 120,
              child: MemberPhoto(member: member, initialsSize: 44),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            member.displayName,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          if (relation.isNotEmpty)
            Text(
              relation,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, color: AppColors.textSecondary),
            ),
          const SizedBox(height: 20),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BigAction(
                  icon: Icons.phone,
                  label: l10n.call,
                  semanticsLabel: l10n.callName(member.displayName),
                  color: AppColors.voiceCallText,
                  onPressed: () =>
                      finish((screen) => callMember(screen, member, CallType.voice)),
                ),
                const SizedBox(width: 10),
                _BigAction(
                  icon: Icons.videocam,
                  label: l10n.video,
                  semanticsLabel: l10n.videoCallName(member.displayName),
                  color: AppColors.videoCall,
                  onPressed: () =>
                      finish((screen) => callMember(screen, member, CallType.video)),
                ),
                const SizedBox(width: 10),
                _BigAction(
                  icon: Icons.chat_bubble,
                  label: l10n.message,
                  semanticsLabel: l10n.messageName(member.displayName),
                  color: AppColors.primary,
                  onPressed: () => finish((screen) => openChatWith(screen, member)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BigAction extends StatelessWidget {
  const _BigAction({
    required this.icon,
    required this.label,
    required this.semanticsLabel,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final String semanticsLabel;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 84),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 30),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                semanticsLabel: semanticsLabel,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
