import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../widgets/input_field.dart';
import '../widgets/primary_button.dart';
import '../services/account_service.dart';
import 'account_gate.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  int _tabIndex = 0; // 0 = Sign In, 1 = Sign Up
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  String? _errorText;
  bool _busy = false;

  Future<void> _run(
    Future<void> Function() action, {
    bool navigate = true,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      await action();
      if (mounted && navigate) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const AccountGate()),
          (_) => false,
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errorText = AccountService.errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (_busy) return;
    final isSignIn = _tabIndex == 0;
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _errorText = 'Please enter a valid email address.';
      });
      return;
    }
    if (password.length < 6) {
      setState(() {
        _errorText = 'Password should be at least 6 characters.';
      });
      return;
    }
    if (!isSignIn && (name.isEmpty || name.length > 80)) {
      setState(() => _errorText = 'Enter a name between 1 and 80 characters.');
      return;
    }
    await _run(
      () => isSignIn
          ? AccountService.instance.signIn(email, password)
          : AccountService.instance.signUp(name, email, password),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isSignIn = _tabIndex == 0;

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Logo row + Skip
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          gradient: kGradPrimary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: const Text('🧠', style: TextStyle(fontSize: 20)),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'EmoTrack',
                        style: textTheme.titleMedium?.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: kText,
                        ),
                      ),
                    ],
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(AccountService.instance.enterGuest),
                    child: Text(
                      'Use locally',
                      style: textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: kText3,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 26),
              if (AccountService.instance.setupError != null)
                Text(
                  AccountService.instance.setupError!,
                  style: const TextStyle(color: Colors.orange),
                ),
              Text(
                isSignIn ? 'Welcome back' : 'Create your account',
                style: textTheme.headlineSmall?.copyWith(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: kText,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isSignIn
                    ? 'Sign in to continue tracking your emotional health.'
                    : 'A few details so EmoTrack can support you best.',
                style: textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  color: kText2,
                ),
              ),
              const SizedBox(height: 22),
              _AuthTabs(
                index: _tabIndex,
                onChanged: (i) => setState(() => _tabIndex = i),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!isSignIn) ...[
                        InputField(
                          label: 'Name',
                          hintText: 'How should EmoTrack greet you?',
                          controller: _nameController,
                        ),
                        const SizedBox(height: 14),
                      ],
                      InputField(
                        label: 'Email',
                        hintText: 'you@example.com',
                        controller: _emailController,
                      ),
                      const SizedBox(height: 14),
                      InputField(
                        label: 'Password',
                        hintText: '••••••••',
                        obscureText: true,
                        controller: _passwordController,
                      ),
                      if (isSignIn) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: GestureDetector(
                            onTap: () => _run(() async {
                              final email = _emailController.text.trim();
                              if (!email.contains('@')) {
                                throw StateError('Enter your email first.');
                              }
                              await AccountService.instance.resetPassword(
                                email,
                              );
                              if (mounted) {
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'If an account exists, a password reset email will be sent.',
                                    ),
                                  ),
                                );
                              }
                            }, navigate: false),
                            child: Text(
                              'Forgot password?',
                              style: textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                                color: kAccent,
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                      PrimaryButton(
                        label: _busy
                            ? 'Please wait…'
                            : isSignIn
                            ? 'Sign In'
                            : 'Create account',
                        onPressed: _busy ? null : _handleSubmit,
                      ),
                      if (_errorText != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _errorText!,
                          style: textTheme.bodySmall?.copyWith(
                            fontSize: 12,
                            color: Colors.redAccent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      const _AuthDivider(),
                      const SizedBox(height: 16),
                      _GoogleButton(
                        onTap: _busy
                            ? null
                            : () => _run(AccountService.instance.googleSignIn),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AuthTabs extends StatelessWidget {
  const _AuthTabs({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          _TabPill(
            label: 'Sign In',
            selected: index == 0,
            onTap: () => onChanged(0),
            textTheme: textTheme,
          ),
          _TabPill(
            label: 'Sign Up',
            selected: index == 1,
            onTap: () => onChanged(1),
            textTheme: textTheme,
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.textTheme,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? kSurface3 : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: textTheme.titleSmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? kText : kText2,
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthDivider extends StatelessWidget {
  const _AuthDivider();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(child: Container(height: 1, color: kBorder)),
        const SizedBox(width: 10),
        Text(
          'or continue with',
          style: textTheme.bodySmall?.copyWith(fontSize: 12, color: kText3),
        ),
        const SizedBox(width: 10),
        Expanded(child: Container(height: 1, color: kBorder)),
      ],
    );
  }
}

class _GoogleButton extends StatelessWidget {
  const _GoogleButton({this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          color: kSurface2,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kBorder, width: 1.5),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
              ),
              alignment: Alignment.center,
              child: Text(
                'G',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.black87,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'Continue with Google',
              style: textTheme.titleSmall?.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: kText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
