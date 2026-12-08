import 'dart:convert';
import 'package:EmoTrack/services/evaluation_export_service.dart';
import 'package:EmoTrack/services/video_checkin_service.dart';
import 'package:EmoTrack/widgets/face_crop_preview_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final bytes = Uint8List.fromList(
    img.encodeJpg(img.Image(width: 16, height: 16)),
  );
  FaceCropPreview preview(int ms, String status) => FaceCropPreview(
    bytes: bytes,
    timeMs: ms,
    status: status,
    scores: {'happy': .4, 'sad': .35, 'fear': .25},
    quality: {'mean_brightness': 120},
  );
  final result = VideoCheckinResult(
    capturedAt: DateTime.utc(2026, 10, 8),
    durationMs: 25000,
    evidence: [],
    warnings: [List.filled(40000, 'x').join()],
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(
    () => messenger.setMockMethodCallHandler(
      EvaluationExportService.channel,
      null,
    ),
  );

  test(
    'crop samples retain bounded first/latest accepted/latest rejected examples',
    () {
      final diagnostics = FaceAnalysisDiagnostics();
      for (var n = 0; n < 100; n++) {
        diagnostics.addPreview(
          preview(n * 1000, n.isEven ? 'accepted' : 'low_confidence'),
        );
      }
      expect(diagnostics.previews.map((p) => p.timeMs), [0, 98000, 99000]);
      expect(diagnostics.previews.length, 3);
    },
  );
  test('crop image bytes never enter serialized diagnostics or check-in', () {
    final diagnostics = FaceAnalysisDiagnostics()
      ..addPreview(preview(0, 'low_confidence'));
    final json = diagnostics.toJson();
    final sample = (json['cropSamples'] as List).single as Map;
    expect(sample['imageIncluded'], false);
    expect(sample.containsKey('bytes'), false);
    expect(sample['scores']['happy'], .4);
    expect(jsonEncode(json), isNot(contains(base64Encode(bytes))));
  });
  test(
    'full JSON is passed intact to native save dialog, beyond typical pasted length',
    () async {
      MethodCall? request;
      messenger.setMockMethodCallHandler(EvaluationExportService.channel, (
        call,
      ) async {
        request = call;
        return true;
      });
      expect(
        await EvaluationExportService(supported: () => true).save(result),
        true,
      );
      expect(request!.method, 'saveJson');
      final args = request!.arguments as Map;
      expect(args['filename'], matches(RegExp(r'^emotrack_\d+\.json$')));
      final content = args['content'] as String;
      expect(content.length, greaterThan(40000));
      final decoded = jsonDecode(content) as Map;
      expect(decoded['warnings'], result.warnings);
      expect(decoded.containsKey('evaluationComparisons'), true);
    },
  );
  test('invalid diagnostic numbers cannot break JSON export', () {
    final sample = FaceCropPreview(
      bytes: bytes,
      timeMs: 0,
      status: 'invalid_distribution',
      scores: {'happy': double.nan},
      quality: {'yaw_deg': double.infinity},
    );
    final json = jsonDecode(jsonEncode(sample.toJson())) as Map;
    expect(json['scores']['happy'], isNull);
    expect(json['quality']['yaw_deg'], isNull);
  });
  test('cancelled picker is not reported as a saved file', () async {
    messenger.setMockMethodCallHandler(
      EvaluationExportService.channel,
      (_) async => false,
    );
    expect(
      await EvaluationExportService(supported: () => true).save(result),
      false,
    );
  });
  test('native write failures propagate for a useful retry message', () async {
    messenger.setMockMethodCallHandler(
      EvaluationExportService.channel,
      (_) async => throw PlatformException(code: 'EXPORT_FAILED'),
    );
    await expectLater(
      EvaluationExportService(supported: () => true).save(result),
      throwsA(isA<PlatformException>()),
    );
  });
  test('unsupported platforms never invoke native export', () async {
    var called = false;
    messenger.setMockMethodCallHandler(EvaluationExportService.channel, (
      _,
    ) async {
      called = true;
      return true;
    });
    await expectLater(
      EvaluationExportService(supported: () => false).save(result),
      throwsUnsupportedError,
    );
    expect(called, false);
  });
  testWidgets(
    'crop preview shows actual image and uncertain per-frame predictions',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FaceCropPreviewPanel(
                previews: [preview(1000, 'low_confidence')],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('1.0s · low confidence'), findsOneWidget);
      expect(find.textContaining('happy: 40.0%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('no crops has an explicit explanation rather than a stale face', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: FaceCropPreviewPanel(previews: [])),
      ),
    );
    expect(find.byType(Image), findsNothing);
    expect(find.textContaining('No crop available yet'), findsOneWidget);
  });
}
