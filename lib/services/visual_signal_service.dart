import '../models/cbt_models.dart';
import '../models/visual_signal.dart';

class VisualSignalService {
  VisualSignalService({this.windowSize = 8});

  final int windowSize;
  final List<_Observation> _window = <_Observation>[];

  void addObservation({
    required FacialEmotionResult result,
    required bool faceFound,
    BodyPostureAnalysis? posture,
    required DateTime capturedAt,
  }) {
    _window.add(
      _Observation(
        result: result,
        faceFound: faceFound,
        posture: posture,
        capturedAt: capturedAt,
      ),
    );
    if (_window.length > windowSize) {
      _window.removeAt(0);
    }
  }

  VisualSignal? currentSignal() {
    if (_window.isEmpty) return null;
    final valid = _window.where((o) => o.result != null).toList(growable: false);
    if (valid.isEmpty) return null;

    final scoresAccumulator = <String, double>{};
    for (final obs in valid) {
      obs.result!.allScores.forEach((label, score) {
        scoresAccumulator[label] = (scoresAccumulator[label] ?? 0) + score;
      });
    }
    final divisor = valid.length;
    final smoothed = <String, double>{
      for (final entry in scoresAccumulator.entries) entry.key: entry.value / divisor,
    };

    final dominantEntry = smoothed.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final dominantHistory = valid
        .map((o) => o.result!.allScores.entries.reduce((a, b) => a.value >= b.value ? a : b).key)
        .toList(growable: false);
    final transitions = _countTransitions(dominantHistory);
    final stability =
        dominantHistory.length <= 1 ? 1.0 : (1 - (transitions / (dominantHistory.length - 1))).clamp(0.0, 1.0);
    final volatility = (1.0 - stability).clamp(0.0, 1.0);

    final facePresenceRatio = (_window.where((o) => o.faceFound).length / _window.length).clamp(0.0, 1.0);
    final engagement = _engagementFromFacePresence(facePresenceRatio);

    final negativeAffect = (smoothed['angry'] ?? 0) +
        (smoothed['fear'] ?? 0) +
        (smoothed['sad'] ?? 0) +
        (smoothed['disgust'] ?? 0);
    final agitation = _agitationFromMetrics(volatility: volatility, negativeAffect: negativeAffect);
    final posture = _mergePosture(valid.map((o) => o.posture).whereType<BodyPostureAnalysis>().toList());
    final postureTrend = _postureFromMetrics(
      facePresenceRatio: facePresenceRatio,
      volatility: volatility,
      engagement: engagement,
      posture: posture,
    );

    return VisualSignal(
      smoothedScores: smoothed,
      dominantEmotion: dominantEntry.key,
      dominantConfidence: dominantEntry.value,
      stability: stability,
      volatility: volatility,
      facePresenceRatio: facePresenceRatio,
      engagement: engagement,
      agitation: agitation,
      postureTrend: postureTrend,
      posture: posture,
      sampleCount: _window.length,
    );
  }

  int _countTransitions(List<String> labels) {
    if (labels.length <= 1) return 0;
    var transitions = 0;
    for (var i = 1; i < labels.length; i++) {
      if (labels[i] != labels[i - 1]) transitions++;
    }
    return transitions;
  }

  SignalLevel _engagementFromFacePresence(double ratio) {
    if (ratio >= 0.8) return SignalLevel.high;
    if (ratio >= 0.5) return SignalLevel.medium;
    return SignalLevel.low;
  }

  SignalLevel _agitationFromMetrics({
    required double volatility,
    required double negativeAffect,
  }) {
    final score = (0.6 * volatility + 0.4 * negativeAffect).clamp(0.0, 1.0);
    if (score >= 0.65) return SignalLevel.high;
    if (score >= 0.35) return SignalLevel.medium;
    return SignalLevel.low;
  }

  PostureTrend _postureFromMetrics({
    required double facePresenceRatio,
    required double volatility,
    required SignalLevel engagement,
    required BodyPostureAnalysis? posture,
  }) {
    if (posture != null && posture.confidence >= 0.5) {
      if (posture.torsoLeanDeg >= 14 || posture.headForwardRatio >= 0.5) {
        return PostureTrend.withdrawn;
      }
      if (posture.shoulderTiltDeg >= 10 || volatility >= 0.6) {
        return PostureTrend.restless;
      }
      return PostureTrend.steady;
    }
    if (volatility >= 0.6) return PostureTrend.restless;
    if (engagement == SignalLevel.low || facePresenceRatio < 0.4) return PostureTrend.withdrawn;
    return PostureTrend.steady;
  }

  BodyPostureAnalysis? _mergePosture(List<BodyPostureAnalysis> values) {
    if (values.isEmpty) return null;
    double avg(double Function(BodyPostureAnalysis p) f) =>
        values.map(f).reduce((a, b) => a + b) / values.length;
    return BodyPostureAnalysis(
      shoulderTiltDeg: avg((p) => p.shoulderTiltDeg),
      torsoLeanDeg: avg((p) => p.torsoLeanDeg),
      headForwardRatio: avg((p) => p.headForwardRatio),
      confidence: avg((p) => p.confidence),
    );
  }
}

class _Observation {
  const _Observation({
    required this.result,
    required this.faceFound,
    required this.posture,
    required this.capturedAt,
  });

  final FacialEmotionResult? result;
  final bool faceFound;
  final BodyPostureAnalysis? posture;
  final DateTime capturedAt;
}
