import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/cbt_models.dart';
import '../theme/colors.dart';
import '../services/account_service.dart';
import '../services/care_follow_up_service.dart';
import '../widgets/care_follow_up_option.dart';
import '../widgets/trusted_contact_dialog.dart';
import '../widgets/resource_card.dart';
import 'wellness_report_screen.dart';

const _primaryHelplineName = 'Umang Helpline (Pakistan)';
final _primaryHelpline = Uri(scheme: 'tel', path: '03117786264');

class CrisisScreen extends StatelessWidget {
  const CrisisScreen({super.key, this.assessment, this.careAssignment});

  final CrisisAssessment? assessment;
  final CareAssignment? careAssignment;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final care = AccountService.instance.careFollowUp;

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
                  colors: [kDanger.withValues(alpha: 0.12), Colors.transparent],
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
                  if (assessment != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: kSurface2,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: kBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Support check: ${assessment!.levelLabel}',
                            style: textTheme.titleSmall?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: kText,
                            ),
                          ),
                          if (assessment!.contributors.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            ...assessment!.contributors
                                .take(3)
                                .map(
                                  (c) => Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      '• $c',
                                      style: textTheme.bodySmall?.copyWith(
                                        fontSize: 12,
                                        color: kText2,
                                      ),
                                    ),
                                  ),
                                ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (assessment?.shouldEscalateImmediately == true &&
                      careAssignment != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: care != null
                          ? CareDeliveryStatus(
                              service: care,
                              assignment: careAssignment!,
                            )
                          : const Text(
                              'The follow-up request needs an active verified sign-in.',
                            ),
                    ),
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
                  ResourceCard(
                    icon: Icons.phone_in_talk_rounded,
                    title: _primaryHelplineName,
                    subtitle: 'Call for emotional support',
                    onTap: () => _open(context, _primaryHelpline),
                  ),
                  ResourceCard(
                    icon: Icons.local_phone_outlined,
                    title: 'Other helplines in Pakistan',
                    subtitle: 'Browse current support options',
                    onTap: () => _open(
                      context,
                      Uri.parse('https://findahelpline.com/countries/pk'),
                    ),
                  ),
                  ResourceCard(
                    icon: Icons.person_outline,
                    title: 'Find a therapist',
                    subtitle: 'Search for a licensed professional near you',
                    onTap: () => _open(
                      context,
                      Uri.https('www.google.com', '/search', {
                        'q': 'licensed therapist near me',
                      }),
                    ),
                  ),
                  const SizedBox(height: 10),
                  AnimatedBuilder(
                    animation: AccountService.instance,
                    builder: (context, _) {
                      final contact = AccountService.instance.trustedContact;
                      if (contact == null) {
                        return ResourceCard(
                          icon: Icons.favorite_rounded,
                          title: 'Trusted Contact',
                          subtitle: 'Set a trusted contact',
                          onTap: () => editTrustedContact(context),
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Trusted Contact', style: textTheme.titleMedium),
                          Wrap(
                            spacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _open(
                                  context,
                                  Uri(scheme: 'tel', path: contact.phone),
                                ),
                                icon: const Icon(Icons.call),
                                label: Text('Call ${contact.name}'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _open(
                                  context,
                                  Uri(
                                    scheme: 'sms',
                                    path: contact.phone,
                                    query:
                                        'body=${Uri.encodeComponent('I need support. Please call me when you can.')}',
                                  ),
                                ),
                                icon: const Icon(Icons.message_outlined),
                                label: Text('Text ${contact.name}'),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const WellnessReportScreen(),
                      ),
                    ),
                    child: const Text(
                      'Share a summary with a trusted person or counselor',
                    ),
                  ),
                  const SizedBox(height: 10),
                  ResourceCard(
                    icon: Icons.self_improvement_rounded,
                    title: 'Self-Help',
                    subtitle: 'Grounding and breathing exercises',
                    onTap: () => _open(
                      context,
                      Uri.parse(
                        'https://www.verywellmind.com/box-breathing-technique-5199585',
                      ),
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

class _AlertBanner extends StatelessWidget {
  const _AlertBanner({required this.textTheme});

  final TextTheme? textTheme;

  @override
  Widget build(BuildContext context) {
    final theme = textTheme ?? Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: kDanger.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kDanger.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: Text('🆘', style: TextStyle(fontSize: 48))),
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
            onTap: () => _open(context, _primaryHelpline),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: kDanger,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: kDanger.withValues(alpha: 0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Text(
                'Call $_primaryHelplineName now',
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
            onTap: () =>
                _open(context, Uri.parse('https://www.befrienders.org/')),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kDanger.withValues(alpha: 0.7)),
                color: Colors.transparent,
              ),
              alignment: Alignment.center,
              child: Text(
                'Find support with Befrienders Worldwide',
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

Future<void> _open(BuildContext context, Uri uri) async {
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {
    // An appropriate calling, messaging, or browsing app may be unavailable.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('This device could not open that support option.'),
      ),
    );
  }
}
