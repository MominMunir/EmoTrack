import 'dart:async';

import 'package:flutter/material.dart';

import '../services/account_service.dart';
import '../theme/colors.dart';
import '../widgets/trusted_contact_dialog.dart';
import 'account_gate.dart';
import 'care_follow_up_screen.dart';
import 'insights_screen.dart';
import 'multimodal_fusion_screen.dart';
import 'wellness_report_screen.dart';
import 'wellness_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.showNavBar = true});

  final bool showNavBar;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _account = AccountService.instance;
  final _scope = AccountService.instance.scope;
  bool _busy = false;
  String? _savingPrefKey;
  String? _savedPrefKey;
  ({String key, String label, bool value, String error})? _prefFailure;
  bool _savingProfile = false;
  bool _profileSaved = false;
  ({Map<String, dynamic> fields, String error})? _profileFailure;
  Timer? _savedFeedbackTimer;

  @override
  void dispose() {
    _savedFeedbackTimer?.cancel();
    super.dispose();
  }

  void _scheduleSavedClear() {
    _savedFeedbackTimer?.cancel();
    _savedFeedbackTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _savedPrefKey = null;
        _profileSaved = false;
      });
    });
  }

  Future<void> _action(Future<void> Function() action) async {
    if (_busy || _account.switching || _account.scope != _scope) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) _message(AccountService.errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePreference(String key, String label, bool value) async {
    if (_busy || _savingPrefKey != null) return;
    setState(() {
      _savingPrefKey = key;
      _savedPrefKey = null;
      _prefFailure = null;
    });
    try {
      await _account.updateProfile({key: value}, expectedScope: _scope);
      if (!mounted) return;
      setState(() {
        _savingPrefKey = null;
        _savedPrefKey = key;
      });
      _scheduleSavedClear();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savingPrefKey = null;
        _prefFailure = (
          key: key,
          label: label,
          value: value,
          error: AccountService.errorMessage(e),
        );
      });
    }
  }

  Future<void> _saveProfileFields(Map<String, dynamic> fields) async {
    if (_busy || _savingProfile) return;
    setState(() {
      _savingProfile = true;
      _profileSaved = false;
      _profileFailure = null;
    });
    try {
      await _account.updateProfile(fields, expectedScope: _scope);
      if (!mounted) return;
      setState(() {
        _savingProfile = false;
        _profileSaved = true;
      });
      _scheduleSavedClear();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savingProfile = false;
        _profileFailure = (
          fields: fields,
          error: AccountService.errorMessage(e),
        );
      });
    }
  }

  void _message(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  void _returnToGate() => Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const AccountGate()),
    (_) => false,
  );

  void _open(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  DialogRoute<bool> _accountDialog(WidgetBuilder builder) {
    final navigator = Navigator.of(context, rootNavigator: true);
    return DialogRoute<bool>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: builder,
    );
  }

  Future<void> _edit() async {
    final name = TextEditingController(text: _account.displayName);
    final goals = TextEditingController(
      text: '${_account.profile['goals'] ?? ''}',
    );
    var invalidName = false;
    final route = _accountDialog(
      (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: kSurface,
          title: const Text('Personalize your account'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  maxLength: 80,
                  decoration: InputDecoration(
                    labelText: 'Name',
                    errorText: invalidName ? 'Enter a name.' : null,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: goals,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Wellness goals',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty) {
                  setDialogState(() => invalidName = true);
                  return;
                }
                Navigator.pop(context, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final save = await Navigator.of(context, rootNavigator: true).push(route);
    final newName = name.text.trim();
    final newGoals = goals.text.trim();
    await route.completed;
    name.dispose();
    goals.dispose();
    if (save == true && mounted) {
      await _saveProfileFields({'name': newName, 'goals': newGoals});
    }
  }

  Future<void> _delete() async {
    final password = TextEditingController();
    final route = _accountDialog(
      (context) => AlertDialog(
        backgroundColor: kSurface,
        title: const Text('Delete your account?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'This permanently removes your cloud profile, check-ins, CBT completions and reports. Internet and reauthentication are required.',
              ),
              if (_account.user?.providerData.any(
                    (p) => p.providerId == 'password',
                  ) ==
                  true) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Current password',
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: kDanger),
            child: const Text('Delete permanently'),
          ),
        ],
      ),
    );
    final confirm = await Navigator.of(
      context,
      rootNavigator: true,
    ).push(route);
    final value = password.text;
    await route.completed;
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
        backgroundColor: kSurface,
        title: const Text('Import device history?'),
        content: const Text(
          'Confirm that the legacy reports and guest history on this device belong to you. Copies will be saved and synced to your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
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
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final textTheme = Theme.of(context).textTheme;

    return AnimatedBuilder(
      animation: _account,
      builder: (_, _) {
        if (_account.scope != _scope) {
          return Scaffold(
            backgroundColor: kBg,
            appBar: AppBar(title: const Text('Profile')),
            body: const Center(
              child: Text('Account changed. Reopen Profile to continue.'),
            ),
          );
        }
        final user = _account.user;
        final checkinsCount = _account.ofKind('checkin').length;
        final exercisesCount = _account.ofKind('cbt').length;
        final reportsCount = _account.ofKind('fusion').length;
        final goals = '${_account.profile['goals'] ?? ''}'.trim();

        return Scaffold(
          backgroundColor: kBg,
          appBar: AppBar(
            backgroundColor: kBg,
            surfaceTintColor: Colors.transparent,
            automaticallyImplyLeading: widget.showNavBar,
            title: const Text('Profile'),
          ),
          body: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ProfileHeaderCard(
                    displayName: _account.displayName,
                    subtitle: user?.email ?? 'Guest · stored on this device',
                    syncLabel: _account.syncLabel,
                    syncError: _account.syncError,
                    setupError: _account.setupError,
                    goals: goals,
                    busy: _busy,
                    savingProfile: _savingProfile,
                    profileSaved: _profileSaved,
                    profileFailure: _profileFailure,
                    reduceMotion: reduceMotion,
                    onEditProfile: _edit,
                    onRetryProfile: _profileFailure == null
                        ? null
                        : () => _saveProfileFields(_profileFailure!.fields),
                    onRetrySync: user == null
                        ? null
                        : () => _action(_account.sync),
                  ),
                  const SizedBox(height: 16),
                  _ShortcutStrip(
                    checkinsCount: checkinsCount,
                    exercisesCount: exercisesCount,
                    reportsCount: reportsCount,
                    onOpenInsights: () => _open(const InsightsScreen()),
                    onOpenWellness: () => _open(const WellnessScreen()),
                    onOpenFusion: () => _open(const MultimodalFusionScreen()),
                  ),
                  const SizedBox(height: 24),
                  const _SectionHeading('Preferences'),
                  const SizedBox(height: 10),
                  _GroupedSettingsContainer(
                    children: [
                      _PreferenceSwitchTile(
                        title: 'Voice analysis',
                        value: _account.profile['voiceEnabled'] != false,
                        saving: _savingPrefKey == 'voiceEnabled',
                        saved: _savedPrefKey == 'voiceEnabled',
                        disabled: _busy || _savingPrefKey != null,
                        reduceMotion: reduceMotion,
                        onChanged: (v) => _savePreference(
                          'voiceEnabled',
                          'Voice analysis',
                          v,
                        ),
                      ),
                      const _HairlineDivider(),
                      _PreferenceSwitchTile(
                        title: 'Camera and face analysis',
                        value: _account.profile['cameraEnabled'] != false,
                        saving: _savingPrefKey == 'cameraEnabled',
                        saved: _savedPrefKey == 'cameraEnabled',
                        disabled: _busy || _savingPrefKey != null,
                        reduceMotion: reduceMotion,
                        onChanged: (v) => _savePreference(
                          'cameraEnabled',
                          'Camera and face analysis',
                          v,
                        ),
                      ),
                      const _HairlineDivider(),
                      _PreferenceSwitchTile(
                        title: 'Daily in-app check-in reminder',
                        subtitle:
                            'Shows a nudge on Home when you have no check-in today.',
                        value: _account.profile['remindersEnabled'] == true,
                        saving: _savingPrefKey == 'remindersEnabled',
                        saved: _savedPrefKey == 'remindersEnabled',
                        disabled: _busy || _savingPrefKey != null,
                        reduceMotion: reduceMotion,
                        onChanged: (v) => _savePreference(
                          'remindersEnabled',
                          'Daily in-app check-in reminder',
                          v,
                        ),
                      ),
                    ],
                  ),
                  if (_prefFailure case final failure?) ...[
                    const SizedBox(height: 10),
                    _InlineErrorRetryBanner(
                      message:
                          'Could not save ${failure.label}: ${failure.error}',
                      onRetry: _savingPrefKey != null
                          ? null
                          : () => _savePreference(
                              failure.key,
                              failure.label,
                              failure.value,
                            ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  const _SectionHeading('Support and Privacy'),
                  const SizedBox(height: 10),
                  _GroupedSettingsContainer(
                    children: [
                      _ActionTile(
                        icon: Icons.person_outline_rounded,
                        iconColor: kAccent3,
                        title: 'Trusted contact',
                        subtitle:
                            _account.trustedContact?.name ??
                            'Set a contact on this device',
                        enabled: !_busy,
                        onTap: () => editTrustedContact(context),
                      ),
                      const _HairlineDivider(),
                      _ActionTile(
                        icon: Icons.share_outlined,
                        iconColor: kAccent,
                        title: 'Generate & Share Wellness Report',
                        subtitle:
                            'Choose sections, review preview, save or share',
                        enabled: !_busy,
                        onTap: () => _open(const WellnessReportScreen()),
                      ),
                      if (_account.careFollowUp case final care?) ...[
                        const _HairlineDivider(),
                        _ActionTile(
                          icon: Icons.medical_services_outlined,
                          iconColor: kAccent2,
                          title: 'Care follow-up',
                          subtitle:
                              'Manage assigned clinician permission and inbox',
                          enabled: !_busy,
                          onTap: () => _open(CareFollowUpScreen(service: care)),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 24),
                  const _SectionHeading('Account'),
                  const SizedBox(height: 10),
                  if (user == null)
                    _GroupedSettingsContainer(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'You are using EmoTrack as a guest. Your check-ins and exercises stay on this device.',
                                style: textTheme.bodySmall?.copyWith(
                                  color: kText2,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 14),
                              FilledButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _action(() async {
                                        await _account.signOut();
                                        if (mounted) _returnToGate();
                                      }),
                                style: FilledButton.styleFrom(
                                  backgroundColor: kAccent,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: const Icon(Icons.login_rounded),
                                label: const Text('Sign in / create account'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  else ...[
                    if (!user.emailVerified) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: kAccent4.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: kAccent4.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.mark_email_unread_outlined,
                                  size: 18,
                                  color: kAccent4,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Your email has not been verified.',
                                    style: textTheme.titleSmall?.copyWith(
                                      color: kText,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _action(() async {
                                          await _account.verifyEmail();
                                          if (mounted) {
                                            _message(
                                              'Verification email sent.',
                                            );
                                          }
                                        }),
                                  child: const Text('Send verification email'),
                                ),
                                FilledButton.tonal(
                                  onPressed: _busy
                                      ? null
                                      : () => _action(_account.reloadUser),
                                  child: const Text('I have verified my email'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                    _GroupedSettingsContainer(
                      children: [
                        _ActionTile(
                          icon: Icons.sync_rounded,
                          iconColor: kAccent3,
                          title: 'Retry cloud sync',
                          subtitle: _account.syncLabel,
                          enabled: !_busy,
                          onTap: () => _action(_account.sync),
                        ),
                        const _HairlineDivider(),
                        _ActionTile(
                          icon: Icons.file_download_outlined,
                          iconColor: kAccent,
                          title: 'Import existing device history',
                          subtitle: 'Copy local guest history to this account',
                          enabled: !_busy,
                          onTap: _import,
                        ),
                        if (user.email != null) ...[
                          const _HairlineDivider(),
                          _ActionTile(
                            icon: Icons.lock_reset_rounded,
                            iconColor: kText2,
                            title: 'Reset password',
                            subtitle: 'Send a reset link to ${user.email}',
                            enabled: !_busy,
                            onTap: () => _action(() async {
                              await _account.resetPassword(user.email!);
                              if (mounted) {
                                _message('Password reset email requested.');
                              }
                            }),
                          ),
                        ],
                        const _HairlineDivider(),
                        _ActionTile(
                          icon: Icons.logout_rounded,
                          iconColor: kText,
                          title: 'Sign out',
                          subtitle: 'Return to sign-in screen',
                          enabled: !_busy,
                          onTap: () => _action(() async {
                            await _account.signOut();
                            if (mounted) _returnToGate();
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    const _SectionHeading('Danger Zone'),
                    const SizedBox(height: 10),
                    Material(
                      color: kDanger.withValues(alpha: 0.08),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(
                          color: kDanger.withValues(alpha: 0.35),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _ActionTile(
                        icon: Icons.delete_forever_outlined,
                        iconColor: kDanger,
                        titleColor: kDanger,
                        title: 'Delete account',
                        subtitle:
                            'Permanently erase cloud profile, check-ins, and reports',
                        enabled: !_busy,
                        onTap: _delete,
                      ),
                    ),
                  ],
                  if (_busy) ...[
                    const SizedBox(height: 16),
                    const LinearProgressIndicator(),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProfileHeaderCard extends StatelessWidget {
  const _ProfileHeaderCard({
    required this.displayName,
    required this.subtitle,
    required this.syncLabel,
    required this.syncError,
    required this.setupError,
    required this.goals,
    required this.busy,
    required this.savingProfile,
    required this.profileSaved,
    required this.profileFailure,
    required this.reduceMotion,
    required this.onEditProfile,
    required this.onRetryProfile,
    required this.onRetrySync,
  });

  final String displayName;
  final String subtitle;
  final String syncLabel;
  final String? syncError;
  final String? setupError;
  final String goals;
  final bool busy;
  final bool savingProfile;
  final bool profileSaved;
  final ({Map<String, dynamic> fields, String error})? profileFailure;
  final bool reduceMotion;
  final VoidCallback onEditProfile;
  final VoidCallback? onRetryProfile;
  final VoidCallback? onRetrySync;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final initial = displayName.trim().isEmpty
        ? '?'
        : displayName.trim().substring(0, 1).toUpperCase();
    final hasSyncIssue = syncError != null || setupError != null;
    final statusColor = hasSyncIssue
        ? kAccent4
        : syncLabel == 'Synced'
        ? kAccent3
        : kAccent;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: kAccent.withValues(alpha: 0.28)),
        gradient: const LinearGradient(
          colors: [Color(0xFF1A1D2E), Color(0xFF181A24)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final compactHeader = constraints.maxWidth < 310 || textScale > 1.25;
          final editButton = OutlinedButton.icon(
            onPressed: (busy || savingProfile) ? null : onEditProfile,
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text('Edit profile'),
            style: OutlinedButton.styleFrom(
              foregroundColor: kText,
              side: const BorderSide(color: kBorder),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(50),
              ),
            ),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      gradient: kGradPrimary,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initial,
                      style: textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: kText,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: textTheme.bodySmall?.copyWith(color: kText2),
                        ),
                      ],
                    ),
                  ),
                  if (!compactHeader) ...[const SizedBox(width: 8), editButton],
                ],
              ),
              if (compactHeader) ...[const SizedBox(height: 12), editButton],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(50),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: statusColor,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            syncLabel,
                            style: textTheme.labelSmall?.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    child: savingProfile
                        ? Row(
                            key: const ValueKey('saving_profile'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.sync_rounded,
                                size: 14,
                                color: kAccent,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Saving profile...',
                                style: textTheme.bodySmall?.copyWith(
                                  color: kText2,
                                ),
                              ),
                            ],
                          )
                        : profileSaved
                        ? Row(
                            key: const ValueKey('saved_profile'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.check_circle_rounded,
                                size: 14,
                                color: kAccent3,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Profile saved',
                                style: textTheme.bodySmall?.copyWith(
                                  color: kAccent3,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
              if (goals.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: kSurface2,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.flag_outlined,
                        size: 16,
                        color: kAccent3,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          goals,
                          style: textTheme.bodySmall?.copyWith(
                            color: kText,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (profileFailure != null) ...[
                const SizedBox(height: 12),
                _InlineErrorRetryBanner(
                  message: 'Could not save profile: ${profileFailure!.error}',
                  onRetry: savingProfile ? null : onRetryProfile,
                ),
              ],
              if (syncError != null) ...[
                const SizedBox(height: 10),
                _InlineErrorRetryBanner(
                  message: syncError!,
                  onRetry: busy ? null : onRetrySync,
                ),
              ],
              if (setupError != null) ...[
                const SizedBox(height: 8),
                Text(
                  setupError!,
                  style: textTheme.bodySmall?.copyWith(color: kText2),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ShortcutStrip extends StatelessWidget {
  const _ShortcutStrip({
    required this.checkinsCount,
    required this.exercisesCount,
    required this.reportsCount,
    required this.onOpenInsights,
    required this.onOpenWellness,
    required this.onOpenFusion,
  });

  final int checkinsCount;
  final int exercisesCount;
  final int reportsCount;
  final VoidCallback onOpenInsights;
  final VoidCallback onOpenWellness;
  final VoidCallback onOpenFusion;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final useWrap = constraints.maxWidth < 340 || textScale > 1.35;
        final items = [
          _ShortcutTile(
            count: checkinsCount,
            label: 'Check-ins',
            destinationHint: 'Insights',
            accent: kAccent,
            onTap: onOpenInsights,
          ),
          _ShortcutTile(
            count: exercisesCount,
            label: 'Exercises',
            destinationHint: 'Wellness',
            accent: kAccent3,
            onTap: onOpenWellness,
          ),
          _ShortcutTile(
            count: reportsCount,
            label: 'Reports',
            destinationHint: 'Analysis',
            accent: kAccent2,
            onTap: onOpenFusion,
          ),
        ];
        if (useWrap) {
          final width = (constraints.maxWidth - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final item in items) SizedBox(width: width, child: item),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: items[0]),
            const SizedBox(width: 10),
            Expanded(child: items[1]),
            const SizedBox(width: 10),
            Expanded(child: items[2]),
          ],
        );
      },
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({
    required this.count,
    required this.label,
    required this.destinationHint,
    required this.accent,
    required this.onTap,
  });

  final int count;
  final String label;
  final String destinationHint;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '$count $label, open $destinationHint',
      child: Material(
        color: kSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: kBorder),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '$count',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: kText,
                      ),
                    ),
                    Icon(Icons.arrow_outward_rounded, size: 16, color: accent),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: textTheme.bodySmall?.copyWith(
                    color: kText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  destinationHint,
                  style: textTheme.labelSmall?.copyWith(color: kText2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title.toUpperCase(),
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        fontSize: 11,
        letterSpacing: 1.8,
        color: kText2,
      ),
    );
  }
}

class _GroupedSettingsContainer extends StatelessWidget {
  const _GroupedSettingsContainer({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: kBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

class _HairlineDivider extends StatelessWidget {
  const _HairlineDivider();

  @override
  Widget build(BuildContext context) =>
      const Divider(height: 1, thickness: 1, color: kBorder);
}

class _PreferenceSwitchTile extends StatelessWidget {
  const _PreferenceSwitchTile({
    required this.title,
    this.subtitle,
    required this.value,
    required this.saving,
    required this.saved,
    required this.disabled,
    required this.reduceMotion,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final bool saving;
  final bool saved;
  final bool disabled;
  final bool reduceMotion;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      activeThumbColor: Colors.white,
      activeTrackColor: kAccent,
      title: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: textTheme.bodyMedium?.copyWith(
                color: kText,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          AnimatedSwitcher(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 160),
            child: saving
                ? Padding(
                    key: const ValueKey('saving'),
                    padding: const EdgeInsets.only(left: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.sync_rounded,
                          size: 14,
                          color: kAccent,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Saving...',
                          style: textTheme.labelSmall?.copyWith(color: kText2),
                        ),
                      ],
                    ),
                  )
                : saved
                ? Padding(
                    key: const ValueKey('saved'),
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      'Saved',
                      style: textTheme.labelSmall?.copyWith(
                        color: kAccent3,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: textTheme.bodySmall?.copyWith(color: kText2),
            ),
      value: value,
      onChanged: disabled ? null : onChanged,
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.titleColor,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final Color? titleColor;
  final String title;
  final String? subtitle;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      enabled: enabled,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, size: 19, color: iconColor),
      ),
      title: Text(
        title,
        style: textTheme.bodyMedium?.copyWith(
          color: titleColor ?? kText,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: textTheme.bodySmall?.copyWith(color: kText2),
            ),
      trailing: const Icon(Icons.chevron_right_rounded, color: kText2),
      onTap: enabled ? onTap : null,
    );
  }
}

class _InlineErrorRetryBanner extends StatelessWidget {
  const _InlineErrorRetryBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: kDanger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kDanger.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, size: 18, color: kDanger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodySmall?.copyWith(color: kText),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(foregroundColor: kText),
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }
}
