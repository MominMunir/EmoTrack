import 'dart:convert';
import 'package:flutter/services.dart';
import 'checkin_context.dart';
import 'video_checkin_service.dart';

/// User-selected document destination; no clipboard limits or raw media export.
class EvaluationExportService {
  EvaluationExportService({bool Function()? supported})
    : _supported = supported ?? (() => VideoMediaAdapter.supported);
  final bool Function() _supported;
  static const channel = MethodChannel('emotrack/evaluation_export');
  Future<bool> save(
    VideoCheckinResult result, {
    String? reportedMood,
    Iterable<CheckinContext> selectedContext = const [],
  }) async {
    if (!_supported()) {
      throw UnsupportedError(
        'Evaluation file export currently supports Android.',
      );
    }
    final saved = await channel.invokeMethod<bool>('saveJson', {
      'filename':
          'emotrack_${result.capturedAt.toUtc().microsecondsSinceEpoch}.json',
      'content': const JsonEncoder.withIndent('  ').convert(
        result.toJson(
          reportedMood: reportedMood,
          selectedContext: selectedContext,
        ),
      ),
    });
    return saved == true;
  }
}
