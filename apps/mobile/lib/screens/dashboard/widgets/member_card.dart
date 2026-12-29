import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/constants.dart';
import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import '../../../models/family_member_model.dart';

class MemberCard extends StatelessWidget {
  const MemberCard({
    super.key,
    required this.member,
    required this.onVoiceCall,
    required this.onVideoCall,
    this.onMessage,
  });

  final FamilyMemberModel member;
  final VoidCallback onVoiceCall;
  final VoidCallback onVideoCall;
  final VoidCallback? onMessage;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          children: [
            Row(
              children: [
                _Avatar(name: member.displayName, photoUrl: member.photoURL),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    member.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                if (onMessage != null) _ContactAction(
                  icon: Icons.chat_bubble,
                  label: l10n.message,
                  color: AppColors.primary,
                  semanticsLabel: l10n.messageName(member.displayName),
                  onPressed: onMessage!,
                ),
                _ContactAction(
                  icon: Icons.phone,
                  label: l10n.call,
                  color: AppColors.voiceCallText,
                  semanticsLabel: l10n.callName(member.displayName),
                  onPressed: onVoiceCall,
                ),
                _ContactAction(
                  icon: Icons.videocam,
                  label: l10n.video,
                  color: AppColors.videoCall,
                  semanticsLabel: l10n.videoCallName(member.displayName),
                  onPressed: onVideoCall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ContactAction extends StatelessWidget {
  const _ContactAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.semanticsLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final Color color;
  final String semanticsLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: TextButton.icon(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: color,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 4),
        ),
        icon: Icon(icon, size: 22),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            semanticsLabel: semanticsLabel,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, this.photoUrl});

  final String name;
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final initials = initialsFromName(name);
    if (photoUrl != null && photoUrl!.isNotEmpty) {
      return CircleAvatar(
        radius: 24,
        backgroundImage: CachedNetworkImageProvider(photoUrl!),
      );
    }
    return CircleAvatar(
      radius: 24,
      backgroundColor: AppColors.accent.withValues(alpha: 0.3),
      child: Text(initials, style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }
}
