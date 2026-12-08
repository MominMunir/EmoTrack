import '../models/cbt_models.dart';

class CrisisDetectionService {
  const CrisisDetectionService();

  static const List<String> _highRiskKeywords = <String>[
    'suicide',
    'kill myself',
    'end my life',
    'self harm',
    'hurt myself',
    'die',
    'hopeless',
    'no reason to live',
    'can\'t go on',
  ];

  static final _highRiskWording = RegExp(
    r'\b(?:' + _highRiskKeywords.map(RegExp.escape).join('|') + r')\b',
  );

  CrisisAssessment assess({
    required double intensity,
    required String? primaryEmotion,
    required double? primaryConfidence,
    String? userText,
    VoiceEmotionResult? voiceResult,
    FacialEmotionResult? facialResult,
  }) {
    var score = 0.0;
    final contributors = <String>[];

    final label = (primaryEmotion ?? '').toLowerCase();
    final confidence = (primaryConfidence ?? 0.0).clamp(0.0, 1.0);
    final text = (userText ?? '').toLowerCase().replaceAll('’', "'");

    if (_highRiskWording.hasMatch(text)) {
      score += 0.55;
      contributors.add('High-risk wording detected in text input');
    }

    if (label == 'sadness' ||
        label == 'fear' ||
        label == 'anger' ||
        label == 'disgust') {
      score += 0.18 * confidence;
      contributors.add('Primary emotion indicates elevated distress ($label)');
    }

    if (intensity >= 0.75) {
      score += 0.18;
      contributors.add('Self-reported intensity is high');
    } else if (intensity >= 0.5) {
      score += 0.10;
    }

    if (voiceResult != null && voiceResult.isReliable) {
      final v = voiceResult.emotion.toLowerCase();
      if (v == 'sad' || v == 'fear' || v == 'angry') {
        score += 0.10 * voiceResult.confidence.clamp(0.0, 1.0);
        contributors.add(
          'Supporting vocal expression estimate: ${voiceResult.displayLabel} (not a diagnosis)',
        );
      }
    }

    if (facialResult != null && facialResult.isReliable) {
      final f = facialResult.emotion.toLowerCase();
      if (f == 'sad' || f == 'fear' || f == 'angry' || f == 'disgust') {
        score += 0.10 * facialResult.confidence.clamp(0.0, 1.0);
        contributors.add(
          'Supporting facial expression estimate: ${facialResult.displayLabel} (not a diagnosis)',
        );
      }
    }

    final bounded = score.clamp(0.0, 1.0);
    final level = _levelFromScore(bounded);

    return CrisisAssessment(
      level: level,
      score: bounded,
      contributors: contributors,
      shouldShowReferral:
          level == CrisisRiskLevel.high || level == CrisisRiskLevel.critical,
      shouldEscalateImmediately: level == CrisisRiskLevel.critical,
    );
  }

  CrisisRiskLevel _levelFromScore(double score) {
    if (score >= 0.78) return CrisisRiskLevel.critical;
    if (score >= 0.55) return CrisisRiskLevel.high;
    if (score >= 0.30) return CrisisRiskLevel.moderate;
    return CrisisRiskLevel.low;
  }
}
