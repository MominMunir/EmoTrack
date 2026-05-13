import 'package:flutter/foundation.dart';

import '../emotion_classifier.dart';
import '../models/cbt_models.dart';

class EmotionSnapshot {
  const EmotionSnapshot({
    required this.label,
    required this.confidence,
    required this.source,
    required this.capturedAt,
  });

  final String label;
  final double confidence;
  final String source;
  final DateTime capturedAt;

  String get displayLabel {
    if (label.isEmpty) return 'Unknown';
    return label[0].toUpperCase() + label.substring(1);
  }

  String get emoji {
    switch (label) {
      case 'happiness':
        return '😊';
      case 'sadness':
        return '😢';
      case 'anger':
        return '😤';
      case 'fear':
      case 'anxiety':
        return '😰';
      case 'surprise':
        return '😮';
      case 'love':
        return '🥰';
      case 'disgust':
        return '🤢';
      case 'gratitude':
        return '🙏';
      case 'loneliness':
        return '😞';
      case 'calm':
        return '😌';
      default:
        return '🫶';
    }
  }

  String get sourceLabel {
    switch (source) {
      case 'text':
        return 'Text check-in';
      case 'voice':
        return 'Voice check-in';
      case 'face':
        return 'Face scan';
      default:
        return source.isEmpty ? 'Check-in' : source;
    }
  }

  String get ageLabel {
    final age = DateTime.now().difference(capturedAt);
    if (age.inSeconds < 30) return 'just now';
    if (age.inMinutes < 1) return '${age.inSeconds}s ago';
    if (age.inMinutes < 60) return '${age.inMinutes}m ago';
    if (age.inHours < 24) return '${age.inHours}h ago';
    return '${age.inDays}d ago';
  }

  String get supportLabel {
    switch (label) {
      case 'sadness':
      case 'loneliness':
        return 'Reach out';
      case 'anxiety':
      case 'fear':
        return 'Grounding';
      case 'anger':
        return 'Pause';
      case 'happiness':
      case 'gratitude':
      case 'love':
        return 'Reinforce';
      case 'calm':
        return 'Maintain';
      default:
        return 'Check in';
    }
  }

  String get supportMessage {
    switch (label) {
      case 'sadness':
        return 'Try one small, low-effort action and avoid isolating.';
      case 'loneliness':
        return 'Send one message or call someone you trust.';
      case 'anxiety':
      case 'fear':
        return 'Slow your breathing and reduce extra stimulation.';
      case 'anger':
        return 'Pause before reacting and give yourself a short reset.';
      case 'happiness':
      case 'gratitude':
      case 'love':
        return 'Protect the momentum by repeating what is working.';
      case 'calm':
        return 'Keep the routine that is already supporting you.';
      default:
        return 'Run a quick check-in to sharpen this recommendation.';
    }
  }
}

class EmotionStateService extends ChangeNotifier {
  EmotionStateService._();

  static final EmotionStateService instance = EmotionStateService._();

  EmotionSnapshot? _latest;

  EmotionSnapshot? get latest => _latest;

  void clear() {
    _latest = null;
    notifyListeners();
  }

  void captureTextEmotion(EmotionResult result) {
    _store(
      label: result.label,
      confidence: result.confidence,
      source: 'text',
    );
  }

  void captureVoiceEmotion(VoiceEmotionResult result) {
    _store(
      label: _normalizeLabel(result.emotion),
      confidence: result.confidence,
      source: 'voice',
    );
  }

  void captureFacialEmotion(FacialEmotionResult result) {
    _store(
      label: result.normalizedAppLabel,
      confidence: result.confidence,
      source: 'face',
    );
  }

  void _store({
    required String label,
    required double confidence,
    required String source,
  }) {
    _latest = EmotionSnapshot(
      label: label,
      confidence: confidence.clamp(0.0, 1.0),
      source: source,
      capturedAt: DateTime.now(),
    );
    notifyListeners();
  }

  String _normalizeLabel(String raw) {
    switch (raw.toLowerCase()) {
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
      case 'neutral':
        return 'calm';
      default:
        return raw.toLowerCase();
    }
  }
}