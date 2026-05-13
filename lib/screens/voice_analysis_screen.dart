import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../models/cbt_models.dart';
import '../theme/colors.dart';
import '../widgets/back_top_bar.dart';
import '../config/api_config.dart';
import '../services/emotion_state_service.dart';

// Reuse the centralized base URL from config/api_config.dart
final String _kVoiceApiBase = kApiBaseUrl;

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

  // Voice emotion analysis state
  VoiceEmotionResult? _voiceResult;
  bool _isAnalyzing = false;
  String? _analyzeError;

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
          '${dir.path}/emotrack_${DateTime.now().millisecondsSinceEpoch}.wav';
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: path,
      );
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
        // Clear any previous result so the loading indicator shows fresh
        _voiceResult = null;
        _analyzeError = null;
      });
      if (path != null) _analyzeAudio(path);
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

  Future<void> _analyzeAudio(String audioPath) async {
    setState(() {
      _isAnalyzing = true;
      _analyzeError = null;
    });
    try {
      final uri = Uri.parse('$_kVoiceApiBase/voice/emotion');
      final request = http.MultipartRequest('POST', uri)
        ..files.add(await http.MultipartFile.fromPath('audio', audioPath));

      final streamed = await request.send().timeout(const Duration(seconds: 60));
      final body = await streamed.stream.bytesToString();

      if (!mounted) return;
      if (streamed.statusCode == 200) {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        setState(() {
          _voiceResult = VoiceEmotionResult.fromJson(decoded);
          _isAnalyzing = false;
        });
        EmotionStateService.instance.captureVoiceEmotion(_voiceResult!);
      } else {
        final msg = (jsonDecode(body) as Map?)?['error'] ?? 'Server error ${streamed.statusCode}';
        setState(() {
          _isAnalyzing = false;
          _analyzeError = msg.toString();
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isAnalyzing = false;
        _analyzeError = 'Could not reach backend: $e';
      });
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

  String _statusLabel() {
    if (_isRecording) return 'Recording Active';
    if (_isAnalyzing) return 'Analysing…';
    if (_voiceResult != null) return 'Analysis complete';
    if (_analyzeError != null) return 'Analysis failed';
    return 'Tap to start recording';
  }

  Color _statusColor() {
    if (_isRecording) return kAccent;
    if (_isAnalyzing) return kAccent3;
    if (_voiceResult != null) return kAccent2;
    if (_analyzeError != null) return kDanger;
    return kText2;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return PopScope(
      // When user presses hardware back, still return whatever result we have
      onPopInvokedWithResult: (didPop, _) {},
      child: Scaffold(
        backgroundColor: kBg,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BackTopBar(
                  title: 'Voice Check-In',
                  onBack: () => Navigator.of(context).pop(_voiceResult),
                ),
                const SizedBox(height: 16),
                Center(
                  child: Text(
                    _statusLabel(),
                    style: textTheme.labelLarge?.copyWith(
                      fontSize: 12,
                      letterSpacing: 1.8,
                      fontWeight: FontWeight.w600,
                      color: _statusColor(),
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
                // ── Dynamic results section ───────────────────────────────
                if (_isAnalyzing) ...[
                  _AnalysingCard(textTheme: textTheme),
                ] else if (_voiceResult != null) ...[
                  Text(
                    'Detected Emotion',
                    style: textTheme.titleSmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: kText2,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _EmotionResultCard(result: _voiceResult!, textTheme: textTheme),
                  if (_voiceResult!.hasTranscript) ...[
                    const SizedBox(height: 16),
                    _TranscriptCard(
                      transcript: _voiceResult!.transcript,
                      textTheme: textTheme,
                    ),
                  ],
                  if (_voiceResult!.hasAcousticFeatures) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Vocal Parameters',
                      style: textTheme.titleSmall?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kText2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _AcousticFeaturesCard(
                      features: _voiceResult!.acousticFeatures!,
                      textTheme: textTheme,
                    ),
                  ],
                  const SizedBox(height: 16),
                  _VocalInsightBox(result: _voiceResult!, textTheme: textTheme),
                  const SizedBox(height: 24),
                  _UseResultButton(
                    result: _voiceResult!,
                    onUse: () => Navigator.of(context).pop(_voiceResult),
                  ),
                ] else if (_analyzeError != null) ...[
                  _ErrorBox(
                    error: _analyzeError!,
                    textTheme: textTheme,
                    onRetry: () {
                      final p = _recordPath;
                      if (p != null) _analyzeAudio(p);
                    },
                  ),
                ] else ...[
                  // Before any recording — static placeholder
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Emotion emoji helpers ──────────────────────────────────────────────────────

String _emotionEmoji(String emotion) {
  switch (emotion.toLowerCase()) {
    case 'angry':   return '😠';
    case 'disgust': return '🤢';
    case 'fear':    return '😨';
    case 'happy':   return '😊';
    case 'neutral': return '😐';
    case 'sad':     return '😔';
    case 'surprise':return '😲';
    default:        return '🎙';
  }
}

Color _emotionColor(String emotion) {
  switch (emotion.toLowerCase()) {
    case 'angry':   return const Color(0xFFEF5350);
    case 'disgust': return const Color(0xFF8D6E63);
    case 'fear':    return const Color(0xFFAB47BC);
    case 'happy':   return const Color(0xFF66BB6A);
    case 'neutral': return const Color(0xFF78909C);
    case 'sad':     return const Color(0xFF42A5F5);
    case 'surprise':return const Color(0xFFFFCA28);
    default:        return kAccent;
  }
}

String _emotionInsight(String emotion, double confidence) {
  final pct = (confidence * 100).toStringAsFixed(0);
  switch (emotion.toLowerCase()) {
    case 'happy':
      return 'Your voice carries a positive, upbeat quality ($pct % confident). '
          'Elevated pitch variability and energy suggest genuine cheerfulness.';
    case 'sad':
      return 'A slower pace and lower energy in your voice indicate sadness '
          '($pct % confident). Flat intonation is a common vocal marker.';
    case 'angry':
      return 'Increased vocal tension and higher energy point to anger '
          '($pct % confident). Short, clipped syllables often accompany this state.';
    case 'fear':
      return 'Tremors in vocal energy and a slightly faster rate suggest fear '
          '($pct % confident). Breathing patterns also tend to shorten under stress.';
    case 'disgust':
      return 'A lowered, tense vocal quality reflects disgust ($pct % confident). '
          'The model picked up on characteristic downward intonation patterns.';
    case 'surprise':
      return 'A sharp rise in pitch and energy suggests surprise '
          '($pct % confident). Sudden changes in prosody are a key indicator.';
    case 'neutral':
    default:
      return 'Your voice is measured and calm ($pct % confident). '
          'Steady pitch and moderate energy indicate a balanced emotional state.';
  }
}

// ── New dynamic widgets ────────────────────────────────────────────────────────

class _TranscriptCard extends StatelessWidget {
  const _TranscriptCard({
    required this.transcript,
    required this.textTheme,
  });

  final String transcript;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.record_voice_over_rounded,
                  size: 16, color: kAccent3),
              const SizedBox(width: 6),
              Text(
                'What you said',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8,
                  color: kAccent3,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            transcript,
            style: textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              color: kText,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _AcousticFeaturesCard extends StatelessWidget {
  const _AcousticFeaturesCard({
    required this.features,
    required this.textTheme,
  });

  final AcousticFeatures features;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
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
            value: features.pitchNorm,
            valueLabel: features.pitchLabel,
            color: kAccent,
            textTheme: textTheme,
          ),
          const SizedBox(height: 14),
          _VocalParameterRow(
            label: 'Speed',
            value: features.speechRateNorm,
            valueLabel: features.speechRateLabel,
            color: kAccent3,
            textTheme: textTheme,
          ),
          const SizedBox(height: 14),
          _VocalParameterRow(
            label: 'Pauses',
            value: features.pausesNorm,
            valueLabel: features.pauseLabel,
            color: kAccent4,
            textTheme: textTheme,
          ),
          const SizedBox(height: 14),
          _VocalParameterRow(
            label: 'Energy',
            value: features.energyNorm,
            valueLabel: features.energyLabel,
            color: kAccent2,
            textTheme: textTheme,
          ),
        ],
      ),
    );
  }
}

class _AnalysingCard extends StatelessWidget {
  const _AnalysingCard({required this.textTheme});
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        children: [
          const CircularProgressIndicator(color: kAccent3),
          const SizedBox(height: 16),
          Text(
            'Analysing voice…',
            style: textTheme.titleSmall?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: kText,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Transcribing speech · detecting vocal emotion',
            style: textTheme.bodySmall?.copyWith(fontSize: 12, color: kText2),
          ),
        ],
      ),
    );
  }
}

class _EmotionResultCard extends StatelessWidget {
  const _EmotionResultCard({
    required this.result,
    required this.textTheme,
  });

  final VoiceEmotionResult result;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    final color = _emotionColor(result.emotion);

    // Sort scores descending for display
    final sorted = result.allScores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top emotion headline
          Row(
            children: [
              Text(_emotionEmoji(result.emotion),
                  style: const TextStyle(fontSize: 36)),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    result.displayLabel,
                    style: textTheme.titleMedium?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                  Text(
                    '${(result.confidence * 100).toStringAsFixed(1)} % confidence',
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      color: kText2,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Confidence bar for top emotion
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: result.confidence,
              minHeight: 8,
              backgroundColor: kSurface3,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'All scores',
            style: textTheme.bodySmall?.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
              color: kText2,
            ),
          ),
          const SizedBox(height: 10),
          ...sorted.map(
            (e) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _VocalParameterRow(
                label: e.key[0].toUpperCase() + e.key.substring(1),
                value: e.value,
                valueLabel: '${(e.value * 100).toStringAsFixed(0)}%',
                color: _emotionColor(e.key),
                textTheme: textTheme,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VocalInsightBox extends StatelessWidget {
  const _VocalInsightBox({required this.result, required this.textTheme});

  final VoiceEmotionResult result;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: kGradTeal,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kAccent3.withValues(alpha: 0.4)),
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
                Text(
                  _emotionInsight(result.emotion, result.confidence),
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: kText,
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

class _UseResultButton extends StatelessWidget {
  const _UseResultButton({required this.result, required this.onUse});

  final VoiceEmotionResult result;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return GestureDetector(
      onTap: onUse,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          gradient: kGradPrimary,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: kAccent.withValues(alpha: 0.4),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: Text(
          'Use this result  →',
          style: textTheme.titleSmall?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({
    required this.error,
    required this.textTheme,
    required this.onRetry,
  });

  final String error;
  final TextTheme textTheme;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kDanger.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.error_outline_rounded, color: kDanger, size: 20),
              const SizedBox(width: 8),
              Text(
                'Analysis failed',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kDanger,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            error,
            style: textTheme.bodySmall?.copyWith(fontSize: 12, color: kText2),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: onRetry,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: kSurface3,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kBorder),
              ),
              child: Text(
                'Retry',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Animated waveform ─────────────────────────────────────────────────────────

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
                color: kAccent.withValues(alpha: 0.5),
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
        border: Border.all(color: kAccent3.withValues(alpha: 0.4)),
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
