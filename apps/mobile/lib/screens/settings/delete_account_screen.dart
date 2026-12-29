import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/friendly_errors.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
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
      setState(() => _error = l10n.pleaseEnterYourPassword);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.deleteYourAccount),
        content: Text(l10n.thisCantBeUndone),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.keepIt)),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.delete, style: const TextStyle(color: AppColors.dangerText)),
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
            ? l10n.toMakeSureItsYouPlease
            : friendlyError(err, fallback: l10n.weCouldntDeleteYourAccountPlease);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final needsPassword = ref.watch(authServiceProvider).hasPassword;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.deleteMyAccount)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            l10n.thisDeletesYourAccountAndEverything,
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 12),
          for (final line in [
            l10n.yourProfilePhotoAndPhoneNumber,
            l10n.thePhotosVideosAndNewsYou,
            l10n.yourPrivateChatsForBothPeople,
            l10n.yourCallHistory,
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
          Text(
            l10n.ifYouRunAFamilyWhoever,
            style: const TextStyle(color: AppColors.textSecondary),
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
            child: Text(_working ? l10n.deleting : l10n.deleteMyAccount),
          ),
        ],
      ),
    );
  }
}
