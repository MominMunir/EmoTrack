import 'package:flutter/material.dart';
import '../models/multimodal_models.dart';

/// Shared presentation: signal weights are not winning-label contributions.
class FusionSummary extends StatelessWidget {
  const FusionSummary({
    super.key,
    required this.result,
    this.supportedSubset,
    this.showObservations = false,
    this.showDebug = true,
  });
  final FusionResult result;
  final FusionResult? supportedSubset;
  final bool showObservations;
  final bool showDebug;
  // Presentation-only caution, not a calibrated accuracy/abstention threshold.
  bool get _closeScores {
    final scores = result.scores.values.toList()
      ..sort((a, b) => b.compareTo(a));
    return result.hasEstimate &&
        scores.length > 1 &&
        scores[0] - scores[1] < .10;
  }

  String get _title => !result.hasEstimate
      ? 'No clear combined result'
      : result.decisionStatus == 'single_modality'
      ? 'One signal suggests ${result.emotion}'
      : 'Combined estimate: ${result.emotion}';

  String? get _subsetSummary {
    final comparison = supportedSubset;
    if (comparison == null) return null;
    String channel(String name) => switch (name) {
      'text' => 'words',
      'voice' => 'voice',
      'face' => 'face',
      _ => name,
    };
    final included = comparison.weights.keys.map(channel).join(' + ');
    final omitted = result.modalityLeaders.entries.where(
      (entry) => !comparison.weights.containsKey(entry.key),
    );
    return 'Two-channel comparison: $included agree on ${comparison.emotion}. '
        '${omitted.map((entry) => '${channel(entry.key)} appeared ${entry.value}.').join(' ')}';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(_title, style: Theme.of(context).textTheme.titleLarge),
      const Text(
        'Model observations, not proof of how you feel or a diagnosis.',
      ),
      if (result.signalSummary != null &&
          (result.disagreement || !result.hasEstimate))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(result.signalSummary!),
        ),
      if (result.disagreement)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Mixed signals: the models disagree. Your own mood report matters more.',
          ),
        ),
      if (!result.hasEstimate)
        Text(
          result.decisionStatus == 'limited_label_support' ||
                  result.decisionStatus == 'no_shared_labels'
              ? 'The models use different emotion categories, so no single combined label is given. The separate estimates are still available.'
              : 'The available signals cannot support one shared emotion. Review them separately.',
        ),
      if (_subsetSummary case final summary?) Text(summary),
      if (result.decisionStatus == 'single_modality')
        const Text(
          'Only one usable signal was available; this is not a combined confirmation.',
        ),
      if (_closeScores)
        const Text(
          'Other emotions scored similarly. Treat this as a tentative estimate.',
        ),
      if (result.hasEstimate &&
          !result.disagreement &&
          result.weights.length > 1)
        const Text('The available signals agree on this expression.'),
      if (showDebug)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Technical details (debug)'),
          children: [
            Text(result.headline),
            ...result.modalityLeaders.entries.map(
              (e) => Text('${e.key}: ${e.value}'),
            ),
            const SizedBox(height: 12),
            Text(
              'Overall signal weights',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'How strongly each usable channel enters the calculation; not accuracy.',
            ),
            ...result.weights.entries.map(
              (e) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(e.key),
                subtitle: LinearProgressIndicator(value: e.value),
                trailing: Text('${(e.value * 100).toStringAsFixed(1)}%'),
              ),
            ),
            if (result.hasEstimate) ...[
              Text(
                'Support for ${result.emotion}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Text(
                'Share of support for this label only. Zero does not mean a channel was ignored.',
              ),
              ...result.contributions.entries.map(
                (e) => Text('${e.key}: ${(e.value * 100).toStringAsFixed(1)}%'),
              ),
              Text(
                'Model score: ${(result.confidence * 100).toStringAsFixed(1)}% - not calibrated certainty.',
              ),
            ],
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('How this decision was made'),
              children: [
                Text(
                  'Method: compatible-label late fusion v2; ${result.weighting}. Settings are provisional.',
                ),
                Text('Shared labels: ${result.sharedLabels.join(', ')}'),
                ...result.sharedMass.entries.map(
                  (e) => Text(
                    '${e.key}: ${(e.value * 100).toStringAsFixed(1)}% of its probability mass is in shared labels.',
                  ),
                ),
                ...result.explanations
                    .where(
                      (s) =>
                          showObservations ||
                          (!s.startsWith('Head orientation') &&
                              !s.startsWith('Blink rate') &&
                              !s.startsWith('Estimated blink rate') &&
                              !s.contains('nods and') &&
                              !s.startsWith('Facing-camera fraction')),
                    )
                    .map((s) => Text(s)),
                ...result.excluded.map((s) => Text(s)),
              ],
            ),
          ],
        ),
    ],
  );
}
