import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/friendly_errors.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
import '../../models/family_group_model.dart';
import '../../models/family_member_model.dart';
import '../../models/report_model.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../../providers/safety_provider.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../widgets/safety_actions.dart';

/// Everyone in one family. The admin can hand over the family or remove
/// someone here, and anyone can leave.
class FamilyPeopleScreen extends ConsumerWidget {
  const FamilyPeopleScreen({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(userGroupsProvider);
    final group = groupsAsync.valueOrNull?.where((g) => g.id == groupId).firstOrNull;
    if (group == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.people)),
        body: Center(
          child: groupsAsync.isLoading
              ? const CircularProgressIndicator()
              : Text(l10n.youreNotInThisFamilyAny),
        ),
      );
    }

    final uid = ref.watch(authStateProvider).valueOrNull?.uid;
    final isAdmin = group.adminUid == uid;
    final peopleAsync = ref.watch(familyPeopleProvider(groupId));
    final blocked = ref.watch(blockedUidsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(group.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (peopleAsync.hasError)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                l10n.weCouldntLoadThePeopleIn,
                textAlign: TextAlign.center,
              ),
            )
          else if (peopleAsync.valueOrNull case final people?) ...[
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (i, person) in _inOrder(people, group, uid).indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    _PersonTile(
                      person: person,
                      isSelf: person.uid == uid,
                      isAdmin: person.uid == group.adminUid,
                      onMakeAdmin: () => _makeAdmin(context, ref, group, person),
                      onRemove: () => _remove(context, ref, group, person),
                      canManage: isAdmin && person.uid != uid,
                      isBlocked: blocked.contains(person.uid),
                      onReport: () => reportContent(
                        context,
                        ReportTarget.person(
                          uid: person.uid,
                          name: person.displayName,
                          groupId: groupId,
                        ),
                      ),
                      onBlock: () => blocked.contains(person.uid)
                          ? unblockPerson(context, person.uid, person.displayName)
                          : blockPerson(context, person.uid, person.displayName),
                    ),
                  ],
                ],
              ),
            ),
            if (_linkedCount(group, people) case final linked when linked > 0)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  l10n.plusFromLinkedFamilies(linked == 1 ? l10n.n1Person : l10n.peopleCount(linked)),
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
          ] else
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
          const SizedBox(height: 28),
          OutlinedButton.icon(
            onPressed: () => startLeavingFamily(context, ref, group, closeScreen: true),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.dangerText,
              side: const BorderSide(color: AppColors.dangerText),
            ),
            icon: const Icon(Icons.logout),
            label: Text(l10n.leaveThisFamily),
          ),
        ],
      ),
    );
  }
}

/// People who are only on the family's list because another family is linked.
int _linkedCount(FamilyGroupModel group, List<FamilyMemberModel> people) {
  if (group.connectedGroupIds?.isEmpty ?? true) return 0;
  return group.memberUids.toSet().difference({for (final p in people) p.uid}).length;
}

/// You first, then the admin, then everyone else by name.
List<FamilyMemberModel> _inOrder(
  List<FamilyMemberModel> people,
  FamilyGroupModel group,
  String? selfUid,
) {
  int rank(FamilyMemberModel m) => m.uid == selfUid
      ? 0
      : m.uid == group.adminUid
          ? 1
          : 2;
  return [...people]..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.displayName.compareTo(b.displayName);
    });
}

String _nameOf(FamilyMemberModel person) =>
    person.displayName.trim().isEmpty ? l10n.thisPerson : person.displayName.trim();

class _PersonAvatar extends StatelessWidget {
  const _PersonAvatar(this.person);

  final FamilyMemberModel person;

  @override
  Widget build(BuildContext context) {
    final photo = person.photoURL ?? '';
    return CircleAvatar(
      backgroundColor: AppColors.accent.withValues(alpha: 0.3),
      backgroundImage: photo.isEmpty ? null : NetworkImage(photo),
      child: photo.isEmpty ? Text(initialsFromName(person.displayName)) : null,
    );
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({
    required this.person,
    required this.isSelf,
    required this.isAdmin,
    required this.canManage,
    required this.onMakeAdmin,
    required this.onRemove,
    required this.isBlocked,
    required this.onReport,
    required this.onBlock,
  });

  final FamilyMemberModel person;
  final bool isSelf;
  final bool isAdmin;
  final bool canManage;
  final bool isBlocked;
  final VoidCallback onReport;
  final VoidCallback onBlock;
  final VoidCallback onMakeAdmin;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final details = isBlocked
        ? l10n.blocked
        : isAdmin
        ? l10n.familyAdmin
        : person.relationshipPending == true
            ? null
            : relationshipChoiceLabels[person.relationship];
    return ListTile(
      leading: _PersonAvatar(person),
      title: Text(isSelf ? l10n.nameIsYou(person.displayName) : person.displayName),
      subtitle: details == null ? null : Text(details),
      trailing: isSelf
          ? null
          : PopupMenuButton<void>(
              tooltip: l10n.choicesFor(person.displayName),
              itemBuilder: (_) => [
                if (canManage)
                  PopupMenuItem(onTap: onMakeAdmin, child: Text(l10n.makeFamilyAdmin)),
                PopupMenuItem(onTap: onReport, child: Text(l10n.report)),
                PopupMenuItem(onTap: onBlock, child: Text(isBlocked ? l10n.unblock : l10n.block)),
                if (canManage)
                  PopupMenuItem(
                    onTap: onRemove,
                    child: Text(
                      l10n.removeFromFamily,
                      style: const TextStyle(color: AppColors.dangerText),
                    ),
                  ),
              ],
            ),
    );
  }
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool danger = true,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(
            action,
            style: danger ? const TextStyle(color: AppColors.dangerText) : null,
          ),
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// Runs [work] behind a spinner that blocks a second tap, then says how it
/// went. The screen may be gone by then, because leaving a family closes it.
Future<bool> _runAndTell(
  BuildContext context, {
  required Future<void> Function() work,
  required String done,
  required String fallback,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final spinner = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: Center(child: CircularProgressIndicator()),
    ),
  );
  navigator.push(spinner);
  String message;
  var ok = false;
  try {
    await work();
    message = done;
    ok = true;
  } catch (err) {
    message = friendlyError(err, fallback: fallback);
  }
  if (spinner.isActive) navigator.removeRoute(spinner);
  messenger.showSnackBar(SnackBar(content: Text(message)));
  return ok;
}

Future<void> _makeAdmin(
  BuildContext context,
  WidgetRef ref,
  FamilyGroupModel group,
  FamilyMemberModel person,
) async {
  final name = _nameOf(person);
  final service = ref.read(firestoreServiceProvider);
  final confirmed = await _confirm(
    context,
    title: l10n.makeTheAdmin(name),
    message: l10n.youllStayInButOnlyWill(group.name, name),
    action: l10n.makeAdmin,
    danger: false,
  );
  if (!confirmed || !context.mounted) return;
  await _runAndTell(
    context,
    work: () => service.transferFamilyAdmin(
      groupId: group.id,
      adminUid: group.adminUid,
      newAdminUid: person.uid,
    ),
    done: l10n.isNowTheAdminYouCan(name),
    fallback: l10n.weCouldntChangeTheAdminPlease,
  );
}

Future<void> _remove(
  BuildContext context,
  WidgetRef ref,
  FamilyGroupModel group,
  FamilyMemberModel person,
) async {
  final name = _nameOf(person);
  final service = ref.read(firestoreServiceProvider);
  final hasLinks = group.connectedGroupIds?.isNotEmpty ?? false;
  final confirmed = await _confirm(
    context,
    title: l10n.removeFrom(name, group.name),
    message: [
      l10n.theyWontBeAbleToCall,
      l10n.yourFamilyCodeWillChangeSo,
      if (hasLinks) l10n.theyMayStillSeeFamiliesThat,
    ].join('\n\n'),
    action: l10n.remove,
  );
  if (!confirmed || !context.mounted) return;
  await _runAndTell(
    context,
    work: () => service.removeFamilyMember(
      groupId: group.id,
      adminUid: group.adminUid,
      memberUid: person.uid,
    ),
    done: l10n.wasRemovedYourFamilyHasA(name),
    fallback: l10n.weCouldntRemovePleaseTryAgain(name),
  );
}

/// Asks what is needed for [group] to carry on, then leaves it.
///
/// A member just leaves. An admin first picks who takes over. If nobody else is
/// left, the family closes, and FamilyLine support can bring it back.
/// [closeScreen] is for a screen that only makes sense while in the family.
Future<void> startLeavingFamily(
  BuildContext context,
  WidgetRef ref,
  FamilyGroupModel group, {
  bool closeScreen = false,
}) async {
  final uid = ref.read(authStateProvider).valueOrNull?.uid;
  if (uid == null) return;
  // An earlier message would cover the choices that open from the bottom.
  ScaffoldMessenger.of(context).clearSnackBars();
  final service = ref.read(firestoreServiceProvider);
  final selected = ref.read(selectedGroupIdProvider.notifier);

  FamilyMemberModel? newAdmin;
  if (group.adminUid != uid) {
    final confirmed = await _confirm(
      context,
      title: l10n.leaveQuestion(group.name),
      message: l10n.youWontSeeItsMomentsAlbums,
      action: l10n.leave,
    );
    if (!confirmed) return;
  } else {
    List<FamilyMemberModel> others = const [];
    final loaded = await _load(context, () async {
      others = (await service.fetchMembers(group)).where((m) => m.uid != uid).toList()
        ..sort((a, b) => a.displayName.compareTo(b.displayName));
    });
    if (!loaded || !context.mounted) return;

    if (others.isEmpty) {
      final confirmed = await _confirm(
        context,
        title: l10n.leaveAndCloseQuestion(group.name),
        message: l10n.youreTheOnlyOneHereSo,
        action: l10n.leaveAndClose,
      );
      if (!confirmed) return;
    } else {
      newAdmin = await _chooseNewAdmin(context, group, others);
      if (newAdmin == null || !context.mounted) return;
      final name = _nameOf(newAdmin);
      final confirmed = await _confirm(
        context,
        title: l10n.leaveQuestion(group.name),
        message: l10n.willBeTheNewAdminYoull(name),
        action: l10n.leave,
      );
      if (!confirmed) return;
    }
  }
  if (!context.mounted) return;

  final navigator = Navigator.of(context);
  final left = await _runAndTell(
    context,
    work: () => service.leaveFamilyGroup(group: group, uid: uid, newAdminUid: newAdmin?.uid),
    done: l10n.youLeft(group.name),
    fallback: l10n.weCouldntTakeYouOutOf,
  );
  if (!left) return;
  if (selected.state == group.id) selected.state = null;
  if (closeScreen && navigator.mounted && navigator.canPop()) navigator.pop();
}

/// Runs [work], with a message only if it fails.
Future<bool> _load(BuildContext context, Future<void> Function() work) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await work();
    return true;
  } catch (err) {
    messenger.showSnackBar(SnackBar(
      content: Text(friendlyError(
        err,
        fallback: l10n.weCouldntLoadThePeopleIn,
      )),
    ));
    return false;
  }
}

Future<FamilyMemberModel?> _chooseNewAdmin(
  BuildContext context,
  FamilyGroupModel group,
  List<FamilyMemberModel> others,
) {
  return showModalBottomSheet<FamilyMemberModel>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.whoShouldBeTheNewAdmin,
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(l10n.youreTheAdminOfChooseWho(group.name)),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final person in others)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                      leading: _PersonAvatar(person),
                      title: Text(person.displayName),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(ctx, person),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
