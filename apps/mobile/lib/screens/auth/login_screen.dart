import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/friendly_errors.dart';
import '../../core/router.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
import '../../services/auth_service.dart';
import '../../widgets/error_notice.dart';
import '../../widgets/language_choice.dart';
import '../../widgets/legal_links.dart';
import '../../widgets/password_field.dart';

/// Google sign-in has no client IDs for either phone in Firebase, so tapping
/// it can only fail, and on iPhone it closes the app. Apple also asks apps that
/// offer it to offer Sign in with Apple, so add both together.
bool get _googleSignInReady => false;

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _otpController = TextEditingController();

  bool _loading = false;
  bool _phoneMode = false;
  String? _verificationId;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  void _showError(Object error) {
    if (mounted) setState(() => _error = friendlyError(error));
  }

  Future<void> _signInEmail() async {
    if (_emailController.text.trim().isEmpty || _passwordController.text.isEmpty) {
      setState(() => _error = l10n.pleaseEnterYourEmailAndPassword);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).signInWithEmail(
            _emailController.text,
            _passwordController.text,
          );
      if (mounted) context.go('/');
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _forgotPassword() async {
    final sentTo = await showDialog<String>(
      context: context,
      builder: (_) => _ResetPasswordDialog(initialEmail: _emailController.text.trim()),
    );
    if (sentTo == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          l10n.ifHasAnAccountWeveEmailed(sentTo),
        ),
        duration: const Duration(seconds: 8),
      ),
    );
  }

  Future<void> _sendOtp() async {
    final phone = _phoneController.text.trim();
    if (!phone.startsWith('+')) {
      setState(() => _error = l10n.startYourPhoneNumberWithAnd);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: phone,
        verificationCompleted: (cred) async {
          await FirebaseAuth.instance.signInWithCredential(cred);
          if (mounted) context.go('/');
        },
        verificationFailed: (e) {
          _showError(e);
          if (mounted) setState(() => _loading = false);
        },
        codeSent: (verificationId, _) {
          if (mounted) {
            setState(() {
              _verificationId = verificationId;
              _loading = false;
            });
          }
        },
        codeAutoRetrievalTimeout: (_) {},
      );
    } catch (e) {
      _showError(e);
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verifyOtp() async {
    if (_verificationId == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).verifyPhoneOtp(
            verificationId: _verificationId!,
            smsCode: _otpController.text.trim(),
          );
      if (mounted) context.go('/');
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInGoogle() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).signInWithGoogle();
      if (mounted) context.go('/');
    } catch (e) {
      // Closing the Google window is a choice, not a problem.
      final cancelled = e is FirebaseAuthException && e.code == 'google-cancelled';
      if (!cancelled) _showError(e);
    } finally {
      if (mounted) setState(() => _loading = false);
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
              const SizedBox(height: 48),
              const Center(child: FamilyLineLogo(size: 56)),
              const SizedBox(height: 12),
              Text(
                l10n.stayCloseToThePeopleWho,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
              const SizedBox(height: 40),
              if (_error != null) ...[
                ErrorNotice(_error!),
                const SizedBox(height: 16),
              ],
              if (!_phoneMode) ...[
                TextField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.email],
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: l10n.email),
                ),
                const SizedBox(height: 12),
                PasswordField(
                  controller: _passwordController,
                  onSubmitted: _loading ? null : _signInEmail,
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _loading ? null : _forgotPassword,
                    child: Text(l10n.forgotYourPassword),
                  ),
                ),
                const SizedBox(height: 4),
                _submitButton(l10n.signIn, _signInEmail),
              ] else if (_verificationId == null) ...[
                TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  decoration: InputDecoration(
                    labelText: l10n.phoneNumber,
                    hintText: '+1 555 123 4567',
                    helperText: l10n.startWithAndYourCountryCode,
                    helperMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 20),
                _submitButton(l10n.textMeACode, _sendOtp),
              ] else ...[
                Text(
                  l10n.weSentATextToType(_phoneController.text.trim()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _otpController,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  decoration: InputDecoration(labelText: l10n.n6DigitCode),
                ),
                const SizedBox(height: 20),
                _submitButton(l10n.signIn, _verifyOtp),
                TextButton(
                  onPressed: _loading
                      ? null
                      : () => setState(() {
                            _verificationId = null;
                            _otpController.clear();
                            _error = null;
                          }),
                  child: Text(l10n.didntGetItTryAgain),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  const Expanded(child: Divider()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      l10n.orSignInAnotherWay,
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _loading
                    ? null
                    : () => setState(() {
                          _phoneMode = !_phoneMode;
                          _verificationId = null;
                          _error = null;
                        }),
                icon: Icon(_phoneMode ? Icons.email_outlined : Icons.phone_iphone),
                label: Text(_phoneMode ? l10n.useMyEmail : l10n.useMyPhoneNumber),
              ),
              if (_googleSignInReady) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _loading ? null : _signInGoogle,
                  child: Text(l10n.continueWithGoogle),
                ),
              ],
              const SizedBox(height: 28),
              Text(l10n.newToFamilyline, textAlign: TextAlign.center),
              TextButton(
                onPressed: _loading ? null : () => context.push('/signup'),
                child: Text(
                  l10n.createAnAccount,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 12),
              const Center(child: LanguageChoice()),
              const SizedBox(height: 12),
              const TermsLinks(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _submitButton(String label, VoidCallback onPressed) {
    return ElevatedButton(
      onPressed: _loading ? null : onPressed,
      child: _loading
          ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            )
          : Text(label),
    );
  }
}

class _ResetPasswordDialog extends ConsumerStatefulWidget {
  const _ResetPasswordDialog({required this.initialEmail});

  final String initialEmail;

  @override
  ConsumerState<_ResetPasswordDialog> createState() => _ResetPasswordDialogState();
}

class _ResetPasswordDialogState extends ConsumerState<_ResetPasswordDialog> {
  late final _controller = TextEditingController(text: widget.initialEmail);
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _controller.text.trim();
    if (email.isEmpty) {
      setState(() => _error = l10n.pleaseEnterYourEmail);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).sendPasswordReset(email);
      if (mounted) Navigator.pop(context, email);
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      // Don't reveal whether an address has an account.
      if (e.code == 'user-not-found') {
        Navigator.pop(context, email);
        return;
      }
      setState(() {
        _error = friendlyError(e);
        _sending = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(e);
        _sending = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(l10n.chooseANewPassword),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.enterYourEmailAndWellSend),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(labelText: l10n.email, errorText: _error, errorMaxLines: 3),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _sending ? null : _send,
          child: Text(_sending ? l10n.sending : l10n.sendLink),
        ),
      ],
    );
  }
}
