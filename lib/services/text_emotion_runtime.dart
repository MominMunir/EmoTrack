import '../emotion_classifier.dart';

/// Owns one app-lifetime model and serializes use of its native tensors.
class TextEmotionRuntime {
  TextEmotionRuntime({EmotionClassifier? classifier})
    : _classifier = classifier ?? EmotionClassifier();

  static final instance = TextEmotionRuntime();
  final EmotionClassifier _classifier;
  Future<void> _tail = Future<void>.value();
  Future<void>? _initialization;

  Future<void> init() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    try {
      await Future<void>.sync(_classifier.init);
    } catch (_) {
      _initialization = null;
      rethrow;
    }
  }

  Future<EmotionResult> classify(
    String text, {
    bool transcript = false,
    bool Function()? cancelled,
  }) {
    final inference = _tail.then((_) async {
      if (cancelled?.call() == true) {
        throw StateError('Text analysis cancelled');
      }
      await init();
      if (cancelled?.call() == true) {
        throw StateError('Text analysis cancelled');
      }
      final result = transcript
          ? await _classifier.classifyTranscript(text, cancelled: cancelled)
          : await _classifier.classifyAsync(text);
      if (cancelled?.call() == true) {
        throw StateError('Text analysis cancelled');
      }
      return result;
    });
    _tail = inference.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return inference;
  }
}
