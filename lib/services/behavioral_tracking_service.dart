import '../models/multimodal_models.dart';

/// Counts complete eye closures and complete out-and-back head gestures.
class BehavioralTrackingService {
  DateTime? _start, _closedAt, _lastSeen;
  int _samples = 0,
      _faces = 0,
      _center = 0,
      _blinks = 0,
      _nods = 0,
      _shakes = 0;
  double? _pitch, _yaw, _roll;
  int _pitchExcursion = 0, _yawExcursion = 0;
  int? _trackingId;
  int _eyeSamples = 0;
  DateTime? _pitchAt, _yawAt;
  void observe({
    required DateTime at,
    required bool faceFound,
    int? trackingId,
    double? leftEye,
    double? rightEye,
    double? pitch,
    double? yaw,
    double? roll,
  }) {
    _start ??= at;
    _samples++;
    if (!faceFound) {
      _resetEvents();
      _pitch = _yaw = _roll = null;
      return;
    }
    if ((_lastSeen != null &&
            at.difference(_lastSeen!) > const Duration(seconds: 1)) ||
        (_trackingId != null && trackingId != _trackingId)) {
      _resetEvents();
    }
    _trackingId = trackingId;
    _lastSeen = at;
    _faces++;
    _pitch = pitch;
    _yaw = yaw;
    _roll = roll;
    if (pitch != null && yaw != null && pitch.abs() < 12 && yaw.abs() < 15) {
      _center++;
    }
    if (leftEye != null && rightEye != null) {
      _eyeSamples++;
      if (leftEye < .3 && rightEye < .3) _closedAt ??= at;
      if (leftEye > .65 && rightEye > .65 && _closedAt != null) {
        final ms = at.difference(_closedAt!).inMilliseconds;
        if (ms >= 40 && ms <= 800) _blinks++;
        _closedAt = null;
      }
    } else {
      _closedAt = null;
    }
    if (pitch != null) {
      if (_pitchAt != null &&
          at.difference(_pitchAt!) > const Duration(seconds: 2)) {
        _pitchExcursion = 0;
      }
      if (pitch.abs() > 18 && _pitchExcursion == 0) {
        _pitchExcursion = pitch.sign.toInt();
        _pitchAt = at;
      }
      if (pitch.abs() < 7 && _pitchExcursion != 0) {
        _nods++;
        _pitchExcursion = 0;
      }
    }
    if (yaw != null) {
      if (_yawAt != null &&
          at.difference(_yawAt!) > const Duration(seconds: 2)) {
        _yawExcursion = 0;
      }
      final sign = yaw.abs() > 20 ? yaw.sign.toInt() : 0;
      if (sign != 0 && _yawExcursion != 0 && sign != _yawExcursion) {
        _shakes++;
        _yawExcursion = 0;
      } else if (sign != 0) {
        if (_yawExcursion == 0) {
          _yawExcursion = sign;
          _yawAt = at;
        }
      }
    }
  }

  void _resetEvents() {
    _closedAt = null;
    _pitchExcursion = _yawExcursion = 0;
    _pitchAt = _yawAt = null;
  }

  BehavioralSignal snapshot(DateTime at) {
    final horizontal = _yaw == null
        ? 'Unavailable'
        : _yaw!.abs() < 15
        ? 'Centre'
        : _yaw! > 0
        ? 'Left'
        : 'Right';
    final vertical = _pitch == null || _pitch!.abs() < 12
        ? ''
        : _pitch! > 0
        ? 'Up'
        : 'Down';
    return BehavioralSignal(
      capturedAt: at,
      durationSeconds: _start == null
          ? 0
          : at.difference(_start!).inMilliseconds / 1000,
      sampleCount: _samples,
      facePresence: _samples == 0 ? 0 : _faces / _samples,
      attentionScore: _samples == 0 ? 0 : _center / _samples,
      gazeDirection: vertical.isEmpty ? horizontal : '$vertical-$horizontal',
      pitch: _pitch,
      yaw: _yaw,
      roll: _roll,
      blinkCount: _blinks,
      nodCount: _nods,
      shakeCount: _shakes,
      eyeSampleFraction: _samples == 0 ? 0 : _eyeSamples / _samples,
    );
  }
}
