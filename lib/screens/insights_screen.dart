import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../widgets/bottom_nav_bar.dart';
import '../widgets/trend_badge.dart';

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key, this.showNavBar = true});

  final bool showNavBar;

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  int _navIndex = 1; // Insights tab active

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Your Insights',
                    style: textTheme.headlineSmall?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: kText,
                    ),
                  ),
                  GestureDetector(
                    onTap: () {},
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: kSurface2,
                        borderRadius: BorderRadius.circular(50),
                        border: Border.all(color: kBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'This Week',
                            style: textTheme.bodySmall?.copyWith(
                              fontSize: 12,
                              color: kText,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: kText2,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _WellnessScoreCard(),
                    const SizedBox(height: 24),
                    Text(
                      'Emotion Distribution',
                      style: textTheme.titleSmall?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kText2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const _EmotionDistributionCard(),
                    const SizedBox(height: 24),
                    Text(
                      'Predictive Forecast',
                      style: textTheme.titleSmall?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kText2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const _PredictiveForecastCard(),
                    const SizedBox(height: 24),
                    _SectionLabel(textTheme: textTheme),
                    const SizedBox(height: 10),
                    const _TriggersCard(),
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.textTheme});

  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Text(
      'AI-DETECTED TRIGGERS',
      style: textTheme.labelSmall?.copyWith(
        fontSize: 11,
        letterSpacing: 2.0,
        color: kText3,
      ),
    );
  }
}

class _WellnessScoreCard extends StatelessWidget {
  const _WellnessScoreCard();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    const values = [0.5, 0.6, 0.65, 0.55, 0.72, 0.68, 0.78];
    const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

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
                'Overall Wellness Score',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: kText,
                ),
              ),
              const TrendBadge(
                label: '+12%',
                direction: TrendDirection.up,
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 80,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(
                labels.length,
                (i) => Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      width: 20,
                      height: 56 * values[i],
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        gradient: LinearGradient(
                          colors: [
                            kAccent3.withValues(alpha: 0.5),
                            kAccent3,
                          ],
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      labels[i],
                      style: textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: kText3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmotionDistributionCard extends StatelessWidget {
  const _EmotionDistributionCard();

  static const _emotions = [
    ('Calm', kCalm),
    ('Happy', kHappy),
    ('Anxious', kAnxious),
    ('Sad', kSad),
    ('Angry', kAngry),
  ];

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
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: _emotions.map((e) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: e.$2.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(50),
              border: Border.all(color: e.$2.withValues(alpha: 0.5)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: e.$2,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  e.$1,
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: kText,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _PredictiveForecastCard extends StatelessWidget {
  const _PredictiveForecastCard();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kAccent3.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kAccent3.withValues(alpha: 0.4)),
      ),
      child: Text(
        'Based on your patterns this week, your emotional baseline is likely to stay stable. A slight dip may occur mid-week—consider scheduling a short check-in on Wednesday.',
        style: textTheme.bodySmall?.copyWith(
          fontSize: 13,
          height: 1.5,
          color: kText,
        ),
      ),
    );
  }
}

class _TriggersCard extends StatelessWidget {
  const _TriggersCard();

  static const _triggers = [
    ('📅', 'Work Deadlines', 8),
    ('😴', 'Poor Sleep', 5),
    ('🌅', 'Morning Routine', 3),
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    final maxCount = _triggers.map((t) => t.$3).reduce((a, b) => a > b ? a : b);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        children: _triggers.asMap().entries.map((entry) {
          final i = entry.key;
          final (emoji, name, count) = entry.value;
          final barValue = maxCount > 0 ? count / maxCount : 0.0;
          final showDivider = i < _triggers.length - 1;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(emoji, style: const TextStyle(fontSize: 20)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      name,
                      style: textTheme.titleSmall?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kText,
                      ),
                    ),
                  ),
                  Text(
                    '$count',
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: kText2,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: SizedBox(
                  height: 6,
                  width: double.infinity,
                  child: LinearProgressIndicator(
                    value: barValue,
                    backgroundColor: kSurface3,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      i == 0 ? kAccent : (i == 1 ? kAccent4 : kAccent3),
                    ),
                  ),
                ),
              ),
              if (showDivider) const SizedBox(height: 14),
              if (showDivider)
                Divider(height: 1, color: kBorder.withValues(alpha: 0.8)),
              if (showDivider) const SizedBox(height: 14),
            ],
          );
        }).toList(),
      ),
    );
  }
}
