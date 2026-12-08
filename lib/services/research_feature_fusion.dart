import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

const researchFusionEnabled = bool.fromEnvironment('EMOTRACK_RESEARCH_FUSION');

/// Descriptors shared with notebooks/samsemo_app_feature_fusion.py.
class ResearchFusionFeatures {
  static const version = 'ascii-hash128_pyin_v1_face-gradient64_v1';
  static const textWidth = 128, voiceWidth = 7, faceWidth = 64;
  static const width = textWidth + voiceWidth + faceWidth;
  static final _word = RegExp(r"[A-Za-z]+(?:'[A-Za-z]+)?");

  static List<double>? words(String transcript) {
    final counts = List<double>.filled(textWidth, 0);
    for (final match in _word.allMatches(transcript).take(512)) {
      var index = 0;
      for (final letter in match[0]!.toLowerCase().codeUnits) {
        index = (31 * index + letter) % textWidth;
      }
      counts[index]++;
    }
    return _normalize(counts);
  }

  static List<double>? face(img.Image crop) {
    const size = 32;
    final luma = List<int>.generate(size * size, (i) {
      final pixel = crop.getPixel(
        (i % size) * crop.width ~/ size,
        (i ~/ size) * crop.height ~/ size,
      );
      return 299 * pixel.r.toInt() +
          587 * pixel.g.toInt() +
          114 * pixel.b.toInt();
    });
    final counts = List<double>.filled(faceWidth, 0);
    for (var y = 1; y < size - 1; y++) {
      for (var x = 1; x < size - 1; x++) {
        final i = y * size + x;
        final dx = luma[i + 1] - luma[i - 1];
        final dy = luma[i + size] - luma[i - size];
        final bin = dx.abs() >= dy.abs()
            ? (dx >= 0 ? 0 : 1)
            : (dy >= 0 ? 2 : 3);
        final cell = (y ~/ 8) * 4 + x ~/ 8;
        counts[cell * 4 + bin] += dx.abs() + dy.abs();
      }
    }
    return _normalize(counts);
  }

  static List<double>? _normalize(List<double> values) {
    final length = math.sqrt(
      values.fold(0.0, (sum, value) => sum + value * value),
    );
    if (length == 0) return null;
    return List.generate(values.length, (i) => values[i] / length);
  }
}

class ResearchFusionModel {
  ResearchFusionModel._(
    this._mean,
    this._scale,
    this._hiddenWeights,
    this._hiddenBias,
    this._outputWeights,
    this._outputBias,
  );

  static const classes = ['anger', 'happiness', 'neutral', 'sadness'];
  static const _hiddenWidth = 12;

  static final Future<ResearchFusionModel> bundled = rootBundle
      .loadString('assets/models/research_feature_fusion.json')
      .then(ResearchFusionModel.fromJson);

  final List<double> _mean, _scale, _hiddenBias, _outputBias;
  final List<List<double>> _hiddenWeights, _outputWeights;

  factory ResearchFusionModel.fromJson(String json) {
    final model = jsonDecode(json);
    if (model is! Map ||
        model['featureVersion'] != ResearchFusionFeatures.version) {
      throw const FormatException('Unsupported research fusion contract');
    }
    final labels = model['classes'];
    if (labels is! List || !listEquals(labels, classes)) {
      throw const FormatException('Unsupported research fusion labels');
    }
    List<double> vector(Object? values, int length) {
      if (values is! List ||
          values.length != length ||
          values.any((v) => v is! num || !v.isFinite)) {
        throw const FormatException('Invalid research fusion tensor');
      }
      return values.map((v) => (v as num).toDouble()).toList();
    }

    List<List<double>> matrix(Object? values, int rows, int columns) {
      if (values is! List || values.length != rows) {
        throw const FormatException('Invalid research fusion matrix');
      }
      return values.map((row) => vector(row, columns)).toList();
    }

    const width = ResearchFusionFeatures.width;
    final scale = vector(model['scale'], width);
    if (scale.any((v) => v <= 0)) {
      throw const FormatException('Invalid research fusion scaling');
    }
    return ResearchFusionModel._(
      vector(model['mean'], width),
      scale,
      matrix(model['hiddenWeights'], _hiddenWidth, width),
      vector(model['hiddenBias'], _hiddenWidth),
      matrix(model['outputWeights'], classes.length, _hiddenWidth),
      vector(model['outputBias'], classes.length),
    );
  }

  Map<String, double>? predict({
    required List<double>? words,
    required List<double>? voice,
    required List<double>? face,
  }) {
    if (words?.length != ResearchFusionFeatures.textWidth ||
        voice?.length != ResearchFusionFeatures.voiceWidth ||
        face?.length != ResearchFusionFeatures.faceWidth) {
      return null;
    }
    final input = [...words!, ...voice!, ...face!];
    if (input.any((v) => !v.isFinite)) return null;
    final scaled = List.generate(input.length, (i) {
      return ((input[i] - _mean[i]) / _scale[i]).clamp(-5.0, 5.0).toDouble();
    });

    List<double> dense(
      List<double> values,
      List<List<double>> weights,
      List<double> bias,
    ) => List.generate(weights.length, (row) {
      var sum = bias[row];
      for (var col = 0; col < values.length; col++) {
        sum += weights[row][col] * values[col];
      }
      return sum;
    });

    final hidden = dense(
      scaled,
      _hiddenWeights,
      _hiddenBias,
    ).map((v) => 2 / (1 + math.exp(-2 * v)) - 1).toList();
    final logits = dense(hidden, _outputWeights, _outputBias);
    final peak = logits.reduce(math.max);
    final exps = logits.map((v) => math.exp(v - peak)).toList();
    final sum = exps.fold(0.0, (a, b) => a + b);
    if (!sum.isFinite || sum <= 0) return null;
    return {for (var i = 0; i < classes.length; i++) classes[i]: exps[i] / sum};
  }
}
