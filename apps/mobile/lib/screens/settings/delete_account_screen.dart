import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/friendly_errors.dart';
import '../../core/theme.dart';
import '../../services/auth_service.dart';
import '../../services/callkit_coordinator.dart';
import '../../widgets/error_notice.dart';
import '../../widgets/password_field.dart';

class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete(bool needsPassword) async {
    if (needsPassword && _password.text.isEmpty) {
      setState(() => _error = 'Please enter your password.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text('This can’t be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.dangerText)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _working = true;
      _error = null;
    });
    final auth = ref.read(authServiceProvider);
    final callKit = ref.read(callKitCoordinatorProvider);
    try {
      await auth.deleteAccount(password: needsPassword ? _password.text : null);
      // The app returns to the sign-in screen by itself. The server also
      // forgets this phone; this only keeps the app from using it again.
      await callKit.unregister();
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = err is FirebaseAuthException && err.code == 'requires-recent-login'
            ? 'To make sure it’s you, please sign out, sign in again and come back here.'
            : friendlyError(err, fallback: 'We couldn’t delete your account. Please try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final needsPassword = ref.watch(authServiceProvider).hasPassword;
    return Scaffold(
      appBar: AppBar(title: const Text('Delete my account')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const Text(
            'This deletes your account and everything FamilyLine keeps about you:',
            style: TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 12),
          for (final line in const [
            'Your profile, photo and phone number',
            'The photos, videos and news you shared',
            'Your private chats, for both people',
            'Your call history',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.remove_circle_outline, size: 20, color: AppColors.dangerText),
                  const SizedBox(width: 8),
                  Expanded(child: Text(line, style: const TextStyle(fontSize: 16))),
                ],
              ),
            ),
          const SizedBox(height: 8),
          const Text(
            'If you run a family, whoever joined first after you becomes its admin. To choose '
            'someone yourself, do that in Settings first. A family with nobody else in it is '
            'deleted.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 24),
          if (needsPassword) ...[
            PasswordField(controller: _password),
            const SizedBox(height: 16),
          ],
          if (_error != null) ...[
            ErrorNotice(_error!),
            const SizedBox(height: 16),
          ],
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.dangerText),
            onPressed: _working ? null : () => _delete(needsPassword),
            child: Text(_working ? 'Deleting…' : 'Delete my account'),
          ),
        ],
      ),
    );
  }
}
