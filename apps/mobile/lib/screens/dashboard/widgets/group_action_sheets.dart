import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants.dart';
import '../../../core/theme.dart';
import '../../../models/family_member_model.dart';
import '../../../providers/groups_provider.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';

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
  return 'Join $groupName on FamilyLine. Your invite code is $inviteCode';
}

Future<void> showInviteFamilySheet(
  BuildContext context, {
  required String groupName,
  required String inviteCode,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _InviteFamilySheet(groupName: groupName, inviteCode: inviteCode),
  );
}

Future<void> _sendInvite(String schemeUri, String fallbackMessage) async {
  final uri = Uri.parse(schemeUri);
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
      setState(() => _error = err.toString().replaceFirst('Exception: ', ''));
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
            'Create Family Group',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          const Text('You can belong to more than one family group.'),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Family group name'),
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
                : const Text('Create Group'),
          ),
        ],
      ),
    );
  }
}

class _InviteFamilySheet extends StatelessWidget {
  const _InviteFamilySheet({required this.groupName, required this.inviteCode});

  final String groupName;
  final String inviteCode;

  @override
  Widget build(BuildContext context) {
    final message = inviteMessage(groupName, inviteCode);
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.viewPaddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Invite your family',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text('$groupName is ready. Send this code so they can join.'),
          const SizedBox(height: 16),
          Text(
            inviteCode,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, letterSpacing: 6),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: () => _sendInvite('sms:&body=${Uri.encodeComponent(message)}', message),
            icon: const Icon(Icons.sms_outlined),
            label: const Text('Text'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _sendInvite(
              'mailto:?subject=${Uri.encodeComponent('Join $groupName on FamilyLine')}&body=${Uri.encodeComponent(message)}',
              message,
            ),
            icon: const Icon(Icons.email_outlined),
            label: const Text('Email'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: inviteCode));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Code copied')),
                );
              }
            },
            child: const Text('Copy code'),
          ),
        ],
      ),
    );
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
  Relationship _relationship = Relationship.cousin;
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
      setState(() => _error = 'Enter the 6-character invite code.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final group = await ref.read(firestoreServiceProvider).findGroupByInviteCode(code);
      if (group == null) {
        setState(() => _error = 'Group not found. Check the invite code.');
        return;
      }
      if (await ref.read(firestoreServiceProvider).isGroupMember(user.uid, group.groupId)) {
        setState(() => _error = 'You are already a member of this group.');
        return;
      }
      setState(() => _pending = group);
    } catch (err) {
      setState(() => _error = err.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _join() async {
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    final group = _pending;
    if (profile == null || group == null) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await ref.read(firestoreServiceProvider).joinFamilyGroup(
            group: group,
            user: profile,
            relationship: _relationship,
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
                ? 'Request sent. An admin will review your request to join ${group.groupName}.'
                : 'Joined ${group.groupName}',
          ),
        ),
      );
    } catch (err) {
      setState(() => _error = err.toString().replaceFirst('Exception: ', ''));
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
            pending == null ? 'Join a Group' : 'Your Relationship',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            pending == null
                ? 'Enter the 6-character invite code from your family admin.'
                : 'What is your relationship to ${pending.groupName}?',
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
                labelText: 'Invite code',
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
              decoration: const InputDecoration(labelText: 'Relationship'),
              items: relationshipOrder
                  .where((r) => r != Relationship.admin)
                  .map(
                    (r) => DropdownMenuItem(
                      value: r,
                      child: Text(relationshipLabels[r]!),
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
            onPressed: _loading ? null : (pending == null ? _validateCode : _join),
            child: _loading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(pending == null ? 'Continue' : 'Join Group'),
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
      setState(() => _error = 'Select a family group first.');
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
        const SnackBar(content: Text('Connection request sent')),
      );
    } catch (err) {
      setState(() => _error = err.toString().replaceFirst('Exception: ', ''));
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
            'Connect Families',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          const Text('Link your family group with another using their invite code.'),
          const SizedBox(height: 16),
          if (!isAdmin)
            const Text(
              'Only your family group admin can send connection requests.',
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
                labelText: 'Their invite code',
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
                  : const Text('Send Connection Request'),
            ),
          ],
        ],
      ),
    );
  }
}
