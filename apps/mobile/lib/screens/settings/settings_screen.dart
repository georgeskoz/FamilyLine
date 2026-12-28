import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants.dart';
import '../../widgets/media_source_sheet.dart';
import '../../core/theme.dart';
import '../../models/family_member_model.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../dashboard/widgets/group_action_sheets.dart';
import '../../services/auth_service.dart';
import '../../services/callkit_coordinator.dart';
import '../../services/firestore_service.dart';
import '../../services/notification_service.dart';
import '../../services/storage_service.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.inviteCode});

  final String? inviteCode;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _dobController = TextEditingController();
  bool _notifications = true;
  bool _saving = false;
  bool _notificationsHydrated = false;

  @override
  void initState() {
    super.initState();
    if (widget.inviteCode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showJoinGroupSheet(context, ref, initialCode: widget.inviteCode);
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _dobController.dispose();
    super.dispose();
  }

  Future<void> _uploadPhoto() async {
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;

    final choice = await showMediaSourceSheet(context, videos: false);
    try {
      final picked = await pickFromChoice(choice);
      if (picked == null || !mounted) return;

      setState(() => _saving = true);
      final url = await ref.read(storageServiceProvider).uploadProfilePhoto(
            user.uid,
            File(picked.file.path),
            extension: picked.extension,
          );
      await ref.read(firestoreServiceProvider).updateProfilePhoto(user.uid, url);
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not change your photo. $err')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveProfile() async {
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;

    setState(() => _saving = true);
    try {
      final dob = _dobController.text.trim();
      await ref.read(firestoreServiceProvider).updateUser(user.uid, {
        'displayName': _nameController.text.trim(),
        'phone': _phoneController.text.trim(),
        if (dob.isNotEmpty) ...{
          'dateOfBirth': dob,
          'isMinor': dateOfBirthIsMinor(dob),
        },
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile updated')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save your profile. If you are under age, a FamilyLine '
              'admin must change your date of birth.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _logout() async {
    await ref.read(callKitCoordinatorProvider).unregister();
    await ref.read(authServiceProvider).signOut();
    if (mounted) context.go('/login');
  }

  Future<void> _setNotifications(bool enabled) async {
    final user = ref.read(authStateProvider).valueOrNull;
    setState(() => _notifications = enabled);
    if (enabled) {
      await ref.read(notificationServiceProvider).requestPermission();
    }
    if (user == null) return;
    await ref.read(firestoreServiceProvider).updateUser(user.uid, {
      'notificationsEnabled': enabled,
    });
  }

  void _showInviteSheet(String inviteCode, String groupName) {
    showInviteFamilySheet(context, groupName: groupName, inviteCode: inviteCode);
  }

  Future<void> _confirmDeleteGroup(String groupId, String groupName, String inviteCode) async {
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (profile == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this group?'),
        content: Text('$groupName will be removed for everyone in it. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(firestoreServiceProvider).deleteFamilyGroup(
            groupId: groupId,
            adminUid: profile.uid,
            inviteCode: inviteCode,
          );
      if (ref.read(selectedGroupIdProvider) == groupId) {
        ref.read(selectedGroupIdProvider.notifier).state = null;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$groupName deleted')));
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentUserProfileProvider).valueOrNull;
    final groups = ref.watch(userGroupsProvider).valueOrNull ?? [];
    final currentMember = ref.watch(currentMemberInGroupProvider);
    final selectedGroup = ref.watch(selectedGroupProvider);

    if (profile != null && _nameController.text.isEmpty) {
      _nameController.text = profile.displayName;
      _phoneController.text = profile.phone;
      _dobController.text = profile.dateOfBirth ?? '';
    }
    if (profile != null && !_notificationsHydrated) {
      _notifications = profile.notificationsEnabled ?? true;
      _notificationsHydrated = true;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  GestureDetector(
                    onTap: _uploadPhoto,
                    child: CircleAvatar(
                      radius: 40,
                      backgroundColor: AppColors.accent.withValues(alpha: 0.3),
                      backgroundImage: profile?.photoURL.isNotEmpty == true
                          ? NetworkImage(profile!.photoURL)
                          : null,
                      child: profile?.photoURL.isEmpty != false
                          ? Text(initialsFromName(profile?.displayName ?? '?'))
                          : null,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(labelText: 'Display name'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Phone number'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _dobController,
                    keyboardType: TextInputType.datetime,
                    decoration: const InputDecoration(
                      labelText: 'Date of birth',
                      hintText: 'YYYY-MM-DD',
                      helperText: 'Used to protect accounts under 18',
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _saving ? null : _saveProfile,
                    child: _saving
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('Save Profile'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            title: const Text('Notifications'),
            subtitle: const Text('Call, doorbell, and moment alerts'),
            value: _notifications,
            onChanged: (v) => _setNotifications(v),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('Create Family Group'),
            onTap: () => showCreateGroupSheet(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.login),
            title: const Text('Join a Group'),
            onTap: () => showJoinGroupSheet(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text('Connect Families'),
            subtitle: const Text('Link your group with another family'),
            onTap: () => showConnectFamiliesSheet(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Photo Gallery'),
            subtitle: const Text('Albums and shared memories'),
            onTap: () => context.go('/gallery'),
          ),
          const SizedBox(height: 8),
          Text(
            'Your Groups',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          for (final group in groups)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(group.name),
                subtitle: Text(
                  group.adminUid == profile?.uid ? 'Admin' : 'Member · ${group.inviteCode}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Invite',
                      icon: const Icon(Icons.qr_code),
                      onPressed: () => _showInviteSheet(group.inviteCode, group.name),
                    ),
                    if (group.adminUid == profile?.uid)
                      IconButton(
                        tooltip: 'Delete group',
                        icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                        onPressed: () => _confirmDeleteGroup(group.id, group.name, group.inviteCode),
                      ),
                  ],
                ),
                onTap: () => ref.read(selectedGroupIdProvider.notifier).state = group.id,
              ),
            ),
          if (selectedGroup != null) ...[
            const SizedBox(height: 16),
            Text(
              'Relationship in ${selectedGroup.name}',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DropdownButtonFormField<Relationship>(
                  initialValue: currentMember?.relationship ?? Relationship.sibling,
                  decoration: const InputDecoration(border: InputBorder.none),
                  items: relationshipOrder
                      .where((r) => r != Relationship.admin)
                      .map(
                        (r) => DropdownMenuItem(
                          value: r,
                          child: Text(relationshipLabels[r]!),
                        ),
                      )
                      .toList(),
                  onChanged: (rel) async {
                    if (rel == null || profile == null) return;
                    await ref.read(firestoreServiceProvider).updateMemberRelationship(
                          profile.uid,
                          selectedGroup.id,
                          rel,
                        );
                  },
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),
          OutlinedButton(
            onPressed: _logout,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.danger,
              side: const BorderSide(color: AppColors.danger),
            ),
            child: const Text('Log Out'),
          ),
        ],
      ),
    );
  }
}
