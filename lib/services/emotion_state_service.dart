import 'package:flutter/foundation.dart';

import '../emotion_classifier.dart';
import '../models/cbt_models.dart';
import '../models/multimodal_models.dart';
import '../models/visual_signal.dart';
import 'multimodal_fusion_service.dart';
import 'account_service.dart';
import 'dart:async';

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
        return 'Expression observation';
      case 'self_report':
        return 'Your reported mood';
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
  final Map<String, ModalityEvidence> _evidence = {};
  BehavioralSignal? latestBehavior;
  FusionResult? latestFusion;
  bool _textFromVoice = false;
  List<ModalityEvidence> get evidence => List.unmodifiable(_evidence.values);

  void captureBehavior(BehavioralSignal signal) {
    latestBehavior = signal;
    notifyListeners();
  }

  FusionResult? generateFusion() {
    latestFusion = MultimodalFusionService().fuse(
      evidence,
      behavior: latestBehavior,
      textFromVoice: _textFromVoice,
    );
    notifyListeners();
    return latestFusion;
  }

  void captureTextExplanation(
    Map<String, double> words, {
    Map<String, double>? expectedScores,
  }) {
    final existing = _evidence['text'];
    if (existing == null || words.isEmpty) return;
    if (expectedScores != null &&
        (existing.scores.length != expectedScores.length ||
            expectedScores.entries.any(
              (e) => existing.scores[e.key] != e.value,
            ))) {
      return;
    }
    final ranked = words.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    _evidence['text'] = ModalityEvidence(
      modality: 'text',
      scores: existing.scores,
      confidence: existing.confidence,
      capturedAt: existing.capturedAt,
      observations: [
        'Influential words: ${ranked.take(5).map((e) => e.key).join(', ')}.',
      ],
    );
    notifyListeners();
  }

  EmotionSnapshot? get latest => _latest;
  void captureSelfReport(String label) {
    _store(label: label, confidence: 1, source: 'self_report');
  }

  void clear() {
    _textFromVoice = false;
    _latest = null;
    _evidence.clear();
    latestBehavior = null;
    latestFusion = null;
    notifyListeners();
  }

  void captureTextEmotion(
    EmotionResult result, {
    bool saveToHistory = true,
    bool fromVoice = false,
  }) {
    _textFromVoice = fromVoice;
    if (saveToHistory) {
      unawaited(
        AccountService.instance.recordCheckin(
          result,
          'text',
          result.label,
          result.confidence,
          result.allScores,
        ),
      );
    }
    _evidence['text'] = ModalityEvidence(
      modality: 'text',
      scores: Map.of(result.allScores),
      confidence: result.confidence,
      capturedAt: DateTime.now(),
    );
    latestFusion = null;
    if (_latest?.source != 'self_report') {
      _store(
        label: result.label,
        confidence: result.confidence,
        source: 'text',
      );
    } else {
      notifyListeners();
    }
  }

  void captureVoiceEmotion(
    VoiceEmotionResult result, {
    bool saveToHistory = true,
  }) {
    _textFromVoice = false;
    if (!result.isReliable) {
      invalidateVoiceEvidence();
      return;
    }
    if (saveToHistory) {
      unawaited(
        AccountService.instance.recordCheckin(
          result,
          'voice',
          _normalizeLabel(result.emotion),
          result.confidence,
          result.allScores,
        ),
      );
    }
    final features = result.acousticFeatures;
    _evidence['voice'] = ModalityEvidence(
      modality: 'voice',
      scores: Map.of(result.allScores),
      confidence: result.confidence,
      capturedAt: DateTime.now(),
      observations: [
        if (features != null)
          'Pitch ${features.pitchHz.toStringAsFixed(0)} Hz, '
              'energy ${features.energyLabel.toLowerCase()}, ${features.pauseCount} pauses, '
              'speech rate ${features.speechRateLabel}.',
      ],
    );
    latestFusion = null;
    if (_latest?.source != 'self_report') {
      _store(
        label: _normalizeLabel(result.emotion),
        confidence: result.confidence,
        source: 'voice',
      );
    } else {
      notifyListeners();
    }
  }

  void captureFacialEmotion(
    FacialEmotionResult result, {
    VisualSignal? signal,
  }) {
    if (!result.isReliable) {
      invalidateFacialEvidence();
      return;
    }
    if (signal == null && _evidence['face']?.capturedAt == result.capturedAt) {
      return;
    }
    final fusionResult = signal == null
        ? result
        : FacialEmotionResult(
            emotion: signal.dominantEmotion,
            confidence: signal.dominantConfidence,
            allScores: signal.smoothedScores,
            capturedAt: result.capturedAt,
          );
    if (!fusionResult.isReliable) {
      invalidateFacialEvidence();
      return;
    }
    _evidence['face'] = ModalityEvidence(
      modality: 'face',
      scores: Map.of(signal?.smoothedScores ?? result.allScores),
      confidence: signal?.dominantConfidence ?? result.confidence,
      quality: signal == null
          ? 1
          : signal.facePresenceRatio * (.5 + .5 * signal.stability),
      capturedAt: result.capturedAt,
      observations: [
        'Detected facial expression: ${signal?.dominantEmotion ?? result.displayLabel}.',
        if (signal != null)
          'Expression stability ${(signal.stability * 100).round()}% across ${signal.sampleCount} captures.',
        if (signal?.posture != null)
          'Shoulder tilt ${signal!.posture!.shoulderTiltDeg.toStringAsFixed(1)}°, torso lean ${signal.posture!.torsoLeanDeg.toStringAsFixed(1)}°.',
      ],
    );
    // Facial expression is supporting evidence, not the person's reported mood.
    latestFusion = null;
    notifyListeners();
  }

  void invalidateVoiceEvidence() {
    final removed = _evidence.remove('voice');
    final hadSnapshot = _latest?.source == 'voice';
    if (hadSnapshot) _latest = null;
    latestFusion = null;
    if (removed != null || hadSnapshot) notifyListeners();
  }

  /// Publish one isolated video session without auto-saving separate modalities.
  void captureVideoCheckin({
    required List<ModalityEvidence> evidence,
    required BehavioralSignal? behavior,
    required FusionResult? fusion,
    String? reportedMood,
  }) {
    _evidence.clear();
    for (final item in evidence) {
      _evidence[item.modality] = item;
    }
    latestBehavior = behavior;
    latestFusion = fusion;
    _textFromVoice = true;
    _latest = null;
    if (reportedMood != null || fusion?.hasEstimate == true) {
      _store(
        label: reportedMood ?? fusion!.emotion,
        confidence: reportedMood == null ? fusion!.confidence : 1,
        source: reportedMood == null ? 'multimodal' : 'self_report',
      );
    } else {
      notifyListeners();
    }
  }

  /// A failed current scan must not leave a previous face in live fusion.
  /// Saved historical check-ins are intentionally unaffected.
  void invalidateFacialEvidence() {
    final removed = _evidence.remove('face');
    final hadFaceSnapshot = _latest?.source == 'face';
    if (hadFaceSnapshot) _latest = null;
    if (removed != null || hadFaceSnapshot) {
      latestFusion = null;
      notifyListeners();
    }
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
      default:
        return raw.toLowerCase();
    }
  }
}
