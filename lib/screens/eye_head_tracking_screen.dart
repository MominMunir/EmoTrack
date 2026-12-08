import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import '../models/multimodal_models.dart';
import '../services/behavioral_tracking_service.dart';
import '../services/emotion_state_service.dart';
import '../services/account_service.dart';

class EyeHeadTrackingScreen extends StatefulWidget {
  const EyeHeadTrackingScreen({super.key});
  @override
  State<EyeHeadTrackingScreen> createState() => _EyeHeadTrackingScreenState();
}

class _EyeHeadTrackingScreenState extends State<EyeHeadTrackingScreen>
    with WidgetsBindingObserver {
  var _tracker = BehavioralTrackingService();
  final _detector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: true,
      enableLandmarks: true,
      enableTracking: true,
    ),
  );
  CameraController? _camera;
  BehavioralSignal? _signal;
  String? _error;
  bool _busy = false, _disposed = false;
  bool _starting = false;
  bool _foreground = true;
  Future<void> _release = Future<void>.value();
  int _generation = 0;
  DateTime _lastFrame = DateTime.fromMillisecondsSinceEpoch(0);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  Future<void> _start() async {
    if (AccountService.instance.profile['cameraEnabled'] == false) {
      setState(() => _error = 'Enable camera analysis in Profile first.');
      return;
    }
    if (_starting || _disposed) return;
    final generation = _generation;
    if (kIsWeb ||
        !(defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      setState(() => _error = 'Eye and head tracking requires Android or iOS.');
      return;
    }
    CameraController? controller;
    _starting = true;
    try {
      await _release;
      if (_disposed || !_foreground || generation != _generation) return;
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('No camera available.');
      final camera =
          cameras
              .where((c) => c.lensDirection == CameraLensDirection.front)
              .firstOrNull ??
          cameras.first;
      controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      await controller.initialize();
      if (_disposed || generation != _generation) {
        await controller.dispose();
        return;
      }
      _camera = controller;
      await controller.startImageStream(_process);
      if (mounted) setState(() => _error = null);
    } catch (e) {
      await controller?.dispose();
      if (mounted) {
        setState(() {
          _camera = null;
          _error = 'Camera tracking unavailable: $e';
        });
      }
    } finally {
      _starting = false;
      if (!_disposed &&
          _foreground &&
          generation != _generation &&
          _camera == null) {
        unawaited(_start());
      }
    }
  }

  Future<void> _process(CameraImage frame) async {
    final now = DateTime.now();
    if (_busy ||
        _disposed ||
        !_foreground ||
        now.difference(_lastFrame).inMilliseconds < 65) {
      return;
    }
    final generation = _generation;
    final controller = _camera;
    if (controller == null) return;
    _busy = true;
    _lastFrame = now;
    try {
      final deviceDegrees = switch (controller.value.deviceOrientation) {
        DeviceOrientation.portraitUp => 0,
        DeviceOrientation.landscapeLeft => 90,
        DeviceOrientation.portraitDown => 180,
        DeviceOrientation.landscapeRight => 270,
      };
      final camera = controller.description;
      final degrees = Platform.isIOS
          ? camera.sensorOrientation
          : camera.lensDirection == CameraLensDirection.front
          ? (camera.sensorOrientation + deviceDegrees) % 360
          : (camera.sensorOrientation - deviceDegrees + 360) % 360;
      final rotation = InputImageRotationValue.fromRawValue(degrees);
      final format = InputImageFormatValue.fromRawValue(frame.format.raw);
      if (rotation == null ||
          format == null ||
          frame.planes.length != 1 ||
          (Platform.isAndroid && format != InputImageFormat.nv21) ||
          (Platform.isIOS && format != InputImageFormat.bgra8888)) {
        throw StateError('Unsupported camera format: NV21 or BGRA required.');
      }
      final image = InputImage.fromBytes(
        bytes: frame.planes.first.bytes,
        metadata: InputImageMetadata(
          size: Size(frame.width.toDouble(), frame.height.toDouble()),
          rotation: rotation,
          format: format,
          bytesPerRow: frame.planes.first.bytesPerRow,
        ),
      );
      final faces = await _detector.processImage(image);
      if (_disposed || !_foreground || generation != _generation) return;
      final face = faces.length == 1 ? faces.first : null;
      _tracker.observe(
        at: now,
        faceFound: face != null,
        trackingId: face?.trackingId,
        leftEye: face?.leftEyeOpenProbability,
        rightEye: face?.rightEyeOpenProbability,
        pitch: face?.headEulerAngleX,
        yaw: face?.headEulerAngleY,
        roll: face?.headEulerAngleZ,
      );
      if (mounted) {
        setState(() {
          _signal = _tracker.snapshot(now);
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Tracking unavailable: $e');
    } finally {
      _busy = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _foreground = false;
      _generation++;
      final controller = _camera;
      _camera = null;
      if (controller != null) _release = controller.dispose();
    } else if (_camera == null && !_disposed) {
      _foreground = true;
      _tracker = BehavioralTrackingService();
      _signal = null;
      _start();
    }
  }

  void _save() {
    final signal = _signal;
    if (signal == null ||
        signal.facePresence < .5 ||
        signal.durationSeconds < 20 ||
        _error != null) {
      return;
    }
    EmotionStateService.instance.captureBehavior(signal);
    Navigator.of(context).pop(signal);
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_close(_camera));
    super.dispose();
  }

  Future<void> _close(CameraController? controller) async {
    await _release;
    await controller?.dispose();
    while (_busy || _starting) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await _detector.close();
  }

  @override
  Widget build(BuildContext context) {
    final signal = _signal;
    final camera = _camera;
    return Scaffold(
      appBar: AppBar(title: const Text('Eye & Head Tracking')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (camera != null && camera.value.isInitialized)
            SizedBox(height: 280, child: ClipRect(child: CameraPreview(camera)))
          else if (_error == null)
            const Center(child: CircularProgressIndicator()),
          if (_error != null) Text(_error!),
          const SizedBox(height: 16),
          const Text(
            'Face the camera for at least 20 seconds. Gaze is estimated from head orientation; eye direction may differ.',
          ),
          if (signal != null) ...[
            ListTile(
              title: const Text('Estimated gaze'),
              subtitle: Text(signal.gazeDirection),
            ),
            ListTile(
              title: const Text('Head pitch / yaw / tilt'),
              subtitle: Text(
                '${signal.pitch?.toStringAsFixed(1) ?? "-"}° / ${signal.yaw?.toStringAsFixed(1) ?? "-"}° / ${signal.roll?.toStringAsFixed(1) ?? "-"}°',
              ),
            ),
            ...signal.observations.map(
              (o) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(o),
              ),
            ),
            Text(
              'Captured ${signal.sampleCount} frames; face visible in ${(signal.facePresence * 100).round()}%.',
            ),
          ],
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed:
                signal != null &&
                    signal.durationSeconds >= 20 &&
                    signal.facePresence >= .5 &&
                    _error == null
                ? _save
                : null,
            child: const Text('Add to Multimodal Analysis'),
          ),
        ],
      ),
    );
  }
}
