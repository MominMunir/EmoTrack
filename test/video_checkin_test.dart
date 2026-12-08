import 'package:EmoTrack/emotion_classifier.dart' as text_model;
import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/models/multimodal_models.dart';
import 'package:EmoTrack/services/account_local_store.dart';
import 'package:EmoTrack/services/account_service.dart';
import 'package:EmoTrack/services/emotion_state_service.dart';
import 'package:EmoTrack/services/multimodal_fusion_service.dart';
import 'package:EmoTrack/services/video_checkin_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeMedia extends VideoMediaAdapter {
  FakeMedia({this.noAudio = false, this.failPrepare = false});
  final bool noAudio, failPrepare;
  int cleaned = 0, discarded = 0;
  @override
  Future<PreparedCheckinVideo> prepare(String path) async {
    if (failPrepare) throw StateError('Bad video');
    return PreparedCheckinVideo(
      directory: '/cache/session',
      durationMs: 20000,
      frames: [],
      audioPath: noAudio ? null : '/cache/session/audio.wav',
    );
  }

  @override
  Future<void> cleanup(PreparedCheckinVideo video) async {
    cleaned++;
  }

  @override
  Future<void> discardRecording(String path) async {
    discarded++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const speech = VoiceEmotionResult(
    emotion: 'happy',
    confidence: .8,
    allScores: {'happy': .8, 'sad': .2},
    transcript: 'I feel happy today',
    status: 'accepted',
  );
  const text = text_model.EmotionResult(
    label: 'happiness',
    confidence: .8,
    allScores: {'happiness': .8, 'sadness': .2},
  );
  ModalityEvidence face(DateTime at) => ModalityEvidence(
    modality: 'face',
    capturedAt: at,
    confidence: .8,
    scores: {'happy': .8, 'sad': .2},
  );

  Future<VideoCheckinResult> run(
    VideoCheckinService service, {
    bool Function()? cancelled,
  }) => service.analyze(
    '/cache/capture.mp4',
    capturedAt: DateTime.now(),
    cancelled: cancelled ?? () => false,
    progress: (_) {},
  );

  test('all modalities use one recording and cleanup media', () async {
    final media = FakeMedia();
    String? textInput, audioInput;
    final result = await run(
      VideoCheckinService(
        media: media,
        analyzeVoice: (path) async {
          audioInput = path;
          return speech;
        },
        analyzeText: (transcript) async {
          textInput = transcript;
          return text;
        },
        analyzeVision: (_, at, _, _) async =>
            VideoVisionResult(evidence: face(at)),
      ),
    );
    expect(audioInput, '/cache/session/audio.wav');
    expect(textInput, speech.transcript);
    expect(result.evidence.map((e) => e.modality), ['voice', 'text', 'face']);
    expect(result.evidence.map((e) => e.capturedAt).toSet(), hasLength(1));
    expect(
      result.fusion!.explanations.join(' '),
      contains('share one recording'),
    );
    expect(media.cleaned, 1);
    expect(media.discarded, 1);
    expect(result.toJson().containsKey('videoPath'), false);
  });

  test(
    'offline voice failure retains local face evidence, not invented text',
    () async {
      var textCalled = false;
      final media = FakeMedia();
      final result = await run(
        VideoCheckinService(
          media: media,
          analyzeVoice: (_) async => throw StateError('Offline'),
          analyzeText: (_) async {
            textCalled = true;
            return text;
          },
          analyzeVision: (_, at, _, _) async =>
              VideoVisionResult(evidence: face(at)),
        ),
      );
      expect(textCalled, false);
      expect(result.evidence.map((e) => e.modality), ['face']);
      expect(result.fusion!.weights, {'face': 1.0});
      expect(result.toJson()['transcript'], '');
      expect(media.cleaned, 1);
    },
  );

  test(
    'uncertain voice can supply a transcript but not vocal-emotion evidence',
    () async {
      const uncertain = VoiceEmotionResult(
        emotion: 'happy',
        confidence: .4,
        allScores: {'happy': .4, 'sad': .35},
        transcript: 'I feel happy',
        status: 'uncertain',
      );
      final result = await run(
        VideoCheckinService(
          media: FakeMedia(),
          analyzeVoice: (_) async => uncertain,
          analyzeText: (_) async => text,
          analyzeVision: (_, _, _, _) async => const VideoVisionResult(),
        ),
      );
      expect(result.evidence.map((e) => e.modality), ['text']);
      expect(result.warnings.join(' '), contains('excluded'));
    },
  );

  test('missing audio and face produce unknown, not neutral', () async {
    final result = await run(
      VideoCheckinService(
        media: FakeMedia(noAudio: true),
        analyzeVoice: (_) async => throw StateError('Must not be called'),
        analyzeVision: (_, _, _, _) async => const VideoVisionResult(),
      ),
    );
    expect(result.fusion, isNull);
    expect(result.toJson()['emotion'], 'unknown');
  });

  test('text model failure preserves voice, transcript and face', () async {
    final result = await run(
      VideoCheckinService(
        media: FakeMedia(),
        analyzeVoice: (_) async => speech,
        analyzeText: (_) async => throw StateError('Bad model'),
        analyzeVision: (_, at, _, _) async =>
            VideoVisionResult(evidence: face(at)),
      ),
    );
    expect(result.evidence.map((e) => e.modality), ['voice', 'face']);
    expect(result.voice!.transcript, speech.transcript);
  });

  test('nonfinite text output is excluded and remains JSON-safe', () async {
    final invalid = text_model.EmotionResult(
      label: 'happiness',
      confidence: double.nan,
      allScores: {'happiness': double.nan},
    );
    final result = await run(
      VideoCheckinService(
        media: FakeMedia(),
        analyzeVoice: (_) async => speech,
        analyzeText: (_) async => invalid,
        analyzeVision: (_, _, _, _) async => const VideoVisionResult(),
      ),
    );
    expect(result.text, isNull);
    expect(result.evidence.map((e) => e.modality), ['voice']);
  });

  test(
    'cancelled processing always cleans extracted media and recording',
    () async {
      final media = FakeMedia();
      var cancelled = false;
      final service = VideoCheckinService(
        media: media,
        analyzeVoice: (_) async {
          cancelled = true;
          return speech;
        },
      );
      await expectLater(
        run(service, cancelled: () => cancelled),
        throwsStateError,
      );
      expect(media.cleaned, 1);
      expect(media.discarded, 1);
    },
  );

  test('preparation failure still discards the raw recording', () async {
    final media = FakeMedia(failPrepare: true);
    await expectLater(run(VideoCheckinService(media: media)), throwsStateError);
    expect(media.cleaned, 0);
    expect(media.discarded, 1);
  });

  test('linked transcript weighting is explicit and opt-in', () {
    final at = DateTime.now();
    final inputs = ['text', 'voice', 'face'].map(
      (modality) => ModalityEvidence(
        modality: modality,
        scores: {'happy': 1},
        confidence: 1,
        capturedAt: at,
      ),
    );
    final independent = MultimodalFusionService().fuse(inputs, now: at)!;
    final linked = MultimodalFusionService().fuse(
      inputs,
      now: at,
      textFromVoice: true,
    )!;
    expect(independent.weights['face'], closeTo(.3, 1e-9));
    expect(linked.weights['face'], closeTo(.3 / .65, 1e-9));
    expect(linked.weights.values.reduce((a, b) => a + b), closeTo(1, 1e-9));
  });

  test('refreshing a published video fusion preserves linked weighting', () {
    final at = DateTime.now();
    final inputs = ['text', 'voice', 'face']
        .map(
          (modality) => ModalityEvidence(
            modality: modality,
            scores: {'happy': 1},
            confidence: 1,
            capturedAt: at,
          ),
        )
        .toList();
    final state = EmotionStateService.instance;
    state.captureVideoCheckin(
      evidence: inputs,
      behavior: null,
      fusion: MultimodalFusionService().fuse(
        inputs,
        now: at,
        textFromVoice: true,
      ),
    );
    expect(state.generateFusion()!.weights['face'], closeTo(.3 / .65, 1e-9));
    state.clear();
  });

  test(
    'saving and publishing writes one idempotent check-in, not three',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await AccountService.instance.useLocalStoreForTesting(prefs);
      final at = DateTime.now();
      final evidence = [face(at)];
      final fusion = MultimodalFusionService().fuse(evidence, now: at);
      final result = VideoCheckinResult(
        capturedAt: at,
        durationMs: 20000,
        evidence: evidence,
        warnings: [],
        fusion: fusion,
      );
      final account = AccountService.instance;
      await account.saveRecord(
        'checkin',
        result.toJson(reportedMood: 'sadness'),
        id: 'video_test',
      );
      await account.saveRecord(
        'checkin',
        result.toJson(reportedMood: 'sadness'),
        id: 'video_test',
      );
      final state = EmotionStateService.instance;
      state.clear();
      state.captureVideoCheckin(
        evidence: evidence,
        behavior: null,
        fusion: fusion,
        reportedMood: 'sadness',
      );
      expect(account.ofKind('checkin'), hasLength(1));
      expect(state.latest!.label, 'sadness');
      expect(state.latest!.source, 'self_report');
      expect(AccountLocalStore.key(account.scope), isNotEmpty);
      state.clear();
    },
  );

  test(
    'video session replaces stale evidence rather than mixing separate screens',
    () {
      final state = EmotionStateService.instance;
      state.clear();
      state.captureFacialEmotion(
        FacialEmotionResult(
          emotion: 'happy',
          confidence: .8,
          allScores: {'happy': .8, 'sad': .2},
          capturedAt: DateTime.now(),
        ),
      );
      state.captureVideoCheckin(evidence: [], behavior: null, fusion: null);
      expect(state.evidence, isEmpty);
      expect(state.latest, isNull);
      state.clear();
    },
  );

  test('media manifest rejects duration, traversal and nonordered frames', () {
    Map<Object?, Object?> manifest() => {
      'directory': '/cache/session',
      'durationMs': 20000,
      'audioPath': '/cache/session/audio.wav',
      'frames': [
        {'path': '/cache/session/frame_0.jpg', 'timeMs': 0},
      ],
    };
    expect(PreparedCheckinVideo.fromMap(manifest()).frames, hasLength(1));
    final longVideo = manifest()..['durationMs'] = 50000;
    expect(() => PreparedCheckinVideo.fromMap(longVideo), throwsStateError);
    final outside = manifest()
      ..['frames'] = [
        {'path': '/private/frame.jpg', 'timeMs': 0},
      ];
    expect(() => PreparedCheckinVideo.fromMap(outside), throwsStateError);
    final duplicate = manifest()
      ..['frames'] = [
        {'path': '/cache/session/a.jpg', 'timeMs': 0},
        {'path': '/cache/session/b.jpg', 'timeMs': 0},
      ];
    expect(() => PreparedCheckinVideo.fromMap(duplicate), throwsStateError);
  });
}
