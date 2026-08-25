import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/constants.dart';
import '../../../core/theme.dart';
import '../../../models/family_member_model.dart';

class MemberCard extends StatelessWidget {
  const MemberCard({
    super.key,
    required this.member,
    required this.isSelf,
    required this.onVoiceCall,
    required this.onVideoCall,
    this.onMessage,
  });

  final FamilyMemberModel member;
  final bool isSelf;
  final VoidCallback onVoiceCall;
  final VoidCallback onVideoCall;
  final VoidCallback? onMessage;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            _Avatar(name: member.displayName, photoUrl: member.photoURL),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${member.displayName}${isSelf ? ' (You)' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      relationshipLabels[member.relationship] ?? 'Member',
                      style: const TextStyle(fontSize: 12, color: AppColors.primary),
                    ),
                  ),
                ],
              ),
            ),
            if (!isSelf) ...[
              if (onMessage != null)
                IconButton(
                  onPressed: onMessage,
                  icon: const Icon(Icons.chat_bubble_outline, color: AppColors.primary),
                  tooltip: 'Message',
                  iconSize: 26,
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
                ),
              IconButton(
                onPressed: onVoiceCall,
                icon: const Icon(Icons.phone, color: AppColors.voiceCall),
                tooltip: 'Voice call',
                iconSize: 26,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
              ),
              IconButton(
                onPressed: onVideoCall,
                icon: const Icon(Icons.videocam, color: AppColors.videoCall),
                tooltip: 'Video call',
                iconSize: 26,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
              ),
            ],
          ],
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
