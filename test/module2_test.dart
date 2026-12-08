import 'package:flutter_test/flutter_test.dart';
import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/models/visual_signal.dart';
import 'package:EmoTrack/services/posture_geometry.dart';
import 'package:EmoTrack/services/visual_signal_service.dart';
import 'package:EmoTrack/services/emotion_state_service.dart';
import 'package:EmoTrack/vision/square_crop_geometry.dart';

void main() {
  final now = DateTime.now();
  FacialEmotionResult result(Map<String, double> scores) {
    final top = scores.entries.reduce((a, b) => a.value >= b.value ? a : b);
    return FacialEmotionResult(
      emotion: top.key,
      confidence: top.value,
      allScores: scores,
      capturedAt: now,
    );
  }

  final happy = result({'happy': .8, 'sad': .2});
  test(
    'quality gate rejects low confidence, small margins and invalid scores',
    () {
      expect(happy.isReliable, isTrue);
      expect(
        result({'happy': .49, 'sad': .30, 'neutral': .21}).isReliable,
        isFalse,
      );
      expect(result({'happy': .52, 'sad': .48}).isReliable, isFalse);
      expect(result({'happy': .8, 'sad': double.nan}).isReliable, isFalse);
      expect(result({'happy': .8, 'sad': -.1}).isReliable, isFalse);
      expect(result({'happy': .8, 'sad': .3}).isReliable, isFalse);
    },
  );
  BodyPostureAnalysis? pose({
    bool mirror = false,
    double confidence = 1,
    double shift = 0,
  }) => measurePosture(
    leftShoulder: PosturePoint(mirror ? 100 : 0, 10, confidence),
    rightShoulder: PosturePoint(mirror ? 0 : 100, 10, 1),
    leftHip: PosturePoint(0 + shift, 110, 1),
    rightHip: PosturePoint(100 + shift, 110, 1),
    nose: const PosturePoint(50, 0, 1),
  );
  test('upright and mirrored pose has zero tilt rather than 180 degrees', () {
    expect(pose()!.shoulderTiltDeg, closeTo(0, 1e-8));
    expect(pose()!.torsoLeanDeg, closeTo(0, 1e-8));
    expect(pose(mirror: true)!.shoulderTiltDeg, closeTo(0, 1e-8));
    expect(pose(shift: 100)!.torsoLeanDeg, closeTo(45, 1e-8));
    expect(pose(confidence: .49), isNull);
  });
  test('degenerate and nonfinite pose is not reported as measured posture', () {
    const p = PosturePoint(0, 0, 1);
    expect(
      measurePosture(
        leftShoulder: p,
        rightShoulder: p,
        leftHip: p,
        rightHip: p,
        nose: p,
      ),
      isNull,
    );
    expect(pose(confidence: double.nan), isNull);
  });
  test(
    'missed faces count in visibility and uncertain results do not smooth',
    () {
      final service = VisualSignalService();
      service.addObservation(result: happy, faceFound: true, capturedAt: now);
      service.addObservation(faceFound: false, capturedAt: now);
      service.addObservation(
        result: result({'happy': .52, 'sad': .48}),
        faceFound: true,
        capturedAt: now,
      );
      final signal = service.currentSignal()!;
      expect(signal.facePresenceRatio, closeTo(2 / 3, 1e-8));
      expect(signal.dominantConfidence, .8);
      expect(signal.sampleCount, 3);
      for (var i = 0; i < 3; i++) {
        service.addObservation(faceFound: false, capturedAt: now);
      }
      expect(service.currentSignal(), isNull);
    },
  );
  test('negative expression alone is not labelled as agitation', () {
    final service = VisualSignalService();
    service.addObservation(
      result: result({'sad': .9, 'happy': .1}),
      faceFound: true,
      capturedAt: now,
    );
    expect(service.currentSignal()!.agitation, SignalLevel.low);
  });
  test('failed or uncertain scans remove live face evidence and fusion', () {
    final state = EmotionStateService.instance;
    state.clear();
    state.captureFacialEmotion(happy);
    expect(state.evidence.single.modality, 'face');
    expect(state.generateFusion(), isNotNull);
    state.invalidateFacialEvidence();
    expect(state.evidence, isEmpty);
    expect(state.latestFusion, isNull);
    expect(state.latest, isNull);
    state.captureFacialEmotion(result({'happy': .52, 'sad': .48}));
    expect(state.evidence, isEmpty);
    state.clear();
  });
  test(
    'ambiguous smoothed trend is excluded even if latest capture is clear',
    () {
      final service = VisualSignalService();
      service.addObservation(result: happy, faceFound: true, capturedAt: now);
      service.addObservation(
        result: result({'sad': .8, 'happy': .2}),
        faceFound: true,
        capturedAt: now,
      );
      final state = EmotionStateService.instance;
      state.clear();
      state.captureFacialEmotion(happy, signal: service.currentSignal());
      expect(state.evidence, isEmpty);
      state.clear();
    },
  );
  test(
    'edge crops shift inside image without shrinking the requested square',
    () {
      final r = squareCropRegion(
        width: 300,
        height: 200,
        centerX: 290,
        centerY: 5,
        requestedSide: 100,
      );
      expect(r, (x: 200, y: 0, side: 100));
      expect(
        squareCropRegion(
          width: 300,
          height: 200,
          centerX: 150,
          centerY: 100,
          requestedSide: 500,
        ).side,
        200,
      );
      expect(
        () => squareCropRegion(
          width: 0,
          height: 200,
          centerX: 0,
          centerY: 0,
          requestedSide: 100,
        ),
        throwsArgumentError,
      );
    },
  );
}
