import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/cbt_models.dart';
import '../models/visual_signal.dart';
import '../services/body_posture_service.dart';
import '../services/visual_signal_service.dart';
import '../services/vision_emotion_runtime.dart';
import '../services/emotion_state_service.dart';
import '../services/account_service.dart';
import '../theme/colors.dart';
import '../vision/face_cropper.dart';
import '../widgets/back_top_bar.dart';
import '../widgets/primary_button.dart';
import '../services/live_face_outline_service.dart';
import '../vision/face_feature_overlay.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

class FaceScanScreen extends StatefulWidget {
  const FaceScanScreen({super.key, this.initializeCamera = true});
  final bool initializeCamera;

  @override
  State<FaceScanScreen> createState() => _FaceScanScreenState();
}

class _FaceScanScreenState extends State<FaceScanScreen>
    with WidgetsBindingObserver {
  Timer? _countdownTicker;
  final FaceCropper _cropper = FaceCropper();
  final BodyPostureService _bodyPostureService = BodyPostureService();
  VisualSignalService _visualSignalService = VisualSignalService();
  CameraController? _cameraController;
  String? _cameraError;
  String? _modelError;
  bool _cameraInitialized = false;
  bool _emotionModelReady = false;
  bool _isBusy = false;
  bool _faceSeenInLastCapture = false;
  DateTime _lastCaptureAt = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _captureInterval = const Duration(seconds: 5);
  final _outlines = LiveFaceOutlineService();
  bool _automatic = false,
      _showOutlines = true,
      _active = true,
      _opening = false,
      _disposing = false;
  CameraLensDirection _preferredLens = CameraLensDirection.front;
  List<CameraDescription> _cameras = [];
  Future<void>? _cameraClosing;
  FacialEmotionResult? _latestResult;
  VisualSignal? _visualSignal;
  String? _inferenceError;
  Uint8List? _latestCropBytes;
  bool _explaining = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _outlines.addListener(_refreshOutlines);
    _countdownTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final now = DateTime.now();
      if (_automatic &&
          _active &&
          _cameraInitialized &&
          _emotionModelReady &&
          !_isBusy &&
          now.difference(_lastCaptureAt) >= _captureInterval) {
        unawaited(_captureAndClassify());
      }
      setState(() {});
    });
    if (widget.initializeCamera) unawaited(_initCamera());
  }

  Future<void> _initCamera() async {
    await _cameraClosing;
    if (!mounted ||
        !_active ||
        _opening ||
        _cameraController != null ||
        _disposing) {
      return;
    }
    if (AccountService.instance.profile['cameraEnabled'] == false) {
      setState(() => _cameraError = 'Enable camera analysis in Profile first.');
      return;
    }
    setState(() {
      _cameraError = null;
      _modelError = null;
      _inferenceError = null;
    });
    _opening = true;
    CameraController? pending;
    try {
      final cameras = await availableCameras();
      _cameras = cameras;
      if (cameras.isEmpty) throw StateError('No camera available');
      final front = cameras
          .where((c) => c.lensDirection == _preferredLens)
          .firstOrNull;
      final camera = front ?? cameras.first;
      final controller = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: defaultTargetPlatform == TargetPlatform.iOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.nv21,
      );
      pending = controller;
      await controller.initialize();
      if (!mounted || !_active || _disposing) {
        await controller.dispose();
        return;
      }
      setState(() {
        _cameraController = controller;
        _cameraInitialized = true;
        _lastCaptureAt = DateTime.now();
      });
      if (_showOutlines) await _outlines.start(controller);
      try {
        // Load once on demand; model failures stay within this screen.
        await VisionEmotionRuntime.init();
        if (!mounted) return;
        setState(() {
          _emotionModelReady = true;
          _modelError = null;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _emotionModelReady = false;
          _modelError = 'Facial model unavailable: $e';
        });
      }
    } catch (e) {
      await pending?.dispose();
      if (!mounted) return;
      setState(() {
        _cameraError = e.toString();
        _cameraInitialized = false;
      });
    } finally {
      _opening = false;
      if (mounted &&
          _active &&
          _cameraController == null &&
          _cameraError == null &&
          !_disposing) {
        unawaited(_initCamera());
      }
    }
  }

  void _refreshOutlines() {
    if (mounted && !_disposing) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) {
      unawaited(_initCamera());
    } else {
      unawaited(_closeCamera());
    }
  }

  Future<void> _closeCamera() async {
    final controller = _cameraController;
    _cameraController = null;
    _cameraInitialized = false;
    if (mounted && !_disposing) setState(() {});
    if (controller == null) {
      await _cameraClosing;
      return;
    }
    final work = _releaseCamera(controller);
    _cameraClosing = work;
    try {
      await work;
    } finally {
      if (_cameraClosing == work) _cameraClosing = null;
    }
  }

  Future<void> _releaseCamera(CameraController controller) async {
    await _outlines.stop();
    try {
      await controller.dispose();
    } catch (_) {
      /* lifecycle */
    }
  }

  Future<void> _switchCamera() async {
    if (_isBusy || _opening || _cameraController == null) return;
    final lens =
        _cameraController!.description.lensDirection ==
            CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    if (!_cameras.any((c) => c.lensDirection == lens)) return;
    setState(() {
      _isBusy = true;
      _preferredLens = lens;
      _latestResult = null;
      _latestCropBytes = null;
      _visualSignal = null;
      _visualSignalService = VisualSignalService();
    });
    EmotionStateService.instance.invalidateFacialEvidence();
    try {
      await _closeCamera();
      await _initCamera();
    } finally {
      _isBusy = false;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _disposing = true;
    WidgetsBinding.instance.removeObserver(this);
    _outlines.removeListener(_refreshOutlines);
    _countdownTicker?.cancel();
    unawaited(_closeResources());
    super.dispose();
  }

  Future<void> _closeResources() async {
    while (_isBusy || _opening) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await _closeCamera();
    await _outlines.close();
    await _bodyPostureService.dispose();
    _cropper.dispose();
  }

  Future<void> _captureAndClassify() async {
    if (_isBusy || !mounted || !_active) return;
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    if (!_emotionModelReady) return;
    _isBusy = true;
    _lastCaptureAt = DateTime.now();
    String? temporaryPath;
    try {
      await _outlines.stop();
      if (!_active || _cameraController != controller) return;
      final shot = await controller.takePicture();
      temporaryPath = shot.path;
      BodyPostureAnalysis? posture;
      try {
        posture = await _bodyPostureService.analyzeFromImagePath(shot.path);
      } catch (_) {
        // Pose is optional. A pose plugin failure must not block facial inference.
      }
      final crop = await _cropper.cropLargestFace(shot.path);
      if (!mounted || !_active || _cameraController != controller) return;
      if (!crop.faceFound || crop.faceCount != 1) {
        _rejectCapture(
          crop.faceFound,
          !crop.faceFound
              ? 'No face detected. Face the camera to collect valid evidence.'
              : 'Multiple faces detected. Only one person should be in frame.',
        );
        return;
      }
      if (crop.quality?.blockers.isNotEmpty == true) {
        _rejectCapture(true, crop.quality!.blockers.join(' '));
        return;
      }
      final pred = await VisionEmotionRuntime.classifier.predictBytes(
        crop.bytes,
        useTta: true,
      );
      final mappedResult = FacialEmotionResult(
        emotion: pred.top.label,
        confidence: pred.top.score,
        allScores: <String, double>{
          for (final score in pred.scores) score.label: score.score,
        },
        capturedAt: DateTime.now(),
      );
      if (!mounted || !_active || _cameraController != controller) return;
      if (!mappedResult.isReliable) {
        _rejectCapture(
          true,
          'Uncertain expression. Improve lighting and face the camera; no emotion saved.',
        );
        return;
      }
      setState(() {
        _faceSeenInLastCapture = crop.faceFound;
        _latestResult = mappedResult;
        _latestCropBytes = crop.bytes;
        _visualSignalService.addObservation(
          result: mappedResult,
          faceFound: crop.faceFound,
          posture: posture,
          capturedAt: mappedResult.capturedAt,
        );
        _visualSignal = _visualSignalService.currentSignal();
        _inferenceError = null;
      });
      EmotionStateService.instance.captureFacialEmotion(
        mappedResult,
        signal: _visualSignal,
      );
    } catch (e) {
      if (mounted) {
        _rejectCapture(false, 'Inference failed: $e');
      }
    } finally {
      if (temporaryPath != null) {
        try {
          await File(temporaryPath).delete();
        } catch (_) {
          /* Already removed. */
        }
      }
      _isBusy = false;
      if (mounted) setState(() {});
      if (_active &&
          _showOutlines &&
          _cameraController == controller &&
          !_disposing) {
        await _outlines.start(controller);
      }
    }
  }

  void _rejectCapture(bool faceFound, String reason) {
    _visualSignalService.addObservation(
      faceFound: faceFound,
      capturedAt: DateTime.now(),
    );
    EmotionStateService.instance.invalidateFacialEvidence();
    setState(() {
      _faceSeenInLastCapture = faceFound;
      _latestResult = null;
      _latestCropBytes = null;
      _visualSignal = null;
      _inferenceError = reason;
    });
  }

  String _formatTime(DateTime ts) {
    final h = ts.hour.toString().padLeft(2, '0');
    final m = ts.minute.toString().padLeft(2, '0');
    final s = ts.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Future<void> _explainCurrentCapture() async {
    final bytes = _latestCropBytes;
    if (bytes == null || _isBusy || !mounted) return;
    _isBusy = true;
    setState(() => _explaining = true);
    try {
      final explanation = await VisionEmotionRuntime.classifier
          .explainOcclusion(bytes);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Why ${explanation.label}?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.memory(explanation.png),
                const SizedBox(height: 12),
                Text(
                  'Red tiles mark regions where masking reduced the model score. '
                  'Largest drop: ${(explanation.maxDrop * 100).toStringAsFixed(1)} percentage points. '
                  'This coarse sensitivity map is not proof of someone\'s emotion. '
                  'No red means no positive drop was measured.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Explanation unavailable: $e')));
      }
    } finally {
      _isBusy = false;
      if (mounted) setState(() => _explaining = false);
    }
  }

  int _secondsUntilNextCapture() {
    if (!_cameraInitialized || !_emotionModelReady) {
      return _captureInterval.inSeconds;
    }
    final elapsed = DateTime.now().difference(_lastCaptureAt);
    final remaining = _captureInterval - elapsed;
    if (remaining <= Duration.zero) return 0;
    final whole = remaining.inSeconds;
    return remaining.inMilliseconds % 1000 == 0 ? whole : whole + 1;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: BackTopBar(
                      title: 'Face & posture',
                      onBack: () => Navigator.of(context).pop(_latestResult),
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.only(right: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: kSurface2,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: kBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.timer_outlined,
                          size: 14,
                          color: kText2,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${_secondsUntilNextCapture()}s',
                          style: textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: kText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Your check-in comes first',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: kText,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Expressions and posture are optional clues, not a reading of your feelings. You do not need to pose.',
                style: TextStyle(color: kText2),
              ),
              const SizedBox(height: 12),
              _LiveCameraPreview(
                controller: _cameraController,
                error: _cameraError,
                initialized: _cameraInitialized,
                hasFace: _faceSeenInLastCapture,
                onRetry: _initCamera,
                faces: _showOutlines ? _outlines.faces : const [],
                sourceSize: _outlines.sourceSize,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed:
                        _isBusy || !_emotionModelReady || !_cameraInitialized
                        ? null
                        : _captureAndClassify,
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Check expression'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isBusy
                        ? null
                        : () => setState(() {
                            _automatic = !_automatic;
                            _lastCaptureAt = DateTime.now();
                          }),
                    icon: Icon(_automatic ? Icons.pause : Icons.play_arrow),
                    label: Text(_automatic ? 'Pause auto' : 'Start auto'),
                  ),
                  IconButton(
                    onPressed: _isBusy || _opening ? null : _switchCamera,
                    tooltip: 'Switch camera',
                    icon: const Icon(Icons.flip_camera_android),
                  ),
                  DropdownButton<int>(
                    value: _captureInterval.inSeconds,
                    items: [
                      for (final seconds in [3, 5, 10, 15])
                        DropdownMenuItem(
                          value: seconds,
                          child: Text('${seconds}s'),
                        ),
                    ],
                    onChanged: _isBusy
                        ? null
                        : (seconds) => setState(() {
                            _captureInterval = Duration(seconds: seconds!);
                            _lastCaptureAt = DateTime.now();
                          }),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show face outlines'),
                value: _showOutlines,
                onChanged: _isBusy || _opening
                    ? null
                    : (value) async {
                        setState(() {
                          _isBusy = true;
                          _showOutlines = value;
                        });
                        try {
                          if (value && _cameraController != null) {
                            await _outlines.start(_cameraController!);
                          } else {
                            await _outlines.stop();
                          }
                        } finally {
                          _isBusy = false;
                          if (mounted) setState(() {});
                        }
                      },
              ),
              if (_outlines.warning != null && _showOutlines)
                Text(_outlines.warning!, style: const TextStyle(color: kText2)),
              const SizedBox(height: 10),
              if (_modelError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _modelError!,
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: Colors.redAccent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (_inferenceError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _inferenceError!,
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: Colors.orangeAccent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: kSurface3,
                    borderRadius: BorderRadius.circular(50),
                    border: Border.all(color: kAccent3.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _latestResult != null
                            ? Icons.check_circle_rounded
                            : _faceSeenInLastCapture
                            ? Icons.sync_problem_rounded
                            : Icons.pending_rounded,
                        size: 16,
                        color: _latestResult != null
                            ? kAccent3
                            : _faceSeenInLastCapture
                            ? Colors.orangeAccent
                            : kText3,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _modelError != null
                            ? 'Camera ready, model missing'
                            : _latestResult != null
                            ? 'Expression updated from latest capture'
                            : _faceSeenInLastCapture
                            ? 'Face detected; no reliable expression yet'
                            : 'Looking for face...',
                        style: textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          color: kText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              if (_latestResult != null)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: kSurface2,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kAccent3.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    'Last capture (${_formatTime(_latestResult!.capturedAt)}): '
                    '${_latestResult!.displayLabel} '
                    '(${(_latestResult!.confidence * 100).toStringAsFixed(1)}%)',
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      color: kText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (_latestResult != null) const SizedBox(height: 14),
              if (_visualSignal != null)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: kSurface2,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kAccent.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    'Trend (${_visualSignal!.sampleCount} captures): '
                    '${_visualSignal!.dominantEmotion} '
                    '${(_visualSignal!.dominantConfidence * 100).toStringAsFixed(1)}% · '
                    'stability ${(_visualSignal!.stability * 100).toStringAsFixed(0)}%',
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      color: kText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (_visualSignal != null) const SizedBox(height: 14),
              Text(
                'Expression estimates',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText2,
                ),
              ),
              const SizedBox(height: 10),
              _EmotionsGrid(result: _latestResult),
              if (_latestResult != null)
                TextButton.icon(
                  onPressed: _isBusy ? null : _explainCurrentCapture,
                  icon: const Icon(Icons.search),
                  label: Text(
                    _explaining
                        ? 'Explaining capture...'
                        : 'Explain this expression',
                  ),
                ),
              const Text(
                'These model scores are not certainty about your feelings. Looking neutral does not mean feeling calm. Your reported mood takes priority.',
              ),
              const SizedBox(height: 24),
              Text(
                'Body Language',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText2,
                ),
              ),
              const SizedBox(height: 10),
              _BodyLanguageCard(signal: _visualSignal),
              const SizedBox(height: 28),
              PrimaryButton(
                label: 'Return to my check-in',
                onPressed: () => Navigator.of(context).pop(_latestResult),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveCameraPreview extends StatelessWidget {
  const _LiveCameraPreview({
    required this.controller,
    required this.error,
    required this.initialized,
    required this.hasFace,
    required this.onRetry,
    required this.faces,
    required this.sourceSize,
  });

  final CameraController? controller;
  final String? error;
  final bool initialized;
  final bool hasFace;
  final VoidCallback onRetry;
  final List<Face> faces;
  final Size sourceSize;

  @override
  Widget build(BuildContext context) {
    const height = 280.0;

    if (error != null) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: kSurface2,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: kBorder),
        ),
        alignment: Alignment.center,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.videocam_off_rounded, size: 48, color: kText3),
              const SizedBox(height: 12),
              Text(
                'Camera unavailable',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: kText,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                error!,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(fontSize: 11, color: kText2),
              ),
              const SizedBox(height: 12),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    if (!initialized ||
        controller == null ||
        !controller!.value.isInitialized) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: kSurface2,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: kBorder),
        ),
        alignment: Alignment.center,
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(strokeWidth: 2, color: kAccent3),
            ),
            SizedBox(height: 12),
            Text(
              'Starting camera…',
              style: TextStyle(fontSize: 12, color: kText2),
            ),
          ],
        ),
      );
    }

    // Keep the full natural preview aspect ratio: no hidden cover-cropping.
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: CameraPreview(
        controller!,
        child: IgnorePointer(
          child: CustomPaint(
            painter: FaceFeaturePainter(
              faces,
              sourceSize,
              mirror:
                  controller!.description.lensDirection ==
                  CameraLensDirection.front,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmotionsGrid extends StatelessWidget {
  const _EmotionsGrid({required this.result});

  final FacialEmotionResult? result;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    final entries = result?.allScores.entries.toList();
    entries?.sort((a, b) => b.value.compareTo(a.value));
    final emotions = entries == null || entries.isEmpty
        ? const <(String, String, String)>[('🙂', 'No data yet', '-')]
        : entries.take(4).map((entry) {
            final label = entry.key;
            final emoji = switch (label) {
              'happy' => '😊',
              'sad' => '😔',
              'angry' => '😠',
              'fear' => '😨',
              'disgust' => '🤢',
              'surprise' => '😲',
              'neutral' => '😐',
              _ => '🙂',
            };
            final pretty = '${label[0].toUpperCase()}${label.substring(1)}';
            return (
              emoji,
              pretty,
              '${(entry.value * 100).toStringAsFixed(1)}%',
            );
          }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final single = emotions.length == 1;
        final cardWidth = single
            ? constraints.maxWidth
            : (constraints.maxWidth - 14) / 2;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: List.generate(emotions.length, (index) {
            final isTop = index == 0 && result != null;
            final (emoji, label, percent) = emotions[index];
            return Container(
              width: cardWidth,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: kSurface2,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isTop ? kAccent3 : kBorder,
                  width: isTop ? 1.7 : 1.3,
                ),
              ),
              child: Row(
                children: [
                  Text(emoji, style: const TextStyle(fontSize: 26)),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: textTheme.titleSmall?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: kText,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        percent,
                        style: textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          color: kText2,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
        );
      },
    );
  }
}

class _BodyLanguageCard extends StatelessWidget {
  const _BodyLanguageCard({required this.signal});

  final VisualSignal? signal;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    final posture = signal?.posture;
    final rows = <(String, String)>[
      (
        'Posture trend',
        posture == null ? 'Pose landmarks unavailable' : signal!.postureLabel,
      ),
      (
        'Face visibility',
        signal != null
            ? '${signal!.engagementLabel} (${(signal!.facePresenceRatio * 100).toStringAsFixed(0)}% face presence)'
            : 'Awaiting enough captures',
      ),
      (
        'Expression variability',
        signal != null
            ? '${signal!.agitationLabel} (volatility ${(signal!.volatility * 100).toStringAsFixed(0)}%)'
            : 'Awaiting enough captures',
      ),
      (
        'Torso lean',
        posture == null
            ? 'Pose landmarks unavailable'
            : '${posture.torsoLeanDeg.toStringAsFixed(1)}° from vertical',
      ),
      (
        'Shoulder balance',
        posture == null
            ? 'Pose landmarks unavailable'
            : '${posture.shoulderTiltDeg.toStringAsFixed(1)}° tilt',
      ),
      (
        'Head lateral offset',
        posture == null
            ? 'Pose landmarks unavailable'
            : '${(posture.headForwardRatio * 100).toStringAsFixed(0)}% of shoulder width',
      ),
      (
        'Expression shifts',
        signal == null
            ? 'Awaiting enough captures'
            : signal!.volatility >= 0.6
            ? 'Frequent rapid shifts detected'
            : signal!.volatility >= 0.35
            ? 'Moderate short-term shifts'
            : 'Mostly stable expressions',
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        children: rows
            .map(
              (row) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 100,
                      child: Text(
                        row.$1,
                        style: textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: kText2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        row.$2,
                        style: textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          color: kText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}
