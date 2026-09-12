import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/theme.dart';
import '../../../models/call_session_model.dart';
import '../../../models/family_member_model.dart';
import '../../../providers/call_provider.dart';
import '../../../providers/groups_provider.dart';
import '../../../providers/members_provider.dart';
import '../../../services/auth_service.dart';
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
    final grouped = ref.watch(groupedMembersProvider);
    final selfUid = ref.watch(authStateProvider).valueOrNull?.uid;
    final selectedGroup = ref.watch(selectedGroupProvider);

    return groupsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            'Could not load your family groups.',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(err.toString(), style: const TextStyle(color: AppColors.danger)),
          const SizedBox(height: 16),
          _GroupStartActions(onCreate: () => showCreateGroupSheet(context, ref)),
        ],
      ),
      data: (groups) {
        if (groups.isEmpty) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              const SizedBox(height: 24),
              Icon(Icons.groups_outlined, size: 56, color: AppColors.primary.withValues(alpha: 0.4)),
              const SizedBox(height: 16),
              Text(
                'Create your first family group',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Start a new group or join one with an invite code from your family admin.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () => showCreateGroupSheet(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('Create Family Group'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => showJoinGroupSheet(context, ref),
                icon: const Icon(Icons.login),
                label: const Text('Join a Group'),
              ),
            ],
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            const GroupSwitcher(),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => showJoinGroupSheet(context, ref),
                    icon: const Icon(Icons.login),
                    label: const Text('Join'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => showCreateGroupSheet(context, ref),
                    icon: const Icon(Icons.add),
                    label: const Text('Create'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const ConnectRequestsInbox(),
            const SizedBox(height: 4),
            const DoorbellButton(),
            const SizedBox(height: 12),
            const FamilyCallButton(),
            const SizedBox(height: 12),
            if (grouped.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('No family members in this group yet.')),
              )
            else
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
                    onMessage: () => _openChat(ref, member, context),
                    onVoiceCall: () => _call(ref, member, CallType.voice, context),
                    onVideoCall: () => _call(ref, member, CallType.video, context),
                  ),
              ],
            const SizedBox(height: 16),
            if (selectedGroup != null)
              OutlinedButton.icon(
                onPressed: () => showConnectFamiliesSheet(context, ref),
                icon: const Icon(Icons.link),
                label: const Text('Connect Families'),
              ),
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
      final cameraStatus = await Permission.camera.request();
      final micStatus = await Permission.microphone.request();
      // ignore: avoid_print
      print('[ContactList] camera=$cameraStatus mic=$micStatus');

      if (cameraStatus.isDenied || micStatus.isDenied) {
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
            title: const Text('Call Error'),
            content: Text('$e'),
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

class _GroupStartActions extends StatelessWidget {
  const _GroupStartActions({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onCreate,
      child: const Text('Create Family Group'),
    );
  }
}
