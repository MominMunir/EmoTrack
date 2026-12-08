import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/services/checkin_priority.dart';
import 'package:EmoTrack/services/emotion_state_service.dart';
import 'package:EmoTrack/vision/camera_frame_input.dart';
import 'package:EmoTrack/vision/face_feature_overlay.dart';
import 'package:EmoTrack/vision/face_quality.dart';

void main() {
  VoiceEmotionResult voice(double happy, {String? status}) =>
      VoiceEmotionResult(
        emotion: 'happy',
        confidence: happy,
        allScores: {'happy': happy, 'sad': 1 - happy},
        status: status,
      );
  test(
    'reported mood has priority and no available evidence stays unknown',
    () {
      expect(
        primaryCheckinLabel(
          reportedMood: 'sadness',
          textEstimate: 'happiness',
          reliableVoiceEstimate: 'calm',
        ),
        'sadness',
      );
      expect(primaryCheckinLabel(), isNull);
    },
  );
  test('uncertain or rejected voice does not enter live fusion', () {
    final state = EmotionStateService.instance;
    state.clear();
    state.captureVoiceEmotion(voice(.52));
    expect(state.evidence, isEmpty);
    state.captureSelfReport('sadness');
    state.captureVoiceEmotion(voice(.8, status: 'accepted'));
    expect(state.latest!.label, 'sadness');
    state.captureVoiceEmotion(voice(.8, status: 'poor_quality'));
    expect(state.evidence, isEmpty);
    expect(state.latest!.source, 'self_report');
    state.clear();
  });
  test('face observation never replaces reported mood', () {
    final state = EmotionStateService.instance;
    state.clear();
    state.captureSelfReport('sadness');
    state.captureFacialEmotion(
      FacialEmotionResult(
        emotion: 'neutral',
        confidence: .8,
        allScores: {'neutral': .8, 'sad': .2},
        capturedAt: DateTime.now(),
      ),
    );
    expect(state.latest!.label, 'sadness');
    expect(state.evidence.single.modality, 'face');
    state.clear();
  });
  test('missing acoustic measurements display unavailable', () {
    final f = AcousticFeatures.fromJson({
      'pitch_hz': null,
      'speech_rate_norm': null,
    });
    expect(f.pitchLabel, 'Unavailable');
    expect(f.speechRateLabel, 'Unavailable');
    final result = VoiceEmotionResult(
      emotion: 'unknown',
      confidence: 0,
      allScores: {},
      status: 'poor_quality',
      acousticFeatures: f,
    );
    expect(
      voiceObservationSummary(result),
      contains('not enough reliable evidence'),
    );
    expect(
      voiceObservationSummary(result),
      isNot(contains('genuine cheerfulness')),
    );
  });
  test('overlay point mapping mirrors and scales correctly', () {
    expect(
      mapFacePoint(
        const Offset(20, 40),
        const Size(100, 200),
        const Size(300, 600),
        mirror: true,
      ),
      const Offset(240, 120),
    );
    expect(frameRotation(90, DeviceOrientation.landscapeLeft, false), 0);
  });
  test('padded YUV planes are converted to NV21', () {
    expect(
      packNv21(
        2,
        2,
        [
          Uint8List.fromList([1, 2, 99, 3, 4, 99]),
          Uint8List.fromList([5]),
          Uint8List.fromList([6]),
        ],
        [3, 1, 1],
        [1, 1, 1],
      ),
      [1, 2, 3, 4, 6, 5],
    );
  });
  test('dark face requires retake without inventing an emotion', () {
    final image = img.Image(width: 100, height: 100);
    final quality = measureFaceQuality(image, faceWidth: 150, faceHeight: 150);
    expect(quality.blockers, isNotEmpty);
  });
}
