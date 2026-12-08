import '../vision/emotion_classifier.dart';

/// App-scoped holder for the visual classifier.
class VisionEmotionRuntime {
  VisionEmotionRuntime._();

  static EmotionClassifier? _classifier;
  static Future<void>? _loading;

  static Future<void> init() async {
    if (_classifier != null) return;
    await (_loading ??= _load());
  }

  static Future<void> _load() async {
    try {
      _classifier = await EmotionClassifier.load();
    } finally {
      _loading = null;
    }
  }

  static EmotionClassifier get classifier {
    final value = _classifier;
    if (value == null) {
      throw StateError('VisionEmotionRuntime.init() must be called first.');
    }
    return value;
  }
}
