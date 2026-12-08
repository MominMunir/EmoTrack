import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import '../vision/camera_frame_input.dart';

/// Lightweight preview-only contours; never used as emotion-model input.
class LiveFaceOutlineService extends ChangeNotifier {
  final _detector = FaceDetector(
    options: FaceDetectorOptions(
      enableContours: true,
      enableLandmarks: true,
      performanceMode: FaceDetectorMode.fast,
    ),
  );
  List<Face> faces = const [];
  Size sourceSize = Size.zero;
  String? warning;
  CameraController? _controller;
  Future<void>? _work;
  DateTime _lastFrame = DateTime.fromMillisecondsSinceEpoch(0);
  bool _disposed = false;
  Future<void> start(CameraController controller) async {
    if (_disposed ||
        controller.value.isStreamingImages ||
        controller.value.isTakingPicture) {
      return;
    }
    _controller = controller;
    try {
      await controller.startImageStream((frame) {
        if (_disposed ||
            _controller != controller ||
            _work != null ||
            DateTime.now().difference(_lastFrame).inMilliseconds < 250) {
          return;
        }
        _lastFrame = DateTime.now();
        final work = _update(frame, controller);
        _work = work;
        unawaited(work.whenComplete(() => _work = null));
      });
    } catch (_) {
      if (!_disposed) {
        warning = 'Outlines unavailable; photo checks can still work.';
        notifyListeners();
      }
    }
  }

  Future<void> _update(CameraImage frame, CameraController controller) async {
    try {
      final input = cameraFrameInput(frame, controller);
      if (input == null) throw StateError('Unsupported camera frame');
      final found = await _detector.processImage(input.image);
      if (_disposed || _controller != controller) return;
      faces = found;
      sourceSize = input.orientedSize;
      warning = faces.isEmpty ? 'Bring your face into view.' : null;
      notifyListeners();
    } catch (_) {
      if (!_disposed && _controller == controller) {
        faces = const [];
        warning = 'Outlines unavailable; photo checks can still work.';
        notifyListeners();
      }
    }
  }

  Future<void> stop() async {
    final controller = _controller;
    _controller = null;
    if (controller != null && controller.value.isStreamingImages) {
      try {
        await controller.stopImageStream();
      } catch (_) {
        /* lifecycle */
      }
    }
    await _work;
    faces = const [];
    if (!_disposed) notifyListeners();
  }

  Future<void> close() async {
    _disposed = true;
    await stop();
    await _detector.close();
    super.dispose();
  }
}
