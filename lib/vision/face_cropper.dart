import 'dart:io';
import 'dart:typed_data';

import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;

/// The result of running face detection on a picked image.
class FaceCropResult {
  const FaceCropResult({
    required this.bytes,
    required this.faceFound,
    required this.cropSizePx,
  });

  /// JPEG-encoded bytes of the cropped square that should be fed to the model.
  final Uint8List bytes;

  /// Whether a face was actually detected. When false, [bytes] is a centered
  /// square fallback so the pipeline still produces a result, but the UI
  /// should warn the user that the prediction may be unreliable.
  final bool faceFound;

  /// Side length (in pixels) of the returned square crop.
  final int cropSizePx;
}

/// Detects the largest face in a picked image and returns a tight square crop.
class FaceCropper {
  FaceCropper()
      : _detector = FaceDetector(
          options: FaceDetectorOptions(
            performanceMode: FaceDetectorMode.accurate,
            enableLandmarks: false,
            enableClassification: false,
            enableTracking: false,
            minFaceSize: 0.1,
          ),
        );

  static const double _bboxScale = 1.4;

  final FaceDetector _detector;
  bool _disposed = false;

  Future<FaceCropResult> cropLargestFace(String path) async {
    if (_disposed) {
      throw StateError('FaceCropper has been disposed.');
    }

    final List<Face> faces =
        await _detector.processImage(InputImage.fromFilePath(path));

    final Uint8List originalBytes = await File(path).readAsBytes();
    img.Image? decoded = img.decodeImage(originalBytes);
    if (decoded == null) {
      throw StateError('Could not decode image at $path');
    }

    decoded = img.bakeOrientation(decoded);

    if (faces.isEmpty) {
      final img.Image fallback = _centerCropSquare(decoded);
      return FaceCropResult(
        bytes: Uint8List.fromList(img.encodeJpg(fallback, quality: 92)),
        faceFound: false,
        cropSizePx: fallback.width,
      );
    }

    Face largest = faces.first;
    double largestArea =
        largest.boundingBox.width * largest.boundingBox.height;
    for (final Face face in faces.skip(1)) {
      final double area = face.boundingBox.width * face.boundingBox.height;
      if (area > largestArea) {
        largest = face;
        largestArea = area;
      }
    }

    final img.Image cropped = _cropAroundFace(decoded, largest);
    return FaceCropResult(
      bytes: Uint8List.fromList(img.encodeJpg(cropped, quality: 92)),
      faceFound: true,
      cropSizePx: cropped.width,
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _detector.close();
  }

  img.Image _centerCropSquare(img.Image src) {
    final int side = src.width < src.height ? src.width : src.height;
    final int dx = (src.width - side) ~/ 2;
    final int dy = (src.height - side) ~/ 2;
    return img.copyCrop(src, x: dx, y: dy, width: side, height: side);
  }

  img.Image _cropAroundFace(img.Image src, Face face) {
    final double cx = face.boundingBox.left + face.boundingBox.width / 2;
    final double cy = face.boundingBox.top + face.boundingBox.height / 2;
    final double longer = face.boundingBox.width > face.boundingBox.height
        ? face.boundingBox.width
        : face.boundingBox.height;
    final double sideD = longer * _bboxScale;

    int x = (cx - sideD / 2).round();
    int y = (cy - sideD / 2).round();
    int side = sideD.round();

    if (x < 0) {
      side -= -x;
      x = 0;
    }
    if (y < 0) {
      side -= -y;
      y = 0;
    }
    if (x + side > src.width) side = src.width - x;
    if (y + side > src.height) side = src.height - y;
    if (side < 1) side = 1;

    return img.copyCrop(src, x: x, y: y, width: side, height: side);
  }
}
