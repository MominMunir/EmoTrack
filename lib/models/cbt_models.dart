class HighlightedToken {
  const HighlightedToken({
    required this.start,
    required this.end,
    required this.score,
  });

  final int start;
  final int end;
  final double score;

  static final _word = RegExp(
    r"[\p{L}\p{N}]+(?:['’-][\p{L}\p{N}]+)*",
    unicode: true,
  );

  /// Match whole words using offsets in the original text, preserving spacing.
  static Iterable<HighlightedToken> find(
    String text,
    Map<String, double> scores,
  ) sync* {
    for (final match in _word.allMatches(text)) {
      final score = scores[match.group(0)!.toLowerCase()];
      if (score == null || !score.isFinite || score <= .03) continue;
      yield HighlightedToken(start: match.start, end: match.end, score: score);
    }
  }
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
  final double? pitchLowHz,
      pitchHighHz,
      pitchVariationSemitones,
      voicedFraction,
      rmsDbfs;
  final bool qualityUsable;
  final List<String> warnings;
  final List<double>? researchVector;

  const AcousticFeatures({
    required this.pitchHz,
    required this.pitchNorm,
    required this.pitchStability,
    required this.energyNorm,
    required this.pauseCount,
    required this.pausesNorm,
    required this.speechRateNorm,
    this.speechRateWpm,
    this.pitchLowHz,
    this.pitchHighHz,
    this.pitchVariationSemitones,
    this.voicedFraction,
    this.rmsDbfs,
    this.qualityUsable = true,
    this.warnings = const [],
    this.researchVector,
  });

  factory AcousticFeatures.fromJson(Map<String, dynamic> json) {
    final measured = [
      for (final key in [
        'pitch_norm',
        'pitch_stability',
        'energy_norm',
        'pauses_norm',
        'pitch_variation_semitones',
        'voiced_fraction',
        'rms_dbfs',
      ])
        json[key],
    ];
    final complete =
        json['feature_version'] == 'voiced_pyin_v1' &&
        json['quality_usable'] == true &&
        measured.every((value) => value is num && value.isFinite);
    return AcousticFeatures(
      pitchHz: (json['pitch_hz'] as num?)?.toDouble() ?? 0.0,
      pitchNorm: (json['pitch_norm'] as num?)?.toDouble() ?? 0,
      pitchStability: (json['pitch_stability'] as num?)?.toDouble() ?? 0.5,
      energyNorm: (json['energy_norm'] as num?)?.toDouble() ?? 0,
      pauseCount: (json['pause_count'] as num?)?.toInt() ?? 0,
      pausesNorm: (json['pauses_norm'] as num?)?.toDouble() ?? 0.0,
      speechRateNorm: (json['speech_rate_norm'] as num?)?.toDouble() ?? 0,
      speechRateWpm: (json['speech_rate_wpm'] as num?)?.toInt(),
      pitchLowHz: (json['pitch_low_hz'] as num?)?.toDouble(),
      pitchHighHz: (json['pitch_high_hz'] as num?)?.toDouble(),
      pitchVariationSemitones: (json['pitch_variation_semitones'] as num?)
          ?.toDouble(),
      voicedFraction: (json['voiced_fraction'] as num?)?.toDouble(),
      rmsDbfs: (json['rms_dbfs'] as num?)?.toDouble(),
      qualityUsable: json['quality_usable'] != false,
      researchVector: complete
          ? List<double>.unmodifiable(
              measured.map((v) => (v as num).toDouble()),
            )
          : null,
      warnings:
          (json['warnings'] as List?)?.whereType<String>().toList() ?? const [],
    );
  }

  /// Human-readable pitch label.
  String get pitchLabel {
    if (!pitchHz.isFinite || pitchHz <= 0) return 'Unavailable';
    return '${pitchHz.toStringAsFixed(0)} Hz';
  }

  String get pitchVariationLabel => pitchVariationSemitones == null
      ? 'Unavailable'
      : '${pitchVariationSemitones!.toStringAsFixed(1)} semitones';
  String get pitchHeightLabel {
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
    return 'Unavailable';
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
  final String? status;
  final List<String> warnings;
  final Map<String, dynamic>? explanation;
  final String? apiVersion;
  final Map<String, double> serverTimingsMs;

  const VoiceEmotionResult({
    required this.emotion,
    required this.confidence,
    required this.allScores,
    this.transcript = '',
    this.acousticFeatures,
    this.status,
    this.warnings = const [],
    this.explanation,
    this.apiVersion,
    this.serverTimingsMs = const {},
  });

  factory VoiceEmotionResult.fromJson(Map<String, dynamic> json) {
    final af = json['acoustic_features'];
    return VoiceEmotionResult(
      emotion: json['emotion'] as String? ?? 'unknown',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      allScores: Map<String, double>.from(
        ((json['all_scores'] as Map?) ?? {}).map(
          (k, v) => MapEntry(k as String, (v as num).toDouble()),
        ),
      ),
      transcript: (json['transcript'] as String?) ?? '',
      acousticFeatures: af != null
          ? AcousticFeatures.fromJson(af as Map<String, dynamic>)
          : null,
      status: json['status'] as String?,
      apiVersion: json['api_version'] as String?,
      serverTimingsMs: {
        for (final e in ((json['timings_ms'] as Map?) ?? {}).entries)
          if (e.value is num &&
              (e.value as num).isFinite &&
              (e.value as num) >= 0)
            e.key.toString(): (e.value as num).toDouble(),
      },
      explanation: json['explanation'] is Map
          ? Map<String, dynamic>.from(json['explanation'] as Map)
          : null,
      warnings:
          (json['warnings'] as List?)?.whereType<String>().toList() ?? const [],
    );
  }

  bool get hasTranscript => transcript.isNotEmpty;
  bool get hasAcousticFeatures => acousticFeatures != null;
  bool get isReliable =>
      (status == null || status == 'accepted') &&
      (acousticFeatures?.qualityUsable ?? true) &&
      FacialEmotionResult(
        emotion: emotion,
        confidence: confidence,
        allScores: allScores,
        capturedAt: DateTime.now(),
      ).isReliable;

  /// Capitalised emotion label for display, e.g. "Happy".
  String get displayLabel => emotion.isEmpty
      ? 'Unknown'
      : emotion[0].toUpperCase() + emotion.substring(1);
}

/// On-device facial emotion output from the ONNX model.
/// Label set follows FER-style classes:
/// angry | disgust | fear | happy | neutral | sad | surprise
String voiceObservationSummary(VoiceEmotionResult result) {
  final features = result.acousticFeatures;
  return [
    result.isReliable
        ? 'The speech model estimates ${result.displayLabel.toLowerCase()} vocal expression.'
        : 'There is not enough reliable evidence for a vocal expression estimate.',
    if (features != null && features.pitchHz > 0)
      'Measured pitch: ${features.pitchLabel}.',
    if (features?.pitchVariationSemitones != null)
      'Measured pitch variation: ${features!.pitchVariationLabel}.',
    if (features?.speechRateWpm != null)
      'Transcript-based speed: ${features!.speechRateLabel}.',
    if (features != null) '${features.pauseCount} pauses were measured.',
    'These observations do not explain which cues the neural model used, and do not prove how you feel.',
  ].join(' ');
}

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

  /// Conservative pilot gate, not a calibrated probability of being correct.
  /// Tune only against an independent validation set, never the final test set.
  bool get isReliable {
    if (!confidence.isFinite ||
        confidence < 0.50 ||
        confidence > 1 ||
        allScores.isEmpty ||
        !allScores.containsKey(emotion)) {
      return false;
    }
    final values = allScores.values.toList()..sort((a, b) => b.compareTo(a));
    if (values.any((v) => !v.isFinite || v < 0 || v > 1)) {
      return false;
    }
    final total = values.fold(0.0, (a, b) => a + b);
    if ((total - 1).abs() > 0.01 ||
        (allScores[emotion]! - confidence).abs() > 0.001 ||
        (values.first - confidence).abs() > 0.001) {
      return false;
    }
    return values.length == 1 || values[0] - values[1] >= 0.10 - 1e-9;
  }

  String get displayLabel => emotion.isEmpty
      ? 'Unknown'
      : emotion[0].toUpperCase() + emotion.substring(1);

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
  final String
  type; // e.g. 'behavioral_activation', 'breathing', 'thought_record'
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
      estimatedDuration: Duration(
        minutes: (json['estimated_minutes'] as num).toInt(),
      ),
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
