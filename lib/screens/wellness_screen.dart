import 'package:flutter/material.dart';

import '../services/account_service.dart';
import '../services/emotion_state_service.dart';
import '../services/insights_analytics_service.dart';
import '../services/wellness_exercises.dart';
import '../theme/colors.dart';
import '../widgets/exercise_card.dart';
import 'cbt_exercise_screen.dart';

class WellnessScreen extends StatelessWidget {
  const WellnessScreen({
    super.key,
    this.showNavBar = true,
    this.initialExercise,
  });

  /// The standalone route shows a back button. MainShell owns the tab bar.
  final bool showNavBar;
  final WellnessExercise? initialExercise;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      AccountService.instance,
      EmotionStateService.instance,
    ]),
    builder: (context, _) {
      final emotion = _recentEmotion();
      final recommended =
          initialExercise ?? WellnessExercise.recommendedFor(emotion);
      void open(WellnessExercise exercise, {String? target}) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => CbtExerciseScreen(
              intervention: exercise.intervention(emotion: target),
            ),
          ),
        );
      }

      return Scaffold(
        backgroundColor: kBg,
        appBar: AppBar(
          title: const Text('Wellness'),
          automaticallyImplyLeading: showNavBar,
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              child: ListTile(
                title: Text(recommended.title),
                subtitle: Text(
                  initialExercise == null && emotion != null
                      ? 'Suggested after your recent $emotion check-in'
                      : recommended.description,
                ),
                trailing: const Icon(Icons.play_circle_outline),
                onTap: () => open(
                  recommended,
                  target: initialExercise == null ? emotion : null,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'All exercises',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final exercise in WellnessExercise.values)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: ExerciseCard(
                  icon: _icon(exercise),
                  title: exercise.label,
                  description: exercise.description,
                  duration: '${exercise.minutes} min',
                  onTap: () => open(exercise),
                ),
              ),
          ],
        ),
      );
    },
  );

  static String? _recentEmotion() {
    final snapshot = EmotionStateService.instance.latest;
    if (snapshot != null) return snapshot.label;
    final account = AccountService.instance;
    final candidates = <Map<String, dynamic>>[];
    for (final kind in const ['checkin', 'fusion']) {
      for (final record in account.ofKind(kind)) {
        if (InsightsAnalyticsService.observation(record) == null ||
            InsightsAnalyticsService.capturedAt(record) == null) {
          continue;
        }
        candidates.add(record);
        break;
      }
    }
    candidates.sort(
      (a, b) => InsightsAnalyticsService.capturedAt(
        b,
      )!.compareTo(InsightsAnalyticsService.capturedAt(a)!),
    );
    return candidates.isEmpty
        ? null
        : InsightsAnalyticsService.observation(candidates.first)?.emotion;
  }

  static IconData _icon(WellnessExercise exercise) => switch (exercise) {
    WellnessExercise.breathing => Icons.self_improvement_rounded,
    WellnessExercise.reframing => Icons.psychology_rounded,
    WellnessExercise.grounding => Icons.landscape_rounded,
    WellnessExercise.gratitude => Icons.edit_note_rounded,
    WellnessExercise.bodyScan => Icons.accessibility_new_rounded,
  };
}
