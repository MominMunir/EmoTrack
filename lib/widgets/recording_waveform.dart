import 'package:flutter/material.dart';

import '../services/recording_waveform_controller.dart';
import '../theme/colors.dart';

class RecordingWaveform extends StatelessWidget {
  const RecordingWaveform({super.key, required this.controller});

  final RecordingWaveformController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final caption = controller.unavailable
            ? 'Microphone level unavailable'
            : controller.isRecording
            ? controller.dbfs == null
                  ? 'Waiting for microphone levels…'
                  : 'Live microphone level · ${controller.dbfs!.toStringAsFixed(0)} dBFS'
            : controller.samples.isEmpty
            ? 'Start recording to see your voice waveform'
            : 'Recent microphone levels';
        return Column(
          children: [
            Semantics(
              label: 'Measured microphone level history',
              child: SizedBox(
                height: 80,
                width: double.infinity,
                child: CustomPaint(
                  painter: MicrophoneWaveformPainter(controller.samples),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              caption,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: kText2),
            ),
          ],
        );
      },
    );
  }
}

/// Symmetric bars visualize sampled dBFS envelopes, not invented audio oscillations.
class MicrophoneWaveformPainter extends CustomPainter {
  MicrophoneWaveformPainter(this.samples);

  final List<double> samples;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.height / 2;
    canvas.drawLine(
      Offset(0, center),
      Offset(size.width, center),
      Paint()..color = kBorder,
    );
    final paint = Paint()
      ..shader = kGradPrimary.createShader(Offset.zero & size);
    final spacing = size.width / RecordingWaveformController.sampleCount;
    final padding = RecordingWaveformController.sampleCount - samples.length;
    for (var i = 0; i < samples.length; i++) {
      final level = samples[i].isFinite ? samples[i].clamp(0.0, 1.0) : 0.0;
      final height = 2 + level * (size.height - 4);
      final x = (padding + i + .5) * spacing;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(x, center),
            width: spacing * .55,
            height: height,
          ),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(MicrophoneWaveformPainter oldDelegate) => true;
}
