import 'package:flutter/services.dart';
import 'video_checkin_service.dart';

/// Imports a user-selected video into owned cache; never deletes the original.
class VideoUploadService {
  VideoUploadService({bool Function()? supported})
    : _supported = supported ?? (() => VideoMediaAdapter.supported);
  final bool Function() _supported;
  static const channel = MethodChannel('emotrack/video_upload');
  Future<UploadedVideo?> pick() async {
    if (!_supported()) {
      throw UnsupportedError('Video upload currently supports Android.');
    }
    final raw = await channel.invokeMapMethod<Object?, Object?>('pick');
    if (raw == null) return null;
    final duration = (raw['durationMs'] as num).toInt();
    if (duration < 1000 || duration > 35000) {
      throw StateError('Choose a video between 1 and 35 seconds.');
    }
    return UploadedVideo(path: raw['path'] as String, durationMs: duration);
  }
}

class UploadedVideo {
  const UploadedVideo({required this.path, required this.durationMs});
  final String path;
  final int durationMs;
}
