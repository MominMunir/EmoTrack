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
import '../theme/colors.dart';
import '../vision/face_cropper.dart';
import '../widgets/back_top_bar.dart';
import '../widgets/primary_button.dart';

class FaceScanScreen extends StatefulWidget {
  const FaceScanScreen({super.key});

  @override
  State<FaceScanScreen> createState() => _FaceScanScreenState();
}

class _FaceScanScreenState extends State<FaceScanScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _cornerController;
  Timer? _countdownTicker;
  final FaceCropper _cropper = FaceCropper();
  final BodyPostureService _bodyPostureService = BodyPostureService();
  final VisualSignalService _visualSignalService = VisualSignalService();
  CameraController? _cameraController;
  String? _cameraError;
  String? _modelError;
  bool _cameraInitialized = false;
  bool _emotionModelReady = false;
  bool _isBusy = false;
  bool _faceSeenInLastCapture = false;
  DateTime _lastCaptureAt = DateTime.fromMillisecondsSinceEpoch(0);
  static const Duration _captureInterval = Duration(seconds: 3);
  FacialEmotionResult? _latestResult;
  VisualSignal? _visualSignal;
  String? _inferenceError;

  @override
  void initState() {
    super.initState();
    _cornerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _countdownTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final now = DateTime.now();
      if (_cameraInitialized &&
          _emotionModelReady &&
          !_isBusy &&
          now.difference(_lastCaptureAt) >= _captureInterval) {
        unawaited(_captureAndClassify());
      }
      setState(() {});
    });
    _initCamera();
  }

  Future<void> _initCamera() async {
    setState(() {
      _cameraError = null;
      _modelError = null;
      _inferenceError = null;
    });
    try {
      final cameras = await availableCameras();
      final front = cameras.where((c) => c.lensDirection == CameraLensDirection.front).firstOrNull;
      final camera = front ?? cameras.first;
      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        imageFormatGroup: defaultTargetPlatform == TargetPlatform.iOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.nv21,
      );
      await controller.initialize();
      if (!mounted) return;
      setState(() {
        _cameraController = controller;
        _cameraInitialized = true;
      });
      try {
        // Must already be initialized in main(); this keeps screen init instant.
        VisionEmotionRuntime.classifier;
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
      if (!mounted) return;
      setState(() {
        _cameraError = e.toString();
        _cameraInitialized = false;
      });
    }
  }

  @override
  void dispose() {
    _countdownTicker?.cancel();
    _cameraController?.dispose();
    _bodyPostureService.dispose();
    _cropper.dispose();
    _cornerController.dispose();
    super.dispose();
  }

  Future<void> _captureAndClassify() async {
    if (_isBusy || !mounted) return;
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    if (!_emotionModelReady) return;
    _isBusy = true;
    _lastCaptureAt = DateTime.now();
    try {
      final shot = await controller.takePicture();
      final posture = await _bodyPostureService.analyzeFromImagePath(shot.path);
      final crop = await _cropper.cropLargestFace(shot.path);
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

      if (!mounted) return;
      setState(() {
        _faceSeenInLastCapture = crop.faceFound;
        _latestResult = mappedResult;
        _visualSignalService.addObservation(
          result: mappedResult,
          faceFound: crop.faceFound,
          posture: posture,
          capturedAt: mappedResult.capturedAt,
        );
        _visualSignal = _visualSignalService.currentSignal();
        _inferenceError = crop.faceFound
            ? null
            : 'No face found; using centered fallback crop. Result may be unreliable.';
      });
      unawaited(File(shot.path).delete());
    } catch (e) {
      if (mounted) {
        setState(() {
          _inferenceError = 'Inference failed: $e';
        });
      }
    } finally {
      _isBusy = false;
    }
  }

  String _formatTime(DateTime ts) {
    final h = ts.hour.toString().padLeft(2, '0');
    final m = ts.minute.toString().padLeft(2, '0');
    final s = ts.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  int _secondsUntilNextCapture() {
    if (!_cameraInitialized || !_emotionModelReady) return _captureInterval.inSeconds;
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
                      title: 'Face & Body Scan',
                      onBack: () => Navigator.of(context).pop(_latestResult),
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.only(right: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: kSurface2,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: kBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.timer_outlined, size: 14, color: kText2),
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
                _LiveCameraPreview(
                  controller: _cameraController,
                  cornerController: _cornerController,
                  error: _cameraError,
                  initialized: _cameraInitialized,
                  hasFace: _faceSeenInLastCapture,
                  onRetry: _initCamera,
                ),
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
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
                                ? 'Emotion updated from latest capture'
                            : _faceSeenInLastCapture
                                ? 'Face detected, waiting for emotion output'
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
                    'stability ${( _visualSignal!.stability * 100).toStringAsFixed(0)}%',
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      color: kText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (_visualSignal != null) const SizedBox(height: 14),
              Text(
                'Emotions',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText2,
                ),
              ),
              const SizedBox(height: 10),
              _EmotionsGrid(result: _latestResult),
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
                label: 'Save to Timeline',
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
    required this.cornerController,
    required this.error,
    required this.initialized,
    required this.hasFace,
    required this.onRetry,
  });

  final CameraController? controller;
  final AnimationController cornerController;
  final String? error;
  final bool initialized;
  final bool hasFace;
  final VoidCallback onRetry;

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
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: kText2,
                    ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: onRetry,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (!initialized || controller == null || !controller!.value.isInitialized) {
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
            Text('Starting camera…', style: TextStyle(fontSize: 12, color: kText2)),
          ],
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: controller!.value.previewSize?.height ?? 1,
                height: controller!.value.previewSize?.width ?? 1,
                child: CameraPreview(controller!),
              ),
            ),
            Center(
              child: AnimatedBuilder(
                animation: cornerController,
                builder: (context, child) {
                  final t = cornerController.value;
                  final borderOpacity = 0.4 + 0.6 * t;
                  return SizedBox(
                    width: 110,
                    height: 120,
                    child: CustomPaint(
                      painter: _DetectionBoxPainter(
                        color: (hasFace ? kAccent3 : kText3).withValues(alpha: borderOpacity),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetectionBoxPainter extends CustomPainter {
  _DetectionBoxPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    final cornerLength = 14.0;

    // Top-left
    canvas.drawLine(
      rect.topLeft,
      rect.topLeft + Offset(cornerLength, 0),
      paint,
    );
    canvas.drawLine(
      rect.topLeft,
      rect.topLeft + Offset(0, cornerLength),
      paint,
    );

    // Top-right
    canvas.drawLine(
      rect.topRight,
      rect.topRight + Offset(-cornerLength, 0),
      paint,
    );
    canvas.drawLine(
      rect.topRight,
      rect.topRight + Offset(0, cornerLength),
      paint,
    );

    // Bottom-left
    canvas.drawLine(
      rect.bottomLeft,
      rect.bottomLeft + Offset(cornerLength, 0),
      paint,
    );
    canvas.drawLine(
      rect.bottomLeft,
      rect.bottomLeft + Offset(0, -cornerLength),
      paint,
    );

    // Bottom-right
    canvas.drawLine(
      rect.bottomRight,
      rect.bottomRight + Offset(-cornerLength, 0),
      paint,
    );
    canvas.drawLine(
      rect.bottomRight,
      rect.bottomRight + Offset(0, -cornerLength),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _DetectionBoxPainter oldDelegate) {
    return oldDelegate.color != color;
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
        ? const <(String, String, String)>[
            ('🙂', 'No data yet', '—'),
          ]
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
            return (emoji, pretty, '${(entry.value * 100).toStringAsFixed(1)}%');
          }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final single = emotions.length == 1;
        final cardWidth = single ? constraints.maxWidth : (constraints.maxWidth - 14) / 2;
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
                  Text(
                    emoji,
                    style: const TextStyle(fontSize: 26),
                  ),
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
        signal?.postureLabel ?? 'Awaiting enough captures',
      ),
      (
        'Engagement',
        signal != null
            ? '${signal!.engagementLabel} (${(signal!.facePresenceRatio * 100).toStringAsFixed(0)}% face presence)'
            : 'Awaiting enough captures',
      ),
      (
        'Agitation',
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
        'Head forward',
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

