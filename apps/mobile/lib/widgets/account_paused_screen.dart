import 'package:flutter/material.dart';

import '../core/router.dart';
import '../core/theme.dart';

/// Shown instead of the app when an admin has suspended this account.
class AccountPausedScreen extends StatelessWidget {
  const AccountPausedScreen({super.key, required this.onSignOut});

  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const FamilyLineLogo(size: 48),
                const SizedBox(height: 32),
                Text(
                  'Your account is paused',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'A FamilyLine admin has paused this account, so you can’t call, message '
                  'or see your family’s photos for now.\n\n'
                  'If you think this is a mistake, ask your family to contact FamilyLine for you.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, height: 1.4),
                ),
                const SizedBox(height: 28),
                OutlinedButton(onPressed: onSignOut, child: const Text('Sign out')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
