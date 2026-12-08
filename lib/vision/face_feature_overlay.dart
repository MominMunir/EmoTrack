import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

Offset mapFacePoint(
  Offset point,
  Size source,
  Size target, {
  bool mirror = false,
}) {
  final x = point.dx / source.width;
  return Offset(
    (mirror ? 1 - x : x) * target.width,
    point.dy / source.height * target.height,
  );
}

class FaceFeaturePainter extends CustomPainter {
  FaceFeaturePainter(this.faces, this.sourceSize, {required this.mirror});
  final List<Face> faces;
  final Size sourceSize;
  final bool mirror;
  @override
  void paint(Canvas canvas, Size size) {
    if (sourceSize.isEmpty) return;
    for (final face in faces) {
      for (final type in FaceContourType.values) {
        final points = face.contours[type]?.points;
        if (points == null || points.length < 2) continue;
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = switch (type) {
            FaceContourType.face => Colors.greenAccent,
            FaceContourType.leftEye ||
            FaceContourType.rightEye => Colors.cyanAccent,
            FaceContourType.noseBridge ||
            FaceContourType.noseBottom => Colors.yellowAccent,
            _ => Colors.pinkAccent,
          };
        final path = Path();
        for (var i = 0; i < points.length; i++) {
          final p = mapFacePoint(
            Offset(points[i].x.toDouble(), points[i].y.toDouble()),
            sourceSize,
            size,
            mirror: mirror,
          );
          if (i == 0) {
            path.moveTo(p.dx, p.dy);
          } else {
            path.lineTo(p.dx, p.dy);
          }
        }
        if (type == FaceContourType.face ||
            type == FaceContourType.leftEye ||
            type == FaceContourType.rightEye) {
          path.close();
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(FaceFeaturePainter oldDelegate) => true;
}
