import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../models/call_session_model.dart';
import '../../../models/family_member_model.dart';
import '../../../providers/call_provider.dart';
import '../../../providers/members_provider.dart';
import '../../../services/auth_service.dart';
import 'family_call_button.dart';
import 'group_switcher.dart';
import 'member_card.dart';

class ContactList extends ConsumerWidget {
  const ContactList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final grouped = ref.watch(groupedMembersProvider);
    final selfUid = ref.watch(authStateProvider).valueOrNull?.uid;

    if (grouped.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('No family members in this group yet.')),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        const GroupSwitcher(),
        const SizedBox(height: 12),
        const FamilyCallButton(),
        const SizedBox(height: 16),
        for (final entry in grouped.entries) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8, top: 8),
            child: Text(
              entry.key,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
          ),
          for (final member in entry.value)
            MemberCard(
              member: member,
              isSelf: member.uid == selfUid,
              onVoiceCall: () => _call(ref, member, CallType.voice, context),
              onVideoCall: () => _call(ref, member, CallType.video, context),
            ),
        ],
      ],
    );
  }

  Future<void> _call(
    WidgetRef ref,
    FamilyMemberModel member,
    CallType type,
    BuildContext context,
  ) async {
    await ref.read(callQueueProvider.notifier).startDirectCall(
          member: member,
          type: type,
        );
    final active = ref.read(activeCallProvider);
    if (active != null && context.mounted) {
      context.push('/call/${active.id}');
    }
  }
}
