import 'dart:async';

import 'package:EmoTrack/emotion_classifier.dart';
import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/models/multimodal_models.dart';
import 'package:EmoTrack/services/checkin_context.dart';
import 'package:EmoTrack/services/emotion_state_service.dart';
import 'package:EmoTrack/services/multimodal_fusion_service.dart';
import 'package:EmoTrack/services/video_checkin_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _SplitMedia extends VideoMediaAdapter {
  final frames = Completer<PreparedCheckinVideo>();
  var cleaned = false, discarded = false;
  static const manifest = PreparedCheckinVideo(
    directory: '/cache/session',
    durationMs: 2000,
    frames: [],
    mediaDiagnostics: {
      'frameMethod': 'sequential_codec_v1',
      'timingsMs': {'frameExtraction': 350},
    },
  );

  @override
  Future<VideoMediaSession> open(String path) async => VideoMediaSession(
    frames: frames.future,
    audio: Future.value((
      path: '/cache/session/audio.wav',
      warning: null,
      elapsedMs: 40,
    )),
    cleanup: () async {
      cleaned = true;
    },
  );

  @override
  Future<void> discardRecording(String path) async {
    discarded = true;
  }
}

void main() {
  final now = DateTime(2026, 12, 5);
  const voice = VoiceEmotionResult(
    emotion: 'sad',
    confidence: .85,
    allScores: {'sad': .85, 'neutral': .15},
    transcript: 'I feel hopeless about my deadline.',
    status: 'accepted',
  );
  const text = EmotionResult(
    label: 'sadness',
    confidence: .8,
    allScores: {'sadness': .8, 'happiness': .2},
  );

  test(
    'audio analysis starts before frames and cleanup waits for both branches',
    () async {
      final media = _SplitMedia();
      final voiceStarted = Completer<void>(), allowVoice = Completer<void>();
      final visualStarted = Completer<void>();
      final service = VideoCheckinService(
        media: media,
        analyzeVoice: (path) async {
          expect(path, '/cache/session/audio.wav');
          voiceStarted.complete();
          await allowVoice.future;
          return voice;
        },
        analyzeText: (_) async => text,
        analyzeVision: (_, _, _, _) async {
          visualStarted.complete();
          return const VideoVisionResult();
        },
      );
      final pending = service.analyze(
        '/cache/video.mp4',
        capturedAt: now,
        cancelled: () => false,
        progress: (_) {},
      );
      await voiceStarted.future;
      expect(media.frames.isCompleted, isFalse);
      expect(media.cleaned, isFalse);
      media.frames.complete(_SplitMedia.manifest);
      await visualStarted.future;
      expect(media.cleaned, isFalse);
      allowVoice.complete();
      final result = await pending;
      expect(media.cleaned && media.discarded, isTrue);
      expect(result.timingsMs['audioExtraction'], 40);
      expect(result.timingsMs['frameExtraction'], 350);
      expect(result.mediaDiagnostics['frameMethod'], 'sequential_codec_v1');
      expect(result.mediaDiagnostics['timingsMs'], {
        'frameExtraction': 350,
        'audioExtraction': 40,
      });
      final followUp = result.followUp();
      expect(followUp.assessment.shouldShowReferral, isTrue);
      expect(followUp.exercise.emotionTarget, 'sadness');
      expect(
        result.followUp(reportedMood: 'anxiety').exercise.type,
        'grounding',
      );
      expect(
        result.toJson(selectedContext: [CheckinContext.family])['contextTags'],
        ['work', 'family'],
      );
    },
  );

  test('cancelling audio waits for an in-flight native frame branch', () async {
    final media = _SplitMedia();
    final began = Completer<void>(), release = Completer<void>();
    var cancelled = false, analysedFrames = false;
    final service = VideoCheckinService(
      media: media,
      analyzeVoice: (_) async {
        began.complete();
        await release.future;
        return voice;
      },
      analyzeVision: (_, _, _, _) async {
        analysedFrames = true;
        return const VideoVisionResult();
      },
    );
    final pending = service.analyze(
      '/cache/video.mp4',
      capturedAt: now,
      cancelled: () => cancelled,
      progress: (_) {},
    );
    final rejected = expectLater(pending, throwsStateError);
    await began.future;
    cancelled = true;
    release.complete();
    await Future<void>.delayed(Duration.zero);
    expect(media.cleaned, isFalse);
    media.frames.complete(_SplitMedia.manifest);
    await rejected;
    expect(analysedFrames, isFalse);
    expect(media.cleaned && media.discarded, isTrue);
  });

  test(
    'two-channel replay names agreeing channels and keeps the primary abstention',
    () {
      final evidence = [
        ModalityEvidence(
          modality: 'text',
          scores: text.allScores,
          confidence: .8,
          capturedAt: now,
        ),
        ModalityEvidence(
          modality: 'voice',
          scores: voice.allScores,
          confidence: .85,
          capturedAt: now,
        ),
        ModalityEvidence(
          modality: 'face',
          scores: {'neutral': .9, 'sad': .1},
          confidence: .9,
          capturedAt: now,
        ),
      ];
      final fusion = MultimodalFusionService().fuse(
        evidence,
        now: now,
        textFromVoice: true,
      );
      final result = VideoCheckinResult(
        capturedAt: now,
        durationMs: 2000,
        evidence: evidence,
        warnings: const [],
        fusion: fusion,
        text: text,
        voice: voice,
      );
      expect(fusion?.emotion, 'unknown');
      expect(fusion?.decisionStatus, 'limited_label_support');
      final replay = result.evaluationComparisons()['twoChannelSubset'] as Map;
      expect(replay['emotion'], 'sadness');
      expect(replay['participatingChannels'], ['text', 'voice']);
      expect(replay['otherChannelLeaders'], {'face': 'neutral'});
      expect(result.toJson()['emotion'], 'unknown');
    },
  );

  test(
    'averaged rejected faces and ordinary words do not trigger crisis referral',
    () {
      final result = VideoCheckinResult(
        capturedAt: now,
        durationMs: 2000,
        warnings: const [],
        voice: const VoiceEmotionResult(
          emotion: 'neutral',
          confidence: .4,
          allScores: {'neutral': .4},
          status: 'uncertain',
          transcript: 'I studied today.',
        ),
        evidence: [
          ModalityEvidence(
            modality: 'face',
            scores: {'sad': .41, 'neutral': .39, 'happy': .2},
            confidence: .41,
            capturedAt: now,
          ),
        ],
      );
      final assessment = result.followUp().assessment;
      expect(assessment.shouldShowReferral, isFalse);
      expect(assessment.contributors, isEmpty);
    },
  );

  test('neutral facial expression and voice evidence do not map to calm', () {
    final face = FacialEmotionResult(
      emotion: 'neutral',
      confidence: .8,
      allScores: {'neutral': .8, 'sad': .2},
      capturedAt: now,
    );
    expect(face.normalizedAppLabel, 'neutral');
    final state = EmotionStateService.instance..clear();
    state.captureFacialEmotion(face);
    expect(state.latest, isNull);
    state.captureVoiceEmotion(
      const VoiceEmotionResult(
        emotion: 'neutral',
        confidence: .85,
        allScores: {'neutral': .85, 'sad': .15},
        transcript: '',
        status: 'accepted',
      ),
      saveToHistory: false,
    );
    expect(state.latest?.label, 'neutral');
    state.clear();
  });
}
