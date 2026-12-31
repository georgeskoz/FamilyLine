import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import '../../../models/family_group_model.dart';
import 'group_action_sheets.dart';
import 'group_switcher.dart';

/// The family showing on Home, which a tap changes, and the way to invite.
class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key, required this.groups, required this.selected});

  final List<FamilyGroupModel> groups;
  final FamilyGroupModel? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = this.selected;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showFamilyPicker(context, ref, groups, selected),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          selected?.name ?? l10n.chooseAFamily,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.expand_more, size: 28, semanticLabel: l10n.changeFamily),
                    ],
                  ),
                  Text(
                    formatGroupRosterCount(selected?.memberUids ?? []),
                    style: const TextStyle(fontSize: 15, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        FilledButton.icon(
          onPressed: selected == null
              ? null
              : () => showInviteFamilySheet(
                    context,
                    groupName: selected.name,
                    inviteCode: selected.inviteCode,
                  ),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.softBlue,
            foregroundColor: AppColors.primary,
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          icon: const Icon(Icons.person_add, size: 22),
          label: Text(l10n.invite),
        ),
      ],
    );
  }
}
