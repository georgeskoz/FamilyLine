import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../models/family_member_model.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../dashboard/widgets/group_action_sheets.dart';
import '../../services/auth_service.dart';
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

    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    setState(() => _saving = true);
    try {
      final url = await ref.read(storageServiceProvider).uploadProfilePhoto(
            user.uid,
            File(picked.path),
          );
      await ref.read(firestoreServiceProvider).updateUser(user.uid, {'photoURL': url});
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
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _logout() async {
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
    final link = '$deepLinkScheme://join/$inviteCode';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Invite to $groupName', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 16),
            QrImageView(data: link, size: 180),
            const SizedBox(height: 12),
            SelectableText(
              inviteCode,
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 4),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Share.share('Join $groupName on FamilyLine! Code: $inviteCode\n$link');
                    },
                    child: const Text('Share'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      Share.share(inviteCode);
                    },
                    child: const Text('Copy Code'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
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
                trailing: IconButton(
                  icon: const Icon(Icons.qr_code),
                  onPressed: () => _showInviteSheet(group.inviteCode, group.name),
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
