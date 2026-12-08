import 'dart:math' as math;

/// Shift the complete square inside the image rather than truncating its side
/// at each boundary, which previously removed part of edge-positioned faces.
({int x, int y, int side}) squareCropRegion({
  required int width,
  required int height,
  required double centerX,
  required double centerY,
  required double requestedSide,
}) {
  if (width < 1 ||
      height < 1 ||
      !centerX.isFinite ||
      !centerY.isFinite ||
      !requestedSide.isFinite ||
      requestedSide <= 0) {
    throw ArgumentError('Invalid image or face bounds');
  }
  final side = requestedSide.round().clamp(1, math.min(width, height)).toInt();
  return (
    x: (centerX - side / 2).round().clamp(0, width - side).toInt(),
    y: (centerY - side / 2).round().clamp(0, height - side).toInt(),
    side: side,
  );
}
