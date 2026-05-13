import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/colors.dart';
import '../services/emotion_state_service.dart';
import '../widgets/bottom_nav_bar.dart';
import '../widgets/trend_badge.dart';
import 'emotion_checkin_screen.dart';
import 'voice_analysis_screen.dart';
import 'wellness_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.showNavBar = true});

  final bool showNavBar;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _navIndex = 0;
  String _displayName = 'there';

  @override
  void initState() {
    super.initState();
    _loadName();
  }

  Future<void> _loadName() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString('user_name');
    if (!mounted) return;
    setState(() {
      _displayName = (name == null || name.isEmpty) ? 'there' : name;
    });
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AnimatedBuilder(
      animation: EmotionStateService.instance,
      builder: (context, _) {
        final snapshot = EmotionStateService.instance.latest;

        return Scaffold(
          backgroundColor: kBg,
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _HeaderRow(textTheme: textTheme, displayName: _displayName),
                        const SizedBox(height: 18),
                        _MoodCard(snapshot: snapshot),
                        const SizedBox(height: 24),
                        const _SectionLabel('Quick Actions'),
                        const SizedBox(height: 12),
                        _QuickActionsGrid(onVoice: () => _push(context, const VoiceAnalysisScreen()), onTextJournal: () => _push(context, const EmotionCheckInScreen()), onBreathing: () => _push(context, const WellnessScreen()), onSleepPrep: () => _push(context, const WellnessScreen())),
                        const SizedBox(height: 24),
                        const _SectionLabel('Latest Insights'),
                        const SizedBox(height: 12),
                        _InsightsRow(snapshot: snapshot),
                        const SizedBox(height: 18),
                        _WeeklyMoodCard(snapshot: snapshot),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
                if (widget.showNavBar)
                  BottomNavBar(
                    currentIndex: _navIndex,
                    onItemSelected: (i) {
                      setState(() => _navIndex = i);
                    },
                    onFabTap: () => _push(context, const EmotionCheckInScreen()),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  static void _push(BuildContext context, Widget screen) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => screen),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.textTheme, required this.displayName});

  final TextTheme textTheme;
  final String displayName;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Good evening,',
              style: textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: kText2,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              displayName,
              style: textTheme.titleMedium?.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: kText,
              ),
            ),
          ],
        ),
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: kSurface2,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: kBorder),
              ),
              child: const Icon(
                Icons.notifications_none_rounded,
                size: 20,
                color: kText2,
              ),
            ),
            Positioned(
              top: -2,
              right: -2,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: kDanger,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: kBg, width: 2),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MoodCard extends StatelessWidget {
  const _MoodCard({required this.snapshot});

  final EmotionSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final label = snapshot?.label ?? '';
    final accent = _emotionColor(label);
    final hasSnapshot = snapshot != null;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
        gradient: const LinearGradient(
          colors: [Color(0xFF1A1D2E), Color(0xFF1E1626)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -30,
            top: -30,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    kAccent.withValues(alpha: 0.4),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hasSnapshot ? 'Current emotional state' : 'No recent emotional snapshot',
                style: textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  color: kText2,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: hasSnapshot
                          ? LinearGradient(
                              colors: [accent, accent.withValues(alpha: 0.65)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            )
                          : kGradPrimary,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      snapshot?.emoji ?? '🫶',
                      style: const TextStyle(fontSize: 30),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          snapshot?.displayLabel ?? 'Ready when you are',
                          style: textTheme.titleMedium?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: kText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          hasSnapshot
                              ? '${snapshot!.sourceLabel} · ${snapshot!.ageLabel}'
                              : 'Run a text, voice, or face check-in to personalize this screen.',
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
              const SizedBox(height: 16),
              _EmotionBar(
                label: hasSnapshot ? 'Emotion confidence' : 'Emotion confidence',
                percentLabel: hasSnapshot
                    ? '${(snapshot!.confidence * 100).toStringAsFixed(0)}%'
                    : '--',
                value: hasSnapshot ? snapshot!.confidence.clamp(0.0, 1.0) : 0.0,
                color: hasSnapshot ? accent : kCalm,
              ),
              const SizedBox(height: 10),
              _EmotionBar(
                label: hasSnapshot ? snapshot!.supportLabel : 'Support mode',
                percentLabel: hasSnapshot ? 'Suggested' : 'Ready',
                value: hasSnapshot ? _supportNeedValue(label) : 0.0,
                color: hasSnapshot ? _supportColor(label) : kAccent3,
              ),
              const SizedBox(height: 10),
              _EmotionBar(
                label: hasSnapshot ? 'Freshness' : 'Freshness',
                percentLabel: hasSnapshot ? snapshot!.ageLabel : 'No data',
                value: hasSnapshot ? _freshnessValue(snapshot!.capturedAt) : 0.0,
                color: hasSnapshot ? accent.withValues(alpha: 0.75) : kBorder,
              ),
              const SizedBox(height: 14),
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const EmotionCheckInScreen(),
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(50),
                    border: Border.all(color: accent),
                    color: Colors.transparent,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    hasSnapshot ? 'Update check-in' : '+ Start Emotion Check-In',
                    style: textTheme.titleSmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmotionBar extends StatelessWidget {
  const _EmotionBar({
    required this.label,
    required this.percentLabel,
    required this.value,
    required this.color,
  });

  final String label;
  final String percentLabel;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: kText2,
              ),
            ),
            Text(
              percentLabel,
              style: textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: kText2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = value.clamp(0.0, 1.0) * constraints.maxWidth;
              return Container(
                height: 8,
                color: kSurface3,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: w,
                    height: 8,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: color,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Text(
      text.toUpperCase(),
      style: textTheme.labelSmall?.copyWith(
        fontSize: 11,
        letterSpacing: 2.0,
        color: kText3,
      ),
    );
  }
}

class _QuickActionsGrid extends StatelessWidget {
  const _QuickActionsGrid({
    required this.onVoice,
    required this.onTextJournal,
    required this.onBreathing,
    required this.onSleepPrep,
  });

  final VoidCallback onVoice;
  final VoidCallback onTextJournal;
  final VoidCallback onBreathing;
  final VoidCallback onSleepPrep;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = (constraints.maxWidth - 14) / 2;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            _QuickActionCard(
              width: cardWidth,
              icon: Icons.mic_rounded,
              title: 'Voice check-in',
              description: 'Talk it out for 2 min.',
              textTheme: textTheme,
              onTap: onVoice,
            ),
            _QuickActionCard(
              width: cardWidth,
              icon: Icons.edit_note_rounded,
              title: 'Text journal',
              description: 'Capture a quick note.',
              textTheme: textTheme,
              onTap: onTextJournal,
            ),
            _QuickActionCard(
              width: cardWidth,
              icon: Icons.self_improvement_rounded,
              title: 'Breathing',
              description: '4-min calming exercise.',
              textTheme: textTheme,
              onTap: onBreathing,
            ),
            _QuickActionCard(
              width: cardWidth,
              icon: Icons.bedtime_rounded,
              title: 'Sleep prep',
              description: 'Wind-down routine ideas.',
              textTheme: textTheme,
              onTap: onSleepPrep,
            ),
          ],
        );
      },
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({
    required this.width,
    required this.icon,
    required this.title,
    required this.description,
    required this.textTheme,
    this.onTap,
  });

  final double width;
  final IconData icon;
  final String title;
  final String description;
  final TextTheme textTheme;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: kSurface3,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              size: 18,
              color: kAccent3,
            ),
          ),
          const SizedBox(height: 10),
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
            description,
            style: textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: kText2,
            ),
          ),
        ],
      );
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: width,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: kBorder),
        ),
        child: content,
      ),
    );
  }
}

class _InsightsRow extends StatelessWidget {
  const _InsightsRow({required this.snapshot});

  final EmotionSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _InsightChip(
            icon: Icons.timeline_rounded,
            value: snapshot?.displayLabel ?? 'No recent data',
            label: snapshot != null ? 'Latest emotion' : 'Emotion status',
          ),
          const SizedBox(width: 8),
          _InsightChip(
            icon: Icons.bolt_rounded,
            value: snapshot != null ? '${(snapshot!.confidence * 100).toStringAsFixed(0)}%' : '--',
            label: 'Confidence',
          ),
          const SizedBox(width: 8),
          _InsightChip(
            icon: Icons.input_rounded,
            value: snapshot?.sourceLabel ?? 'Any mode',
            label: 'Captured via',
          ),
          const SizedBox(width: 8),
          _InsightChip(
            icon: Icons.schedule_rounded,
            value: snapshot?.ageLabel ?? 'Awaiting input',
            label: 'Freshness',
          ),
          const SizedBox(width: 8),
          _InsightChip(
            icon: Icons.self_improvement_rounded,
            value: snapshot?.supportLabel ?? 'Check in',
            label: 'Suggested focus',
          ),
        ],
      ),
    );
  }
}

class _InsightChip extends StatelessWidget {
  const _InsightChip({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(50),
        border: Border.all(color: kBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: kAccent3),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: kText2,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WeeklyMoodCard extends StatelessWidget {
  const _WeeklyMoodCard({required this.snapshot});

  final EmotionSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final label = snapshot?.label ?? '';
    final accent = _emotionColor(label);
    final isPositive = _isPositiveEmotion(label);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                snapshot == null ? 'No history yet' : 'Recommended focus',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: kText,
                ),
              ),
              TrendBadge(
                label: snapshot == null
                    ? 'Waiting for a check-in'
                    : (isPositive ? 'Steady' : 'Needs support'),
                direction: snapshot == null
                  ? TrendDirection.neutral
                    : (isPositive ? TrendDirection.up : TrendDirection.down),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            snapshot == null
                ? 'Run a check-in to tailor this area to the user\'s current emotion.'
                : snapshot!.supportMessage,
            style: textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: kText2,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: accent.withValues(alpha: 0.15)),
            ),
            child: Text(
              snapshot == null
                  ? 'Once the user completes a check-in, the screen will surface the latest emotion and a matching next step.'
                  : 'Next step: ${snapshot!.supportLabel.toLowerCase()} based on ${snapshot!.displayLabel.toLowerCase()}.',
              style: textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: kText,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Color _emotionColor(String label) {
  switch (label) {
    case 'happiness':
    case 'gratitude':
    case 'love':
      return kHappy;
    case 'sadness':
    case 'loneliness':
      return kCalm;
    case 'anger':
      return kDanger;
    case 'fear':
    case 'anxiety':
      return kAnxious;
    case 'calm':
      return kCalm;
    case 'surprise':
      return kAccent3;
    case 'disgust':
      return Colors.green.shade300;
    default:
      return kAccent;
  }
}

bool _isPositiveEmotion(String label) {
  return label == 'happiness' || label == 'gratitude' || label == 'love' || label == 'calm';
}

double _supportNeedValue(String label) {
  switch (label) {
    case 'sadness':
    case 'loneliness':
    case 'anxiety':
    case 'fear':
    case 'anger':
      return 0.88;
    case 'disgust':
    case 'surprise':
      return 0.62;
    case 'happiness':
    case 'gratitude':
    case 'love':
    case 'calm':
      return 0.34;
    default:
      return 0.55;
  }
}

double _freshnessValue(DateTime capturedAt) {
  final minutes = DateTime.now().difference(capturedAt).inMinutes;
  if (minutes <= 0) return 1.0;
  if (minutes >= 240) return 0.15;
  return (1.0 - (minutes / 240.0)).clamp(0.15, 1.0);
}
