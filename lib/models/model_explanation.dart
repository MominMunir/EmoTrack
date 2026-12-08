import 'dart:typed_data';

class AudioIntervalEffect {
  const AudioIntervalEffect(this.start, this.end, this.drop);
  final double start, end, drop;
  Map<String, double> toJson() => {
    'start_seconds': start,
    'end_seconds': end,
    'score_drop': drop,
  };
}

class AudioModelExplanation {
  const AudioModelExplanation({
    required this.target,
    required this.baseline,
    required this.intervals,
    this.modelId,
  });
  final String target;
  final double baseline;
  final List<AudioIntervalEffect> intervals;
  final String? modelId;
  static AudioModelExplanation? parse(dynamic raw) {
    if (raw is! Map ||
        raw['status'] != 'ready' ||
        raw['method'] != 'temporal_occlusion_v1') {
      return null;
    }
    try {
      final baseline = (raw['baseline_score'] as num).toDouble();
      final target = raw['target'] as String;
      final intervals = (raw['intervals'] as List)
          .map(
            (r) => AudioIntervalEffect(
              (r['start_seconds'] as num).toDouble(),
              (r['end_seconds'] as num).toDouble(),
              (r['score_drop'] as num).toDouble(),
            ),
          )
          .toList();
      var previous = 0.0;
      if (!baseline.isFinite ||
          baseline < 0 ||
          baseline > 1 ||
          target.isEmpty ||
          intervals.isEmpty ||
          intervals.length > 8) {
        return null;
      }
      for (final interval in intervals) {
        if (!interval.start.isFinite ||
            !interval.end.isFinite ||
            !interval.drop.isFinite ||
            interval.drop.abs() > 1 ||
            interval.start < 0 ||
            (interval.start - previous).abs() > .001 ||
            interval.end <= interval.start ||
            interval.end > 35 ||
            interval.drop > baseline + 1e-6 ||
            baseline - interval.drop > 1 + 1e-6) {
          return null;
        }
        previous = interval.end;
      }
      return AudioModelExplanation(
        target: target,
        baseline: baseline,
        intervals: intervals,
        modelId: raw['model_id'] is String ? raw['model_id'] as String : null,
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
    'method': 'temporal_occlusion_v1',
    'target': target,
    'model_id': modelId,
    'baseline': 'zero waveform before feature-extractor normalization',
    'chunk_policy': 'original eligible chunks and duration weights frozen',
    'baseline_score': baseline,
    'intervals': intervals.map((e) => e.toJson()).toList(),
    'interpretation':
        'Sensitivity to silence masking; not named acoustic-feature importance.',
  };
}

/// Overlay stays in screen memory, never in saved/exported account data.
class FaceModelExplanation {
  const FaceModelExplanation({
    required this.png,
    required this.target,
    required this.baseline,
    required this.maxDrop,
    required this.timeMs,
    required this.drops,
  });
  final Uint8List png;
  final String target;
  final double baseline, maxDrop;
  final int timeMs;
  final List<double> drops;
  Map<String, dynamic> toJson() => {
    'method': 'mean_masked_5x5_occlusion_tta_v1',
    'target': target,
    'baseline_score': baseline,
    'max_score_drop': maxDrop,
    'timeMs': timeMs,
    'score_drops': drops,
    'imageIncluded': false,
    'interpretation':
        'Representative frame sensitivity, not whole-video attribution.',
  };
}
