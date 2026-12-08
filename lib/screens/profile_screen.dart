import 'package:flutter/material.dart';
import '../widgets/trusted_contact_dialog.dart';
import 'wellness_report_screen.dart';
import '../services/account_service.dart';
import 'account_gate.dart';
import 'care_follow_up_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.showNavBar = true});
  final bool showNavBar;
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _account = AccountService.instance;
  bool _busy = false;
  Future<void> _action(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) _message(AccountService.errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));
  void _returnToGate() => Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const AccountGate()),
    (_) => false,
  );
  Future<void> _edit() async {
    final name = TextEditingController(text: _account.displayName);
    final goals = TextEditingController(
      text: '${_account.profile['goals'] ?? ''}',
    );
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Personalize your account'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            TextField(
              controller: goals,
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Wellness goals'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (name.text.trim().isNotEmpty) Navigator.pop(context, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final newName = name.text.trim(), newGoals = goals.text.trim();
    // Dispose after the dialog's closing animation has released its fields.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    name.dispose();
    goals.dispose();
    if (save == true && mounted) {
      await _action(
        () => _account.updateProfile({'name': newName, 'goals': newGoals}),
      );
    }
  }

  Future<void> _delete() async {
    final password = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'This permanently removes your cloud profile, check-ins, CBT completions and reports. Internet and reauthentication are required.',
            ),
            if (_account.user?.providerData.any(
                  (p) => p.providerId == 'password',
                ) ==
                true)
              TextField(
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete permanently'),
          ),
        ],
      ),
    );
    final value = password.text;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    password.dispose();
    if (confirm == true && mounted) {
      await _action(() async {
        await _account.deleteAccount(value);
        if (mounted) _returnToGate();
      });
    }
  }

  Future<void> _import() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import device history?'),
        content: const Text(
          'Confirm that the legacy reports and guest history on this device belong to you. Copies will be saved and synced to your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      await _action(() async {
        final count = await _account.importDeviceReports();
        if (mounted) _message('$count records imported.');
      });
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _account,
    builder: (_, _) {
      final user = _account.user;
      return Scaffold(
        appBar: AppBar(title: const Text('Your profile')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            CircleAvatar(
              radius: 36,
              child: Text(
                _account.displayName.isEmpty
                    ? '?'
                    : _account.displayName.substring(0, 1).toUpperCase(),
              ),
            ),
            ListTile(
              title: Text(_account.displayName),
              subtitle: Text(user?.email ?? 'Guest · stored on this device'),
            ),
            Text(_account.syncLabel),
            if (_account.syncError != null) Text(_account.syncError!),
            if (_account.setupError != null) Text(_account.setupError!),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              children: [
                Text('${_account.ofKind('checkin').length} check-ins'),
                Text('${_account.ofKind('cbt').length} CBT completed'),
                Text('${_account.ofKind('fusion').length} reports'),
              ],
            ),
            ListTile(
              title: const Text('Your wellness goals'),
              leading: const Icon(Icons.flag_outlined),
              subtitle: Text(
                '${_account.profile['goals'] ?? 'Add goals to personalize your profile.'}',
              ),
            ),
            if (_account.ofKind('checkin').isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Recent check-ins'),
              ..._account
                  .ofKind('checkin')
                  .take(10)
                  .map(
                    (record) => ListTile(
                      title: Text('${record['emotion']} · ${record['source']}'),
                      subtitle: Text('${record['capturedAt']}'),
                    ),
                  ),
            ],
            OutlinedButton(
              onPressed: _busy ? null : _edit,
              child: const Text('Edit name and goals'),
            ),
            SwitchListTile(
              title: const Text('Voice analysis'),
              value: _account.profile['voiceEnabled'] != false,
              onChanged: _busy
                  ? null
                  : (v) => _action(
                      () => _account.updateProfile({'voiceEnabled': v}),
                    ),
            ),
            SwitchListTile(
              title: const Text('Camera and face analysis'),
              value: _account.profile['cameraEnabled'] != false,
              onChanged: _busy
                  ? null
                  : (v) => _action(
                      () => _account.updateProfile({'cameraEnabled': v}),
                    ),
            ),
            SwitchListTile(
              title: const Text('Daily in-app check-in reminder'),
              subtitle: const Text(
                'Shows a nudge on Home when you have no check-in today.',
              ),
              value: _account.profile['remindersEnabled'] == true,
              onChanged: _busy
                  ? null
                  : (v) => _action(
                      () => _account.updateProfile({'remindersEnabled': v}),
                    ),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Trusted contact'),
              subtitle: Text(
                _account.trustedContact?.name ?? 'Set a contact on this device',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: _busy ? null : () => editTrustedContact(context),
            ),
            if (_account.careFollowUp case final care?)
              ListTile(
                leading: const Icon(Icons.medical_services_outlined),
                title: const Text('Care follow-up'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CareFollowUpScreen(service: care),
                        ),
                      ),
              ),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const WellnessReportScreen(),
                      ),
                    ),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Generate & Share Wellness Report'),
            ),
            if (user != null) ...[
              if (!user.emailVerified) ...[
                const Text('Your email has not been verified.'),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _action(() async {
                          await _account.verifyEmail();
                          if (mounted) _message('Verification email sent.');
                        }),
                  child: const Text('Send verification email'),
                ),
                TextButton(
                  onPressed: _busy ? null : () => _action(_account.reloadUser),
                  child: const Text('I have verified my email'),
                ),
              ],
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _action(() async {
                        await _account.resetPassword(user.email!);
                        if (mounted) {
                          _message('Password reset email requested.');
                        }
                      }),
                child: const Text('Reset password'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : () => _action(_account.sync),
                child: const Text('Retry cloud sync'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : _import,
                child: const Text('Import existing device history'),
              ),
              TextButton(
                onPressed: _busy ? null : _delete,
                child: const Text(
                  'Delete account',
                  style: TextStyle(color: Colors.red),
                ),
              ),
            ],
            ElevatedButton(
              onPressed: _busy
                  ? null
                  : () => _action(() async {
                      await _account.signOut();
                      if (mounted) _returnToGate();
                    }),
              child: Text(
                user == null ? 'Sign in / create account' : 'Sign out',
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
          ],
        ),
      );
    },
  );
}
