import 'dart:async';

import 'package:EmoTrack/services/recording_waveform_controller.dart';
import 'package:EmoTrack/widgets/recording_waveform.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('measured dBFS maps quiet and loud input without invented values', () {
    expect(microphoneLevel(-160), 0);
    expect(microphoneLevel(-60), 0);
    expect(microphoneLevel(-30), .5);
    expect(microphoneLevel(0), 1);
    expect(microphoneLevel(10), 1);
    expect(microphoneLevel(double.negativeInfinity), 0);
    expect(microphoneLevel(double.nan), 0);
  });

  testWidgets('waveform follows input and preserves bounded history on stop', (
    tester,
  ) async {
    final controller = RecordingWaveformController();
    addTearDown(controller.dispose);
    var amplitude = -55.0;
    controller.start(() async => amplitude);
    await tester.pump();
    final quiet = controller.samples.last;
    amplitude = -10;
    await tester.pump(RecordingWaveformController.interval);
    expect(controller.samples.last, greaterThan(quiet));
    for (var i = 0; i < 70; i++) {
      await tester.pump(RecordingWaveformController.interval);
    }
    expect(controller.samples, hasLength(60));
    controller.stop();
    final frozen = controller.samples;
    await tester.pump(const Duration(seconds: 1));
    expect(controller.samples, frozen);
    expect(controller.isRecording, false);
    controller.start(() async => -60);
    await tester.pump();
    expect(controller.samples, [0]);
    controller.stop();
  });

  testWidgets('measurement error stops polling without invented bars', (
    tester,
  ) async {
    final controller = RecordingWaveformController();
    addTearDown(controller.dispose);
    var calls = 0;
    controller.start(() async {
      calls++;
      throw StateError('Microphone levels unavailable');
    });
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(controller.unavailable, true);
    expect(controller.isRecording, true); // Audio recording is independent.
    expect(controller.samples, isEmpty);
    expect(calls, 1);
    controller.stop();
  });

  testWidgets('invalid measurement is unavailable rather than loud input', (
    tester,
  ) async {
    final controller = RecordingWaveformController();
    addTearDown(controller.dispose);
    controller.start(() async => double.nan);
    await tester.pump();
    expect(controller.unavailable, true);
    expect(controller.samples, isEmpty);
    controller.stop();
  });

  testWidgets('late readings cannot update a stopped or restarted recording', (
    tester,
  ) async {
    final controller = RecordingWaveformController();
    addTearDown(controller.dispose);
    final oldReading = Completer<double>();
    controller.start(() => oldReading.future);
    controller.stop();
    controller.start(() async => -45);
    oldReading.complete(-5);
    await tester.pump();
    expect(controller.samples, isEmpty);
    await tester.pump(RecordingWaveformController.interval);
    expect(controller.samples, [.25]);
    controller.stop();
  });

  testWidgets('no overlapping microphone polls or callbacks after dispose', (
    tester,
  ) async {
    final controller = RecordingWaveformController();
    final reading = Completer<double>();
    var calls = 0;
    controller.start(() {
      calls++;
      return reading.future;
    });
    await tester.pump(const Duration(seconds: 1));
    expect(calls, 1);
    controller.dispose();
    reading.complete(-10);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('widget shows idle, live, frozen and unavailable states', (
    tester,
  ) async {
    final controller = RecordingWaveformController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RecordingWaveform(controller: controller)),
      ),
    );
    expect(
      find.text('Start recording to see your voice waveform'),
      findsOneWidget,
    );
    controller.start(() async => -24);
    await tester.pump();
    expect(find.text('Live microphone level · -24 dBFS'), findsOneWidget);
    controller.stop();
    await tester.pump();
    expect(
      find.text('Recent microphone levels'),
      findsOneWidget,
    );
    controller.start(() async => throw StateError('Unavailable'));
    await tester.pump();
    expect(find.text('Microphone level unavailable'), findsOneWidget);
    controller.stop();
    await tester.pumpWidget(const SizedBox());
  });
}
