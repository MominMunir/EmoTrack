enum SignalLevel { low, medium, high }

enum PostureTrend { steady, withdrawn, restless }

class BodyPostureAnalysis {
  const BodyPostureAnalysis({
    required this.shoulderTiltDeg,
    required this.torsoLeanDeg,
    required this.headForwardRatio,
    required this.confidence,
  });

  final double shoulderTiltDeg;
  final double torsoLeanDeg;
  final double headForwardRatio;
  // Compatibility field: this measures lateral offset in a 2D image, not depth.
  final double confidence;
}

class VisualSignal {
  const VisualSignal({
    required this.smoothedScores,
    required this.dominantEmotion,
    required this.dominantConfidence,
    required this.stability,
    required this.volatility,
    required this.facePresenceRatio,
    required this.engagement,
    required this.agitation,
    required this.postureTrend,
    this.posture,
    required this.sampleCount,
  });

  final Map<String, double> smoothedScores;
  final String dominantEmotion;
  final double dominantConfidence;
  final double stability;
  final double volatility;
  final double facePresenceRatio;
  final SignalLevel engagement;
  final SignalLevel agitation;
  final PostureTrend postureTrend;
  final BodyPostureAnalysis? posture;
  final int sampleCount;

  String get engagementLabel => switch (engagement) {
    SignalLevel.low => 'Low',
    SignalLevel.medium => 'Medium',
    SignalLevel.high => 'High',
  };

  String get agitationLabel => switch (agitation) {
    SignalLevel.low => 'Low',
    SignalLevel.medium => 'Medium',
    SignalLevel.high => 'High',
  };

  String get postureLabel => switch (postureTrend) {
    PostureTrend.steady => 'Steady',
    PostureTrend.withdrawn => 'Torso leaning',
    PostureTrend.restless => 'Shoulders tilted',
  };
}
