import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../widgets/back_top_bar.dart';
import '../widgets/bottom_nav_bar.dart';
import '../widgets/primary_button.dart';
import '../widgets/xai_box.dart';

class MultimodalFusionScreen extends StatefulWidget {
  const MultimodalFusionScreen({super.key});

  @override
  State<MultimodalFusionScreen> createState() => _MultimodalFusionScreenState();
}

class _MultimodalFusionScreenState extends State<MultimodalFusionScreen> {
  int _navIndex = 0;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: BackTopBar(title: 'Multimodal Fusion'),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _FusedResultHero(textTheme: textTheme),
                    const SizedBox(height: 24),
                    Text(
                      'Signal Weight Breakdown',
                      style: textTheme.titleSmall?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kText2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const _SignalWeightCard(),
                    const SizedBox(height: 18),
                    const _DiscrepancyNoticeCard(),
                    const SizedBox(height: 16),
                    const XaiBox(
                      title: 'How audio + visuals combine',
                      body:
                          'Your tone suggests calm focus while micro facial cues show brief spikes of tension. EmoTrack weights text and voice more heavily when they agree and visual signals are subtle.',
                    ),
                    const SizedBox(height: 28),
                    const PrimaryButton(
                      label: 'Save Fusion Report',
                    ),
                  ],
                ),
              ),
            ),
            BottomNavBar(
              currentIndex: _navIndex,
              onItemSelected: (i) {
                setState(() => _navIndex = i);
                // Prototype: only this screen is shown.
              },
              onFabTap: () {
                // Prototype only.
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _FusedResultHero extends StatelessWidget {
  const _FusedResultHero({required this.textTheme});

  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kAccent.withValues(alpha: 0.25)),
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
                'Fused Emotional State',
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
                      '🙂',
                      style: TextStyle(fontSize: 30),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Calm · Focused',
                        style: textTheme.titleMedium?.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: kText,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Fusion confidence 82%',
                        style: textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          color: kText2,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: const [
                  _SignalPill(
                    label: 'Text ✓',
                    color: kAccent,
                  ),
                  _SignalPill(
                    label: 'Voice ✓',
                    color: kAccent3,
                  ),
                  _SignalPill(
                    label: 'Face ✓',
                    color: kAccent2,
                  ),
                  _SignalPill(
                    label: 'Eye+Head ✓',
                    color: kAccent4,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SignalPill extends StatelessWidget {
  const _SignalPill({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(50),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Text(
        label,
        style: textTheme.bodySmall?.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _SignalWeightCard extends StatelessWidget {
  const _SignalWeightCard();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    final rows = [
      ('Text', 0.35, kAccent),
      ('Voice', 0.30, kAccent3),
      ('Face', 0.20, kAccent2),
      ('Eye+Head', 0.15, kAccent4),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        children: rows
            .map(
              (row) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: _SignalWeightRow(
                  label: row.$1,
                  value: row.$2,
                  color: row.$3,
                  textTheme: textTheme,
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

class _SignalWeightRow extends StatelessWidget {
  const _SignalWeightRow({
    required this.label,
    required this.value,
    required this.color,
    required this.textTheme,
  });

  final String label;
  final double value;
  final Color color;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 70,
          child: Text(
            label,
            style: textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: kText2,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = value.clamp(0.0, 1.0) * constraints.maxWidth;
                return Container(
                  height: 8,
                  decoration: const BoxDecoration(color: kSurface3),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: w,
                      height: 8,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          gradient: LinearGradient(
                            colors: [
                              color.withValues(alpha: 0.3),
                              color,
                            ],
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '${(value * 100).round()}%',
          style: textTheme.bodySmall?.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: kText,
          ),
        ),
      ],
    );
  }
}

class _DiscrepancyNoticeCard extends StatelessWidget {
  const _DiscrepancyNoticeCard();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kAccent4.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kAccent4.withValues(alpha: 0.8)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '⚠️',
            style: TextStyle(fontSize: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Small discrepancy detected',
                  style: textTheme.titleSmall?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kText,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Text and voice suggest calm focus while facial signals show brief moments of tension. EmoTrack flags this so you can reflect on any mismatch between how you feel and how you appear.',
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

