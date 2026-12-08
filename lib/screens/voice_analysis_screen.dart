import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import '../services/account_service.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../models/cbt_models.dart';
import '../theme/colors.dart';
import '../widgets/back_top_bar.dart';
import '../config/api_config.dart';
import '../services/emotion_state_service.dart';
import '../services/backend_auth_headers.dart';
import '../services/recording_waveform_controller.dart';
import '../widgets/recording_waveform.dart';

// Reuse the centralized base URL from config/api_config.dart
final String _kVoiceApiBase = normalizedApiBaseUrl(kApiBaseUrl);

class VoiceAnalysisScreen extends StatefulWidget {
  const VoiceAnalysisScreen({super.key, this.saveToHistory = true});

  final bool saveToHistory;

  @override
  State<VoiceAnalysisScreen> createState() => _VoiceAnalysisScreenState();
}

class _VoiceAnalysisScreenState extends State<VoiceAnalysisScreen> {
  final RecordingWaveformController _waveformController =
      RecordingWaveformController();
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
  bool _changingRecording = false;
  http.Client? _analysisClient;
  String? _analyzeError;

  @override
  void initState() {
    super.initState();
    _playbackPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _isPlaying = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _analysisClient?.close();
    _playbackPlayer.dispose();
    _waveformController.dispose();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _startRecording() async {
    if (_isAnalyzing || _changingRecording || _isRecording) return;
    if (AccountService.instance.profile['voiceEnabled'] == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enable voice analysis in Profile first.'),
        ),
      );
      return;
    }
    _changingRecording = true;
    try {
      await _stopPlayback();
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
        if (!mounted) {
          await _recorder.stop();
          return;
        }
        setState(() {
          _isRecording = true;
          _elapsed = Duration.zero;
          _recordPath = path;
          _voiceResult = null;
          _analyzeError = null;
        });
        EmotionStateService.instance.invalidateVoiceEvidence();
        _waveformController.start(() async {
          final amplitude = await _recorder.getAmplitude();
          return amplitude.current;
        });
        _timer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted) return;
          setState(() => _elapsed += const Duration(seconds: 1));
          if (_elapsed.inSeconds >= 30) unawaited(_stopRecording());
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
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Microphone could not be opened: $e')),
        );
      }
    } finally {
      _changingRecording = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _stopRecording() async {
    if (_changingRecording || !_isRecording) return;
    _changingRecording = true;
    _timer?.cancel();
    _timer = null;
    _waveformController.stop();
    try {
      final path = await _recorder.stop();
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _recordPath = path;
        // Clear any previous result so the loading indicator shows fresh
        _voiceResult = null;
        _analyzeError = null;
      });
      if (path != null) unawaited(_analyzeAudio(path));
    } catch (e) {
      if (!mounted) return;
      setState(() => _isRecording = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not stop recording: $e'),
          backgroundColor: kDanger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      _changingRecording = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _analyzeAudio(String audioPath) async {
    if (_isAnalyzing || !mounted) return;
    EmotionStateService.instance.invalidateVoiceEvidence();
    setState(() {
      _isAnalyzing = true;
      _analyzeError = null;
    });
    final client = http.Client();
    _analysisClient = client;
    try {
      final uri = Uri.parse('$_kVoiceApiBase/voice/emotion');
      final request = http.MultipartRequest('POST', uri)
        ..files.add(await http.MultipartFile.fromPath('audio', audioPath));
      request.headers.addAll(await backendAuthHeaders(uri));

      final response = await (() async {
        final streamed = await client.send(request);
        return http.Response.fromStream(streamed);
      })().timeout(const Duration(seconds: 120));
      final body = response.body;

      if (!mounted) return;
      if (response.statusCode == 200) {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        setState(() {
          _voiceResult = VoiceEmotionResult.fromJson(decoded);
          _isAnalyzing = false;
        });
        EmotionStateService.instance.captureVoiceEmotion(
          _voiceResult!,
          saveToHistory: widget.saveToHistory,
        );
      } else {
        String msg = 'Server error ${response.statusCode}. Please retry.';
        try {
          msg = ((jsonDecode(body) as Map?)?['error'] ?? msg).toString();
        } catch (_) {
          /* non-JSON error */
        }
        setState(() {
          _isAnalyzing = false;
          _analyzeError = msg.toString();
        });
      }
    } catch (e) {
      EmotionStateService.instance.invalidateVoiceEvidence();
      if (!mounted) return;
      setState(() {
        _isAnalyzing = false;
        _analyzeError = e is BackendSignInException
            ? e.message
            : 'Could not reach backend: $e';
      });
    } finally {
      client.close();
      if (_analysisClient == client) _analysisClient = null;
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
                  child: RecordingWaveform(controller: _waveformController),
                ),
                const SizedBox(height: 32),
                _RecordStopButton(
                  isRecording: _isRecording,
                  onTap: _isAnalyzing || _changingRecording
                      ? null
                      : (_isRecording ? _stopRecording : _startRecording),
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
                    'Vocal expression estimate',
                    style: textTheme.titleSmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: kText2,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _EmotionResultCard(
                    result: _voiceResult!,
                    textTheme: textTheme,
                  ),
                  if (_voiceResult!.hasTranscript) ...[
                    const SizedBox(height: 16),
                    _TranscriptCard(
                      transcript: _voiceResult!.transcript,
                      textTheme: textTheme,
                    ),
                  ],
                  if (_voiceResult!.hasAcousticFeatures) ...[
                    ExpansionTile(
                      title: const Text('Recording measurements (debug)'),
                      children: [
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
                  // Do not display invented measurements before a recording.
                  Text(
                    'Vocal Parameters',
                    style: textTheme.titleSmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: kText2,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'No measurements yet. Speak naturally for 5–15 seconds in a quiet room. Recording stops at 30 seconds.',
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Voice and facial expressions are supporting clues. Your own mood check-in takes priority.',
                  ),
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
    case 'angry':
      return '😠';
    case 'disgust':
      return '🤢';
    case 'fear':
      return '😨';
    case 'happy':
      return '😊';
    case 'neutral':
      return '😐';
    case 'sad':
      return '😔';
    case 'surprise':
      return '😲';
    default:
      return '🎙';
  }
}

Color _emotionColor(String emotion) {
  switch (emotion.toLowerCase()) {
    case 'angry':
      return const Color(0xFFEF5350);
    case 'disgust':
      return const Color(0xFF8D6E63);
    case 'fear':
      return const Color(0xFFAB47BC);
    case 'happy':
      return const Color(0xFF66BB6A);
    case 'neutral':
      return const Color(0xFF78909C);
    case 'sad':
      return const Color(0xFF42A5F5);
    case 'surprise':
      return const Color(0xFFFFCA28);
    default:
      return kAccent;
  }
}

class _TranscriptCard extends StatelessWidget {
  const _TranscriptCard({required this.transcript, required this.textTheme});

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
              const Icon(
                Icons.record_voice_over_rounded,
                size: 16,
                color: kAccent3,
              ),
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
            label: 'Change',
            value: (features.pitchVariationSemitones ?? 0) / 12,
            valueLabel: features.pitchVariationLabel,
            color: kAccent,
            textTheme: textTheme,
          ),
          if (features.pitchLowHz != null && features.pitchHighHz != null)
            Text(
              'Measured pitch range: ${features.pitchLowHz!.toStringAsFixed(0)}–${features.pitchHighHz!.toStringAsFixed(0)} Hz',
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
            valueLabel: features.rmsDbfs == null
                ? features.energyLabel
                : '${features.rmsDbfs!.toStringAsFixed(0)} dBFS',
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
  const _EmotionResultCard({required this.result, required this.textTheme});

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
              Text(
                _emotionEmoji(result.emotion),
                style: const TextStyle(fontSize: 36),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    result.isReliable
                        ? result.displayLabel
                        : 'Not enough evidence',
                    style: textTheme.titleMedium?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                  Text(
                    result.isReliable
                        ? 'Estimated vocal expression, not proof of how you feel.'
                        : 'Try a clearer recording or use your mood check-in.',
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
          ExpansionTile(
            title: const Text('Model scores & warnings (debug)'),
            children: [
              // Confidence bar for top emotion
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: result.confidence.isFinite
                      ? result.confidence.clamp(0, 1)
                      : 0,
                  minHeight: 8,
                  backgroundColor: kSurface3,
                  valueColor: AlwaysStoppedAnimation<Color>(color),
                ),
              ),
              const SizedBox(height: 18),
              for (final warning in result.warnings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(warning),
                ),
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
                  result.isReliable
                      ? 'Your voice suggests ${result.displayLabel.toLowerCase()}. A neutral voice can still accompany strong feelings. Your own mood report matters more.'
                      : 'This recording does not give a clear voice-expression estimate. Try clear speech in a quiet place, or tell us how you feel.',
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
          'Return to my check-in  →',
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

class _RecordStopButton extends StatelessWidget {
  const _RecordStopButton({required this.isRecording, required this.onTap});

  final bool isRecording;
  final VoidCallback? onTap;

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

class _VocalParameterRow extends StatelessWidget {
  const _VocalParameterRow({
    required this.label,
    required this.value,
    required this.valueLabel,
    required this.color,
    required this.textTheme,
  });
  final String label, valueLabel;
  final double value;
  final Color color;
  final TextTheme textTheme;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 64,
        child: Text(label, style: textTheme.bodySmall?.copyWith(color: kText2)),
      ),
      Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: value.isFinite ? value.clamp(0, 1) : 0,
            backgroundColor: kSurface3,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ),
      const SizedBox(width: 8),
      SizedBox(
        width: 118,
        child: Text(
          valueLabel,
          textAlign: TextAlign.end,
          style: textTheme.bodySmall?.copyWith(color: kText),
        ),
      ),
    ],
  );
}
