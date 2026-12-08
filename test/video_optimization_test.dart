import 'dart:convert';

import 'package:EmoTrack/models/multimodal_models.dart';
import 'package:EmoTrack/services/multimodal_fusion_service.dart';
import 'package:EmoTrack/services/video_checkin_service.dart';
import 'package:EmoTrack/widgets/fusion_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'video_checkin_test.dart' show FakeMedia;

class TimedMedia extends FakeMedia {
  TimedMedia() : super(noAudio: true);
  @override
  Future<PreparedCheckinVideo> prepare(String path) async =>
      const PreparedCheckinVideo(
        directory: '/cache/session',
        durationMs: 20000,
        frames: [],
        mediaDiagnostics: {
          'frameMethod': 'sequential_codec_v1',
          'compatibilityFallback': false,
          'requestedSamples': 200,
          'returnedSamples': 198,
          'missingSamples': 2,
          'timingsMs': {'audioExtraction': 20, 'frameExtraction': 100},
        },
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final at = DateTime(2026, 10, 9);
  ModalityEvidence evidence(String channel, Map<String, double> scores) =>
      ModalityEvidence(
        modality: channel,
        scores: scores,
        confidence: scores.values.reduce((a, b) => a > b ? a : b),
        capturedAt: at,
      );
  final service = MultimodalFusionService();
  FusionResult mixed() => service.fuse(
    [
      evidence('text', {'sadness': .9, 'happiness': .1}),
      evidence('voice', {'sad': .75, 'happy': .05, 'neutral': .2}),
      evidence('face', {'sad': .1, 'happy': .1, 'neutral': .8}),
    ],
    now: at,
    textFromVoice: true,
  )!;

  test('mixed summary preserves neutral face and does not invent fusion', () {
    final result = mixed();
    expect(
      result.signalSummary,
      'Your words and voice suggest sadness. Your facial expression appears neutral.',
    );
    expect(result.emotion, 'unknown');
    expect(result.decisionStatus, 'limited_label_support');
    expect(result.weights.keys, containsAll(['text', 'voice', 'face']));
    expect(result.contributions, isEmpty);
    expect(result.toJson()['signalSummary'], result.signalSummary);
    expect(result.toJson()['configuration']['calibrated'], false);
  });

  test('summary changes with outputs and never maps anxiety to fear', () {
    final result = service.fuse([
      evidence('text', {'anxiety': .8, 'fear': .2}),
      evidence('voice', {'neutral': .8, 'fear': .2}),
    ], now: at)!;
    expect(
      result.signalSummary,
      'Your words suggest anxiety. Your voice suggests neutral.',
    );
    final agree = service.fuse([
      evidence('text', {'happiness': 1}),
      evidence('voice', {'happy': 1}),
      evidence('face', {'happy': 1}),
    ], now: at)!;
    expect(
      agree.signalSummary,
      'Your words, voice and facial expression suggest happiness.',
    );
    expect(agree.emotion, 'happiness');
    final single = service.fuse([
      evidence('face', {'neutral': 1}),
    ], now: at)!;
    expect(single.signalSummary, 'Your facial expression appears neutral.');
    expect(single.decisionStatus, 'single_modality');
  });

  testWidgets(
    'daily view explains category mismatch without technical clutter',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FusionSummary(result: mixed(), showDebug: false),
          ),
        ),
      );
      expect(find.text(mixed().signalSummary!), findsOneWidget);
      expect(
        find.textContaining('different emotion categories'),
        findsOneWidget,
      );
      expect(find.text('Overall signal weights'), findsNothing);
      expect(find.textContaining('Combined estimate: sadness'), findsNothing);
    },
  );

  Map<Object?, Object?> manifest() => {
    'directory': '/cache/session',
    'durationMs': 20000,
    'frames': [
      {'path': '/cache/session/frame_0.jpg', 'timeMs': 0, 'sourceTimeMs': 33},
      {
        'path': '/cache/session/frame_200.jpg',
        'timeMs': 200,
        'sourceTimeMs': 233,
      },
    ],
    'mediaDiagnostics': {
      'frameMethod': 'sequential_codec_v1',
      'compatibilityFallback': false,
      'requestedSamples': 200,
      'returnedSamples': 2,
      'missingSamples': 198,
      'timingsMs': {'audioExtraction': 25, 'frameExtraction': 100},
      'privatePath': '/private/video.mp4',
    },
  };

  test('manifest keeps actual timestamps and gaps without copying frames', () {
    final prepared = PreparedCheckinVideo.fromMap(manifest());
    expect(prepared.frames.map((f) => f.timeMs), [0, 200]);
    expect(prepared.frames.map((f) => f.sourceTimeMs), [33, 233]);
    expect(prepared.mediaDiagnostics.containsKey('privatePath'), false);
    final legacy = manifest()..remove('mediaDiagnostics');
    legacy['frames'] = [
      {'path': '/cache/session/old.jpg', 'timeMs': 0},
    ];
    expect(
      PreparedCheckinVideo.fromMap(legacy).frames.single.sourceTimeMs,
      isNull,
    );
    expect(PreparedCheckinVideo.fromMap(legacy).mediaDiagnostics, isEmpty);
  });

  test('invalid timestamps are rejected and diagnostics are bounded', () {
    for (final timestamp in [-1, 100, 20000]) {
      final raw = manifest();
      (raw['frames'] as List).first['sourceTimeMs'] = timestamp;
      expect(() => PreparedCheckinVideo.fromMap(raw), throwsStateError);
    }
    final raw = manifest();
    (raw['frames'] as List).first['timeMs'] = 1;
    expect(() => PreparedCheckinVideo.fromMap(raw), throwsStateError);
    final safe = checkedMediaDiagnostics({
      'frameMethod': 'private error body',
      'returnedSamples': 9999,
      'missingSamples': -1,
      'timingsMs': {'audioExtraction': double.nan, 'frameExtraction': 600001},
      'secret': 'not stored',
    });
    expect(safe, {'timingsMs': <String, dynamic>{}});
    expect(() => jsonEncode(safe), returnsNormally);
  });

  test(
    'native substage timings exported, optional explanations stay off',
    () async {
      final media = TimedMedia();
      var explanationCalls = 0;
      final result =
          await VideoCheckinService(
            media: media,
            analyzeVision: (_, _, _, _) async => const VideoVisionResult(),
            explainFace: (_, _, _) async {
              explanationCalls++;
              throw StateError('Must not run');
            },
          ).analyze(
            '/cache/video.mp4',
            capturedAt: at,
            cancelled: () => false,
            progress: (_) {},
          );
      expect(result.timingsMs['audioExtraction'], 20);
      expect(result.timingsMs['frameExtraction'], 100);
      expect(
        result.toJson()['mediaDiagnostics']['frameMethod'],
        'sequential_codec_v1',
      );
      expect(result.warnings.join(' '), contains('not repeated or invented'));
      expect(result.explanationsRequested, false);
      expect(explanationCalls, 0);
      expect(media.cleaned, 1);
    },
  );
}
