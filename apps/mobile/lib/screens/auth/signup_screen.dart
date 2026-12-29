import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/friendly_errors.dart';
import '../../core/router.dart';
import '../../core/theme.dart';
import '../../services/auth_service.dart';
import '../../widgets/date_of_birth_field.dart';
import '../../widgets/error_notice.dart';
import '../../widgets/legal_links.dart';
import '../../widgets/password_field.dart';

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  String _dateOfBirth = '';
  bool _agreed = false;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  String? _missingAnswer() {
    if (_nameController.text.trim().isEmpty) return 'Please enter your name.';
    if (_emailController.text.trim().isEmpty) return 'Please enter your email.';
    if (_passwordController.text.isEmpty) return 'Please choose a password.';
    if (_dateOfBirth.isEmpty) return 'Please choose your date of birth.';
    if (!_agreed) return 'Please tick the box to agree to the terms.';
    return null;
  }

  Future<void> _signUp() async {
    final missing = _missingAnswer();
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).signUpWithEmail(
            email: _emailController.text,
            password: _passwordController.text,
            displayName: _nameController.text,
            dateOfBirth: _dateOfBirth,
          );
      if (mounted) context.go('/');
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Create your account')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: FamilyLineLogo(size: 48)),
              const SizedBox(height: 24),
              TextField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Your name',
                  helperText: 'The name your family knows you by',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 12),
              PasswordField(
                controller: _passwordController,
                isNew: true,
                helperText: 'Longer is safer. A few words together are easy to remember.',
              ),
              const SizedBox(height: 12),
              DateOfBirthField(
                value: _dateOfBirth,
                onChanged: (value) => setState(() => _dateOfBirth = value),
                helperText: 'Helps us protect children on FamilyLine',
              ),
              const SizedBox(height: 16),
              AgreeToTerms(
                agreed: _agreed,
                onChanged: _loading ? null : (value) => setState(() => _agreed = value),
              ),
              const SizedBox(height: 16),
              if (_error != null) ...[
                ErrorNotice(_error!),
                const SizedBox(height: 16),
              ],
              ElevatedButton(
                onPressed: _loading ? null : _signUp,
                child: _loading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Create account'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => context.pop(),
                child: const Text('Already have an account? Sign in'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
