import 'package:EmoTrack/emotion_classifier.dart';
import 'package:EmoTrack/models/multimodal_models.dart';
import 'package:EmoTrack/screens/multimodal_fusion_screen.dart';
import 'package:EmoTrack/services/account_service.dart';
import 'package:EmoTrack/services/emotion_state_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester tester, Size size, double scale) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(size: size, textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: const MultimodalFusionScreen(),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AccountService.instance.useLocalStoreForTesting(
      await SharedPreferences.getInstance(),
    );
    EmotionStateService.instance.clear();
  });

  test('signal age follows the five-minute fusion window', () {
    final now = DateTime(2026, 12, 10, 10);
    expect(signalAge(null, now), 'Not collected');
    expect(signalAge(now, now), 'Collected just now');
    expect(
      signalAge(now.subtract(const Duration(minutes: 3)), now),
      'Collected 3 min ago',
    );
    expect(
      signalAge(now.subtract(const Duration(minutes: 6)), now),
      'Expired, collect again',
    );
  });

  test('saved report times are readable and bad values are kept', () {
    expect(readableTime('not a date'), 'not a date');
    expect(readableTime('2026-12-10T10:05:30'), '2026-12-10 10:05');
  });

  testWidgets('empty screen shows clear entry points and empty states', (
    tester,
  ) async {
    await _pump(tester, const Size(412, 1400), 1);
    expect(find.text('Video check-in'), findsOneWidget);
    expect(find.text('Record a video check-in'), findsOneWidget);
    expect(find.text('Upload a video (up to 35 seconds)'), findsOneWidget);
    expect(find.text('Not collected'), findsNWidgets(4));
    expect(find.text('Movement only, not an emotion'), findsOneWidget);
    expect(find.textContaining('No combined result yet'), findsOneWidget);
    expect(find.textContaining('No saved fusion reports yet'), findsOneWidget);
    expect(find.byTooltip('Refresh combined result'), findsOneWidget);
    await _dispose(tester);
  });

  testWidgets('collected evidence shows status and a combined result', (
    tester,
  ) async {
    EmotionStateService.instance.captureTextEmotion(
      const EmotionResult(
        label: 'sadness',
        confidence: .8,
        allScores: {'sadness': .8, 'joy': .2},
      ),
      saveToHistory: false,
    );
    await _pump(tester, const Size(412, 1600), 1);
    expect(find.text('Collected just now'), findsOneWidget);
    expect(find.text('Not collected'), findsNWidgets(3));
    expect(find.text('Text analysis'), findsOneWidget);
    expect(find.text('Save Fusion Report'), findsOneWidget);
    await _dispose(tester);
  });

  testWidgets('fits a 320 pixel screen with large text', (tester) async {
    await _pump(tester, const Size(320, 2400), 1.6);
    expect(tester.takeException(), isNull);
    expect(find.text('Eye & head'), findsOneWidget);
    await _dispose(tester);
  });

  test('model wording does not call head orientation gaze tracking', () {
    final signal = BehavioralSignal(
      capturedAt: DateTime(2026),
      durationSeconds: 10,
      sampleCount: 10,
      facePresence: 1,
      attentionScore: 1,
      gazeDirection: 'center',
      pitch: 0,
      yaw: 0,
      roll: 0,
      blinkCount: 0,
      nodCount: 0,
      shakeCount: 0,
    );
    expect(signal.observations.first, contains('not eye tracking'));
  });
}
