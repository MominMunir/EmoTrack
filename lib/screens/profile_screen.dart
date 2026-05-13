import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../widgets/bottom_nav_bar.dart';
import '../widgets/toggle_switch.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.showNavBar = true});

  final bool showNavBar;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  int _navIndex = 3; // Profile tab active

  bool _voiceAnalysisOn = true;
  bool _cameraFaceScanOn = true;
  bool _checkInRemindersOn = true;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: Column(
                  children: [
                    _ProfileHero(textTheme: textTheme),
                    const SizedBox(height: 24),
                    const _StatsRow(),
                    const SizedBox(height: 28),
                    Text(
                      'SETTINGS',
                      style: textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        letterSpacing: 2.0,
                        color: kText3,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _SettingsSection(
                      voiceAnalysisOn: _voiceAnalysisOn,
                      cameraFaceScanOn: _cameraFaceScanOn,
                      checkInRemindersOn: _checkInRemindersOn,
                      onVoiceAnalysisChanged: (v) =>
                          setState(() => _voiceAnalysisOn = v),
                      onCameraFaceScanChanged: (v) =>
                          setState(() => _cameraFaceScanOn = v),
                      onCheckInRemindersChanged: (v) =>
                          setState(() => _checkInRemindersOn = v),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
            if (widget.showNavBar)
              BottomNavBar(
                currentIndex: _navIndex,
                onItemSelected: (i) => setState(() => _navIndex = i),
                onFabTap: () {},
              ),
          ],
        ),
      ),
    );
  }
}

class _ProfileHero extends StatelessWidget {
  const _ProfileHero({required this.textTheme});

  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: kGradPrimary,
            boxShadow: [
              BoxShadow(
                color: kAccent.withValues(alpha: 0.35),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: const Text(
            'M',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Momin',
          style: textTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: kText,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Emotional wellness · This week',
          style: textTheme.bodySmall?.copyWith(
            fontSize: 13,
            color: kText2,
          ),
        ),
      ],
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _StatColumn(
            value: '12',
            label: 'Check-ins',
            textTheme: textTheme,
          ),
          Container(
            width: 1,
            height: 36,
            color: kBorder,
          ),
          _StatColumn(
            value: '8',
            label: 'CBT Done',
            textTheme: textTheme,
          ),
          Container(
            width: 1,
            height: 36,
            color: kBorder,
          ),
          _StatColumn(
            value: '78%',
            label: 'Wellness %',
            textTheme: textTheme,
          ),
        ],
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({
    required this.value,
    required this.label,
    required this.textTheme,
  });

  final String value;
  final String label;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: textTheme.titleMedium?.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: kText,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: textTheme.bodySmall?.copyWith(
            fontSize: 11,
            color: kText2,
          ),
        ),
      ],
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.voiceAnalysisOn,
    required this.cameraFaceScanOn,
    required this.checkInRemindersOn,
    required this.onVoiceAnalysisChanged,
    required this.onCameraFaceScanChanged,
    required this.onCheckInRemindersChanged,
  });

  final bool voiceAnalysisOn;
  final bool cameraFaceScanOn;
  final bool checkInRemindersOn;
  final ValueChanged<bool> onVoiceAnalysisChanged;
  final ValueChanged<bool> onCameraFaceScanChanged;
  final ValueChanged<bool> onCheckInRemindersChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        _SettingsRow(
          label: 'Voice Analysis',
          trailing: ToggleSwitch(
            value: voiceAnalysisOn,
            onChanged: onVoiceAnalysisChanged,
          ),
          textTheme: textTheme,
        ),
        const SizedBox(height: 2),
        _SettingsRow(
          label: 'Camera & Face Scan',
          trailing: ToggleSwitch(
            value: cameraFaceScanOn,
            onChanged: onCameraFaceScanChanged,
          ),
          textTheme: textTheme,
        ),
        const SizedBox(height: 2),
        _SettingsRow(
          label: 'Check-In Reminders',
          trailing: ToggleSwitch(
            value: checkInRemindersOn,
            onChanged: onCheckInRemindersChanged,
          ),
          textTheme: textTheme,
        ),
        const SizedBox(height: 2),
        _SettingsRow(
          label: 'Data & Privacy',
          trailing: const Icon(Icons.chevron_right_rounded,
              size: 22, color: kText3),
          textTheme: textTheme,
        ),
        const SizedBox(height: 2),
        _SettingsRow(
          label: 'Emergency Contact',
          trailing: const Icon(Icons.chevron_right_rounded,
              size: 22, color: kText3),
          textTheme: textTheme,
        ),
      ],
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.label,
    required this.trailing,
    required this.textTheme,
  });

  final String label;
  final Widget trailing;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kBorder),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: textTheme.bodyMedium?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: kText,
            ),
          ),
          const Spacer(),
          trailing,
        ],
      ),
    );
  }
}
