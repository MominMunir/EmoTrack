import 'package:flutter/material.dart';
import '../services/video_checkin_service.dart';
import 'fusion_summary.dart';

/// Everyday view. Measurements stay distinct from model attribution and mood.
class CheckinInsights extends StatelessWidget {
  const CheckinInsights({
    super.key,
    required this.result,
    this.showSummary = true,
    this.showSignals = true,
  });
  final VideoCheckinResult result;

  /// The redesigned video screen shows these in its own cards.
  final bool showSummary, showSignals;
  @override
  Widget build(BuildContext context) {
    final face = result.evidence.where((e) => e.modality == 'face').firstOrNull;
    final faceScores = face?.scores.entries.toList()
      ?..sort((a, b) => b.value.compareTo(a.value));
    final behavior = result.behavior;
    final audio = result.audioExplanation;
    final visual = result.faceExplanation;
    final effects = audio?.intervals.where((e) => e.drop > 0).toList()
      ?..sort((a, b) => b.drop.compareTo(a.drop));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showSummary) ...[
          if (result.fusion != null)
            FusionSummary(result: result.fusion!, showDebug: false)
          else ...[
            Text(
              'No clear result',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text('Try again with clear speech and one well-lit face.'),
          ],
          const SizedBox(height: 12),
        ],
        if (showSignals) ...[
          _signal(
            'Voice expression',
            result.voice == null || result.voice?.status == 'unavailable'
                ? 'Voice analysis unavailable'
                : result.voice?.isReliable == true
                ? result.voice!.displayLabel
                : 'Not clear enough to estimate',
          ),
          _signal(
            'Emotion in your words',
            result.text?.label ?? 'No usable text result',
          ),
          _signal(
            'Facial expression',
            faceScores?.isNotEmpty == true
                ? faceScores!.first.key
                : 'Not clear enough to estimate',
          ),
          if (result.evidence.length < 3)
            const Text(
              'Some signals were unavailable or uncertain. They were not used to guess a combined emotion.',
            ),
        ],
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('What you said'),
          children: [
            SelectableText(
              result.voice?.hasTranscript == true
                  ? result.voice!.transcript
                  : 'No transcript available.',
            ),
          ],
        ),
        if (behavior != null && behavior.sampleCount > 0) ...[
          Text(
            'Eye and head movement',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            '${behavior.blinkCount} blinks, ${behavior.nodCount} nods and ${behavior.shakeCount} head shakes detected.',
          ),
          if (behavior.blinkRate != null)
            Text(
              'About ${behavior.blinkRate!.round()} blinks per minute in this clip.',
            ),
          if (behavior.blinkRate == null)
            Text(
              behavior.durationSeconds < 20
                  ? 'Blink rate needs a recording of at least 20 seconds.'
                  : 'Your eyes were not visible clearly enough to estimate blink rate.',
            ),
          if (behavior.gazeDirection != 'Unavailable' &&
              behavior.gazeDirection != 'gazeUnavailable')
            Text(
              'Head orientation: ${behavior.gazeDirection} (approximate, not eye tracking).',
            ),
          Text(
            'Face visible in ${(behavior.facePresence * 100).round()}% of sampled frames.',
          ),
          const Text('These movements do not tell us how you feel.'),
        ],
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Why these model results?'),
          children: [
            if (!result.explanationsRequested)
              const Text(
                'Enable model explanations before your next check-in to see which facial regions and audio moments affected the scores.',
              ),
            if (result.explanationsRequested && visual == null && audio == null)
              const Text(
                'No model explanation available for this check-in. The estimates above are unchanged.',
              ),
            if (visual != null) ...[
              Text('Facial model: ${visual.target}'),
              Text(
                'Example frame at ${(visual.timeMs / 1000).toStringAsFixed(1)} seconds.',
              ),
              Image.memory(
                visual.png,
                width: 220,
                height: 220,
                semanticLabel:
                    'Calculated facial occlusion sensitivity overlay',
              ),
              Text(
                visual.maxDrop > 0
                    ? 'Red regions mark where covering part of this face reduced the ${visual.target} score.'
                    : 'Covering the tested regions did not reduce the target score.',
              ),
              const Text(
                'This explains one sampled frame, not your whole mood or the entire video.',
              ),
            ],
            if (audio != null) ...[
              Text('Voice model: ${audio.target}'),
              if (effects!.isEmpty)
                const Text(
                  'Silencing the tested intervals did not reduce the target score.',
                )
              else ...[
                const Text(
                  'Audio moments with the largest effect when silenced:',
                ),
                for (final effect in effects.take(3))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${effect.start.toStringAsFixed(1)}–${effect.end.toStringAsFixed(1)} seconds',
                    ),
                    subtitle: LinearProgressIndicator(
                      value: effect.drop.clamp(0, 1),
                    ),
                    trailing: Text(
                      '−${(effect.drop * 100).toStringAsFixed(1)} score points',
                    ),
                  ),
              ],
              const Text(
                'These are changes in a model score, not accuracy percentages. They do not identify pitch, loudness or specific words as the cause.',
              ),
            ],
            const Text(
              'Masking changes the input. These explanations describe model sensitivity, not proof of an emotion.',
            ),
            if (result.explanationsRequested && visual != null && audio == null)
              const Text('Voice explanation unavailable for this check-in.'),
            if (result.explanationsRequested && audio != null && visual == null)
              const Text('Facial explanation unavailable for this check-in.'),
          ],
        ),
      ],
    );
  }

  Widget _signal(String name, String value) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(name),
    subtitle: Text(value),
  );
}
