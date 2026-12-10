String normalizeEmotion(String value) => switch (value.toLowerCase().trim()) {
  'happy' => 'happiness',
  'sad' => 'sadness',
  'angry' => 'anger',
  // Neutral expression is not evidence of a calm internal mood.
  final label => label,
};

class ModalityEvidence {
  const ModalityEvidence({
    required this.modality,
    required this.scores,
    required this.confidence,
    required this.capturedAt,
    this.quality = 1,
    this.observations = const [],
  });
  final String modality;
  final Map<String, double> scores;
  final double confidence, quality;
  final DateTime capturedAt;
  final List<String> observations;
}

class BehavioralSignal {
  const BehavioralSignal({
    required this.capturedAt,
    required this.durationSeconds,
    required this.sampleCount,
    required this.facePresence,
    required this.attentionScore,
    required this.gazeDirection,
    required this.pitch,
    required this.yaw,
    required this.roll,
    required this.blinkCount,
    required this.nodCount,
    required this.shakeCount,
    this.eyeSampleFraction = 0,
  });
  final DateTime capturedAt;
  final double durationSeconds, facePresence, attentionScore;
  final double? pitch, yaw, roll;
  final String gazeDirection;
  final int sampleCount, blinkCount, nodCount, shakeCount;
  final double eyeSampleFraction;
  double? get blinkRate => durationSeconds >= 20 && eyeSampleFraction >= .7
      ? blinkCount * 60 / durationSeconds
      : null;
  List<String> get observations => [
    'Head orientation: $gazeDirection (approximate, not eye tracking).',
    blinkRate == null
        ? 'Blink rate unavailable: collect at least 20 seconds with both eyes clearly visible.'
        : 'Estimated blink rate: ${blinkRate!.toStringAsFixed(1)}/min.',
    '$nodCount nods and $shakeCount head shakes during ${durationSeconds.toStringAsFixed(0)} seconds.',
    'Facing-camera fraction: ${(attentionScore * 100).round()}%.',
  ];
}

class FusionResult {
  const FusionResult({
    required this.capturedAt,
    required this.emotion,
    required this.confidence,
    required this.scores,
    required this.weights,
    required this.contributions,
    required this.agreement,
    required this.explanations,
    required this.excluded,
    required this.disagreement,
    this.decisionStatus = 'compatible',
    this.sharedLabels = const [],
    this.modalityLeaders = const {},
    this.sharedMass = const {},
    this.weighting = 'quality_weighted',
  });
  final DateTime capturedAt;
  final String emotion;
  final double confidence, agreement;
  final Map<String, double> scores, weights, contributions;
  final List<String> explanations, excluded;
  final bool disagreement;
  final String decisionStatus, weighting;
  final List<String> sharedLabels;
  final Map<String, String> modalityLeaders;
  final Map<String, double> sharedMass;
  bool get hasEstimate => emotion != 'unknown';

  /// Describe actual leaders, including category mismatches, without asserting
  /// a new fused prediction or silently dropping a valid channel.
  String? get signalSummary {
    final groups = <String, List<String>>{};
    for (final channel in ['text', 'voice', 'face']) {
      final leader = modalityLeaders[channel];
      if (leader == null || leader.trim().isEmpty) continue;
      groups.putIfAbsent(normalizeEmotion(leader), () => []).add(channel);
    }
    if (groups.isEmpty) return null;
    const names = {
      'text': 'words',
      'voice': 'voice',
      'face': 'facial expression',
    };
    return groups.entries
        .map((group) {
          final channels = group.value;
          final label = group.key;
          if (channels.length == 1) {
            return switch (channels.single) {
              'face' => 'Your facial expression appears $label.',
              'voice' => 'Your voice suggests $label.',
              _ => 'Your words suggest $label.',
            };
          }
          final parts = channels.map((c) => names[c]!).toList();
          final joined = parts.length == 2
              ? '${parts[0]} and ${parts[1]}'
              : '${parts[0]}, ${parts[1]} and ${parts[2]}';
          return 'Your $joined suggest $label.';
        })
        .join(' ');
  }

  String get headline => switch (decisionStatus) {
    'limited_label_support' => 'Mixed signals: limited shared-label support',
    'no_shared_labels' => 'No compatible combined estimate',
    'single_modality' => 'Single-model estimate: $emotion',
    _ => 'Shared-label estimate: $emotion',
  };
  Map<String, dynamic> toJson() => {
    'capturedAt': capturedAt.toIso8601String(),
    'emotion': emotion,
    'confidence': confidence,
    'scores': scores,
    'weights': weights,
    'contributions': contributions,
    'agreement': agreement,
    'explanations': explanations,
    'excluded': excluded,
    'disagreement': disagreement,
    'method': 'compatible-label late fusion v2',
    'schemaVersion': 2,
    'configuration': {
      'baseWeights': {'text': .35, 'voice': .35, 'face': .30},
      'expirySeconds': 300,
      'labelPolicy':
          'synonyms only; neutral preserved; no anxiety/fear conversion',
      'unsupportedLeaderPolicy':
          'abstain when a leading label is outside the intersection',
      'sharedMassPolicy': 'not redistributed',
      'calibrated': false,
    },
    'decisionStatus': decisionStatus,
    'sharedLabels': sharedLabels,
    'modalityLeaders': modalityLeaders,
    'signalSummary': signalSummary,
    'sharedMass': sharedMass,
    'weighting': weighting,
  };
}
