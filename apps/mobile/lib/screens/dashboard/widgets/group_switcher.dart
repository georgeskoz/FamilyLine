import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../models/family_group_model.dart';
import '../../../providers/groups_provider.dart';
import 'group_action_sheets.dart';

class GroupSwitcher extends ConsumerWidget {
  const GroupSwitcher({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(userGroupsProvider);
    final selected = ref.watch(selectedGroupProvider);

    return groupsAsync.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, __) => const Text('Could not load groups'),
      data: (groups) {
        if (groups.isEmpty) {
          return const SizedBox.shrink();
        }

        return InkWell(
          onTap: () => _showPicker(context, ref, groups, selected),
          borderRadius: BorderRadius.circular(12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selected?.name ?? 'Select group',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          formatGroupRosterCount(selected?.memberUids ?? []),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: selected == null
                        ? null
                        : () => showInviteFamilySheet(
                              context,
                              groupName: selected.name,
                              inviteCode: selected.inviteCode,
                            ),
                    child: const Text('Invite'),
                  ),
                  const Icon(Icons.expand_more),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showPicker(
    BuildContext context,
    WidgetRef ref,
    List<FamilyGroupModel> groups,
    FamilyGroupModel? selected,
  ) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Switch Family Group', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            for (final group in groups)
              ListTile(
                leading: const Icon(Icons.groups),
                title: Text(group.name),
                subtitle: Text(formatGroupRosterCount(group.memberUids)),
                trailing: group.id == selected?.id ? const Icon(Icons.check) : null,
                onTap: () {
                  ref.read(selectedGroupIdProvider.notifier).state = group.id;
                  Navigator.pop(ctx);
                },
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Create another group'),
              onTap: () {
                Navigator.pop(ctx);
                showCreateGroupSheet(context, ref);
              },
            ),
            ListTile(
              leading: const Icon(Icons.login),
              title: const Text('Join with invite code'),
              onTap: () {
                Navigator.pop(ctx);
                showJoinGroupSheet(context, ref);
              },
            ),
          ],
        ),
      ),
    );
  }
}
