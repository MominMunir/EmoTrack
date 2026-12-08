import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:EmoTrack/emotion_classifier.dart' as text_model;
import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/models/multimodal_models.dart';
import 'package:EmoTrack/services/research_feature_fusion.dart';
import 'package:EmoTrack/services/video_checkin_service.dart';
import 'package:EmoTrack/vision/emotion_classifier.dart' as vision;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'video_checkin_test.dart' show FakeMedia;

const _measurements = {
  'feature_version': 'voiced_pyin_v1',
  'quality_usable': true,
  'pitch_norm': .3,
  'pitch_stability': .8,
  'energy_norm': .2,
  'pauses_norm': .1,
  'pitch_variation_semitones': 6.1,
  'voiced_fraction': .5,
  'rms_dbfs': -30,
};

Map<String, Object> _weights() {
  const width = ResearchFusionFeatures.width;
  final hidden = List.generate(12, (_) => List<double>.filled(width, 0));
  // The first hidden unit depends on all three modalities.
  hidden[0][0] = 1;
  hidden[0][128] = 1;
  hidden[0][135] = 1;
  final output = List.generate(4, (_) => List<double>.filled(12, 0));
  output[2][0] = 1;
  return {
    'featureVersion': ResearchFusionFeatures.version,
    'classes': ResearchFusionModel.classes,
    'mean': List.filled(width, 0),
    'scale': List.filled(width, 1),
    'hiddenWeights': hidden,
    'hiddenBias': List.filled(12, 0),
    'outputWeights': output,
    'outputBias': [0, 0, 1, 0],
  };
}

class _ShortVideoMedia extends FakeMedia {
  @override
  Future<PreparedCheckinVideo> prepare(String path) async =>
      const PreparedCheckinVideo(
        directory: '/cache/session',
        durationMs: 10000,
        frames: [],
        audioPath: '/cache/session/audio.wav',
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ASCII word hashing matches the Python feature layout', () {
    final features = ResearchFusionFeatures.words('A, A, b!')!;
    expect(features[97], closeTo(2 / math.sqrt(5), 1e-12));
    expect(features[98], closeTo(1 / math.sqrt(5), 1e-12));
    expect(features.where((v) => v > 0), hasLength(2));
    expect(ResearchFusionFeatures.words('123 !'), isNull);
  });

  test('face gradients use spatial cells and directional bins', () {
    final crop = img.Image(width: 32, height: 32);
    expect(ResearchFusionFeatures.face(crop), isNull);
    for (var y = 0; y < 32; y++) {
      for (var x = 0; x < 32; x++) {
        crop.setPixelRgb(x, y, x, 0, 0);
      }
    }
    final vector = ResearchFusionFeatures.face(crop)!;
    expect(vector, hasLength(64));
    expect(vector[0], closeTo(49 / 226, 1e-12));
    expect(vector[20], closeTo(64 / 226, 1e-12));
    expect(vector[21], 0);
  });

  test(
    'face model worker reuses the decoded crop for optional features',
    () async {
      final source = img.Image(width: 32, height: 32);
      for (var y = 0; y < source.height; y++) {
        for (var x = 0; x < source.width; x++) {
          source.setPixelRgb(x, y, x * 7, y * 7, 0);
        }
      }
      final jpeg = Uint8List.fromList(img.encodeJpg(source));
      final normal = await vision.prepareFaceInput(jpeg, flip: true);
      final research = await vision.prepareFaceInput(
        jpeg,
        flip: true,
        includeResearchFeatures: true,
      );
      expect(normal.researchFeatures, isNull);
      expect(research.base, orderedEquals(normal.base));
      expect(research.flipped, orderedEquals(normal.flipped!));
      expect(
        research.researchFeatures,
        orderedEquals(ResearchFusionFeatures.face(img.decodeJpg(jpeg)!)!),
      );
    },
  );

  test(
    'acoustics require complete, versioned measurements and usable audio',
    () {
      expect(AcousticFeatures.fromJson(_measurements).researchVector, [
        .3,
        .8,
        .2,
        .1,
        6.1,
        .5,
        -30.0,
      ]);
      for (final change in [
        {'pitch_stability': null},
        {'voiced_fraction': double.nan},
        {'quality_usable': false},
        {'feature_version': 'other'},
      ]) {
        expect(
          AcousticFeatures.fromJson({
            ..._measurements,
            ...change,
          }).researchVector,
          isNull,
        );
      }
    },
  );

  test('joint MLP consumes all three channels and rejects missing data', () {
    final model = ResearchFusionModel.fromJson(jsonEncode(_weights()));
    final words = List<double>.filled(128, 0)..[0] = .5;
    final voice = List<double>.filled(7, 0)..[0] = .25;
    final face = List<double>.filled(64, 0)..[0] = .75;
    final result = model.predict(words: words, voice: voice, face: face)!;
    final logit = 2 / (1 + math.exp(-3)) - 1 + 1;
    expect(
      result['neutral'],
      closeTo(math.exp(logit) / (math.exp(logit) + 3), 1e-12),
    );
    expect(model.predict(words: words, voice: voice, face: null), isNull);
    face[0] = double.nan;
    expect(model.predict(words: words, voice: voice, face: face), isNull);
    expect(
      () => ResearchFusionModel.fromJson(
        jsonEncode({
          ..._weights(),
          'classes': ['calm'],
        }),
      ),
      throwsFormatException,
    );
  });

  test('the bundled Kaggle weights reproduce the Python predictions', () async {
    final fixture =
        jsonDecode(
              await File('test/fixtures/app_fusion_parity.json').readAsString(),
            )
            as Map<String, dynamic>;
    final input = (fixture['input'] as List)
        .map((v) => (v as num).toDouble())
        .toList();
    final expected = fixture['scores'] as List;
    final model = await ResearchFusionModel.bundled;
    final predicted = model.predict(
      words: input.sublist(0, 128),
      voice: input.sublist(128, 135),
      face: input.sublist(135),
    )!;
    for (var i = 0; i < ResearchFusionModel.classes.length; i++) {
      expect(
        predicted[ResearchFusionModel.classes[i]],
        closeTo((expected[i] as num).toDouble(), 2e-7),
      );
    }
  });

  test('video comparison is opt-in and stays out of saved results', () async {
    final model = ResearchFusionModel.fromJson(jsonEncode(_weights()));
    final memory = _ShortVideoMedia();
    var loads = 0;
    final service = VideoCheckinService(
      media: memory,
      analyzeVoice: (_) async => VoiceEmotionResult.fromJson({
        'emotion': 'happy',
        'confidence': .8,
        'all_scores': {'happy': .8, 'sad': .2},
        'status': 'accepted',
        'transcript': 'English words',
        'acoustic_features': _measurements,
      }),
      analyzeText: (_) async => const text_model.EmotionResult(
        label: 'happiness',
        confidence: .8,
        allScores: {'happiness': .8, 'sadness': .2},
      ),
      analyzeVision: (_, at, _, _) async => VideoVisionResult(
        evidence: ModalityEvidence(
          modality: 'face',
          scores: {'happy': .8, 'sad': .2},
          confidence: .8,
          capturedAt: at,
        ),
        researchFace: List.filled(64, .125),
      ),
      loadResearchFusionModel: () async {
        loads++;
        return model;
      },
    );
    Future<VideoCheckinResult> analyze(bool compare) => service.analyze(
      '/cache/video.mp4',
      capturedAt: DateTime(2026, 12, 8),
      cancelled: () => false,
      progress: (_) {},
      compareResearchFusion: compare,
    );

    final standard = await analyze(false);
    expect(loads, 0);
    expect(standard.researchFusionLabel, isNull);
    final research = await analyze(true);
    expect(loads, 1);
    expect(research.researchFusionLabel, 'neutral');
    expect(research.fusion!.emotion, standard.fusion!.emotion);
    expect(research.toJson(), isNot(contains('researchFusionLabel')));
    expect(research.toJson()['emotion'], 'happiness');
    expect(memory.cleaned, 2);
  });
}
