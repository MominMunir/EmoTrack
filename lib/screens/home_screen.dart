import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/colors.dart';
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
                    const _MoodCard(),
                    const SizedBox(height: 24),
                    const _SectionLabel('Quick Actions'),
                    const SizedBox(height: 12),
                    _QuickActionsGrid(onVoice: () => _push(context, const VoiceAnalysisScreen()), onTextJournal: () => _push(context, const EmotionCheckInScreen()), onBreathing: () => _push(context, const WellnessScreen()), onSleepPrep: () => _push(context, const WellnessScreen())),
                    const SizedBox(height: 24),
                    const _SectionLabel('Today\'s Insights'),
                    const SizedBox(height: 12),
                    const _InsightsRow(),
                    const SizedBox(height: 18),
                    const _WeeklyMoodCard(),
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
  const _MoodCard();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kAccent.withOpacity(0.25)),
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
                    kAccent.withOpacity(0.4),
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
                'Current Emotional State',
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
                      gradient: kGradPrimary,
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      '😌',
                      style: TextStyle(fontSize: 30),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Calm',
                          style: textTheme.titleMedium?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: kText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Detected 12 mins ago · Text + Voice',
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
              const _EmotionBar(
                label: 'Calm',
                percentLabel: '82%',
                value: 0.82,
                color: kCalm,
              ),
              const SizedBox(height: 10),
              const _EmotionBar(
                label: 'Happy',
                percentLabel: '64%',
                value: 0.64,
                color: kHappy,
              ),
              const SizedBox(height: 10),
              const _EmotionBar(
                label: 'Anxious',
                percentLabel: '18%',
                value: 0.18,
                color: kAnxious,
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
                    border: Border.all(color: kAccent),
                    color: Colors.transparent,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '+ Start Emotion Check-In',
                    style: textTheme.titleSmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: kAccent,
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
  const _InsightsRow();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: const [
          _InsightChip(
            icon: Icons.bedtime_rounded,
            value: '7.4 h',
            label: 'Sleep (last night)',
          ),
          SizedBox(width: 8),
          _InsightChip(
            icon: Icons.favorite_rounded,
            value: '62 bpm',
            label: 'Resting HR',
          ),
          SizedBox(width: 8),
          _InsightChip(
            icon: Icons.timeline_rounded,
            value: 'Calm',
            label: 'Stress trend',
          ),
          SizedBox(width: 8),
          _InsightChip(
            icon: Icons.group_rounded,
            value: '3 h',
            label: 'Social time',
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
  const _WeeklyMoodCard();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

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
                'Weekly mood',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: kText,
                ),
              ),
              const TrendBadge(
                label: '+9% calmer',
                direction: TrendDirection.up,
              ),
            ],
          ),
          const SizedBox(height: 14),
          const _WeeklyMoodChart(),
        ],
      ),
    );
  }
}

class _WeeklyMoodChart extends StatelessWidget {
  const _WeeklyMoodChart();

  @override
  Widget build(BuildContext context) {
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    const values = [0.4, 0.6, 0.75, 0.5, 0.8, 0.7, 0.9];

    return SizedBox(
      height: 130,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(days.length, (index) {
          final isLast = index == days.length - 1;
          final value = values[index];
          return Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: 14,
                    height: 110 * value,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      gradient: isLast
                          ? kGradPrimary
                          : LinearGradient(
                              colors: [
                                kAccent.withOpacity(0.15),
                                kAccent.withOpacity(0.6),
                              ],
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                days[index],
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: kText3,
                    ),
              ),
            ],
          );
        }),
      ),
    );
  }
}
