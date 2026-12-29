import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/friendly_errors.dart';
import '../../core/router.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../widgets/error_notice.dart';
import '../../widgets/legal_links.dart';

/// Shown in place of the app to anyone who has not agreed to the current terms:
/// people whose first sign-in was by phone or Google, and everyone after the
/// terms change. Calls still ring and open, because they don't use [AppShell].
class AgreeToTermsScreen extends ConsumerStatefulWidget {
  const AgreeToTermsScreen({super.key, required this.uid});

  final String uid;

  @override
  ConsumerState<AgreeToTermsScreen> createState() => _AgreeToTermsScreenState();
}

class _AgreeToTermsScreenState extends ConsumerState<AgreeToTermsScreen> {
  bool _agreed = false;
  bool _saving = false;
  String? _error;

  Future<void> _continue() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(firestoreServiceProvider).acceptTerms(widget.uid);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 32),
              const Center(child: FamilyLineLogo(size: 48)),
              const SizedBox(height: 32),
              Text(
                l10n.beforeYouContinue,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.pleaseReadWhatWeAskOf,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              AgreeToTerms(
                agreed: _agreed,
                onChanged: _saving ? null : (value) => setState(() => _agreed = value),
              ),
              const SizedBox(height: 16),
              if (_error != null) ...[
                ErrorNotice(_error!),
                const SizedBox(height: 16),
              ],
              ElevatedButton(
                onPressed: _agreed && !_saving ? _continue : null,
                child: Text(l10n.continueLabel),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => ref.read(authServiceProvider).signOut(),
                child: Text(l10n.signOut),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
