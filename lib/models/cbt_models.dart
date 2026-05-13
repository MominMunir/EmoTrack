class HighlightedToken {
  final String token;
  final int start; // inclusive char index
  final int end; // exclusive char index
  final bool isEmotionCue;
  final String? emotionLabel;

  HighlightedToken({
    required this.token,
    required this.start,
    required this.end,
    required this.isEmotionCue,
    this.emotionLabel,
  });
}

/// Real acoustic parameters extracted from the voice recording by the backend.
/// All normalised values are in [0.0, 1.0] and can be used directly as
/// LinearProgressIndicator `value` props.
class AcousticFeatures {
  /// Raw mean F0 in Hz (0 if unvoiced / not computed).
  final double pitchHz;

  /// Normalised pitch height: 0 = very low, 1 = very high.
  final double pitchNorm;

  /// Pitch stability: 0 = highly variable, 1 = very steady / monotone.
  final double pitchStability;

  /// Normalised RMS energy: 0 = very quiet, 1 = very loud.
  final double energyNorm;

  /// Number of detected silent pauses in the recording.
  final int pauseCount;

  /// Normalised pause density: 0 = no pauses, 1 = ≥10 pauses.
  final double pausesNorm;

  /// Normalised speech rate: 0 = very slow, 1 = very fast.
  final double speechRateNorm;

  /// Estimated words-per-minute (null when transcript unavailable).
  final int? speechRateWpm;

  const AcousticFeatures({
    required this.pitchHz,
    required this.pitchNorm,
    required this.pitchStability,
    required this.energyNorm,
    required this.pauseCount,
    required this.pausesNorm,
    required this.speechRateNorm,
    this.speechRateWpm,
  });

  factory AcousticFeatures.fromJson(Map<String, dynamic> json) {
    return AcousticFeatures(
      pitchHz:        (json['pitch_hz']         as num?)?.toDouble() ?? 0.0,
      pitchNorm:      (json['pitch_norm']        as num?)?.toDouble() ?? 0.5,
      pitchStability: (json['pitch_stability']   as num?)?.toDouble() ?? 0.5,
      energyNorm:     (json['energy_norm']       as num?)?.toDouble() ?? 0.5,
      pauseCount:     (json['pause_count']       as num?)?.toInt()    ?? 0,
      pausesNorm:     (json['pauses_norm']       as num?)?.toDouble() ?? 0.0,
      speechRateNorm: (json['speech_rate_norm']  as num?)?.toDouble() ?? 0.5,
      speechRateWpm:  (json['speech_rate_wpm']   as num?)?.toInt(),
    );
  }

  /// Human-readable pitch label.
  String get pitchLabel {
    if (pitchNorm < 0.33) return 'Low';
    if (pitchNorm < 0.66) return 'Medium';
    return 'High';
  }

  /// Human-readable energy label.
  String get energyLabel {
    if (energyNorm < 0.33) return 'Low';
    if (energyNorm < 0.66) return 'Medium';
    return 'High';
  }

  /// Human-readable speech-rate label.
  String get speechRateLabel {
    if (speechRateWpm != null) return '$speechRateWpm wpm';
    if (speechRateNorm < 0.33) return 'Slow';
    if (speechRateNorm < 0.66) return 'Moderate';
    return 'Fast';
  }

  /// Human-readable pause label.
  String get pauseLabel => pauseCount.toString();
}

/// Holds the result returned by the backend /voice/emotion endpoint.
/// Emotion labels are those produced by the wav2vec SER model:
/// angry | disgust | fear | happy | neutral | sad | surprise
class VoiceEmotionResult {
  final String emotion;
  final double confidence;
  final Map<String, double> allScores;

  /// Text transcript produced by Groq Whisper from the same audio clip.
  /// Empty string when transcription was not available or failed.
  final String transcript;

  /// Real acoustic parameters extracted by the backend.
  final AcousticFeatures? acousticFeatures;

  const VoiceEmotionResult({
    required this.emotion,
    required this.confidence,
    required this.allScores,
    this.transcript = '',
    this.acousticFeatures,
  });

  factory VoiceEmotionResult.fromJson(Map<String, dynamic> json) {
    final af = json['acoustic_features'];
    return VoiceEmotionResult(
      emotion: json['emotion'] as String,
      confidence: (json['confidence'] as num).toDouble(),
      allScores: Map<String, double>.from(
        (json['all_scores'] as Map).map(
          (k, v) => MapEntry(k as String, (v as num).toDouble()),
        ),
      ),
      transcript: (json['transcript'] as String?) ?? '',
      acousticFeatures: af != null
          ? AcousticFeatures.fromJson(af as Map<String, dynamic>)
          : null,
    );
  }

  bool get hasTranscript => transcript.isNotEmpty;
  bool get hasAcousticFeatures => acousticFeatures != null;

  /// Capitalised emotion label for display, e.g. "Happy".
  String get displayLabel =>
      emotion.isEmpty ? 'Unknown' : emotion[0].toUpperCase() + emotion.substring(1);
}

/// On-device facial emotion output from the ONNX model.
/// Label set follows FER-style classes:
/// angry | disgust | fear | happy | neutral | sad | surprise
class FacialEmotionResult {
  final String emotion;
  final double confidence;
  final Map<String, double> allScores;
  final DateTime capturedAt;

  const FacialEmotionResult({
    required this.emotion,
    required this.confidence,
    required this.allScores,
    required this.capturedAt,
  });

  bool get hasScores => allScores.isNotEmpty;

  String get displayLabel =>
      emotion.isEmpty ? 'Unknown' : emotion[0].toUpperCase() + emotion.substring(1);

  /// Maps 7-class vision labels into the broader app taxonomy used by CBT/text.
  /// This keeps visual and text models interoperable despite different class sets.
  String get normalizedAppLabel {
    switch (emotion.toLowerCase()) {
      case 'happy':
        return 'happiness';
      case 'sad':
        return 'sadness';
      case 'angry':
        return 'anger';
      case 'neutral':
        return 'calm';
      case 'fear':
        return 'fear';
      case 'disgust':
        return 'disgust';
      case 'surprise':
        return 'surprise';
      default:
        return emotion.toLowerCase();
    }
  }
}


class CbtIntervention {
  final String id;
  final String title;
  final String shortDescription;
  final String type; // e.g. 'behavioral_activation', 'breathing', 'thought_record'
  final List<String> steps;
  final Duration estimatedDuration;
  final String emotionTarget;

  CbtIntervention({
    required this.id,
    required this.title,
    required this.shortDescription,
    required this.type,
    required this.steps,
    required this.estimatedDuration,
    required this.emotionTarget,
  });

  factory CbtIntervention.fromJson(Map<String, dynamic> json) {
    return CbtIntervention(
      id: json['id'] as String,
      title: json['title'] as String,
      shortDescription: json['short_description'] as String,
      type: json['type'] as String,
      steps: (json['steps'] as List<dynamic>).cast<String>(),
      estimatedDuration:
          Duration(minutes: (json['estimated_minutes'] as num).toInt()),
      emotionTarget: json['emotion_target'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'short_description': shortDescription,
      'type': type,
      'steps': steps,
      'estimated_minutes': estimatedDuration.inMinutes,
      'emotion_target': emotionTarget,
    };
  }
}

enum CrisisRiskLevel { low, moderate, high, critical }

class CrisisAssessment {
  const CrisisAssessment({
    required this.level,
    required this.score,
    required this.contributors,
    required this.shouldShowReferral,
    required this.shouldEscalateImmediately,
  });

  final CrisisRiskLevel level;
  final double score;
  final List<String> contributors;
  final bool shouldShowReferral;
  final bool shouldEscalateImmediately;

  String get levelLabel => switch (level) {
        CrisisRiskLevel.low => 'Low',
        CrisisRiskLevel.moderate => 'Moderate',
        CrisisRiskLevel.high => 'High',
        CrisisRiskLevel.critical => 'Critical',
      };
}

