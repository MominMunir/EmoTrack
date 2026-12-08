import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../models/visual_signal.dart';
import 'posture_geometry.dart';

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

    PosturePoint point(PoseLandmark p) => PosturePoint(p.x, p.y, p.likelihood);
    return measurePosture(
      leftShoulder: point(leftShoulder),
      rightShoulder: point(rightShoulder),
      leftHip: point(leftHip),
      rightHip: point(rightHip),
      nose: point(nose),
    );
  }

  Future<void> dispose() => _detector.close();
}
