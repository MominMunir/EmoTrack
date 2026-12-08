import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/models/multimodal_models.dart';
import 'package:EmoTrack/services/emotion_state_service.dart';
import 'package:EmoTrack/services/multimodal_fusion_service.dart';
import 'package:EmoTrack/services/video_checkin_service.dart';
import 'package:EmoTrack/vision/face_quality.dart';
import 'package:EmoTrack/widgets/fusion_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final at = DateTime(2026, 10, 8, 12);
  ModalityEvidence evidence(
    String modality,
    Map<String, double> scores, {
    double confidence = .8,
    double quality = 1,
  }) => ModalityEvidence(
    modality: modality,
    scores: scores,
    confidence: confidence,
    quality: quality,
    capturedAt: at,
  );
  final service = MultimodalFusionService();
  final mixed = [
    evidence('text', {'anxiety': .8, 'fear': .1, 'happiness': .1}),
    evidence('voice', {'neutral': .8, 'fear': .1, 'happy': .1}),
  ];
  test(
    'anxiety versus neutral abstains rather than fabricating a shared winner',
    () {
      final result = service.fuse(mixed, now: at)!;
      expect(result.emotion, 'unknown');
      expect(result.decisionStatus, 'limited_label_support');
      expect(result.weights.keys, containsAll(['text', 'voice']));
      expect(result.contributions, isEmpty);
      expect(result.sharedLabels, ['fear', 'happiness']);
      expect(result.modalityLeaders, {'text': 'anxiety', 'voice': 'neutral'});
    },
  );
  test('no shared taxonomy retains individual predictions and weights', () {
    final result = service.fuse([
      evidence('text', {'anxiety': 1}),
      evidence('voice', {'neutral': 1}),
    ], now: at)!;
    expect(result.decisionStatus, 'no_shared_labels');
    expect(result.hasEstimate, false);
  });
  test('single model is explicitly labeled, not multimodal confirmation', () {
    final result = service.fuse([mixed.first], now: at)!;
    expect(result.decisionStatus, 'single_modality');
    expect(result.emotion, 'anxiety');
    expect(result.headline, contains('Single-model'));
  });
  test('neutral stays neutral, calm is not an alias', () {
    expect(normalizeEmotion('neutral'), 'neutral');
    final result = service.fuse([
      evidence('voice', {'neutral': 1}),
      evidence('face', {'neutral': 1}),
    ], now: at)!;
    expect(result.emotion, 'neutral');
    expect(result.scores.containsKey('calm'), false);
  });
  test('zero probability is retained as a supported class', () {
    final result = service.fuse([
      evidence('text', {'happiness': 1, 'sadness': 0}),
      evidence('voice', {'happy': .8, 'sad': .2}),
    ], now: at)!;
    expect(result.sharedLabels, ['happiness', 'sadness']);
    expect(result.confidence, closeTo(.9, 1e-9));
  });
  test('nonshared mass is not renormalized into a stronger result', () {
    final result = service.fuse([
      evidence('text', {'happiness': .6, 'anxiety': .4}),
      evidence('voice', {'happy': .6, 'neutral': .4}),
    ], now: at)!;
    expect(result.emotion, 'happiness');
    expect(result.confidence, closeTo(.6, 1e-9));
    expect(result.scores.values.fold(0.0, (a, b) => a + b), closeTo(.6, 1e-9));
  });
  test(
    'invalid member invalidates the channel instead of being silently removed',
    () {
      expect(
        service.fuse([
          evidence('text', {'happy': .8, 'sad': double.nan}),
        ], now: at),
        isNull,
      );
    },
  );
  test(
    'equal-weight baseline does not silently include confidence or linked discount',
    () {
      final result = service.fuse(
        [
          evidence('text', {'happy': .8, 'sad': .2}, quality: .2),
          evidence('voice', {'happy': .8, 'sad': .2}),
          evidence('face', {'happy': .8, 'sad': .2}),
        ],
        now: at,
        equalWeights: true,
        textFromVoice: true,
      )!;
      for (final w in result.weights.values) {
        expect(w, closeTo(1 / 3, 1e-9));
      }
      expect(result.weighting, 'equal_weight');
    },
  );
  test('diagnostics distinguish confidence, margin and malformed scores', () {
    FacialEmotionResult face(Map<String, double> scores, double confidence) =>
        FacialEmotionResult(
          emotion: 'happy',
          confidence: confidence,
          allScores: scores,
          capturedAt: at,
        );
    expect(
      FaceAnalysisDiagnostics.reliabilityReason(
        face({'happy': .45, 'sad': .3, 'fear': .25}, .45),
      ),
      'low_confidence',
    );
    expect(
      FaceAnalysisDiagnostics.reliabilityReason(
        face({'happy': .52, 'sad': .48}, .52),
      ),
      'small_top_two_margin',
    );
    expect(
      FaceAnalysisDiagnostics.reliabilityReason(
        face({'happy': double.nan}, double.nan),
      ),
      'invalid_distribution',
    );
    expect(
      FaceAnalysisDiagnostics.reliabilityReason(
        face({'happy': .8, 'sad': .2}, .8),
      ),
      'accepted',
    );
  });
  test('quality reasons and sample failures are counted separately', () {
    final diagnostics = FaceAnalysisDiagnostics()
      ..attempted = 2
      ..accepted = 1;
    diagnostics.rejectQuality(
      const FaceQuality(
        meanBrightness: 10,
        edgeEnergy: 1,
        faceWidth: 80,
        faceHeight: 80,
        yaw: 45,
      ),
    );
    diagnostics.missing('no_face');
    expect(diagnostics.rejections, {
      'face_too_small': 1,
      'too_dark': 1,
      'head_angle': 1,
    });
    expect(diagnostics.toJson()['acceptanceFraction'], .5);
    expect(diagnostics.sampleFailures, {'no_face': 1});
  });
  test(
    'saved evaluation contains single-channel and leave-one-out replays',
    () {
      final diagnostics = FaceAnalysisDiagnostics()
        ..attempted = 25
        ..accepted = 5;
      final result = VideoCheckinResult(
        capturedAt: at,
        durationMs: 25000,
        evidence: mixed,
        warnings: [],
        faceDiagnostics: diagnostics,
        fusion: service.fuse(mixed, now: at),
      );
      final json = result.toJson();
      final evaluation = json['evaluationComparisons'] as Map;
      expect((evaluation['singleModels'] as Map)['text']['emotion'], 'anxiety');
      expect((evaluation['singleModels'] as Map)['face'], isNull);
      expect((evaluation['leaveOneOut'] as Map)['text']['emotion'], 'neutral');
      expect(json['faceDiagnostics']['accepted'], 5);
      expect(json['emotion'], 'unknown');
    },
  );
  test('an abstention does not publish a guessed primary mood', () {
    final state = EmotionStateService.instance;
    state.clear();
    state.captureVideoCheckin(
      evidence: mixed,
      behavior: null,
      fusion: service.fuse(mixed, now: at),
    );
    expect(state.latest, isNull);
    state.captureVideoCheckin(
      evidence: mixed,
      behavior: null,
      fusion: service.fuse(mixed, now: at),
      reportedMood: 'anxiety',
    );
    expect(state.latest!.label, 'anxiety');
    state.clear();
  });
  testWidgets(
    'mixed label UI shows weights but no misleading winning support',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FusionSummary(result: service.fuse(mixed, now: at)!),
            ),
          ),
        ),
      );
      expect(find.text('Overall signal weights'), findsNothing);
      expect(find.text('No clear combined result'), findsOneWidget);
      await tester.tap(find.text('Technical details (debug)'));
      await tester.pumpAndSettle();
      expect(find.text('Overall signal weights'), findsOneWidget);
      expect(
        find.text('Mixed signals: limited shared-label support'),
        findsOneWidget,
      );
      expect(find.text('Support for unknown'), findsNothing);
      expect(find.text('text: anxiety'), findsOneWidget);
    },
  );
}
