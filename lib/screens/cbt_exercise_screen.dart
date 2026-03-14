import 'package:flutter/material.dart';

import '../models/cbt_models.dart';
import '../theme/colors.dart';
import '../widgets/back_top_bar.dart';
import '../widgets/primary_button.dart';

class CbtExerciseScreen extends StatelessWidget {
  const CbtExerciseScreen({
    super.key,
    required this.intervention,
  });

  final CbtIntervention intervention;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const BackTopBar(title: 'CBT Exercise'),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      intervention.title,
                      style: textTheme.headlineSmall?.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: kText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Tailored for when you feel ${intervention.emotionTarget}.',
                      style: textTheme.bodyMedium?.copyWith(
                        fontSize: 14,
                        color: kText2,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Steps',
                      style: textTheme.titleSmall?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kText2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...intervention.steps.asMap().entries.map(
                      (entry) {
                        final index = entry.key + 1;
                        final stepText = entry.value;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  gradient: kGradPrimary,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '$index',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  stepText,
                                  style: textTheme.bodyMedium?.copyWith(
                                    fontSize: 14,
                                    color: kText,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 24),
                    PrimaryButton(
                      label: 'Mark exercise as done',
                      onPressed: () {
                        Navigator.of(context).pop();
                      },
                    ),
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

