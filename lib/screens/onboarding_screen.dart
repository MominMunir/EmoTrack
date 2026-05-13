import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../widgets/primary_button.dart';
import '../widgets/toggle_switch.dart';
import 'permissions_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  int _preferredMode = 0;
  int _frequency = 0;
  bool _shareInsights = true;
  bool _shareResearch = false;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(
                children: [
                  const Spacer(),
                  GestureDetector(
                    onTap: () => _goToPage(3),
                    child: Text(
                      'Skip',
                      style: textTheme.bodyMedium?.copyWith(
                            fontSize: 13,
                            color: kText3,
                          ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                child: Column(
                  children: [
                    Expanded(
                      child: PageView(
                        controller: _pageController,
                        onPageChanged: (index) {
                          setState(() => _currentPage = index);
                        },
                        children: [
                          _OnboardInfoPage(
                            icon: '🎭',
                            borderColor: kAccent,
                            bgColor: kAccent.withValues(alpha: 0.18),
                            title: 'Understand Your Emotions',
                            body:
                                "EmoTrack blends your voice, check-ins, and wearable signals to interpret how you're really doing.",
                          ),
                          _OnboardInfoPage(
                            icon: '📊',
                            borderColor: kAccent3,
                            bgColor: kAccent3.withValues(alpha: 0.14),
                            title: 'Track Patterns Over Time',
                            body:
                                'See how sleep, social time, and work load shape your emotional baseline day by day.',
                          ),
                          _OnboardPrivacyPage(),
                          _OnboardPreferencesPage(
                            preferredMode: _preferredMode,
                            frequency: _frequency,
                            shareInsights: _shareInsights,
                            shareResearch: _shareResearch,
                            onPreferredModeChanged: (v) =>
                                setState(() => _preferredMode = v),
                            onFrequencyChanged: (v) =>
                                setState(() => _frequency = v),
                            onShareInsightsChanged: (v) =>
                                setState(() => _shareInsights = v),
                            onShareResearchChanged: (v) =>
                                setState(() => _shareResearch = v),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    _OnboardDots(
                      pageCount: 4,
                      currentIndex: _currentPage,
                    ),
                    const SizedBox(height: 18),
                    if (_currentPage < 3)
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kAccent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () {
                            _goToPage((_currentPage + 1).clamp(0, 3));
                          },
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Continue',
                                style: textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.arrow_forward_rounded,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      PrimaryButton(
                        label: 'All done — Let\'s start 🎉',
                        onPressed: () {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (_) => const PermissionsScreen(),
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OnboardInfoPage extends StatelessWidget {
  const _OnboardInfoPage({
    required this.icon,
    required this.borderColor,
    required this.bgColor,
    required this.title,
    required this.body,
  });

  final String icon;
  final Color borderColor;
  final Color bgColor;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 110,
          height: 110,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(32),
            border: Border.all(
              color: borderColor.withValues(alpha: 0.8),
              width: 1.8,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            icon,
            style: const TextStyle(fontSize: 50),
          ),
        ),
        const SizedBox(height: 26),
        Text(
          title,
          textAlign: TextAlign.center,
          style: textTheme.titleLarge?.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: kText,
              ),
        ),
        const SizedBox(height: 10),
        Text(
          body,
          textAlign: TextAlign.center,
          style: textTheme.bodyMedium?.copyWith(
                fontSize: 14,
                height: 1.6,
                color: kText2,
              ),
        ),
      ],
    );
  }
}

class _OnboardPrivacyPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                color: kAccent4.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(32),
                border: Border.all(
                  color: kAccent4.withValues(alpha: 0.8),
                  width: 1.8,
                ),
              ),
              alignment: Alignment.center,
              child: const Text(
                '🔒',
                style: TextStyle(fontSize: 50),
              ),
            ),
            const SizedBox(height: 26),
            Text(
              'Your Privacy is Sacred',
              textAlign: TextAlign.center,
              style: textTheme.titleLarge?.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: kText,
                  ),
            ),
            const SizedBox(height: 12),
            Text(
              'You stay in control of what you share. EmoTrack never sells your data.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                    fontSize: 14,
                    height: 1.6,
                    color: kText2,
                  ),
            ),
            const SizedBox(height: 18),
            const _PrivacyRow(
                text: 'End-to-end encrypted mood notes and audio.'),
            const SizedBox(height: 10),
            const _PrivacyRow(
                text: 'Wearable and app signals stripped of identifiers.'),
            const SizedBox(height: 10),
            const _PrivacyRow(text: 'You can delete your history at any time.'),
          ],
        ),
      ),
    );
  }
}

class _PrivacyRow extends StatelessWidget {
  const _PrivacyRow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: kAccent3.withValues(alpha: 0.2),
          ),
          child: const Icon(
            Icons.check_rounded,
            size: 16,
            color: kAccent3,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  color: kText2,
                ),
          ),
        ),
      ],
    );
  }
}

class _OnboardPreferencesPage extends StatelessWidget {
  const _OnboardPreferencesPage({
    required this.preferredMode,
    required this.frequency,
    required this.shareInsights,
    required this.shareResearch,
    required this.onPreferredModeChanged,
    required this.onFrequencyChanged,
    required this.onShareInsightsChanged,
    required this.onShareResearchChanged,
  });

  final int preferredMode;
  final int frequency;
  final bool shareInsights;
  final bool shareResearch;
  final ValueChanged<int> onPreferredModeChanged;
  final ValueChanged<int> onFrequencyChanged;
  final ValueChanged<bool> onShareInsightsChanged;
  final ValueChanged<bool> onShareResearchChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Step 4 of 4 · Personalise',
            style: textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  letterSpacing: 0.4,
                  color: kText3,
                ),
          ),
          const SizedBox(height: 14),
          Text(
            'Tune EmoTrack to you',
            style: textTheme.titleLarge?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: kText,
                ),
          ),
          const SizedBox(height: 18),
          Text(
            'Preferred Mode',
            style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText2,
                ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final w = (constraints.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _ModeChip(
                    label: 'Text',
                    icon: Icons.text_fields_rounded,
                    selected: preferredMode == 0,
                    onTap: () => onPreferredModeChanged(0),
                    width: w,
                  ),
                  _ModeChip(
                    label: 'Voice',
                    icon: Icons.mic_rounded,
                    selected: preferredMode == 1,
                    onTap: () => onPreferredModeChanged(1),
                    width: w,
                  ),
                  _ModeChip(
                    label: 'Camera',
                    icon: Icons.videocam_rounded,
                    selected: preferredMode == 2,
                    onTap: () => onPreferredModeChanged(2),
                    width: w,
                  ),
                  _ModeChip(
                    label: 'All',
                    icon: Icons.auto_awesome_rounded,
                    selected: preferredMode == 3,
                    onTap: () => onPreferredModeChanged(3),
                    width: w,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 22),
          Text(
            'Reflection Frequency',
            style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText2,
                ),
          ),
          const SizedBox(height: 10),
          _FrequencyRow(
            index: 0,
            title: 'Once daily',
            subtitle: 'A gentle nudge to reflect every day.',
            selected: frequency == 0,
            onTap: () => onFrequencyChanged(0),
          ),
          const SizedBox(height: 8),
          _FrequencyRow(
            index: 1,
            title: 'A few times a week',
            subtitle: 'Balanced check-ins without feeling like a chore.',
            selected: frequency == 1,
            onTap: () => onFrequencyChanged(1),
          ),
          const SizedBox(height: 8),
          _FrequencyRow(
            index: 2,
            title: 'Only when I need to',
            subtitle: "You'll open EmoTrack when it feels right.",
            selected: frequency == 2,
            onTap: () => onFrequencyChanged(2),
          ),
          const SizedBox(height: 22),
          Text(
            'Data Sharing',
            style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText2,
                ),
          ),
          const SizedBox(height: 10),
          _ToggleRow(
            title: 'Share anonymised insights',
            subtitle:
                'Help improve EmoTrack while keeping your identity safe.',
            value: shareInsights,
            onChanged: onShareInsightsChanged,
          ),
          const SizedBox(height: 10),
          _ToggleRow(
            title: 'Join research studies',
            subtitle: 'Optionally contribute to mental health research.',
            value: shareResearch,
            onChanged: onShareResearchChanged,
          ),
          const SizedBox(height: 8),
          Text(
            'You can change these anytime in Settings.',
            style: textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: kText3,
                ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    required this.width,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: selected ? kAccent.withValues(alpha: 0.18) : kSurface2,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? kAccent : kBorder,
            width: selected ? 1.7 : 1.3,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? kAccent : kText2,
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: selected ? kText : kText2,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FrequencyRow extends StatelessWidget {
  const _FrequencyRow({
    required this.index,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: kSurface2,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? kAccent3 : kBorder,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? kAccent3 : kText3,
                  width: 1.7,
                ),
                color: selected ? kAccent3 : Colors.transparent,
              ),
              child: selected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: textTheme.titleSmall?.copyWith(
                          fontSize: 13,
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
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: textTheme.titleSmall?.copyWith(
                        fontSize: 13,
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
          const SizedBox(width: 10),
          ToggleSwitch(
            value: value,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _OnboardDots extends StatelessWidget {
  const _OnboardDots({
    required this.pageCount,
    required this.currentIndex,
  });

  final int pageCount;
  final int currentIndex;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(
        pageCount,
        (index) {
          final isActive = index == currentIndex;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            margin: const EdgeInsets.symmetric(horizontal: 4),
            width: isActive ? 20 : 7,
            height: 7,
            decoration: BoxDecoration(
              color: isActive ? kAccent : kSurface3,
              borderRadius: BorderRadius.circular(999),
            ),
          );
        },
      ),
    );
  }
}
