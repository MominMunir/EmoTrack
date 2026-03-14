# Flutter Integration Guide – DistilBERT Emotion Classifier

## Files to copy into your Flutter project
```
emotion_model_quantized.tflite  ->  assets/models/
vocab.txt                       ->  assets/
model_metadata.json             ->  assets/
```

## pubspec.yaml
```yaml
dependencies:
  tflite_flutter: ^0.10.4
  flutter:
    sdk: flutter

flutter:
  assets:
    - assets/models/emotion_model_quantized.tflite
    - assets/vocab.txt
    - assets/model_metadata.json
```

> NOTE: The model uses SELECT_TF_OPS (for GeLU/LayerNorm ops).
> tflite_flutter >= 0.10.4 bundles the flex delegate automatically.
> No extra Android/iOS linker flags are needed.

---

## lib/services/emotion_classifier.dart
```dart
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

// ── Basic tokenizer: lowercasing + punctuation splitting ─────────────────────
class _BasicTokenizer {
  List<String> tokenize(String text) {
    text = text.toLowerCase();
    final buf = StringBuffer();
    for (final cp in text.runes) {
      if (_isPunct(cp)) {
        buf.write(' ');
        buf.writeCharCode(cp);
        buf.write(' ');
      } else if (_isWhitespace(cp)) {
        buf.write(' ');
      } else {
        buf.writeCharCode(cp);
      }
    }
    return buf
        .toString()
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
  }

  bool _isWhitespace(int cp) =>
      cp == 0x20 || cp == 0x09 || cp == 0x0A || cp == 0x0D;

  // ASCII punctuation ranges
  bool _isPunct(int cp) =>
      (cp >= 33 && cp <= 47) ||
      (cp >= 58 && cp <= 64) ||
      (cp >= 91 && cp <= 96) ||
      (cp >= 123 && cp <= 126);
}

// ── WordPiece tokenizer: mirrors HuggingFace WordpieceTokenizer ──────────────
class _WordpieceTokenizer {
  final Map<String, int> _vocab;
  final int _unkId;
  static const int _maxCharsPerWord = 100;

  _WordpieceTokenizer(this._vocab) : _unkId = _vocab['[UNK]'] ?? 100;

  List<int> tokenizeWord(String word) {
    if (word.length > _maxCharsPerWord) return [_unkId];
    final ids = <int>[];
    int start = 0;
    while (start < word.length) {
      int end = word.length;
      int? foundId;
      while (start < end) {
        // Continuation subwords are prefixed with '##'
        final sub = (start > 0 ? '##' : '') + word.substring(start, end);
        final id = _vocab[sub];
        if (id != null) {
          foundId = id;
          break;
        }
        end--;
      }
      if (foundId == null) return [_unkId];
      ids.add(foundId);
      start = end;
    }
    return ids;
  }
}

// ── Result type ──────────────────────────────────────────────────────────────
class EmotionResult {
  final String label;
  final double confidence;
  final Map<String, double> allScores;

  const EmotionResult({
    required this.label,
    required this.confidence,
    required this.allScores,
  });

  @override
  String toString() =>
      'EmotionResult(label: $label, '
      'confidence: ${(confidence * 100).toStringAsFixed(1)}%)';
}

// ── Main classifier ──────────────────────────────────────────────────────────
class EmotionClassifier {
  // Must match max_length in model_metadata.json
  static const int _maxLength = 64;

  // Special token IDs for distilbert-base-uncased (never change for this model)
  static const int _clsId = 101;
  static const int _sepId = 102;
  static const int _padId = 0;

  late final Interpreter _interpreter;
  late final _BasicTokenizer _basic;
  late final _WordpieceTokenizer _wordpiece;

  final List<String> _labels = [
    'happiness', 'sadness', 'anger',     'fear',      'anxiety',
    'surprise',  'love',    'disgust',   'gratitude', 'loneliness',
  ];

  // ── Initialise ────────────────────────────────────────────────────────────
  Future<void> init() async {
    _interpreter = await Interpreter.fromAsset(
      'assets/models/emotion_model_quantized.tflite',
    );

    // Load vocab.txt: one token per line, line index == token ID
    final raw   = await rootBundle.loadString('assets/vocab.txt');
    final lines = const LineSplitter().convert(raw);
    final vocab = <String, int>{
      for (int i = 0; i < lines.length; i++) lines[i].trim(): i,
    };

    _basic     = _BasicTokenizer();
    _wordpiece = _WordpieceTokenizer(vocab);
  }

  // ── Tokenise: basic -> WordPiece -> [CLS] ids [SEP] -> pad ───────────────
  List<int> _tokenize(String text) {
    final words = _basic.tokenize(text);
    final ids   = <int>[_clsId];

    for (final word in words) {
      final wpIds = _wordpiece.tokenizeWord(word);
      // Stop before overflow; always leave room for [SEP]
      if (ids.length + wpIds.length >= _maxLength - 1) {
        ids.addAll(wpIds.take(_maxLength - 1 - ids.length));
        break;
      }
      ids.addAll(wpIds);
    }
    ids.add(_sepId);

    // Post-pad to exactly _maxLength
    while (ids.length < _maxLength) ids.add(_padId);
    return ids.sublist(0, _maxLength);
  }

  // ── Classify ─────────────────────────────────────────────────────────────
  EmotionResult classify(String text) {
    final ids  = _tokenize(text);
    final mask = ids.map((id) => id != _padId ? 1 : 0).toList();

    // Inputs must be shape [1, maxLength] (batch size 1 is fixed in TFLite)
    final inputIds = [ids];
    final attnMask = [mask];

    final output = [List<double>.filled(_labels.length, 0.0)];

    _interpreter.runSignature(
      {'input_ids': inputIds, 'attention_mask': attnMask},
      {'probabilities': output},
      signatureKey: 'serving_default',
    );

    final probs   = output[0];
    int    maxIdx  = 0;
    double maxProb = probs[0];
    for (int i = 1; i < probs.length; i++) {
      if (probs[i] > maxProb) {
        maxProb = probs[i];
        maxIdx  = i;
      }
    }

    return EmotionResult(
      label:      _labels[maxIdx],
      confidence: maxProb,
      allScores:  {
        for (int i = 0; i < _labels.length; i++) _labels[i]: probs[i],
      },
    );
  }

  void dispose() => _interpreter.close();
}
```

---

## Usage in a widget
```dart
final classifier = EmotionClassifier();
await classifier.init();

final result = classifier.classify("I feel so grateful today!");
print(result);
// EmotionResult(label: gratitude, confidence: 91.2%)

result.allScores.forEach((emotion, score) {
  print('$emotion: ${(score * 100).toStringAsFixed(1)}%');
});

@override
void dispose() {
  classifier.dispose();
  super.dispose();
}
```

---

## Notes
- Use `emotion_model_quantized.tflite` on device (~4x smaller than float32,
  negligible accuracy difference).
- `vocab.txt` is the DistilBERT WordPiece vocabulary (30,522 tokens, ~230 KB).
  The Dart `_WordpieceTokenizer` mirrors the Python tokenizer exactly.
- `_maxLength = 64` must match `max_length` in `model_metadata.json`.
- Special token IDs (CLS=101, SEP=102, PAD=0) are fixed for
  `distilbert-base-uncased` and are also recorded in `model_metadata.json`.
- The model requires SELECT_TF_OPS (flex delegate) for GeLU/LayerNorm ops.
  `tflite_flutter >= 0.10.4` includes this automatically.
