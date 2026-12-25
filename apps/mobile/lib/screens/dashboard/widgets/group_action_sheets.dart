import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants.dart';
import '../../../core/friendly_errors.dart';
import '../../../core/theme.dart';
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
  return 'Join $groupName on FamilyLine.\n'
      '1. Get the app: $appInstallUrl\n'
      '2. Open it, tap “I have a code” and type $inviteCode';
}

/// What someone chose to do with a relative they found in their contacts.
typedef _RelativeAction = void Function(BuildContext context);

Future<void> showInviteFamilySheet(
  BuildContext context, {
  required String groupName,
  required String inviteCode,
}) async {
  // The widget that opened this may be gone once the sheet closes.
  final screen = Navigator.of(context).context;
  final action = await showModalBottomSheet<_RelativeAction>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _InviteFamilySheet(groupName: groupName, inviteCode: inviteCode),
  );
  if (action != null && screen.mounted) action(screen);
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
      setState(() => _error = 'Please sign in again.');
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
            'Start a new family',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          const Text('Give it a name your family will recognise. Next, you can invite them.'),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Family name',
              hintText: 'Haddad Family',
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
                : const Text('Start family'),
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
        setState(() => _error = 'We couldn’t open your contacts. You can still send the code below.');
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

  void _finish(_RelativeAction action) => Navigator.pop(context, action);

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
      _title(context, 'Invite your family'),
      const SizedBox(height: 8),
      Text('Choose someone from your phone, or send this code to anyone you want in ${widget.groupName}.'),
      const SizedBox(height: 16),
      ElevatedButton.icon(
        onPressed: _loading ? null : _chooseContact,
        icon: const Icon(Icons.contacts_outlined),
        label: const Text('Choose from my contacts'),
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
        label: const Text('Send a text message'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => _sendInvite(
          Uri.parse(
            'mailto:?subject=${Uri.encodeComponent('Join ${widget.groupName} on FamilyLine')}&body=${Uri.encodeComponent(_message)}',
          ),
          _message,
        ),
        icon: const Icon(Icons.email_outlined),
        label: const Text('Send an email'),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: widget.inviteCode));
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Code copied')),
            );
          }
        },
        child: const Text('Copy code'),
      ),
    ];
  }

  List<Widget> _inviteContact(BuildContext context, PhoneContact contact) {
    final relative = _relative;
    final name = contact.name.isEmpty ? 'this person' : contact.name;
    return [
      if (relative != null) ...[
        _title(context, 'Already on FamilyLine'),
        const SizedBox(height: 8),
        Text('$name is in your family here. You can message or call them now.'),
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
            label: Text('Invite them to ${widget.groupName}'),
          ),
      ] else ...[
        _title(context, 'Invite $name'),
        const SizedBox(height: 8),
        Text(
          contact.numbers.isEmpty
              ? 'There’s no phone number saved for them, but you can send the invite another way.'
              : 'We’ll write a text with your family code. You can read it before you send it. '
                  'The code works even if they already use FamilyLine.',
        ),
        const SizedBox(height: 16),
        for (final number in contact.numbers) ...[
          ElevatedButton.icon(
            onPressed: () => _sendInvite(textMessageUri(_message, number: number), _message),
            icon: const Icon(Icons.sms_outlined),
            label: Text('Text $number'),
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton.icon(
          onPressed: () => Share.share(_message),
          icon: const Icon(Icons.ios_share),
          label: const Text('Send another way'),
        ),
      ],
      const SizedBox(height: 8),
      TextButton(
        onPressed: _loading ? null : _chooseContact,
        child: const Text('Choose someone else'),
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
      setState(() => _error = 'The code has 6 letters and numbers. Please check it.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final group = await ref.read(firestoreServiceProvider).findGroupByInviteCode(code);
      if (group == null) {
        setState(() => _error = 'We couldn’t find that code. Please check it and try again.');
        return;
      }
      if (await ref.read(firestoreServiceProvider).isGroupMember(user.uid, group.groupId)) {
        setState(() => _error = 'You’re already in this family.');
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
                ? 'We’ve asked the ${group.groupName} admin to let you in.'
                : 'Welcome to ${group.groupName}!',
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
            pending == null ? 'Join your family' : 'Almost done',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            pending == null
                ? 'Type the code someone in your family sent you. It has 6 letters and numbers.'
                : 'How are you related to ${pending.groupName}?',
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
              decoration: const InputDecoration(
                labelText: 'Family code',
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
              decoration: const InputDecoration(labelText: 'I’m a…'),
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
                : Text(pending == null ? 'Next' : 'Join family'),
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
              child: const Text('Back'),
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
      setState(() => _error = 'Join or start a family first.');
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
        const SnackBar(content: Text('Sent. FamilyLine support will check it before you’re linked.')),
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
            'Link another family',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Ask the other family for their code. Once FamilyLine support approves, '
            'both families can call and message each other.',
          ),
          const SizedBox(height: 16),
          if (!isAdmin)
            const Text(
              'Only your family admin can do this. Please ask them.',
              style: TextStyle(color: AppColors.textSecondary),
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
              decoration: const InputDecoration(
                labelText: 'Their family code',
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
                  : const Text('Ask to link'),
            ),
          ],
        ],
      ),
    );
  }
}
