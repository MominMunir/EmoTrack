import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../theme/colors.dart';
import '../widgets/primary_button.dart';
import 'main_shell_screen.dart';

/// Shown after onboarding to request camera and microphone permissions.
/// Requests permissions from the system when user taps "Allow & Continue".
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> {
  bool _isRequesting = false;

  Future<void> _requestAndContinue() async {
    if (_isRequesting) return;
    setState(() => _isRequesting = true);

    final cameraStatus = await Permission.camera.request();
    final micStatus = await Permission.microphone.request();

    setState(() => _isRequesting = false);

    final cameraDenied = !cameraStatus.isGranted;
    final micDenied = !micStatus.isGranted;
    final cameraPermanent = cameraStatus.isPermanentlyDenied;
    final micPermanent = micStatus.isPermanentlyDenied;

    if (cameraPermanent || micPermanent) {
      if (!mounted) return;
      final which = [
        if (cameraPermanent) 'Camera',
        if (micPermanent) 'Microphone',
      ].join(' and ');
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: kSurface2,
          title: Text(
            'Permission denied',
            style: TextStyle(color: kText),
          ),
          content: Text(
            '$which can only be enabled in app settings.',
            style: TextStyle(color: kText2),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('Cancel', style: TextStyle(color: kText2)),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                openAppSettings();
              },
              child: Text('Open Settings', style: TextStyle(color: kAccent)),
            ),
          ],
        ),
      );
      return;
    }

    if (cameraDenied || micDenied) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cameraDenied && micDenied
                ? 'Camera and microphone are needed for full features.'
                : 'Some permissions were denied. You can enable them later in Settings.',
          ),
          backgroundColor: kSurface2,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const MainShellScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 40, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 20),
              Text(
                'One more step',
                style: textTheme.headlineSmall?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: kText,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'EmoTrack uses your camera and microphone for voice check-ins, face scan, and emotion analysis. You can change these in Settings anytime.',
                style: textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  height: 1.5,
                  color: kText2,
                ),
              ),
              const SizedBox(height: 32),
              _PermissionRow(
                icon: Icons.videocam_rounded,
                title: 'Camera',
                subtitle: 'For face scan and emotion cues',
                textTheme: textTheme,
              ),
              const SizedBox(height: 14),
              _PermissionRow(
                icon: Icons.mic_rounded,
                title: 'Microphone',
                subtitle: 'For voice check-ins and tone analysis',
                textTheme: textTheme,
              ),
              const SizedBox(height: 36),
              PrimaryButton(
                label: _isRequesting ? 'Requesting…' : 'Allow & Continue',
                onPressed: _isRequesting ? null : _requestAndContinue,
              ),
              const SizedBox(height: 16),
              Center(
                child: GestureDetector(
                  onTap: _isRequesting
                      ? null
                      : () {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (_) => const MainShellScreen(),
                            ),
                          );
                        },
                  child: Text(
                    'Skip for now',
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      color: kText3,
                      decoration: TextDecoration.underline,
                    ),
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

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.textTheme,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: kSurface3,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, size: 24, color: kAccent3),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: textTheme.titleSmall?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: kText,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: kText2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
