import 'package:flutter_test/flutter_test.dart';

import 'package:EmoTrack/config/api_config.dart';
import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/services/crisis_detection_service.dart';

void main() {
  group('API config', () {
    test('normalizes base URL with whitespace and missing scheme', () {
      expect(
        normalizedApiBaseUrl(' 172.15.40.56:5000 '),
        'http://172.15.40.56:5000',
      );
    });

    test('removes duplicated scheme prefixes', () {
      expect(
        normalizedApiBaseUrl('http://http://172.15.40.56:5000'),
        'http://172.15.40.56:5000',
      );
    });
  });

  group('Model parsing', () {
    test('parses voice emotion response with acoustic features', () {
      final result = VoiceEmotionResult.fromJson({
        'emotion': 'sad',
        'confidence': 0.84,
        'all_scores': {
          'sad': 0.84,
          'neutral': 0.16,
        },
        'transcript': 'I feel tired and overwhelmed',
        'acoustic_features': {
          'pitch_hz': 142.0,
          'pitch_norm': 0.62,
          'pitch_stability': 0.58,
          'energy_norm': 0.44,
          'pause_count': 3,
          'pauses_norm': 0.3,
          'speech_rate_norm': 0.41,
          'speech_rate_wpm': 128,
        },
      });

      expect(result.emotion, 'sad');
      expect(result.confidence, closeTo(0.84, 1e-9));
      expect(result.hasTranscript, isTrue);
      expect(result.displayLabel, 'Sad');
      expect(result.acousticFeatures, isNotNull);
      expect(result.acousticFeatures!.pitchLabel, '142 Hz');
      expect(result.acousticFeatures!.energyLabel, 'Medium');
      expect(result.acousticFeatures!.speechRateLabel, '128 wpm');
      expect(result.allScores['sad'], closeTo(0.84, 1e-9));
    });

    test('parses CBT intervention response', () {
      final intervention = CbtIntervention.fromJson({
        'id': 'cbt-001',
        'title': 'Grounding Exercise',
        'short_description': 'A short grounding exercise.',
        'type': 'grounding',
        'steps': <String>[
          'Name five things you can see',
          'Name four things you can touch',
        ],
        'estimated_minutes': 5,
        'emotion_target': 'anxiety',
      });

      expect(intervention.id, 'cbt-001');
      expect(intervention.title, 'Grounding Exercise');
      expect(intervention.steps, hasLength(2));
      expect(intervention.estimatedDuration.inMinutes, 5);
      expect(intervention.emotionTarget, 'anxiety');
      expect(intervention.toJson()['type'], 'grounding');
    });
  });

  group('Crisis detection', () {
    const service = CrisisDetectionService();

    test('keeps neutral input in low risk with no referral', () {
      final assessment = service.assess(
        intensity: 0.2,
        primaryEmotion: 'calm',
        primaryConfidence: 0.9,
        userText: 'I feel okay today',
      );

      expect(assessment.level, CrisisRiskLevel.low);
      expect(assessment.score, closeTo(0.0, 1e-9));
      expect(assessment.shouldShowReferral, isFalse);
      expect(assessment.shouldEscalateImmediately, isFalse);
      expect(assessment.contributors, isEmpty);
      expect(assessment.levelLabel, 'Low');
    });

    test('raises moderate risk for distress emotion with high intensity', () {
      final assessment = service.assess(
        intensity: 0.75,
        primaryEmotion: 'sadness',
        primaryConfidence: 1.0,
        userText: 'I feel overwhelmed and down',
      );

      expect(assessment.level, CrisisRiskLevel.moderate);
      expect(assessment.score, closeTo(0.36, 1e-9));
      expect(assessment.shouldShowReferral, isFalse);
      expect(assessment.shouldEscalateImmediately, isFalse);
      expect(
        assessment.contributors,
        contains('Primary emotion indicates elevated distress (sadness)'),
      );
      expect(assessment.contributors, contains('Self-reported intensity is high'));
    });

    test('raises critical risk for high-risk wording plus multimodal distress', () {
      final assessment = service.assess(
        intensity: 0.8,
        primaryEmotion: 'sadness',
        primaryConfidence: 0.9,
        userText: 'I want to end my life',
        voiceResult: VoiceEmotionResult(
          emotion: 'sad',
          confidence: 0.8,
          allScores: {'sad': 0.8, 'neutral': 0.2},
        ),
        facialResult: FacialEmotionResult(
          emotion: 'sad',
          confidence: 0.7,
          allScores: {'sad': 0.7, 'neutral': 0.3},
          capturedAt: DateTime(2026, 5, 14),
        ),
      );

      expect(assessment.level, CrisisRiskLevel.critical);
      expect(assessment.score, closeTo(1.0, 1e-9));
      expect(assessment.shouldShowReferral, isTrue);
      expect(assessment.shouldEscalateImmediately, isTrue);
      expect(
        assessment.contributors,
        contains('High-risk wording detected in text input'),
      );
      expect(
        assessment.contributors,
        contains('Supporting vocal expression estimate: Sad (not a diagnosis)'),
      );
      expect(
        assessment.contributors,
        contains('Supporting facial expression estimate: Sad (not a diagnosis)'),
      );
    });

    test('shows high risk when high-risk wording is present without escalation flag', () {
      final assessment = service.assess(
        intensity: 0.2,
        primaryEmotion: 'calm',
        primaryConfidence: 0.9,
        userText: 'I feel hopeless about everything',
      );

      expect(assessment.level, CrisisRiskLevel.high);
      expect(assessment.score, closeTo(0.55, 1e-9));
      expect(assessment.shouldShowReferral, isTrue);
      expect(assessment.shouldEscalateImmediately, isFalse);
    });
  });
}
