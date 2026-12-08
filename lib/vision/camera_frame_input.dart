import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

/// Converts planar YUV to tightly packed NV21; honours row and pixel strides.
Uint8List packNv21(
  int width,
  int height,
  List<Uint8List> planes,
  List<int> rowStrides,
  List<int> pixelStrides,
) {
  if (width.isOdd || height.isOdd || planes.length != 3) {
    throw ArgumentError('Expected even-sized three-plane YUV420');
  }
  final bytes = Uint8List(width * height * 3 ~/ 2);
  var index = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      bytes[index++] = planes[0][y * rowStrides[0] + x * pixelStrides[0]];
    }
  }
  for (var y = 0; y < height ~/ 2; y++) {
    for (var x = 0; x < width ~/ 2; x++) {
      bytes[index++] = planes[2][y * rowStrides[2] + x * pixelStrides[2]];
      bytes[index++] = planes[1][y * rowStrides[1] + x * pixelStrides[1]];
    }
  }
  return bytes;
}

int frameRotation(int sensor, DeviceOrientation orientation, bool front) {
  final device = switch (orientation) {
    DeviceOrientation.portraitUp => 0,
    DeviceOrientation.landscapeLeft => 90,
    DeviceOrientation.portraitDown => 180,
    DeviceOrientation.landscapeRight => 270,
  };
  return (sensor + (front ? device : -device) + 360) % 360;
}

({InputImage image, Size orientedSize})? cameraFrameInput(
  CameraImage frame,
  CameraController controller,
) {
  final front =
      controller.description.lensDirection == CameraLensDirection.front;
  final degrees = Platform.isIOS
      ? controller.description.sensorOrientation
      : frameRotation(
          controller.description.sensorOrientation,
          controller.value.deviceOrientation,
          front,
        );
  final rotation = InputImageRotationValue.fromRawValue(degrees);
  if (rotation == null) return null;
  Uint8List bytes;
  InputImageFormat format;
  int stride;
  if (Platform.isIOS && frame.format.group == ImageFormatGroup.bgra8888) {
    bytes = frame.planes.first.bytes;
    format = InputImageFormat.bgra8888;
    stride = frame.planes.first.bytesPerRow;
  } else if (Platform.isAndroid && frame.planes.length == 3) {
    bytes = packNv21(
      frame.width,
      frame.height,
      frame.planes.map((p) => p.bytes).toList(),
      frame.planes.map((p) => p.bytesPerRow).toList(),
      frame.planes.map((p) => p.bytesPerPixel ?? 1).toList(),
    );
    format = InputImageFormat.nv21;
    stride = frame.width;
  } else if (Platform.isAndroid &&
      (frame.format.group == ImageFormatGroup.nv21 ||
          controller.imageFormatGroup == ImageFormatGroup.nv21) &&
      frame.planes.length == 1) {
    bytes = frame.planes.first.bytes;
    format = InputImageFormat.nv21;
    stride = frame.planes.first.bytesPerRow;
  } else {
    return null;
  }
  return (
    image: InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(frame.width.toDouble(), frame.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: stride,
      ),
    ),
    orientedSize: degrees == 90 || degrees == 270
        ? Size(frame.height.toDouble(), frame.width.toDouble())
        : Size(frame.width.toDouble(), frame.height.toDouble()),
  );
}
