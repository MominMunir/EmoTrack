import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

class _BertNormalizer {
  String normalize(String text) {
    final buf = StringBuffer();
    for (final cp in text.runes) {
      if (_isControl(cp) || cp == 0xFFFD) continue;
      if (_isWhitespace(cp)) {
        buf.write(' ');
      } else {
        if (_isCjk(cp)) {
          buf
            ..write(' ')
            ..writeCharCode(cp)
            ..write(' ');
        } else {
          buf.writeCharCode(cp);
        }
      }
    }
    return _stripAccents(buf.toString().toLowerCase());
  }

  String _stripAccents(String text) {
    return String.fromCharCodes(
      text.runes.where((cp) => !(cp >= 0x0300 && cp <= 0x036F)),
    );
  }

  bool _isWhitespace(int cp) =>
      cp == 0x20 || cp == 0x09 || cp == 0x0A || cp == 0x0D;

  bool _isControl(int cp) {
    if (cp == 0x09 || cp == 0x0A || cp == 0x0D) return false;
    return (cp >= 0x00 && cp <= 0x1F) || (cp >= 0x7F && cp <= 0x9F);
  }

  bool _isCjk(int cp) =>
      (cp >= 0x4E00 && cp <= 0x9FFF) ||
      (cp >= 0x3400 && cp <= 0x4DBF) ||
      (cp >= 0x20000 && cp <= 0x2A6DF) ||
      (cp >= 0x2A700 && cp <= 0x2B73F) ||
      (cp >= 0x2B740 && cp <= 0x2B81F) ||
      (cp >= 0x2B820 && cp <= 0x2CEAF) ||
      (cp >= 0xF900 && cp <= 0xFAFF) ||
      (cp >= 0x2F800 && cp <= 0x2FA1F);
}

class _BertPreTokenizer {
  List<String> split(String text) {
    final buf = StringBuffer();
    for (final cp in text.runes) {
      if (_isPunct(cp)) {
        buf
          ..write(' ')
          ..writeCharCode(cp)
          ..write(' ');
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

  bool _isPunct(int cp) {
    if ((cp >= 33 && cp <= 47) ||
        (cp >= 58 && cp <= 64) ||
        (cp >= 91 && cp <= 96) ||
        (cp >= 123 && cp <= 126)) {
      return true;
    }
    return (cp >= 0x2000 && cp <= 0x206F) ||
        (cp >= 0x2E00 && cp <= 0x2E7F) ||
        (cp >= 0x3000 && cp <= 0x303F);
  }
}

class _WordpieceTokenizer {
  final Map<String, int> _vocab;
  final int _unkId;
  static const int _maxCharsPerWord = 100;

  _WordpieceTokenizer(this._vocab) : _unkId = _vocab['[UNK]'] ?? 100;

  List<int> tokenizeWord(String word) {
    if (word.length > _maxCharsPerWord) return <int>[_unkId];
    final ids = <int>[];
    var start = 0;

    while (start < word.length) {
      var end = word.length;
      int? foundId;

      while (start < end) {
        final sub = (start > 0 ? '##' : '') + word.substring(start, end);
        final id = _vocab[sub];
        if (id != null) {
          foundId = id;
          break;
        }
        end--;
      }

      if (foundId == null) return <int>[_unkId];
      ids.add(foundId);
      start = end;
    }
    return ids;
  }
}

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
      'EmotionResult(label: $label, confidence: ${(confidence * 100).toStringAsFixed(1)}%)';
}

class EmotionClassifier {
  static const int _maxLength = 64;

  static const int _clsId = 101;
  static const int _sepId = 102;
  static const int _padId = 0;

  // NOTE: In this app the model assets live under the Flutter `assets/` folder.
  static const String _modelAsset =
      'assets/emotion_model_output/emotion_model_quantized.tflite';
  static const String _vocabAsset =
      'assets/emotion_model_output/tokenizer/vocab.txt';

  late final Interpreter _interpreter;
  late final _BertNormalizer _normalizer;
  late final _BertPreTokenizer _preTok;
  late final _WordpieceTokenizer _wordpiece;

  int _inputIdsIdx = 0;
  int _attnMaskIdx = 1;

  final List<String> _labels = const <String>[
    'happiness',
    'sadness',
    'anger',
    'fear',
    'anxiety',
    'surprise',
    'love',
    'disgust',
    'gratitude',
    'loneliness',
  ];

  bool _isReady = false;
  bool get isReady => _isReady;

  Future<void> init() async {
    _interpreter = await Interpreter.fromAsset(_modelAsset);

    _interpreter
      ..resizeInputTensor(0, <int>[1, _maxLength])
      ..resizeInputTensor(1, <int>[1, _maxLength]);
    _interpreter.allocateTensors();

    final inputTensors = _interpreter.getInputTensors();
    for (var i = 0; i < inputTensors.length; i++) {
      final name = inputTensors[i].name.toLowerCase();
      if (name.contains('input_ids')) {
        _inputIdsIdx = i;
      } else if (name.contains('attention_mask')) {
        _attnMaskIdx = i;
      }
    }

    final raw = await rootBundle.loadString(_vocabAsset);
    final lines = const LineSplitter().convert(raw);
    final vocab = <String, int>{
      for (var i = 0; i < lines.length; i++) lines[i].trim(): i,
    };

    _normalizer = _BertNormalizer();
    _preTok = _BertPreTokenizer();
    _wordpiece = _WordpieceTokenizer(vocab);

    _isReady = true;
  }

  List<int> _tokenize(String text) {
    final normalized = _normalizer.normalize(text);
    final words = _preTok.split(normalized);

    final ids = <int>[_clsId];
    for (final word in words) {
      final wpIds = _wordpiece.tokenizeWord(word);
      if (ids.length + wpIds.length > _maxLength - 1) {
        ids.addAll(wpIds.take(_maxLength - 1 - ids.length));
        break;
      }
      ids.addAll(wpIds);
    }
    ids.add(_sepId);

    while (ids.length < _maxLength) {
      ids.add(_padId);
    }
    return ids.sublist(0, _maxLength);
  }

  EmotionResult classify(String text) {
    if (!_isReady) {
      throw StateError('EmotionClassifier.init() must be called before use.');
    }

    final ids = _tokenize(text);
    final mask = ids.map((id) => id != _padId ? 1 : 0).toList();

    final inputIds = <List<int>>[ids];
    final attnMask = <List<int>>[mask];

    final inputs = List<Object>.filled(2, Object());
    inputs[_inputIdsIdx] = inputIds;
    inputs[_attnMaskIdx] = attnMask;

    final output = <List<double>>[List<double>.filled(_labels.length, 0.0)];

    _interpreter.runForMultipleInputs(inputs, <int, Object>{0: output});

    final probs = output[0];
    var maxIdx = 0;
    var maxProb = probs[0];
    for (var i = 1; i < probs.length; i++) {
      if (probs[i] > maxProb) {
        maxProb = probs[i];
        maxIdx = i;
      }
    }

    return EmotionResult(
      label: _labels[maxIdx],
      confidence: maxProb,
      allScores: <String, double>{
        for (var i = 0; i < _labels.length; i++) _labels[i]: probs[i],
      },
    );
  }

  void dispose() => _interpreter.close();
}

