import 'dart:math' as math;
import '../models/visual_signal.dart';

/// Image-coordinate measurements. They do not infer emotion or forward depth.
class PosturePoint {
  const PosturePoint(this.x, this.y, this.likelihood);
  final double x, y, likelihood;
}

BodyPostureAnalysis? measurePosture({
  required PosturePoint leftShoulder,
  required PosturePoint rightShoulder,
  required PosturePoint leftHip,
  required PosturePoint rightHip,
  required PosturePoint nose,
}) {
  final points = [leftShoulder, rightShoulder, leftHip, rightHip, nose];
  if (points.any(
    (p) =>
        !p.x.isFinite ||
        !p.y.isFinite ||
        !p.likelihood.isFinite ||
        p.likelihood < .5 ||
        p.likelihood > 1,
  )) {
    return null;
  }
  final dx = rightShoulder.x - leftShoulder.x;
  final dy = rightShoulder.y - leftShoulder.y;
  final width = math.sqrt(dx * dx + dy * dy);
  final sx = (leftShoulder.x + rightShoulder.x) / 2;
  final sy = (leftShoulder.y + rightShoulder.y) / 2;
  final tx = sx - (leftHip.x + rightHip.x) / 2;
  final ty = sy - (leftHip.y + rightHip.y) / 2;
  if (width < 1 || math.sqrt(tx * tx + ty * ty) < 1) return null;
  return BodyPostureAnalysis(
    shoulderTiltDeg: math.atan2(dy.abs(), dx.abs()) * 180 / math.pi,
    torsoLeanDeg: math.atan2(tx.abs(), ty.abs()) * 180 / math.pi,
    headForwardRatio: ((nose.x - sx).abs() / width).clamp(0.0, 2.0),
    confidence: points.fold(0.0, (v, p) => v + p.likelihood) / points.length,
  );
}
