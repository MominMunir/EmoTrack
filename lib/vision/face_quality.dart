import 'package:image/image.dart' as img;

/// Conservative, provisional capture checks, not validated medical measures.
class FaceQuality {
  const FaceQuality({
    required this.meanBrightness,
    required this.edgeEnergy,
    required this.faceWidth,
    required this.faceHeight,
    this.yaw,
    this.pitch,
  });
  final double meanBrightness, edgeEnergy, faceWidth, faceHeight;
  final double? yaw, pitch;
  List<String> get blockers => [
    if (faceWidth < 100 || faceHeight < 100) 'Move closer to the camera.',
    if (meanBrightness < 25) 'The face is too dark. Add light in front of you.',
    if (meanBrightness > 245) 'The face is too bright. Reduce direct light.',
    if ((yaw?.abs() ?? 0) > 40 || (pitch?.abs() ?? 0) > 35)
      'Face the camera more directly.',
  ];
  List<String> get warnings => [
    if (meanBrightness >= 25 && meanBrightness < 55) 'Try brighter lighting.',
    if (edgeEnergy < 6) 'The image may be blurred. Hold still and check focus.',
    if (faceWidth < 200 || faceHeight < 200)
      'Move closer for clearer eye and lip outlines.',
  ];
  Map<String, dynamic> toJson() => {
    'mean_brightness': meanBrightness,
    'edge_energy': edgeEnergy,
    'face_width_px': faceWidth,
    'face_height_px': faceHeight,
    'yaw_deg': yaw,
    'pitch_deg': pitch,
    'blockers': blockers,
    'warnings': warnings,
    'threshold_version': 'provisional_v1',
    'partial_visibility_check': 'not_reliably_available',
  };
}

FaceQuality measureFaceQuality(
  img.Image face, {
  required double faceWidth,
  required double faceHeight,
  double? yaw,
  double? pitch,
}) {
  final sample = img.copyResize(face, width: 64, height: 64);
  double luma(int x, int y) {
    final p = sample.getPixel(x, y);
    return .299 * p.r + .587 * p.g + .114 * p.b;
  }

  var total = 0.0, edges = 0.0;
  for (var y = 0; y < 64; y++) {
    for (var x = 0; x < 64; x++) {
      final value = luma(x, y);
      total += value;
      if (x > 0) edges += (value - luma(x - 1, y)).abs();
      if (y > 0) edges += (value - luma(x, y - 1)).abs();
    }
  }
  return FaceQuality(
    meanBrightness: total / 4096,
    edgeEnergy: edges / (2 * 64 * 63),
    faceWidth: faceWidth,
    faceHeight: faceHeight,
    yaw: yaw,
    pitch: pitch,
  );
}
