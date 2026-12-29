import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../core/friendly_errors.dart';
import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import '../../../models/call_session_model.dart';
import '../../../providers/groups_provider.dart';
import '../../../providers/members_provider.dart';
import '../../../services/auth_service.dart';
import 'connect_requests_inbox.dart';
import 'doorbell_button.dart';
import 'family_call_button.dart';
import 'group_action_sheets.dart';
import 'group_switcher.dart';
import 'member_actions.dart';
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
                          ? l10n.chooseHowTheyreRelatedOnThe
                          : l10n.yourFamilyAdminWillChooseHow,
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                for (final member in entry.value)
                  MemberCard(
                    member: member,
                    onMessage: () => openChatWith(context, member),
                    onVoiceCall: () => callMember(context, member, CallType.voice),
                    onVideoCall: () => callMember(context, member, CallType.video),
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
