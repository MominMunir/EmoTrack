import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:onnxruntime_v2/onnxruntime_v2.dart';

class EmotionScore {
  const EmotionScore(this.label, this.score);
  final String label;
  final double score;
}

class EmotionPrediction {
  const EmotionPrediction({required this.top, required this.scores});
  final EmotionScore top;
  final List<EmotionScore> scores;
  bool get isConfident => top.score >= 0.50;
}

class EmotionClassifier {
  EmotionClassifier._(this._session, this._labels);

  static const String _modelAsset = 'assets/models/fer_emotion.onnx';
  static const String _labelsAsset = 'assets/models/labels.txt';
  static const int _inputSize = 260;
  static const int _planeSize = _inputSize * _inputSize;
  static const int _tensorLength = 3 * _planeSize;

  static const List<double> _mean = <double>[0.485, 0.456, 0.406];
  static const List<double> _std = <double>[0.229, 0.224, 0.225];

  final OrtSession _session;
  final List<String> _labels;
  bool _disposed = false;

  List<String> get labels => List<String>.unmodifiable(_labels);

  static Future<EmotionClassifier> load() async {
    OrtEnv.instance.init();

    final OrtSessionOptions sessionOptions = OrtSessionOptions();
    try {
      sessionOptions.appendDefaultProviders();
    } catch (_) {}

    final modelBytes = await rootBundle.load(_modelAsset);
    final OrtSession session = OrtSession.fromBuffer(
      modelBytes.buffer.asUint8List(),
      sessionOptions,
    );

    final String labelsRaw = await rootBundle.loadString(_labelsAsset);
    final List<String> labels = labelsRaw
        .split(RegExp(r'\r?\n'))
        .map((String line) => line.trim())
        .where((String line) => line.isNotEmpty)
        .toList(growable: false);

    return EmotionClassifier._(session, labels);
  }

  Future<EmotionPrediction> predict(String path, {bool useTta = true}) async {
    final Uint8List bytes = await File(path).readAsBytes();
    return predictBytes(bytes, useTta: useTta);
  }

  Future<EmotionPrediction> predictBytes(
    Uint8List bytes, {
    bool useTta = true,
  }) async {
    if (_disposed) throw StateError('EmotionClassifier has been disposed.');

    final Float32List tensor = _preprocess(bytes);
    final List<double> probs1 = _softmax(await _runOnce(tensor));
    if (!useTta) return _toPrediction(probs1);

    final List<double> probs2 = _softmax(await _runOnce(_horizontalFlip(tensor)));
    final List<double> averaged = List<double>.generate(
      probs1.length,
      (int i) => (probs1[i] + probs2[i]) / 2.0,
      growable: false,
    );
    return _toPrediction(averaged);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _session.release();
    OrtEnv.instance.release();
  }

  Future<List<double>> _runOnce(Float32List tensorData) async {
    final OrtValueTensor input = OrtValueTensor.createTensorWithDataList(
      tensorData,
      <int>[1, 3, _inputSize, _inputSize],
    );
    final Map<String, OrtValue> inputs = <String, OrtValue>{'input': input};
    final OrtRunOptions runOptions = OrtRunOptions();

    List<OrtValue?>? outputs;
    try {
      outputs = await _session.runAsync(runOptions, inputs);
      if (outputs == null || outputs.isEmpty || outputs.first == null) {
        throw StateError('Model returned no outputs.');
      }
      return _extractLogits(outputs.first!.value);
    } finally {
      input.release();
      runOptions.release();
      if (outputs != null) {
        for (final OrtValue? value in outputs) {
          value?.release();
        }
      }
    }
  }

  Float32List _preprocess(Uint8List bytes) {
    final img.Image? decoded = img.decodeImage(bytes);
    if (decoded == null) throw StateError('Could not decode image.');

    final img.Image resized = img.copyResize(
      decoded,
      width: _inputSize,
      height: _inputSize,
      interpolation: img.Interpolation.linear,
    );

    final Float32List buffer = Float32List(_tensorLength);
    for (int y = 0; y < _inputSize; y++) {
      for (int x = 0; x < _inputSize; x++) {
        final img.Pixel pixel = resized.getPixel(x, y);
        final int idx = y * _inputSize + x;
        buffer[idx] = (pixel.rNormalized - _mean[0]) / _std[0];
        buffer[_planeSize + idx] = (pixel.gNormalized - _mean[1]) / _std[1];
        buffer[2 * _planeSize + idx] = (pixel.bNormalized - _mean[2]) / _std[2];
      }
    }
    return buffer;
  }

  Float32List _horizontalFlip(Float32List src) {
    final Float32List dst = Float32List(_tensorLength);
    for (int c = 0; c < 3; c++) {
      final int planeOffset = c * _planeSize;
      for (int y = 0; y < _inputSize; y++) {
        final int rowOffset = planeOffset + y * _inputSize;
        for (int x = 0; x < _inputSize; x++) {
          dst[rowOffset + x] = src[rowOffset + (_inputSize - 1 - x)];
        }
      }
    }
    return dst;
  }

  List<double> _extractLogits(Object? value) {
    final List<double> flat = <double>[];
    void walk(Object? node) {
      if (node is num) {
        flat.add(node.toDouble());
      } else if (node is Iterable) {
        for (final Object? child in node) {
          walk(child);
        }
      } else {
        throw StateError('Unexpected ONNX output element: ${node.runtimeType}');
      }
    }

    walk(value);
    if (flat.length != _labels.length) {
      throw StateError(
        'Model output length (${flat.length}) does not match label count (${_labels.length}).',
      );
    }
    return flat;
  }

  List<double> _softmax(List<double> logits) {
    final double maxLogit = logits.reduce(math.max);
    final List<double> exps = logits
        .map((double v) => math.exp(v - maxLogit))
        .toList(growable: false);
    final double sumExp = exps.fold<double>(0, (double a, double b) => a + b);
    return exps.map((double v) => v / sumExp).toList(growable: false);
  }

  EmotionPrediction _toPrediction(List<double> probs) {
    final List<EmotionScore> scores = <EmotionScore>[
      for (int i = 0; i < _labels.length; i++) EmotionScore(_labels[i], probs[i]),
    ]..sort((EmotionScore a, EmotionScore b) => b.score.compareTo(a.score));

    return EmotionPrediction(top: scores.first, scores: scores);
  }
}
