import 'dart:async';

import 'package:flutter/foundation.dart';

/// Display-scale microphone levels, not PCM samples or calibrated sound pressure.
double microphoneLevel(double dbfs) {
  if (dbfs == double.negativeInfinity) return 0;
  if (!dbfs.isFinite) return 0;
  return ((dbfs.clamp(-60.0, 0.0) + 60) / 60).toDouble();
}

/// Bounded amplitude history. Poll failures never interrupt the audio recording.
class RecordingWaveformController extends ChangeNotifier {
  static const sampleCount = 60;
  static const interval = Duration(milliseconds: 100);

  final List<double> _samples = [];
  Timer? _timer;
  int _generation = 0;
  bool _reading = false;
  bool _disposed = false;
  bool isRecording = false;
  bool unavailable = false;
  double? dbfs;

  List<double> get samples => List.unmodifiable(_samples);

  void start(Future<double> Function() readAmplitude) {
    if (_disposed) return;
    _timer?.cancel();
    final generation = ++_generation;
    _samples.clear();
    dbfs = null;
    unavailable = false;
    isRecording = true;
    notifyListeners();
    _timer = Timer.periodic(interval, (_) => _poll(readAmplitude, generation));
    unawaited(_poll(readAmplitude, generation));
  }

  Future<void> _poll(
    Future<double> Function() readAmplitude,
    int generation,
  ) async {
    if (_disposed || !isRecording || _reading || generation != _generation) {
      return;
    }
    _reading = true;
    try {
      final value = await readAmplitude();
      if (_disposed || !isRecording || generation != _generation) return;
      if (value.isNaN || value == double.infinity) {
        throw StateError('Invalid microphone amplitude');
      }
      dbfs = value == double.negativeInfinity ? -60 : value.clamp(-160.0, 0.0);
      _samples.add(microphoneLevel(value));
      if (_samples.length > sampleCount) _samples.removeAt(0);
      notifyListeners();
    } catch (_) {
      if (_disposed || !isRecording || generation != _generation) return;
      unavailable = true;
      dbfs = null;
      _timer?.cancel();
      notifyListeners();
    } finally {
      _reading = false;
    }
  }

  void stop() {
    if (_disposed) return;
    ++_generation;
    _timer?.cancel();
    _timer = null;
    isRecording = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    _timer?.cancel();
    super.dispose();
  }
}
