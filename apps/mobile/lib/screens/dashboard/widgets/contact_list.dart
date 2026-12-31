import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../core/friendly_errors.dart';
import '../../../core/router.dart';
import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import '../../../models/family_member_model.dart';
import '../../../providers/chat_provider.dart';
import '../../../providers/groups_provider.dart';
import '../../../providers/members_provider.dart';
import '../../../services/auth_service.dart';
import 'connect_requests_inbox.dart';
import 'doorbell_button.dart';
import 'family_call_button.dart';
import 'group_action_sheets.dart';
import 'home_header.dart';
import 'member_tile.dart';

class ContactList extends ConsumerWidget {
  const ContactList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(userGroupsProvider);
    final membersAsync = ref.watch(groupMembersProvider);
    final grouped = ref.watch(groupedMembersProvider);
    final selfUid = ref.watch(authStateProvider).valueOrNull?.uid;
    final selectedGroup = ref.watch(selectedGroupProvider);
    final unread = ref.watch(unreadByPersonProvider);

    return groupsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const FamilyLineLogo(size: 32),
          const SizedBox(height: 24),
          Text(
            l10n.weCouldntLoadYourFamily,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            friendlyError(
              err,
              fallback: l10n.pleaseCheckYourInternetConnectionAnd,
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () => ref.invalidate(userGroupsProvider),
            child: Text(l10n.tryAgain),
          ),
        ],
      ),
      data: (groups) {
        if (groups.isEmpty) return const _WelcomeSteps();

        final isAdmin = selectedGroup != null && selectedGroup.adminUid == selfUid;
        // Closest relatives first, in the order the family call follows.
        List<FamilyMemberModel> people({required bool pending}) => [
              for (final entry in grouped.entries)
                if ((entry.key == pendingAssignmentLabel) == pending)
                  for (final member in entry.value)
                    if (member.uid != selfUid) member,
            ];
        final related = people(pending: false);
        final newcomers = people(pending: true);
        final alone = related.isEmpty && newcomers.isEmpty;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            HomeHeader(groups: groups, selected: selectedGroup),
            const SizedBox(height: 16),
            const ConnectRequestsInbox(),
            DoorbellButton(beside: alone ? null : const FamilyCallButton()),
            const SizedBox(height: 8),
            if (membersAsync.hasError)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  l10n.weCouldntLoadThePeopleIn,
                  textAlign: TextAlign.center,
                ),
              )
            else if (membersAsync.valueOrNull == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (alone)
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
              const SizedBox(height: 8),
              MemberWall(members: related, unread: unread),
              if (newcomers.isNotEmpty) ...[
                Text(
                  pendingAssignmentLabel,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  isAdmin
                      ? l10n.chooseHowTheyreRelatedOnThe
                      : l10n.yourFamilyAdminWillChooseHow,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                MemberWall(members: newcomers, unread: unread),
              ],
            ],
            if (isAdmin) ...[
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.link, color: AppColors.primary),
                  title: Text(l10n.linkAnotherFamily),
                  subtitle: Text(l10n.forExampleYourInLawsSo),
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
        const FamilyLineLogo(size: 32),
        const SizedBox(height: 24),
        Text(
          l10n.welcomeLetsFindYourFamily,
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
                Text(l10n.didSomeoneSendYouACode, style: heading),
                const SizedBox(height: 4),
                Text(l10n.yourFamilyIsAlreadyHereType),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => showJoinGroupSheet(context, ref),
                  child: Text(l10n.iHaveACode),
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
                Text(l10n.areYouTheFirstOneHere, style: heading),
                const SizedBox(height: 4),
                Text(l10n.startYourFamilyThenWellHelp),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => showCreateGroupSheet(context, ref),
                  child: Text(l10n.startANewFamily),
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
              l10n.itsJustYouSoFar,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.inviteYourFamilyAndTheyllShow,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: onInvite,
              icon: const Icon(Icons.person_add),
              label: Text(l10n.inviteSomeone),
            ),
          ],
        ),
      ),
    );
  }
}
