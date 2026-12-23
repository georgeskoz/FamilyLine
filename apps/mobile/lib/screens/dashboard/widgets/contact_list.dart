import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants.dart';
import '../../../core/friendly_errors.dart';
import '../../../core/theme.dart';
import '../../../models/call_session_model.dart';
import '../../../models/family_member_model.dart';
import '../../../providers/call_provider.dart';
import '../../../providers/groups_provider.dart';
import '../../../providers/members_provider.dart';
import '../../../services/auth_service.dart';
import '../../../services/call_diagnostics.dart';
import '../../../services/call_permissions.dart';
import 'connect_requests_inbox.dart';
import 'doorbell_button.dart';
import 'family_call_button.dart';
import 'group_action_sheets.dart';
import 'group_switcher.dart';
import 'member_card.dart';

class ContactList extends ConsumerWidget {
  const ContactList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(userGroupsProvider);
    final membersAsync = ref.watch(groupMembersProvider);
    final grouped = ref.watch(groupedMembersProvider);
    final selfUid = ref.watch(authStateProvider).valueOrNull?.uid;
    final selectedGroup = ref.watch(selectedGroupProvider);

    return groupsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            'We couldn’t load your family',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            friendlyError(
              err,
              fallback: 'Please check your internet connection and try again.',
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () => ref.invalidate(userGroupsProvider),
            child: const Text('Try again'),
          ),
        ],
      ),
      data: (groups) {
        if (groups.isEmpty) return const _WelcomeSteps();

        final isAdmin = selectedGroup != null && selectedGroup.adminUid == selfUid;
        final others = {
          for (final entry in grouped.entries)
            if (entry.value.any((m) => m.uid != selfUid))
              entry.key: entry.value.where((m) => m.uid != selfUid).toList(),
        };

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            const GroupSwitcher(),
            const SizedBox(height: 12),
            const ConnectRequestsInbox(),
            const DoorbellButton(),
            const SizedBox(height: 8),
            if (membersAsync.hasError)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'We couldn’t load the people in this family. Please try again in a moment.',
                  textAlign: TextAlign.center,
                ),
              )
            else if (membersAsync.valueOrNull == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (others.isEmpty)
              _JustYou(
                onInvite: selectedGroup == null
                    ? null
                    : () => showInviteFamilySheet(
                          context,
                          groupName: selectedGroup.name,
                          inviteCode: selectedGroup.inviteCode,
                        ),
              )
            else ...[
              for (final entry in others.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8, top: 12),
                  child: Text(
                    entry.key,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                if (entry.key == pendingAssignmentLabel)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      isAdmin
                          ? 'Choose how they’re related on the FamilyLine website, under Settings.'
                          : 'Your family admin will choose how they’re related.',
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                for (final member in entry.value)
                  MemberCard(
                    member: member,
                    onMessage: () => _openChat(ref, member, context),
                    onVoiceCall: () => _call(ref, member, CallType.voice, context),
                    onVideoCall: () => _call(ref, member, CallType.video, context),
                  ),
              ],
              const SizedBox(height: 12),
              const FamilyCallButton(),
            ],
            if (isAdmin) ...[
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.link, color: AppColors.primary),
                  title: const Text('Link another family'),
                  subtitle: const Text('For example your in-laws, so you can call each other'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showConnectFamiliesSheet(context, ref),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _call(
    WidgetRef ref,
    FamilyMemberModel member,
    CallType type,
    BuildContext context,
  ) async {
    // ignore: avoid_print
    print('[ContactList] call tapped type=${type.name} peer=${member.uid}');
    try {
      final granted = await requestCallMediaPermissions(
        video: type == CallType.video,
      );
      // ignore: avoid_print
      print('[ContactList] media permissions granted=$granted');

      if (!granted) {
        if (context.mounted) await showCallPermissionDeniedDialog(context);
        return;
      }

      await ref.read(callQueueProvider.notifier).startDirectCall(
            member: member,
            type: type,
          );
      final active = ref.read(activeCallProvider);
      if (active != null && context.mounted) {
        // Show Calling screen immediately; WebRTC starts there.
        context.push('/call/${active.id}?role=caller');
      }
    } catch (e, stack) {
      // ignore: avoid_print
      print('Call error: $e');
      // ignore: avoid_print
      print('Stack: $stack');
      if (context.mounted) {
        showDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('The call didn’t start'),
            content: Text(describeCallError(e)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    }
  }

  void _openChat(
    WidgetRef ref,
    FamilyMemberModel member,
    BuildContext context,
  ) {
    final groupId = ref.read(selectedGroupProvider)?.id;
    final uri = Uri(
      path: '/conversation/${member.uid}',
      queryParameters: {
        'name': member.displayName,
        if ((member.photoURL ?? '').isNotEmpty) 'photo': member.photoURL!,
        if (groupId != null) 'groupId': groupId,
      },
    );
    context.push(uri.toString());
  }
}

/// First screen for someone who isn't in a family yet: two clear choices.
class _WelcomeSteps extends ConsumerWidget {
  const _WelcomeSteps();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final heading = Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Text(
          'Welcome! Let’s find your family.',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Did someone send you a code?', style: heading),
                const SizedBox(height: 4),
                const Text('Your family is already here. Type the code to join them.'),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => showJoinGroupSheet(context, ref),
                  child: const Text('I have a code'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Are you the first one here?', style: heading),
                const SizedBox(height: 4),
                const Text('Start your family, then we’ll help you invite everyone.'),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => showCreateGroupSheet(context, ref),
                  child: const Text('Start a new family'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _JustYou extends StatelessWidget {
  const _JustYou({required this.onInvite});

  final VoidCallback? onInvite;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Text(
              'It’s just you so far',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Invite your family and they’ll show up here, ready to call or message.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: onInvite,
              icon: const Icon(Icons.person_add),
              label: const Text('Invite someone'),
            ),
          ],
        ),
      ),
    );
  }
}
