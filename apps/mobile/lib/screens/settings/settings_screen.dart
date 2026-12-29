import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants.dart';
import '../../core/friendly_errors.dart';
import '../../widgets/date_of_birth_field.dart';
import '../../widgets/legal_links.dart';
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
import '../../services/phone_directory.dart';
import '../../services/storage_service.dart';
import 'family_people_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.inviteCode});

  final String? inviteCode;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  String _dateOfBirth = '';
  bool _profileHydrated = false;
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
          SnackBar(content: Text(friendlyError(err, fallback: 'We couldn’t change your photo. Please try again.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveProfile() async {
    // Otherwise the keyboard hides the message that it was saved.
    FocusManager.instance.primaryFocus?.unfocus();
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;
    if (_nameController.text.trim().isEmpty) {
      _tell('Please enter your name.');
      return;
    }

    setState(() => _saving = true);
    try {
      final dob = _dateOfBirth;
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
          const SnackBar(content: Text('Saved')),
        );
      }
    } catch (_) {
      _tell(
        'We couldn’t save that. If you’re under 18, only a FamilyLine admin can '
        'change your date of birth.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _phoneHelp(DirectoryListing? listing) => switch (listing) {
        DirectoryListing.listed =>
          'Any adult on FamilyLine who knows this number can call you for free. Remove it '
              'to only get calls from your family.',
        DirectoryListing.noNumber =>
          'Add it so that people on FamilyLine who know your number can call you for free.',
        DirectoryListing.unclearNumber =>
          'Add your country code, such as +1, so that people who know this number can call '
              'you for free.',
        DirectoryListing.taken =>
          'Someone else on FamilyLine already uses this number, so calls to it won’t reach '
              'you. Please contact support.',
        DirectoryListing.minor || null => 'Your family sees this number.',
      };

  void _tell(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You won’t get calls on this phone until you sign in again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay signed in')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign out', style: TextStyle(color: AppColors.dangerText)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(callKitCoordinatorProvider).unregister();
    await ref.read(authServiceProvider).signOut();
    if (mounted) context.go('/login');
  }

  Future<void> _saveRelationship(String groupId, Relationship? relationship) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (relationship == null || uid == null) return;
    try {
      await ref
          .read(firestoreServiceProvider)
          .updateMemberRelationship(uid, groupId, relationship);
      _tell('Saved');
    } catch (err) {
      _tell(friendlyError(err, fallback: 'We couldn’t save that. Please try again.'));
    }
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
        title: Text('Delete $groupName?'),
        content: const Text('It will be removed for everyone in it. This can’t be undone.'),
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
          SnackBar(content: Text(friendlyError(err))),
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

    if (profile != null && !_profileHydrated) {
      _nameController.text = profile.displayName;
      _phoneController.text = profile.phone;
      _dateOfBirth = profile.dateOfBirth ?? '';
      _profileHydrated = true;
    }
    if (profile != null && !_notificationsHydrated) {
      _notifications = profile.notificationsEnabled ?? true;
      _notificationsHydrated = true;
    }

    final heading = Theme.of(context).textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        );
    final hasPhoto = profile?.photoURL.isNotEmpty == true;
    final isSelectedAdmin =
        selectedGroup != null && selectedGroup.adminUid == profile?.uid;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text('About you', style: heading),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 44,
                    backgroundColor: AppColors.accent.withValues(alpha: 0.3),
                    backgroundImage: hasPhoto ? NetworkImage(profile!.photoURL) : null,
                    child: hasPhoto
                        ? null
                        : Text(
                            initialsFromName(profile?.displayName ?? '?'),
                            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                          ),
                  ),
                  TextButton.icon(
                    onPressed: _saving ? null : _uploadPhoto,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(hasPhoto ? 'Change photo' : 'Add a photo'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Your name',
                      helperText: 'The name your family sees',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: 'Phone number (optional)',
                      helperText: _phoneHelp(ref.watch(directoryListingProvider).valueOrNull),
                      helperMaxLines: 4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DateOfBirthField(
                    value: _dateOfBirth,
                    onChanged: (value) => setState(() => _dateOfBirth = value),
                    helperText: 'Helps us protect children on FamilyLine',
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
                        : const Text('Save changes'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 28),
          Text(groups.length > 1 ? 'Your families' : 'Your family', style: heading),
          const SizedBox(height: 8),
          if (groups.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('You’re not in a family yet. Join one with a code, or start your own.'),
            ),
          for (final group in groups)
            _FamilyCard(
              name: group.name,
              details: [
                formatGroupRosterCount(group.memberUids),
                if (group.adminUid == profile?.uid) 'You’re the admin',
              ].join(' · '),
              showing: groups.length > 1 ? group.id == selectedGroup?.id : null,
              onShow: () => ref.read(selectedGroupIdProvider.notifier).state = group.id,
              onInvite: () => _showInviteSheet(group.inviteCode, group.name),
              onDelete: group.adminUid == profile?.uid
                  ? () => _confirmDeleteGroup(group.id, group.name, group.inviteCode)
                  : null,
              onPeople: () => context.go('/settings/family/${group.id}'),
              onLeave: () => startLeavingFamily(context, ref, group),
            ),
          if (selectedGroup != null && !isSelectedAdmin) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<Relationship>(
              key: ValueKey(
                '${selectedGroup.id}-${currentMember?.relationship}-'
                '${currentMember?.relationshipPending}',
              ),
              // Someone who just handed over the family hasn't chosen yet.
              initialValue: currentMember?.relationship == Relationship.admin ||
                      currentMember?.relationshipPending == true
                  ? null
                  : currentMember?.relationship,
              isExpanded: true,
              decoration: InputDecoration(labelText: 'In ${selectedGroup.name}, I’m a…'),
              items: [
                for (final entry in relationshipChoiceLabels.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (rel) => _saveRelationship(selectedGroup.id, rel),
            ),
            const SizedBox(height: 12),
          ],
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.group_add_outlined),
                  title: const Text('Join a family'),
                  subtitle: const Text('Use the code someone sent you'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showJoinGroupSheet(context, ref),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.add_home_outlined),
                  title: const Text('Start a new family'),
                  subtitle: const Text('Then invite everyone'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showCreateGroupSheet(context, ref),
                ),
                if (isSelectedAdmin) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.link),
                    title: const Text('Link another family'),
                    subtitle: const Text('For example your in-laws, so you can call each other'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showConnectFamiliesSheet(context, ref),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 28),
          Text('More', style: heading),
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Photo albums'),
                  subtitle: const Text('Photos and videos your family shares'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/gallery'),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_outlined),
                  title: const Text('Alerts'),
                  subtitle: const Text('Show calls and the doorbell on this phone'),
                  value: _notifications,
                  onChanged: _setNotifications,
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Text('Help and safety', style: heading),
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.help_outline),
                  title: const Text('Get help'),
                  subtitle: const Text('Write to FamilyLine'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openSitePage(context, supportUrl),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.block),
                  title: const Text('People you’ve blocked'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/settings/blocked'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Privacy'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openSitePage(context, privacyUrl),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Terms'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openSitePage(context, termsUrl),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.favorite_border),
                  title: const Text('Community rules'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openSitePage(context, rulesUrl),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          OutlinedButton.icon(
            onPressed: _confirmLogout,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.dangerText,
              side: const BorderSide(color: AppColors.dangerText),
            ),
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => context.go('/settings/delete-account'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.dangerText,
              minimumSize: const Size(0, 48),
            ),
            child: const Text('Delete my account'),
          ),
        ],
      ),
    );
  }
}

class _FamilyCard extends StatelessWidget {
  const _FamilyCard({
    required this.name,
    required this.details,
    required this.showing,
    required this.onShow,
    required this.onInvite,
    required this.onDelete,
    required this.onPeople,
    required this.onLeave,
  });

  final String name;
  final String details;

  /// Whether this family is on the Home screen. Null when there is only one.
  final bool? showing;
  final VoidCallback onShow;
  final VoidCallback onInvite;
  final VoidCallback? onDelete;
  final VoidCallback onPeople;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                      Text(details, style: const TextStyle(color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                PopupMenuButton<void>(
                  tooltip: 'More choices for $name',
                  itemBuilder: (_) => [
                    PopupMenuItem(onTap: onLeave, child: const Text('Leave this family')),
                    if (onDelete != null)
                      PopupMenuItem(
                        onTap: onDelete,
                        child: const Text(
                          'Delete this family',
                          style: TextStyle(color: AppColors.dangerText),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  onPressed: onInvite,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(Icons.person_add, size: 20),
                  label: const Text('Invite'),
                ),
                OutlinedButton.icon(
                  onPressed: onPeople,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: const Icon(Icons.people_outline, size: 20),
                  label: const Text('People'),
                ),
                if (showing == true)
                  const Text(
                    'Showing on Home',
                    style: TextStyle(color: AppColors.textSecondary),
                  )
                else if (showing == false)
                  TextButton(
                    onPressed: onShow,
                    style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                    child: const Text('Show on Home'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
