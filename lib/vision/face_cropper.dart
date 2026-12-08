import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'square_crop_geometry.dart';
import 'face_quality.dart';

/// The result of running face detection on a picked image.
class FaceCropResult {
  const FaceCropResult({
    required this.bytes,
    required this.faceFound,
    required this.cropSizePx,
    this.faceCount = 1,
    this.quality,
  });

  /// JPEG-encoded bytes of the cropped square that should be fed to the model.
  final Uint8List bytes;

  /// Whether a face was actually detected. When false, [bytes] is a centered
  /// square fallback so the pipeline still produces a result, but the UI
  /// should warn the user that the prediction may be unreliable.
  final bool faceFound;
  final int faceCount;
  final FaceQuality? quality;

  /// Side length (in pixels) of the returned square crop.
  final int cropSizePx;
}

/// Detects the largest face in a picked image and returns a tight square crop.
class FaceCropper {
  FaceDetector? _detector;

  FaceDetector _createDetector() => FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.accurate,
      enableLandmarks: true,
      enableClassification: false,
      enableTracking: false,
      minFaceSize: 0.1,
    ),
  );

  static const double _bboxScale = 1.4;

  bool _disposed = false;

  Future<FaceCropResult> cropLargestFace(String path) async {
    if (_disposed) {
      throw StateError('FaceCropper has been disposed.');
    }

    final List<Face> faces = await (_detector ??= _createDetector())
        .processImage(InputImage.fromFilePath(path));
    return cropFromDetectedFaces(path, faces);
  }

  /// Reuses boxes and pose estimates from a detector pass on this same image.
  Future<FaceCropResult> cropFromDetectedFaces(String path, List<Face> faces) {
    if (_disposed) throw StateError('FaceCropper has been disposed.');
    return _cropInWorker(path, faces);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _detector?.close();
  }

  static Future<FaceCropResult> _cropInWorker(String path, List<Face> faces) =>
      Isolate.run(() => _crop(path, faces));

  static Future<FaceCropResult> _crop(String path, List<Face> faces) async {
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
        faceCount: 0,
        cropSizePx: fallback.width,
      );
    }

    Face largest = faces.first;
    double largestArea = largest.boundingBox.width * largest.boundingBox.height;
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
      faceCount: faces.length,
      cropSizePx: cropped.width,
      quality: measureFaceQuality(
        img.copyCrop(
          decoded,
          x: largest.boundingBox.left.round().clamp(0, decoded.width - 1),
          y: largest.boundingBox.top.round().clamp(0, decoded.height - 1),
          width: largest.boundingBox.width.round().clamp(
            1,
            decoded.width -
                largest.boundingBox.left.round().clamp(0, decoded.width - 1),
          ),
          height: largest.boundingBox.height.round().clamp(
            1,
            decoded.height -
                largest.boundingBox.top.round().clamp(0, decoded.height - 1),
          ),
        ),
        faceWidth: largest.boundingBox.width,
        faceHeight: largest.boundingBox.height,
        yaw: largest.headEulerAngleY,
        pitch: largest.headEulerAngleX,
      ),
    );
  }

  static img.Image _centerCropSquare(img.Image src) {
    final int side = src.width < src.height ? src.width : src.height;
    final int dx = (src.width - side) ~/ 2;
    final int dy = (src.height - side) ~/ 2;
    return img.copyCrop(src, x: dx, y: dy, width: side, height: side);
  }

  static img.Image _cropAroundFace(img.Image src, Face face) {
    final double cx = face.boundingBox.left + face.boundingBox.width / 2;
    final double cy = face.boundingBox.top + face.boundingBox.height / 2;
    final double longer = face.boundingBox.width > face.boundingBox.height
        ? face.boundingBox.width
        : face.boundingBox.height;
    final double sideD = longer * _bboxScale;

    final region = squareCropRegion(
      width: src.width,
      height: src.height,
      centerX: cx,
      centerY: cy,
      requestedSide: sideD,
    );
    return img.copyCrop(
      src,
      x: region.x,
      y: region.y,
      width: region.side,
      height: region.side,
    );
  }
}
