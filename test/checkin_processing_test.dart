import 'dart:async';
import 'dart:convert';

import 'package:EmoTrack/emotion_classifier.dart';
import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/services/video_checkin_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'video_checkin_test.dart' show FakeMedia;

const speech = VoiceEmotionResult(
  emotion: 'happy',
  confidence: .8,
  allScores: {'happy': .8, 'sad': .2},
  transcript: 'hello',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'full transcript windows cover tail and correct overlapping weights',
    () async {
      final seen = <List<int>>[];
      final result = await classifyTokenWindows(List.generate(139, (i) => i), (
        ids,
      ) async {
        seen.add(ids);
        final happy = ids.last == 138 ? .1 : .8;
        return EmotionResult(
          label: happy > .5 ? 'happy' : 'sad',
          confidence: happy > .5 ? happy : 1 - happy,
          allScores: {'happy': happy, 'sad': 1 - happy},
        );
      });
      expect(seen.map((ids) => ids.length), [62, 62, 47]);
      expect(seen.expand((ids) => ids).toSet().length, 139);
      expect(seen.last.last, 138);
      final meta = result.documentAnalysis!;
      expect(meta['coveredTokens'], 139);
      final weight = (meta['windows'] as List).fold<double>(
        0,
        (a, b) => a + (b['weight'] as num).toDouble(),
      );
      expect(weight, closeTo(139, 1e-9));
      expect(result.allScores['happy'], lessThan(.8));
      expect(result.allScores.values.reduce((a, b) => a + b), closeTo(1, 1e-9));
    },
  );
  test(
    'short transcript has unchanged scores; invalid windows fail closed',
    () async {
      const original = EmotionResult(
        label: 'happy',
        confidence: .8,
        allScores: {'happy': .8, 'sad': .2},
      );
      final result = await classifyTokenWindows([1, 2], (_) async => original);
      expect(result.allScores, original.allScores);
      await expectLater(
        classifyTokenWindows(
          [1],
          (_) async => const EmotionResult(
            label: 'happy',
            confidence: 2,
            allScores: {'happy': 2},
          ),
        ),
        throwsStateError,
      );
    },
  );
  test(
    'window loop observes cancellation and does not infer later windows',
    () async {
      var cancelled = false, calls = 0;
      await expectLater(
        classifyTokenWindows(List.filled(100, 1), (_) async {
          calls++;
          cancelled = true;
          return const EmotionResult(
            label: 'happy',
            confidence: 1,
            allScores: {'happy': 1},
          );
        }, cancelled: () => cancelled),
        throwsStateError,
      );
      expect(calls, 1);
    },
  );
  test(
    'audio and vision overlap; cleanup waits for both and timing is exported',
    () async {
      final media = FakeMedia();
      final audioStarted = Completer<void>(), releaseVision = Completer<void>();
      final service = VideoCheckinService(
        media: media,
        analyzeVoice: (_) async {
          audioStarted.complete();
          await releaseVision.future;
          return speech;
        },
        analyzeText: (_) async => const EmotionResult(
          label: 'happy',
          confidence: 1,
          allScores: {'happy': 1},
        ),
        analyzeVision: (_, _, _, _) async {
          await audioStarted.future;
          expect(media.cleaned, 0);
          releaseVision.complete();
          return const VideoVisionResult();
        },
      );
      final result = await service.analyze(
        '/cache/test.mp4',
        capturedAt: DateTime.now(),
        cancelled: () => false,
        progress: (_) {},
      );
      expect(media.cleaned, 1);
      expect(
        result.timingsMs.keys,
        containsAll([
          'mediaPreparation',
          'visualAnalysis',
          'voiceAndTranscript',
          'textAnalysis',
          'parallelAnalysis',
          'cleanup',
          'total',
        ]),
      );
      expect(result.toJson(reportedMood: 'sad')['confidence'], isNull);
      expect(
        result.toJson(reportedMood: 'sad')['primarySource'],
        'self_report',
      );
      expect(
        result.toJson(reportedMood: 'sad')['modelEmotion'],
        result.fusion?.emotion,
      );
      expect(() => jsonEncode(result.toJson()), returnsNormally);
    },
  );
  test(
    'cancelled concurrent branches finish before deleting shared media',
    () async {
      final media = FakeMedia();
      final release = Completer<void>(), visionStarted = Completer<void>();
      var cancelled = false, visionFinished = false;
      final service = VideoCheckinService(
        media: media,
        analyzeVoice: (_) async {
          await visionStarted.future;
          cancelled = true;
          release.complete();
          return speech;
        },
        analyzeVision: (_, _, _, _) async {
          visionStarted.complete();
          await release.future;
          expect(media.cleaned, 0);
          visionFinished = true;
          return const VideoVisionResult();
        },
      );
      await expectLater(
        service.analyze(
          '/cache/test.mp4',
          capturedAt: DateTime.now(),
          cancelled: () => cancelled,
          progress: (_) {},
        ),
        throwsStateError,
      );
      expect(visionFinished, true);
      expect(media.cleaned, 1);
    },
  );
  test('aggregate facial rejection exposes actual scores and reason', () {
    final diagnostics = FaceAnalysisDiagnostics()
      ..accepted = 13
      ..attempted = 25;
    diagnostics.recordAverage({
      'happy': .45,
      'sad': .4,
      'neutral': .15,
    }, DateTime.now());
    expect(diagnostics.toJson()['aggregateRejectionReason'], 'low_confidence');
    expect(diagnostics.toJson()['aggregateTopTwoMargin'], closeTo(.05, 1e-9));
    expect((diagnostics.toJson()['averagedScores'] as Map)['happy'], .45);
    diagnostics.recordAverage({'happy': .51, 'sad': .49}, DateTime.now());
    expect(diagnostics.aggregateRejectionReason, 'small_top_two_margin');
  });
  test(
    'explanation diagnostics distinguish old backend, invalid payload and mismatch',
    () {
      expect(
        checkedAudioExplanation({}, speech)['status'],
        'missing_explanation',
      );
      expect(
        checkedAudioExplanation({
          'explanation': {'status': 'processing_budget_exceeded'},
        }, speech)['status'],
        'processing_budget_exceeded',
      );
      expect(
        checkedAudioExplanation({
          'explanation': {'status': 'ready'},
        }, speech)['status'],
        'invalid_explanation_payload',
      );
      Map<String, dynamic> report(String target, double score) => {
        'explanation': {
          'status': 'ready',
          'method': 'temporal_occlusion_v1',
          'target': target,
          'baseline_score': score,
          'intervals': [
            {'start_seconds': 0, 'end_seconds': 3, 'score_drop': .1},
          ],
        },
        'api_version': 'voice_diagnostics_v2',
      };
      expect(
        checkedAudioExplanation(report('sad', .8), speech)['status'],
        'target_mismatch',
      );
      expect(
        checkedAudioExplanation(report('happy', .7), speech)['status'],
        'baseline_mismatch',
      );
      expect(
        checkedAudioExplanation(report('happy', .8), speech)['status'],
        'ready',
      );
      final raw = report('happy', .8);
      (raw['explanation'] as Map)['unexpected_error_body'] = 'not for storage';
      final checked = checkedAudioExplanation(raw, speech);
      expect(checked.containsKey('unexpected_error_body'), false);
      expect(checked['target'], 'happy');
    },
  );
}
