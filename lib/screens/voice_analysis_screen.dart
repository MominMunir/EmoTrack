import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../theme/colors.dart';
import '../widgets/back_top_bar.dart';

class VoiceAnalysisScreen extends StatefulWidget {
  const VoiceAnalysisScreen({super.key});

  @override
  State<VoiceAnalysisScreen> createState() => _VoiceAnalysisScreenState();
}

class _VoiceAnalysisScreenState extends State<VoiceAnalysisScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveformController;
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _playbackPlayer = AudioPlayer();

  bool _isRecording = false;
  Duration _elapsed = Duration.zero;
  Timer? _timer;
  String? _recordPath;
  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();
    _waveformController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _playbackPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _isPlaying = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _playbackPlayer.dispose();
    _recorder.dispose();
    _waveformController.dispose();
    super.dispose();
  }

  Future<void> _startRecording() async {
    final hasPermission = await _recorder.hasPermission();
    if (!hasPermission) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Microphone access is required for voice check-in. Enable it in Settings.',
          ),
          backgroundColor: kSurface2,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/emotrack_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(const RecordConfig(), path: path);
      if (!mounted) return;
      setState(() {
        _isRecording = true;
        _elapsed = Duration.zero;
        _recordPath = path;
      });
      _waveformController.repeat(reverse: true);
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _elapsed += const Duration(seconds: 1));
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not start recording: $e'),
          backgroundColor: kDanger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _stopRecording() async {
    _timer?.cancel();
    _timer = null;
    try {
      final path = await _recorder.stop();
      if (!mounted) return;
      _waveformController.stop();
      _waveformController.reset();
      setState(() {
        _isRecording = false;
        _recordPath = path;
      });
    } catch (e) {
      if (!mounted) return;
      _waveformController.stop();
      _waveformController.reset();
      setState(() => _isRecording = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not stop recording: $e'),
          backgroundColor: kDanger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String get _elapsedLabel {
    final m = _elapsed.inMinutes;
    final s = _elapsed.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _playRecording() async {
    final path = _recordPath;
    if (path == null || _isPlaying) return;
    try {
      await _playbackPlayer.play(DeviceFileSource(path));
      if (mounted) setState(() => _isPlaying = true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not play recording: $e'),
          backgroundColor: kDanger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _stopPlayback() async {
    await _playbackPlayer.stop();
    if (mounted) setState(() => _isPlaying = false);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const BackTopBar(title: 'Voice Check-In'),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  _isRecording ? 'Recording Active' : 'Tap to start recording',
                  style: textTheme.labelLarge?.copyWith(
                    fontSize: 12,
                    letterSpacing: 1.8,
                    fontWeight: FontWeight.w600,
                    color: _isRecording ? kAccent : kText2,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              RepaintBoundary(
                child: _AnimatedWaveform(
                    controller: _waveformController, barCount: 12),
              ),
              const SizedBox(height: 32),
              _RecordStopButton(
                isRecording: _isRecording,
                onTap: _isRecording ? _stopRecording : _startRecording,
              ),
              const SizedBox(height: 10),
              Center(
                child: Text(
                  _isRecording
                      ? 'Tap to stop · $_elapsedLabel'
                      : (_recordPath != null
                          ? 'Last recording: $_elapsedLabel'
                          : 'Tap the button to start'),
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: kText2,
                  ),
                ),
              ),
              if (_recordPath != null && !_isRecording) ...[
                const SizedBox(height: 16),
                _ReplayBar(
                  isPlaying: _isPlaying,
                  onPlay: _playRecording,
                  onStop: _stopPlayback,
                  textTheme: textTheme,
                ),
              ],
              const SizedBox(height: 28),
              Text(
                'Vocal Parameters',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText2,
                ),
              ),
              const SizedBox(height: 10),
              const _VocalParametersCard(),
              const SizedBox(height: 16),
              _XaiBoxVocalInsights(textTheme: textTheme),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnimatedWaveform extends StatelessWidget {
  const _AnimatedWaveform({
    required this.controller,
    this.barCount = 12,
  });

  final AnimationController controller;
  final int barCount;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, child) {
          return _WaveformControllerScope(
            value: controller.value,
            child: child!,
          );
        },
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: List.generate(
            barCount,
            (i) => _WaveformBar(index: i, total: barCount),
          ),
        ),
      ),
    );
  }
}

// Need to pass controller value to bars. Use InheritedWidget or pass in build.
// Simpler: make _AnimatedWaveform a StatefulWidget that has the controller and in build
// uses AnimatedBuilder, then Row of bars that take controller and index.
class _WaveformControllerScope extends InheritedWidget {
  const _WaveformControllerScope({
    required this.value,
    required super.child,
  });

  final double value;

  static double of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_WaveformControllerScope>();
    return scope?.value ?? 0.0;
  }

  @override
  bool updateShouldNotify(_WaveformControllerScope oldWidget) =>
      value != oldWidget.value;
}

class _WaveformBar extends StatelessWidget {
  const _WaveformBar({required this.index, required this.total});

  final int index;
  final int total;

  @override
  Widget build(BuildContext context) {
    final value = _WaveformControllerScope.of(context);
    // Stagger: phase = (value + index/total) % 1.0, scaleY 0.3 + 0.7 * curve(phase)
    final phase = (value + index / total) % 1.0;
    final scaleY = 0.3 + 0.7 * (math.sin(phase * math.pi * 2) + 1) / 2;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          width: 4,
          height: 32 * scaleY,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(2),
            gradient: kGradPrimary,
          ),
        ),
      ),
    );
  }
}

class _RecordStopButton extends StatelessWidget {
  const _RecordStopButton({
    required this.isRecording,
    required this.onTap,
  });

  final bool isRecording;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: kGradPrimary,
            boxShadow: [
              BoxShadow(
                color: kAccent.withOpacity(0.5),
                blurRadius: 24,
                spreadRadius: 2,
              ),
              const BoxShadow(
                color: Color(0x33000000),
                blurRadius: 16,
                offset: Offset(0, 8),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Icon(
            isRecording ? Icons.stop_rounded : Icons.mic_rounded,
            size: 40,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _ReplayBar extends StatelessWidget {
  const _ReplayBar({
    required this.isPlaying,
    required this.onPlay,
    required this.onStop,
    required this.textTheme,
  });

  final bool isPlaying;
  final VoidCallback onPlay;
  final VoidCallback onStop;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: InkWell(
        onTap: isPlaying ? onStop : onPlay,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            color: kSurface2,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: kBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded,
                size: 28,
                color: kAccent3,
              ),
              const SizedBox(width: 10),
              Text(
                isPlaying ? 'Stop playback' : 'Replay recording',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: kText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VocalParametersCard extends StatelessWidget {
  const _VocalParametersCard();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        children: [
          _VocalParameterRow(
            label: 'Pitch',
            value: 0.6,
            valueLabel: 'Medium',
            color: kAccent,
            textTheme: textTheme,
          ),
          const SizedBox(height: 14),
          _VocalParameterRow(
            label: 'Speed',
            value: 0.5,
            valueLabel: 'Moderate',
            color: kAccent3,
            textTheme: textTheme,
          ),
          const SizedBox(height: 14),
          _VocalParameterRow(
            label: 'Pauses',
            value: 0.2,
            valueLabel: '3',
            color: kAccent4,
            textTheme: textTheme,
          ),
          const SizedBox(height: 14),
          _VocalParameterRow(
            label: 'Energy',
            value: 0.75,
            valueLabel: 'High',
            color: kAccent2,
            textTheme: textTheme,
          ),
        ],
      ),
    );
  }
}

class _VocalParameterRow extends StatelessWidget {
  const _VocalParameterRow({
    required this.label,
    required this.value,
    required this.valueLabel,
    required this.color,
    required this.textTheme,
  });

  final String label;
  final double value;
  final String valueLabel;
  final Color color;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 64,
          child: Text(
            label,
            style: textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: kText2,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: value,
              backgroundColor: kSurface3,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          valueLabel,
          style: textTheme.bodySmall?.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: kText,
          ),
        ),
      ],
    );
  }
}

class _XaiBoxVocalInsights extends StatelessWidget {
  const _XaiBoxVocalInsights({required this.textTheme});

  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: kGradTeal,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kAccent3.withOpacity(0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('🔍', style: TextStyle(fontSize: 20)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Vocal insights',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                RichText(
                  text: TextSpan(
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      color: kText,
                    ),
                    children: [
                      const TextSpan(
                        text: 'Steady pace and ',
                      ),
                      TextSpan(
                        text: 'moderate pitch',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: kAccent4,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      const TextSpan(
                        text: ' suggest you’re relatively calm. A few ',
                      ),
                      TextSpan(
                        text: 'pauses',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: kAccent4,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      const TextSpan(
                        text: ' may indicate you’re choosing your words carefully.',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
