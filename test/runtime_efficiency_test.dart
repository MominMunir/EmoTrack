import 'dart:async';
import 'dart:io';

import 'package:EmoTrack/emotion_classifier.dart';
import 'package:EmoTrack/models/cbt_models.dart';
import 'package:EmoTrack/services/text_emotion_runtime.dart';
import 'package:EmoTrack/vision/emotion_classifier.dart' as vision;
import 'package:EmoTrack/vision/face_cropper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;

class _TextClassifier extends EmotionClassifier {
  final gate = Completer<void>();
  final firstEntered = Completer<void>();
  final calls = <String>[];
  bool failFirstInit = false;
  int loads = 0;

  @override
  Future<void> init() async {
    loads++;
    if (failFirstInit && loads == 1) throw StateError('Unavailable asset');
  }

  @override
  Future<EmotionResult> classifyAsync(String text) async {
    calls.add(text);
    if (text == 'first') {
      firstEntered.complete();
      await gate.future;
    }
    if (text == 'failure') throw StateError('Failed inference');
    return EmotionResult(label: text, confidence: 1, allScores: {text: 1});
  }

  @override
  Future<EmotionResult> classifyTranscript(
    String text, {
    bool Function()? cancelled,
  }) => classifyAsync(text);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'text runtime initializes once and never overlaps typed and transcript requests',
    () async {
      final fake = _TextClassifier();
      final runtime = TextEmotionRuntime(classifier: fake);
      await Future.wait([runtime.init(), runtime.init()]);
      final first = runtime.classify('first');
      await fake.firstEntered.future;
      final second = runtime.classify('second', transcript: true);
      await Future<void>.delayed(Duration.zero);
      expect(fake.calls, ['first']);
      fake.gate.complete();
      expect((await first).label, 'first');
      expect((await second).label, 'second');
      expect(fake.loads, 1);
      expect(fake.calls, ['first', 'second']);
    },
  );

  test(
    'text runtime retries a failed load and survives inference errors and cancellation',
    () async {
      final fake = _TextClassifier()..failFirstInit = true;
      final runtime = TextEmotionRuntime(classifier: fake);
      await expectLater(runtime.classify('unavailable'), throwsStateError);
      await expectLater(runtime.classify('failure'), throwsStateError);
      await expectLater(
        runtime.classify('cancelled', cancelled: () => true),
        throwsStateError,
      );
      expect((await runtime.classify('available')).label, 'available');
      expect(fake.loads, 2);
      expect(fake.calls, ['failure', 'available']);
    },
  );

  test(
    'known-face crop chooses the largest box without calling ML Kit',
    () async {
      final dir = await Directory.systemTemp.createTemp('emotrack-crop-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/sample.jpg');
      await file.writeAsBytes(
        img.encodeJpg(img.Image(width: 200, height: 160)),
      );
      const channel = MethodChannel('google_mlkit_face_detector');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var nativeCalls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        nativeCalls++;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final cropper = FaceCropper();
      Face face(Rect box, double yaw) => Face(
        boundingBox: box,
        landmarks: {},
        contours: {},
        headEulerAngleY: yaw,
      );
      final result = await cropper.cropFromDetectedFaces(file.path, [
        face(const Rect.fromLTWH(0, 0, 30, 30), 0),
        face(const Rect.fromLTWH(50, 20, 80, 70), 12),
      ]);
      expect(result.faceCount, 2);
      expect(result.cropSizePx, 112);
      expect(result.quality, isNotNull);
      final fallback = await cropper.cropFromDetectedFaces(file.path, []);
      expect(fallback.faceFound, isFalse);
      expect(fallback.cropSizePx, 160);
      cropper.dispose();
      expect(nativeCalls, 0);
    },
  );

  test(
    'worker normalization and horizontal flip match reference pixel math',
    () async {
      final image = img.Image(width: 4, height: 2);
      image.setPixelRgb(0, 0, 250, 50, 80);
      image.setPixelRgb(3, 1, 30, 200, 150);
      final jpeg = Uint8List.fromList(img.encodeJpg(image));
      final expected = img.copyResize(
        img.decodeImage(jpeg)!,
        width: 260,
        height: 260,
        interpolation: img.Interpolation.linear,
      );
      final actual = await vision.prepareFaceInput(jpeg, flip: true);
      const means = [.485, .456, .406];
      const deviations = [.229, .224, .225];
      for (final (x, y) in [(0, 0), (259, 259), (53, 144), (190, 50)]) {
        final pixel = expected.getPixel(x, y);
        final channels = [
          pixel.rNormalized,
          pixel.gNormalized,
          pixel.bNormalized,
        ];
        for (var c = 0; c < 3; c++) {
          final offset = c * 260 * 260 + y * 260;
          final value = (channels[c] - means[c]) / deviations[c];
          expect(actual.base[offset + x], closeTo(value, 1e-6));
          expect(actual.flipped![offset + 259 - x], actual.base[offset + x]);
        }
      }
      expect(
        (await vision.prepareFaceInput(jpeg, flip: false)).flipped,
        isNull,
      );
    },
  );

  test(
    'PNG worker preserves zero/negative tiles and applies only positive red overlay',
    () async {
      final resized = img.Image(width: 260, height: 260);
      img.fill(resized, color: img.ColorRgb8(100, 120, 140));
      final drops = List<double>.filled(25, 0)
        ..[0] = .2
        ..[1] = -.3;
      final overlay = img.decodePng(
        await vision.encodeFaceHeatmap(resized, drops, .2),
      )!;
      expect((overlay.width, overlay.height), (260, 260));
      expect(overlay.getPixel(1, 1).r, (100 * .35 + 255 * .65).toInt());
      expect(overlay.getPixel(1, 1).g, (120 * .35).toInt());
      expect(overlay.getPixel(52, 2).r, 100);
      expect(overlay.getPixel(259, 259).b, 140);
      expect(resized.getPixel(1, 1).r, 100);
    },
  );

  test(
    'highlight spans preserve UTF-16 offsets and only match complete words',
    () {
      const text = '🙂 Sad, sadness; SAD.';
      final hits = HighlightedToken.find(text, {
        'sad': .5,
        'sadness': double.nan,
      }).toList();
      expect(hits.map((hit) => text.substring(hit.start, hit.end)), [
        'Sad',
        'SAD',
      ]);
      expect(hits.first.start, 3);
    },
  );
}
