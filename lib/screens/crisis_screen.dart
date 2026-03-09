import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../widgets/resource_card.dart';

class CrisisScreen extends StatelessWidget {
  const CrisisScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: kBg,
      body: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.5),
                  radius: 0.85,
                  colors: [
                    kDanger.withOpacity(0.12),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AlertBanner(textTheme: textTheme),
                  const SizedBox(height: 24),
                  Text(
                    'SUPPORT RESOURCES',
                    style: textTheme.labelSmall?.copyWith(
                      fontSize: 11,
                      letterSpacing: 2.0,
                      color: kText3,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const ResourceCard(
                    icon: Icons.phone_in_talk_rounded,
                    title: 'Umang Helpline',
                    subtitle: '24/7 emotional support · 022-2556-1111',
                  ),
                  const SizedBox(height: 10),
                  const ResourceCard(
                    icon: Icons.person_rounded,
                    title: 'Connect Therapist',
                    subtitle: 'Book a session with a licensed professional',
                  ),
                  const SizedBox(height: 10),
                  const ResourceCard(
                    icon: Icons.favorite_rounded,
                    title: 'Trusted Contact',
                    subtitle: 'Reach out to someone you’ve added',
                  ),
                  const SizedBox(height: 10),
                  const ResourceCard(
                    icon: Icons.self_improvement_rounded,
                    title: 'Self-Help',
                    subtitle: 'Grounding and breathing exercises',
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

class _AlertBanner extends StatelessWidget {
  const _AlertBanner({required this.textTheme});

  final TextTheme? textTheme;

  @override
  Widget build(BuildContext context) {
    final theme = textTheme ?? Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: kDanger.withOpacity(0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kDanger.withOpacity(0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(
            child: Text(
              '🆘',
              style: TextStyle(fontSize: 48),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'We\'re here for you',
            style: theme.titleLarge?.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: kAccent2,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'If you\'re in crisis or need someone to talk to, reach out now. You don\'t have to go through this alone.',
            style: theme.bodySmall?.copyWith(
              fontSize: 14,
              height: 1.45,
              color: kText2,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: () {},
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: kDanger,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: kDanger.withOpacity(0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Text(
                '📞 Call Crisis Helpline Now',
                style: theme.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () {},
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kDanger.withOpacity(0.7)),
                color: Colors.transparent,
              ),
              alignment: Alignment.center,
              child: Text(
                '💬 Chat with a Counselor',
                style: theme.titleSmall?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: kAccent2,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => Navigator.of(context).maybePop(),
            child: Center(
              child: Text(
                'I\'m okay, take me back',
                style: theme.bodySmall?.copyWith(
                  fontSize: 13,
                  color: kText3,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
