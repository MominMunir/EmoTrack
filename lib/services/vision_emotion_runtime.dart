import '../vision/emotion_classifier.dart';

/// App-scoped holder for the visual classifier.
class VisionEmotionRuntime {
  VisionEmotionRuntime._();

  static EmotionClassifier? _classifier;

  static Future<void> init() async {
    _classifier ??= await EmotionClassifier.load();
  }

  static EmotionClassifier get classifier {
    final value = _classifier;
    if (value == null) {
      throw StateError('VisionEmotionRuntime.init() must be called first.');
    }
    return value;
  }
}
