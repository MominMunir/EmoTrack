import 'package:flutter_test/flutter_test.dart';
import 'package:EmoTrack/models/multimodal_models.dart';
import 'package:EmoTrack/services/behavioral_tracking_service.dart';
import 'package:EmoTrack/services/multimodal_fusion_service.dart';

void main() {
  final now = DateTime(2026, 10, 4, 12);
  ModalityEvidence evidence(
    String modality,
    Map<String, double> scores, {
    DateTime? at,
    double quality = 1,
  }) => ModalityEvidence(
    modality: modality,
    scores: scores,
    confidence: .9,
    capturedAt: at ?? now,
    quality: quality,
  );
  final fusion = MultimodalFusionService();
  test(
    'normalizes labels and preserves total probability and contributions',
    () {
      final result = fusion.fuse([
        evidence('text', {'happiness': .8, 'sadness': .2}),
        evidence('voice', {'happy': .6, 'sad': .4}),
      ], now: now)!;
      expect(result.emotion, 'happiness');
      expect(result.confidence, closeTo(.7, 1e-9));
      expect(result.weights.values.reduce((a, b) => a + b), closeTo(1, 1e-9));
      expect(
        result.contributions.values.reduce((a, b) => a + b),
        closeTo(1, 1e-9),
      );
      expect(result.disagreement, false);
    },
  );
  test('rejects stale, future, missing and invalid evidence', () {
    expect(fusion.fuse([], now: now), isNull);
    expect(
      fusion.fuse([
        evidence('text', {
          'sad': 1,
        }, at: now.subtract(const Duration(minutes: 5))),
        evidence('voice', {'sad': 1}, at: now.add(const Duration(seconds: 1))),
        evidence('face', {'sad': double.nan}),
      ], now: now),
      isNull,
    );
    final single = fusion.fuse([
      evidence('text', {'happy': 1}),
      evidence('face', {'sad': 1}, quality: 0),
    ], now: now)!;
    expect(single.weights, {'text': 1});
    expect(single.excluded, hasLength(1));
  });
  test('reports conflicting modalities and reduces aging evidence weight', () {
    final result = fusion.fuse([
      evidence('text', {'sad': .9, 'happy': .1}),
      evidence('voice', {
        'happy': .9,
        'sad': .1,
      }, at: now.subtract(const Duration(minutes: 4))),
    ], now: now)!;
    expect(result.emotion, 'sadness');
    expect(result.disagreement, true);
    expect(result.weights['text']!, greaterThan(result.weights['voice']!));
  });
  test(
    'blink counter counts reopening once and ignores prolonged closures',
    () {
      final tracker = BehavioralTrackingService();
      void sample(int ms, double eye) => tracker.observe(
        at: now.add(Duration(milliseconds: ms)),
        faceFound: true,
        leftEye: eye,
        rightEye: eye,
        pitch: 0,
        yaw: 0,
        roll: 0,
      );
      sample(0, 1);
      sample(100, .1);
      sample(200, .1);
      sample(300, 1);
      sample(400, 1);
      expect(tracker.snapshot(now).blinkCount, 1);
      sample(500, .1);
      sample(1000, .1);
      sample(1500, 1);
      expect(tracker.snapshot(now).blinkCount, 1);
      expect(tracker.snapshot(now).blinkRate, isNull);
    },
  );
  test('complete head gestures count once and face loss cancels events', () {
    final tracker = BehavioralTrackingService();
    void sample(int ms, double pitch, double yaw, {bool face = true}) =>
        tracker.observe(
          at: now.add(Duration(milliseconds: ms)),
          faceFound: face,
          pitch: pitch,
          yaw: yaw,
        );
    sample(0, 0, 0);
    sample(100, 22, 0);
    sample(200, 0, 0);
    sample(300, 0, 0);
    sample(400, 0, 25);
    sample(500, 0, -25);
    sample(600, 0, 0);
    expect(tracker.snapshot(now).nodCount, 1);
    expect(tracker.snapshot(now).shakeCount, 1);
    sample(700, 22, 0);
    sample(800, 0, 0, face: false);
    sample(900, 0, 0);
    expect(tracker.snapshot(now).nodCount, 1);
  });
}
