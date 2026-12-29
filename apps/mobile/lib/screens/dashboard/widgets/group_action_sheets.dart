import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants.dart';
import '../../../core/friendly_errors.dart';
import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import '../../../models/call_session_model.dart';
import '../../../models/family_group_model.dart';
import '../../../models/family_member_model.dart';
import '../../../providers/groups_provider.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';
import '../../../services/phone_contacts.dart';
import 'member_actions.dart';
import 'member_card.dart';

Future<void> showCreateGroupSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _CreateGroupSheet(),
  );
}

Future<void> showJoinGroupSheet(
  BuildContext context,
  WidgetRef ref, {
  String? initialCode,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _JoinGroupSheet(initialCode: initialCode),
  );
}

String inviteMessage(String groupName, String inviteCode) {
  return l10n.joinOnFamilyline1GetThe(groupName, appInstallUrl, inviteCode);
}

/// The invite to send to someone new: to [family], or only to the app for
/// someone who isn't in a family yet.
String tellAboutAppMessage(FamilyGroupModel? family) => family != null
    ? inviteMessage(family.name, family.inviteCode)
    : l10n.imOnFamilylineWhereFamiliesCall(appInstallUrl);

Future<void> showInviteFamilySheet(
  BuildContext context, {
  required String groupName,
  required String inviteCode,
}) {
  return showSheetThenAct(
    context,
    (_) => _InviteFamilySheet(groupName: groupName, inviteCode: inviteCode),
  );
}

Future<void> _sendInvite(Uri uri, String fallbackMessage) async {
  final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!opened) {
    await Share.share(fallbackMessage);
  }
}

Future<void> showConnectFamiliesSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _ConnectFamiliesSheet(),
  );
}

class _CreateGroupSheet extends ConsumerStatefulWidget {
  const _CreateGroupSheet();

  @override
  ConsumerState<_CreateGroupSheet> createState() => _CreateGroupSheetState();
}

class _CreateGroupSheetState extends ConsumerState<_CreateGroupSheet> {
  final _nameController = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (profile == null) {
      setState(() => _error = l10n.pleaseSignInAgain);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final created = await ref.read(firestoreServiceProvider).createFamilyGroup(
            name: _nameController.text,
            user: profile,
          );
      ref.read(selectedGroupIdProvider.notifier).state = created.id;
      if (!mounted) return;
      final groupName = _nameController.text.trim();
      Navigator.pop(context);
      showInviteFamilySheet(
        context,
        groupName: groupName,
        inviteCode: created.inviteCode,
      );
    } catch (err) {
      setState(() => _error = friendlyError(err));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.startANewFamily,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Text(l10n.giveItANameYourFamily),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            autofocus: true,
            decoration: InputDecoration(
              labelText: l10n.familyName,
              hintText: l10n.haddadFamily,
            ),
            onSubmitted: (_) => _loading ? null : _create(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: AppColors.danger)),
          ],
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _loading ? null : _create,
            child: _loading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(l10n.startFamily),
          ),
        ],
      ),
    );
  }
}

class _InviteFamilySheet extends ConsumerStatefulWidget {
  const _InviteFamilySheet({required this.groupName, required this.inviteCode});

  final String groupName;
  final String inviteCode;

  @override
  ConsumerState<_InviteFamilySheet> createState() => _InviteFamilySheetState();
}

class _InviteFamilySheetState extends ConsumerState<_InviteFamilySheet> {
  PhoneContact? _contact;
  FamilyMemberModel? _relative;
  bool _loading = false;
  String? _error;

  String get _message => inviteMessage(widget.groupName, widget.inviteCode);

  Future<void> _chooseContact() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final contact = await ref.read(pickPhoneContactProvider)();
      if (contact == null) return;
      final relative = findRelative(contact, await _relatives());
      if (!mounted) return;
      setState(() {
        _contact = contact;
        _relative = relative;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = l10n.weCouldntOpenYourContactsYouCan);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Everyone else in the families this person belongs to. A family that
  /// can't be loaded is skipped, because the invite works without it. The
  /// family being invited to comes first, for people who are in several.
  Future<List<FamilyMemberModel>> _relatives() async {
    final selfUid = ref.read(authStateProvider).valueOrNull?.uid;
    final all = ref.read(userGroupsProvider).valueOrNull ?? [];
    final groups = [...all.where(_isThisFamily), ...all.where((group) => !_isThisFamily(group))];
    final service = ref.read(firestoreServiceProvider);
    final rosters = await Future.wait([
      for (final group in groups)
        service
            .watchMembers(group.id)
            .first
            .timeout(const Duration(seconds: 5))
            .catchError((Object _) => <FamilyMemberModel>[]),
    ]);
    return [
      for (final roster in rosters)
        for (final member in roster)
          if (member.uid != selfUid) member,
    ];
  }

  bool _isThisFamily(FamilyGroupModel group) => group.inviteCode == widget.inviteCode;

  bool _isInThisFamily(FamilyMemberModel relative) =>
      (ref.read(userGroupsProvider).valueOrNull ?? [])
          .any((group) => group.id == relative.groupId && _isThisFamily(group));

  void _finish(SheetAction action) => Navigator.pop(context, action);

  @override
  Widget build(BuildContext context) {
    final contact = _contact;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.viewPaddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: contact == null ? _inviteAnyone(context) : _inviteContact(context, contact),
      ),
    );
  }

  Widget _title(BuildContext context, String text) => Text(
        text,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      );

  List<Widget> _inviteAnyone(BuildContext context) {
    return [
      _title(context, l10n.inviteYourFamily),
      const SizedBox(height: 8),
      Text(l10n.chooseSomeoneFromYourPhoneOr(widget.groupName)),
      const SizedBox(height: 16),
      ElevatedButton.icon(
        onPressed: _loading ? null : _chooseContact,
        icon: const Icon(Icons.contacts_outlined),
        label: Text(l10n.chooseFromMyContacts),
      ),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(_error!, style: const TextStyle(color: AppColors.danger)),
      ],
      const SizedBox(height: 20),
      Text(
        widget.inviteCode,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, letterSpacing: 6),
      ),
      const SizedBox(height: 20),
      OutlinedButton.icon(
        onPressed: () => _sendInvite(textMessageUri(_message), _message),
        icon: const Icon(Icons.sms_outlined),
        label: Text(l10n.sendATextMessage),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => _sendInvite(
          Uri.parse(
            'mailto:?subject=${Uri.encodeComponent(l10n.joinOnFamilyline(widget.groupName))}&body=${Uri.encodeComponent(_message)}',
          ),
          _message,
        ),
        icon: const Icon(Icons.email_outlined),
        label: Text(l10n.sendAnEmail),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: widget.inviteCode));
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.codeCopied)),
            );
          }
        },
        child: Text(l10n.copyCode),
      ),
    ];
  }

  List<Widget> _inviteContact(BuildContext context, PhoneContact contact) {
    final relative = _relative;
    final name = contact.name.isEmpty ? l10n.thisPerson : contact.name;
    return [
      if (relative != null) ...[
        _title(context, l10n.alreadyOnFamilyline),
        const SizedBox(height: 8),
        Text(l10n.isInYourFamilyHereYou(name)),
        const SizedBox(height: 16),
        MemberCard(
          member: relative,
          onMessage: () => _finish((screen) => openChatWith(screen, relative)),
          onVoiceCall: () => _finish((screen) => callMember(screen, relative, CallType.voice)),
          onVideoCall: () => _finish((screen) => callMember(screen, relative, CallType.video)),
        ),
        if (!_isInThisFamily(relative))
          OutlinedButton.icon(
            onPressed: () => setState(() => _relative = null),
            icon: const Icon(Icons.person_add_alt_1),
            label: Text(l10n.inviteThemTo(widget.groupName)),
          ),
      ] else ...[
        _title(context, l10n.inviteName(name)),
        const SizedBox(height: 8),
        Text(
          contact.numbers.isEmpty
              ? l10n.theresNoPhoneNumberSavedFor
              : l10n.wellWriteATextWithYour,
        ),
        const SizedBox(height: 16),
        for (final number in contact.numbers) ...[
          ElevatedButton.icon(
            onPressed: () => _sendInvite(textMessageUri(_message, number: number), _message),
            icon: const Icon(Icons.sms_outlined),
            label: Text(l10n.text(number)),
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton.icon(
          onPressed: () => Share.share(_message),
          icon: const Icon(Icons.ios_share),
          label: Text(l10n.sendAnotherWay),
        ),
      ],
      const SizedBox(height: 8),
      TextButton(
        onPressed: _loading ? null : _chooseContact,
        child: Text(l10n.chooseSomeoneElse),
      ),
      if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.danger)),
    ];
  }
}

class _JoinGroupSheet extends ConsumerStatefulWidget {
  const _JoinGroupSheet({this.initialCode});

  final String? initialCode;

  @override
  ConsumerState<_JoinGroupSheet> createState() => _JoinGroupSheetState();
}

class _JoinGroupSheetState extends ConsumerState<_JoinGroupSheet> {
  late final TextEditingController _codeController;
  InviteLookup? _pending;
  Relationship? _relationship;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final normalized = normalizeInviteCode(widget.initialCode ?? '');
    final prefill = normalized.length > 6 ? normalized.substring(0, 6) : normalized;
    _codeController = TextEditingController(text: prefill);
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _validateCode() async {
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;

    final code = normalizeInviteCode(_codeController.text);
    if (code.length != 6) {
      setState(() => _error = l10n.theCodeHas6LettersAnd);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final group = await ref.read(firestoreServiceProvider).findGroupByInviteCode(code);
      if (group == null) {
        setState(() => _error = l10n.weCouldntFindThatCodePlease);
        return;
      }
      if (await ref.read(firestoreServiceProvider).isGroupMember(user.uid, group.groupId)) {
        setState(() => _error = l10n.youreAlreadyInThisFamily);
        return;
      }
      setState(() => _pending = group);
    } catch (err) {
      setState(() => _error = friendlyError(err));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _join() async {
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    final group = _pending;
    final relationship = _relationship;
    if (profile == null || group == null || relationship == null) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await ref.read(firestoreServiceProvider).joinFamilyGroup(
            group: group,
            user: profile,
            relationship: relationship,
          );
      if (result == JoinGroupResult.joined) {
        ref.read(selectedGroupIdProvider.notifier).state = group.groupId;
      }
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result == JoinGroupResult.pendingApproval
                ? l10n.weveAskedTheAdminToLet(group.groupName)
                : l10n.welcomeTo(group.groupName),
          ),
        ),
      );
    } catch (err) {
      setState(() => _error = friendlyError(err));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pending;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            pending == null ? l10n.joinYourFamily : l10n.almostDone,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            pending == null
                ? l10n.typeTheCodeSomeoneInYour
                : l10n.howAreYouRelatedTo(pending.groupName),
          ),
          const SizedBox(height: 16),
          if (pending == null)
            TextField(
              controller: _codeController,
              textCapitalization: TextCapitalization.characters,
              maxLength: 6,
              autofocus: true,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: 8,
              ),
              decoration: InputDecoration(
                labelText: l10n.familyCode,
                counterText: '',
                hintText: 'ABC123',
              ),
              onChanged: (value) {
                final normalized = normalizeInviteCode(value);
                if (normalized != value) {
                  _codeController.value = TextEditingValue(
                    text: normalized,
                    selection: TextSelection.collapsed(offset: normalized.length),
                  );
                }
              },
              onSubmitted: (_) => _loading ? null : _validateCode(),
            )
          else
            DropdownButtonFormField<Relationship>(
              initialValue: _relationship,
              decoration: InputDecoration(labelText: l10n.imA),
              items: relationshipOrder
                  .where((r) => r != Relationship.admin)
                  .map(
                    (r) => DropdownMenuItem(
                      value: r,
                      child: Text(relationshipChoiceLabels[r]!),
                    ),
                  )
                  .toList(),
              onChanged: (rel) {
                if (rel != null) setState(() => _relationship = rel);
              },
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: AppColors.danger)),
          ],
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _loading ? null : (pending == null ? _validateCode : (_relationship == null ? null : _join)),
            child: _loading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(pending == null ? l10n.next : l10n.joinFamily),
          ),
          if (pending != null) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _loading
                  ? null
                  : () => setState(() {
                        _pending = null;
                        _error = null;
                      }),
              child: Text(l10n.back),
            ),
          ],
        ],
      ),
    );
  }
}

class _ConnectFamiliesSheet extends ConsumerStatefulWidget {
  const _ConnectFamiliesSheet();

  @override
  ConsumerState<_ConnectFamiliesSheet> createState() => _ConnectFamiliesSheetState();
}

class _ConnectFamiliesSheetState extends ConsumerState<_ConnectFamiliesSheet> {
  final _codeController = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final group = ref.read(selectedGroupProvider);
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (group == null || profile == null) {
      setState(() => _error = l10n.joinOrStartAFamilyFirst);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await ref.read(firestoreServiceProvider).createConnectRequest(
            fromGroup: group,
            targetInviteCode: _codeController.text,
            requester: profile,
          );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.sentFamilylineSupportWillCheckIt)),
      );
    } catch (err) {
      setState(() => _error = friendlyError(err));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = ref.watch(selectedGroupProvider);
    final profile = ref.watch(currentUserProfileProvider).valueOrNull;
    final isAdmin = group != null && profile != null && group.adminUid == profile.uid;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.linkAnotherFamily,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.askTheOtherFamilyForTheir,
          ),
          const SizedBox(height: 16),
          if (!isAdmin)
            Text(
              l10n.onlyYourFamilyAdminCanDo,
              style: const TextStyle(color: AppColors.textSecondary),
            )
          else ...[
            TextField(
              controller: _codeController,
              textCapitalization: TextCapitalization.characters,
              maxLength: 6,
              autofocus: true,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: 8,
              ),
              decoration: InputDecoration(
                labelText: l10n.theirFamilyCode,
                counterText: '',
                hintText: 'ABC123',
              ),
              onChanged: (value) {
                final normalized = normalizeInviteCode(value);
                if (normalized != value) {
                  _codeController.value = TextEditingValue(
                    text: normalized,
                    selection: TextSelection.collapsed(offset: normalized.length),
                  );
                }
              },
              onSubmitted: (_) => _loading ? null : _send(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loading ? null : _send,
              child: _loading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(l10n.askToLink),
            ),
          ],
        ],
      ),
    );
  }
}
