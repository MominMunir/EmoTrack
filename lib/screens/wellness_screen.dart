import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../widgets/bottom_nav_bar.dart';
import '../widgets/exercise_card.dart';

class WellnessScreen extends StatefulWidget {
  const WellnessScreen({super.key, this.showNavBar = true});

  final bool showNavBar;

  @override
  State<WellnessScreen> createState() => _WellnessScreenState();
}

class _WellnessScreenState extends State<WellnessScreen> {
  int _navIndex = 2; // Wellness tab active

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
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Wellness',
                  style: textTheme.headlineSmall?.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: kText,
                  ),
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _HeroExerciseCard(),
                    const SizedBox(height: 24),
                    Text(
                      'ALL EXERCISES',
                      style: textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        letterSpacing: 2.0,
                        color: kText3,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const ExerciseCard(
                      icon: Icons.self_improvement_rounded,
                      title: 'Breathing',
                      description: 'Calm your nervous system with guided breath.',
                      duration: '4 min',
                    ),
                    const SizedBox(height: 10),
                    const ExerciseCard(
                      icon: Icons.psychology_rounded,
                      title: 'Cognitive Reframing',
                      description: 'Challenge unhelpful thoughts step by step.',
                      duration: '6 min',
                    ),
                    const SizedBox(height: 10),
                    const ExerciseCard(
                      icon: Icons.landscape_rounded,
                      title: 'Grounding',
                      description: '5-4-3-2-1 sensory grounding technique.',
                      duration: '5 min',
                    ),
                    const SizedBox(height: 10),
                    const ExerciseCard(
                      icon: Icons.edit_note_rounded,
                      title: 'Gratitude Journal',
                      description: 'Short prompts to notice what went well.',
                      duration: '3 min',
                    ),
                    const SizedBox(height: 10),
                    const ExerciseCard(
                      icon: Icons.accessibility_new_rounded,
                      title: 'Body Scan',
                      description: 'Scan for tension from head to toe.',
                      duration: '7 min',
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

class _HeroExerciseCard extends StatelessWidget {
  const _HeroExerciseCard();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: kAccent3.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kAccent3.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('⚡', style: TextStyle(fontSize: 16)),
              const SizedBox(width: 6),
              Text(
                'Recommended For You',
                style: textTheme.labelMedium?.copyWith(
                  fontSize: 11,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w600,
                  color: kAccent3,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Box Breathing',
            style: textTheme.titleLarge?.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: kText,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Match your breath to a 4-4-4-4 cycle. Ideal when you feel scattered or anxious.',
            style: textTheme.bodySmall?.copyWith(
              fontSize: 13,
              height: 1.45,
              color: kText2,
            ),
          ),
          const SizedBox(height: 14),
          GestureDetector(
            onTap: () {},
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: kAccent3.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kAccent3),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.play_arrow_rounded,
                    size: 20,
                    color: kAccent3,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Start Exercise · 3 min',
                    style: textTheme.titleSmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: kAccent3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
