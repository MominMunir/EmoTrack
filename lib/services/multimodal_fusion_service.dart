import '../models/multimodal_models.dart';

class MultimodalFusionService {
  static const maxAge = Duration(minutes: 5);

  /// A labelled replay of two agreeing channels from a three-channel abstention.
  FusionResult? supportedSubset(
    Iterable<ModalityEvidence> evidence,
    FusionResult? original, {
    BehavioralSignal? behavior,
    bool textFromVoice = false,
  }) {
    if (original == null ||
        original.hasEstimate ||
        original.modalityLeaders.length != 3 ||
        !const [
          'limited_label_support',
          'no_shared_labels',
        ].contains(original.decisionStatus)) {
      return null;
    }
    for (final omitted in original.modalityLeaders.keys) {
      final leaders = original.modalityLeaders.entries.where(
        (entry) => entry.key != omitted,
      );
      if (leaders.first.value != leaders.last.value) continue;
      final replay = fuse(
        evidence.where((item) => item.modality != omitted),
        now: original.capturedAt,
        behavior: behavior,
        textFromVoice: textFromVoice,
      );
      if (replay?.hasEstimate == true &&
          replay!.weights.length == 2 &&
          replay.emotion == leaders.first.value &&
          !replay.disagreement) {
        return replay;
      }
    }
    return null;
  }

  FusionResult? fuse(
    Iterable<ModalityEvidence> evidence, {
    BehavioralSignal? behavior,
    DateTime? now,
    bool textFromVoice = false,
    bool equalWeights = false,
    bool useBehaviorQuality = true,
  }) {
    final time = now ?? DateTime.now();
    final distributions = <String, Map<String, double>>{};
    final rawWeights = <String, double>{};
    final explanations = <String>[];
    final excluded = <String>[];
    for (final item in evidence) {
      final age = time.difference(item.capturedAt);
      final scores = <String, double>{};
      for (final entry in item.scores.entries) {
        if (entry.value.isFinite && entry.value >= 0) {
          final key = normalizeEmotion(entry.key);
          scores[key] = (scores[key] ?? 0) + entry.value;
        }
      }
      final total = scores.values.fold(0.0, (a, b) => a + b);
      if (age.isNegative ||
          age >= maxAge ||
          total <= 0 ||
          !total.isFinite ||
          item.scores.values.any((v) => !v.isFinite || v < 0 || v > 1) ||
          !item.confidence.isFinite ||
          !item.quality.isFinite ||
          item.quality <= 0 ||
          item.confidence <= 0) {
        excluded.add(
          '${item.modality}: stale, invalid or unavailable evidence',
        );
        continue;
      }
      final base = switch (item.modality) {
        'text' => .35,
        'voice' => .35,
        'face' => .30,
        _ => 0.0,
      };
      var quality = item.quality.clamp(0.0, 1.0);
      // Behavior measures visibility, not an independent emotion prediction.
      if (item.modality == 'face' &&
          useBehaviorQuality &&
          behavior != null &&
          behavior.facePresence.isFinite &&
          behavior.facePresence >= 0 &&
          behavior.facePresence <= 1 &&
          !time.difference(behavior.capturedAt).isNegative &&
          time.difference(behavior.capturedAt) < maxAge &&
          behavior.capturedAt.difference(item.capturedAt).inSeconds.abs() <=
              60) {
        quality *= .5 + .5 * behavior.facePresence;
      }
      final weight =
          base *
          item.confidence.clamp(0.0, 1.0) *
          quality *
          (1 - age.inMilliseconds / maxAge.inMilliseconds);
      if (!weight.isFinite || weight <= 0) continue;
      distributions[item.modality] = {
        for (final e in scores.entries) e.key: e.value / total,
      };
      rawWeights[item.modality] = equalWeights ? 1.0 : weight;
    }
    if (rawWeights.isEmpty) return null;
    if (!equalWeights &&
        textFromVoice &&
        rawWeights.containsKey('text') &&
        rawWeights.containsKey('voice')) {
      rawWeights['text'] = rawWeights['text']! * .5;
      rawWeights['voice'] = rawWeights['voice']! * .5;
      explanations.add(
        'Voice and transcript share one recording. Both raw weights are halved before normalization (provisional policy); with no face this does not change their relative weights.',
      );
    }
    final total = rawWeights.values.fold(0.0, (a, b) => a + b);
    final weights = {
      for (final e in rawWeights.entries) e.key: e.value / total,
    };
    final dominant = distributions.map(
      (k, v) => MapEntry(
        k,
        v.entries.reduce((a, b) => a.value >= b.value ? a : b).key,
      ),
    );
    final shared = distributions.values
        .map((d) => d.keys.toSet())
        .reduce((a, b) => a.intersection(b));
    final sharedMass = {
      for (final e in distributions.entries)
        e.key: e.value.entries
            .where((s) => shared.contains(s.key))
            .fold(0.0, (sum, s) => sum + s.value),
    };
    final limited =
        distributions.length > 1 &&
        dominant.values.any((label) => !shared.contains(label));
    final status = shared.isEmpty
        ? 'no_shared_labels'
        : limited
        ? 'limited_label_support'
        : weights.length == 1
        ? 'single_modality'
        : 'compatible';
    if (shared.isEmpty || limited) {
      explanations.add(
        'The leading labels are not supported by all available models. '
        'Individual estimates are retained; no combined emotion is asserted. '
        'Anxiety is not mapped to fear, and neutral is not mapped to calm.',
      );
      return FusionResult(
        capturedAt: time,
        emotion: 'unknown',
        confidence: 0,
        scores: const {},
        weights: weights,
        contributions: const {},
        agreement: 0,
        explanations: explanations,
        excluded: excluded,
        disagreement: dominant.values.toSet().length > 1,
        decisionStatus: status,
        sharedLabels: shared.toList()..sort(),
        modalityLeaders: dominant,
        sharedMass: sharedMass,
        weighting: equalWeights ? 'equal_weight' : 'quality_weighted',
      );
    }
    final fused = <String, double>{};
    for (final modality in distributions.entries) {
      for (final e in modality.value.entries) {
        if (!shared.contains(e.key)) continue;
        fused[e.key] = (fused[e.key] ?? 0) + weights[modality.key]! * e.value;
      }
    }
    final winner = fused.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final contributions = {
      for (final e in weights.entries)
        e.key:
            e.value * (distributions[e.key]![winner.key] ?? 0) / winner.value,
    };
    final agreement = weights.entries
        .where((e) => dominant[e.key] == winner.key)
        .fold(0.0, (a, b) => a + b.value);
    explanations.insert(
      0,
      '${winner.key} has a shared-label model score of ${(winner.value * 100).round()}%. '
      'Non-shared probability mass is not redistributed. This is not calibrated certainty.',
    );
    if (weights.length == 1) {
      explanations.add(
        'Only one valid modality is available; collect another for multimodal analysis.',
      );
    }
    if (behavior != null &&
        time.difference(behavior.capturedAt) >= Duration.zero &&
        time.difference(behavior.capturedAt) < maxAge) {
      explanations.addAll(behavior.observations);
    }
    explanations.add(
      'Acoustic and behavioral measurements describe the recording; they are not model feature attributions.',
    );
    return FusionResult(
      capturedAt: time,
      emotion: winner.key,
      confidence: winner.value,
      scores: fused,
      weights: weights,
      contributions: contributions,
      agreement: agreement,
      explanations: explanations,
      excluded: excluded,
      disagreement: dominant.values.toSet().length > 1,
      decisionStatus: status,
      sharedLabels: shared.toList()..sort(),
      modalityLeaders: dominant,
      sharedMass: sharedMass,
      weighting: equalWeights ? 'equal_weight' : 'quality_weighted',
    );
  }
}
