import 'dart:math' as math;

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../models/visual_signal.dart';

class BodyPostureService {
  BodyPostureService()
      : _detector = PoseDetector(
          options: PoseDetectorOptions(
            model: PoseDetectionModel.accurate,
            mode: PoseDetectionMode.single,
          ),
        );

  final PoseDetector _detector;

  Future<BodyPostureAnalysis?> analyzeFromImagePath(String path) async {
    final input = InputImage.fromFilePath(path);
    final poses = await _detector.processImage(input);
    if (poses.isEmpty) return null;
    final pose = poses.first;

    final leftShoulder = pose.landmarks[PoseLandmarkType.leftShoulder];
    final rightShoulder = pose.landmarks[PoseLandmarkType.rightShoulder];
    final leftHip = pose.landmarks[PoseLandmarkType.leftHip];
    final rightHip = pose.landmarks[PoseLandmarkType.rightHip];
    final nose = pose.landmarks[PoseLandmarkType.nose];

    if (leftShoulder == null ||
        rightShoulder == null ||
        leftHip == null ||
        rightHip == null ||
        nose == null) {
      return null;
    }

    final shoulderDx = rightShoulder.x - leftShoulder.x;
    final shoulderDy = rightShoulder.y - leftShoulder.y;
    final shoulderTiltDeg = _deg(math.atan2(shoulderDy, shoulderDx)).abs();

    final shoulderMidX = (leftShoulder.x + rightShoulder.x) / 2.0;
    final shoulderMidY = (leftShoulder.y + rightShoulder.y) / 2.0;
    final hipMidX = (leftHip.x + rightHip.x) / 2.0;
    final hipMidY = (leftHip.y + rightHip.y) / 2.0;

    final torsoDx = shoulderMidX - hipMidX;
    final torsoDy = shoulderMidY - hipMidY;
    final torsoLeanFromVerticalDeg = _deg(math.atan2(torsoDx, torsoDy)).abs();

    final shoulderWidth = (shoulderDx.abs()).clamp(1e-3, double.infinity);
    final headForwardRatio = ((nose.x - shoulderMidX).abs() / shoulderWidth).clamp(0.0, 2.0);

    final confidence = ((leftShoulder.likelihood + rightShoulder.likelihood + leftHip.likelihood + rightHip.likelihood + nose.likelihood) / 5.0)
        .clamp(0.0, 1.0);

    return BodyPostureAnalysis(
      shoulderTiltDeg: shoulderTiltDeg,
      torsoLeanDeg: torsoLeanFromVerticalDeg,
      headForwardRatio: headForwardRatio,
      confidence: confidence,
    );
  }

  double _deg(double rad) => rad * 180 / math.pi;

  Future<void> dispose() => _detector.close();
}
