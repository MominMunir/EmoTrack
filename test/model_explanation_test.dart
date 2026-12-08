import 'dart:convert';
import 'dart:typed_data';
import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/models/model_explanation.dart';
import 'package:EmoTrack/models/multimodal_models.dart';
import 'package:EmoTrack/services/video_checkin_service.dart';
import 'package:EmoTrack/widgets/checkin_insights.dart';
import 'package:EmoTrack/widgets/fusion_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'video_checkin_test.dart' show FakeMedia;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final enabled in [false, true]) {
    test(
      'facial explanation opt-in is $enabled and keeps media cleanup',
      () async {
        final media = FakeMedia(noAudio: true);
        var calls = 0;
        final diagnostics = FaceAnalysisDiagnostics();
        final sample = FaceCropPreview(
          bytes: Uint8List.fromList([1]),
          timeMs: 2000,
          status: 'accepted',
          scores: const {'sad': .8, 'happy': .2},
        );
        diagnostics.addPreview(sample);
        final service = VideoCheckinService(
          media: media,
          analyzeVision: (_, at, _, _) async => VideoVisionResult(
            evidence: ModalityEvidence(
              modality: 'face',
              scores: const {'sad': .8, 'happy': .2},
              confidence: .8,
              capturedAt: at,
            ),
            diagnostics: diagnostics,
          ),
          explainFace: (input, target, _) async {
            calls++;
            expect(identical(input, sample), true);
            expect(target, 'sad');
            return FaceModelExplanation(
              png: Uint8List.fromList([2]),
              target: target,
              baseline: .8,
              maxDrop: .2,
              timeMs: input.timeMs,
              drops: [.2],
            );
          },
        );
        final result = await service.analyze(
          '/cache/video.mp4',
          capturedAt: DateTime.now(),
          cancelled: () => false,
          progress: (_) {},
          includeExplanations: enabled,
        );
        expect(calls, enabled ? 1 : 0);
        expect(result.faceExplanation != null, enabled);
        expect(media.cleaned, 1);
        expect(media.discarded, 1);
      },
    );
  }
  test('optional facial failure preserves evidence and cleanup', () async {
    final media = FakeMedia(noAudio: true);
    final diagnostics = FaceAnalysisDiagnostics()
      ..addPreview(
        FaceCropPreview(
          bytes: Uint8List.fromList([1]),
          timeMs: 1000,
          status: 'accepted',
        ),
      );
    final service = VideoCheckinService(
      media: media,
      analyzeVision: (_, at, _, _) async => VideoVisionResult(
        evidence: ModalityEvidence(
          modality: 'face',
          scores: const {'happy': 1},
          confidence: 1,
          capturedAt: at,
        ),
        diagnostics: diagnostics,
      ),
      explainFace: (_, _, _) async => throw StateError('Test failure'),
    );
    final result = await service.analyze(
      '/cache/video.mp4',
      capturedAt: DateTime.now(),
      cancelled: () => false,
      progress: (_) {},
      includeExplanations: true,
    );
    expect(result.evidence.single.modality, 'face');
    expect(result.faceExplanation, isNull);
    expect(media.cleaned, 1);
  });
  Map<String, dynamic> report() => {
    'status': 'ready',
    'method': 'temporal_occlusion_v1',
    'target': 'sad',
    'baseline_score': .8,
    'intervals': [
      {'start_seconds': 0, 'end_seconds': 2, 'score_drop': .2},
      {'start_seconds': 2, 'end_seconds': 4, 'score_drop': -.1},
    ],
  };
  test(
    'audio parser preserves signed effects and rejects malformed reports',
    () {
      expect(AudioModelExplanation.parse(report())!.intervals.last.drop, -.1);
      for (final invalid in [
        report()..['status'] = 'unavailable',
        report()..['baseline_score'] = double.nan,
        report()
          ..['intervals'] = [
            {'start_seconds': 0, 'end_seconds': 36, 'score_drop': .2},
          ],
        report()
          ..['intervals'] = [
            {'start_seconds': 1, 'end_seconds': 0, 'score_drop': .2},
          ],
        report()
          ..['intervals'] = List.filled(9, {
            'start_seconds': 0,
            'end_seconds': 2,
            'score_drop': .2,
          }),
      ]) {
        expect(AudioModelExplanation.parse(invalid), isNull);
      }
    },
  );
  testWidgets('close fused scores produce a dynamic tentative caution', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FusionSummary(
            showDebug: false,
            result: FusionResult(
              capturedAt: DateTime.now(),
              emotion: 'sadness',
              confidence: .32,
              scores: const {'sadness': .32, 'surprise': .30},
              weights: const {'voice': .5, 'text': .5},
              contributions: const {},
              agreement: .5,
              explanations: const [],
              excluded: const [],
              disagreement: true,
            ),
          ),
        ),
      ),
    );
    expect(
      find.text(
        'Other emotions scored similarly. Treat this as a tentative estimate.',
      ),
      findsOneWidget,
    );
  });
  test('old voice results remain compatible and exports contain no image', () {
    final voice = VoiceEmotionResult.fromJson({
      'emotion': 'sad',
      'confidence': .8,
      'all_scores': {'sad': .8, 'happy': .2},
    });
    expect(voice.explanation, isNull);
    final result = VideoCheckinResult(
      capturedAt: DateTime.now(),
      durationMs: 4000,
      evidence: [],
      warnings: [],
      explanationsRequested: true,
      faceExplanation: FaceModelExplanation(
        png: Uint8List.fromList([1, 2, 3]),
        target: 'sad',
        baseline: .8,
        maxDrop: .2,
        timeMs: 1000,
        drops: [.2],
      ),
    );
    final json = result.toJson();
    expect(json['modelExplanations']['face']['imageIncluded'], false);
    expect(jsonEncode(json), isNot(contains('png')));
  });
  testWidgets(
    'daily view shows dynamic signals, not scores or debugging prose',
    (tester) async {
      final result = VideoCheckinResult(
        capturedAt: DateTime.now(),
        durationMs: 4000,
        evidence: [],
        warnings: ['private technical diagnostic'],
        voice: const VoiceEmotionResult(
          emotion: 'sad',
          confidence: .8,
          allScores: {'sad': .8, 'happy': .2},
          transcript: 'Today was difficult',
        ),
        fusion: FusionResult(
          capturedAt: DateTime.now(),
          emotion: 'sadness',
          confidence: .8,
          scores: const {'sadness': .8},
          weights: const {'voice': 1},
          contributions: const {'voice': 1},
          agreement: 1,
          explanations: const [],
          excluded: const [],
          disagreement: false,
          decisionStatus: 'single_modality',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CheckinInsights(result: result)),
          ),
        ),
      );
      expect(find.text('One signal suggests sadness'), findsOneWidget);
      expect(find.text('Sad'), findsOneWidget);
      expect(find.text('Overall signal weights'), findsNothing);
      expect(find.text('private technical diagnostic'), findsNothing);
      expect(find.text('Today was difficult'), findsNothing);
      await tester.tap(find.text('What you said'));
      await tester.pumpAndSettle();
      expect(find.text('Today was difficult'), findsOneWidget);
    },
  );
  testWidgets('audio explanation renders measured effects, not invented cues', (
    tester,
  ) async {
    final result = VideoCheckinResult(
      capturedAt: DateTime.now(),
      durationMs: 4000,
      evidence: [],
      warnings: [],
      explanationsRequested: true,
      voice: VoiceEmotionResult(
        emotion: 'sad',
        confidence: .8,
        allScores: const {'sad': .8, 'happy': .2},
        explanation: report(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: CheckinInsights(result: result)),
        ),
      ),
    );
    await tester.tap(find.text('Why these model results?'));
    await tester.pumpAndSettle();
    expect(find.text('Voice model: sad'), findsOneWidget);
    expect(find.text('0.0–2.0 seconds'), findsOneWidget);
    expect(find.text('−20.0 score points'), findsOneWidget);
    expect(find.text('2.0–4.0 seconds'), findsNothing);
  });
}
