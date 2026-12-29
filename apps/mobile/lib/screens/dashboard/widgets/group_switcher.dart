import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../l10n/l10n.dart';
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
      error: (_, __) => Text(l10n.weCouldntLoadYourFamilies),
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
                          selected?.name ?? l10n.chooseAFamily,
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
                  Icon(Icons.expand_more, semanticLabel: l10n.changeFamily),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: selected == null
                        ? null
                        : () => showInviteFamilySheet(
                              context,
                              groupName: selected.name,
                              inviteCode: selected.inviteCode,
                            ),
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.person_add, size: 20),
                    label: Text(l10n.invite),
                  ),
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
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                l10n.yourFamilies,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
              ),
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
              title: Text(l10n.startAnotherFamily),
              onTap: () {
                Navigator.pop(ctx);
                showCreateGroupSheet(context, ref);
              },
            ),
            ListTile(
              leading: const Icon(Icons.login),
              title: Text(l10n.joinAFamilyWithACode),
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
