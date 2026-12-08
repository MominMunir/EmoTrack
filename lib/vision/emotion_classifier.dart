import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:onnxruntime_v2/onnxruntime_v2.dart';

import '../services/research_feature_fusion.dart';

class EmotionScore {
  const EmotionScore(this.label, this.score);
  final String label;
  final double score;
}

class EmotionPrediction {
  const EmotionPrediction({
    required this.top,
    required this.scores,
    this.researchFeatures,
  });
  final EmotionScore top;
  final List<EmotionScore> scores;
  final List<double>? researchFeatures;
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
  Future<void> _inferenceTail = Future<void>.value();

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
    bool includeResearchFeatures = false,
  }) async {
    if (_disposed) throw StateError('EmotionClassifier has been disposed.');

    final input = await prepareFaceInput(
      bytes,
      flip: useTta,
      includeResearchFeatures: includeResearchFeatures,
    );
    final List<double> probs1 = _softmax(await _runOnce(input.base));
    if (!useTta) return _toPrediction(probs1, input.researchFeatures);

    final List<double> probs2 = _softmax(await _runOnce(input.flipped!));
    final List<double> averaged = List<double>.generate(
      probs1.length,
      (int i) => (probs1[i] + probs2[i]) / 2.0,
      growable: false,
    );
    return _toPrediction(averaged, input.researchFeatures);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _session.release();
    OrtEnv.instance.release();
  }

  /// Model-agnostic sensitivity map for the actual horizontal-flip TTA score.
  /// Positive drops mean masking that tile reduced the chosen class score.
  /// This is not proof of emotion, causality, or anatomical feature attribution.
  Future<
    ({
      Uint8List png,
      String label,
      double baseline,
      double maxDrop,
      List<double> drops,
    })
  >
  explainOcclusion(
    Uint8List bytes, {
    String? targetLabel,
    bool Function()? cancelled,
  }) async {
    if (_disposed) throw StateError('EmotionClassifier has been disposed.');
    void checkCancellation() {
      if (cancelled?.call() == true) throw StateError('Explanation cancelled');
    }

    checkCancellation();
    final input = await prepareFaceInput(bytes, flip: true);
    checkCancellation();
    Future<List<double>> probabilities(
      Float32List base,
      Float32List flipped,
    ) async {
      final a = _softmax(await _runOnce(base));
      checkCancellation();
      final b = _softmax(await _runOnce(flipped));
      return List.generate(a.length, (i) => (a[i] + b[i]) / 2);
    }

    final baseline = await probabilities(input.base, input.flipped!);
    if (baseline.any((v) => !v.isFinite)) {
      throw StateError('Invalid explanation scores');
    }
    var target = 0;
    for (var i = 1; i < baseline.length; i++) {
      if (baseline[i] > baseline[target]) target = i;
    }
    if (targetLabel != null) {
      target = _labels.indexOf(targetLabel);
      if (target < 0) throw StateError('Unsupported explanation target');
    }
    const grid = 5;
    final drops = <double>[];
    final base = Float32List.fromList(input.base);
    final flipped = Float32List.fromList(input.flipped!);
    final zeroRow = Float32List(_inputSize ~/ grid);
    for (var row = 0; row < grid; row++) {
      for (var col = 0; col < grid; col++) {
        checkCancellation();
        final mirrorCol = grid - 1 - col;
        _updateTile(base, row, col, grid, zeroRow);
        _updateTile(flipped, row, mirrorCol, grid, zeroRow);
        final scores = await probabilities(base, flipped);
        if (scores.any((v) => !v.isFinite)) {
          throw StateError('Invalid explanation scores');
        }
        drops.add(baseline[target] - scores[target]);
        _updateTile(base, row, col, grid, input.base, restore: true);
        _updateTile(
          flipped,
          row,
          mirrorCol,
          grid,
          input.flipped!,
          restore: true,
        );
      }
    }
    checkCancellation();
    final maxDrop = drops.fold<double>(0, math.max);
    final png = await encodeFaceHeatmap(input.resized, drops, maxDrop);
    checkCancellation();
    return (
      png: png,
      label: _labels[target],
      baseline: baseline[target],
      maxDrop: maxDrop,
      drops: List<double>.unmodifiable(drops),
    );
  }

  static void _updateTile(
    Float32List tensor,
    int row,
    int col,
    int grid,
    Float32List source, {
    bool restore = false,
  }) {
    final left = col * _inputSize ~/ grid;
    final right = (col + 1) * _inputSize ~/ grid;
    for (var channel = 0; channel < 3; channel++) {
      for (
        var y = row * _inputSize ~/ grid;
        y < (row + 1) * _inputSize ~/ grid;
        y++
      ) {
        final offset = channel * _planeSize + y * _inputSize;
        tensor.setRange(
          offset + left,
          offset + right,
          source,
          restore ? offset + left : 0,
        );
      }
    }
  }

  Future<List<double>> _runOnce(Float32List tensorData) {
    final run = _inferenceTail.then((_) => _runNative(tensorData));
    _inferenceTail = run.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return run;
  }

  Future<List<double>> _runNative(Float32List tensorData) async {
    if (_disposed) throw StateError('EmotionClassifier has been disposed.');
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

  static PreparedFaceInput _prepare(
    Uint8List bytes,
    bool flip,
    bool includeResearchFeatures,
  ) {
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
    return (
      base: buffer,
      flipped: flip ? _horizontalFlip(buffer) : null,
      resized: resized,
      researchFeatures: includeResearchFeatures
          ? ResearchFusionFeatures.face(decoded)
          : null,
    );
  }

  static Float32List _horizontalFlip(Float32List src) {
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

  EmotionPrediction _toPrediction(List<double> probs, List<double>? features) {
    final List<EmotionScore> scores = <EmotionScore>[
      for (int i = 0; i < _labels.length; i++)
        EmotionScore(_labels[i], probs[i]),
    ]..sort((EmotionScore a, EmotionScore b) => b.score.compareTo(a.score));

    return EmotionPrediction(
      top: scores.first,
      scores: scores,
      researchFeatures: features,
    );
  }
}

typedef PreparedFaceInput = ({
  Float32List base,
  Float32List? flipped,
  img.Image resized,
  List<double>? researchFeatures,
});

/// The worker returns the normalized tensor and optional research descriptors.
Future<PreparedFaceInput> prepareFaceInput(
  Uint8List bytes, {
  required bool flip,
  bool includeResearchFeatures = false,
}) => Isolate.run(
  () => EmotionClassifier._prepare(bytes, flip, includeResearchFeatures),
);

/// Encode the same resized image used by the classifier, with positive drops
/// shown in red. The caller no longer needs the resized image after this call.
Future<Uint8List> encodeFaceHeatmap(
  img.Image resized,
  List<double> drops,
  double maxDrop,
) => Isolate.run(() {
  const size = EmotionClassifier._inputSize;
  const grid = 5;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final index = (y * grid ~/ size) * grid + x * grid ~/ size;
      final alpha = maxDrop <= 0
          ? 0.0
          : (drops[index] / maxDrop).clamp(0.0, 1.0) * .65;
      final pixel = resized.getPixel(x, y);
      resized.setPixelRgb(
        x,
        y,
        pixel.r * (1 - alpha) + 255 * alpha,
        pixel.g * (1 - alpha),
        pixel.b * (1 - alpha),
      );
    }
  }
  return Uint8List.fromList(img.encodePng(resized));
});
