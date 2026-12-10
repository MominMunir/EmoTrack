import 'package:flutter/material.dart';
import 'dart:async';
import '../services/account_service.dart';
import '../services/account_local_store.dart';
import '../services/care_follow_up_service.dart';
import '../services/checkin_context.dart';
import '../services/text_emotion_runtime.dart';
import '../widgets/checkin_context_chips.dart';
import '../widgets/care_follow_up_option.dart';

import '../theme/colors.dart';
import '../emotion_classifier.dart';
import '../widgets/back_top_bar.dart';
import '../widgets/mood_pick_item.dart';
import '../widgets/primary_button.dart';
import '../widgets/xai_box.dart';
import 'face_scan_screen.dart';
import 'voice_analysis_screen.dart';
import 'crisis_screen.dart';
import '../models/cbt_models.dart';
import '../services/cbt_api_service.dart';
import '../services/emotion_state_service.dart';
import '../services/crisis_detection_service.dart';
import 'cbt_exercise_screen.dart';
import '../config/api_config.dart';
import '../services/checkin_priority.dart';

// Use the centralized kApiBaseUrl from config/api_config.dart
final String kCbtApiBaseUrl = normalizedApiBaseUrl(kApiBaseUrl);

class EmotionCheckInScreen extends StatefulWidget {
  const EmotionCheckInScreen({super.key});

  @override
  State<EmotionCheckInScreen> createState() => _EmotionCheckInScreenState();
}

class _EmotionCheckInScreenState extends State<EmotionCheckInScreen> {
  int _step = 0;
  int _selectedMoodIndex = -1;
  double _intensity = 0.33; // 0 = Mild, 0.5 = Moderate, 1 = Intense
  int _modalityIndex = 0; // 0 = Text, 1 = Voice, 2 = Camera
  final _textController = TextEditingController(text: '');
  final _textFocusNode = FocusNode();

  final _recordId = AccountLocalStore.newId();
  final _capturedAt = DateTime.now().toUtc().toIso8601String();
  final _accountScope = AccountService.instance.scope;
  final _context = <CheckinContext>{};
  CareAssignment? _careAssignment;
  bool get _sessionActive =>
      mounted &&
      AccountService.instance.scope == _accountScope &&
      !AccountService.instance.switching;
  EmotionResult? _textEmotionResult;
  bool _isRunningTextInference = false;
  String? _textModelError;

  // Voice emotion result (populated when user comes back from VoiceAnalysisScreen)
  VoiceEmotionResult? _voiceEmotionResult;
  FacialEmotionResult? _facialEmotionResult;

  // Explainability + CBT state
  bool _hasModelAttribution = false;
  bool _usesMultipleWindows = false;
  Map<String, double> _wordScores = {};
  bool _isLoadingExplanation = false;
  CbtIntervention? _recommendedIntervention;
  CbtIntervention? _localAlternativeIntervention;
  final CrisisDetectionService _crisisDetector = const CrisisDetectionService();
  CrisisAssessment? _crisisAssessment;
  bool _hasAutoEscalatedThisSession = false;
  late final CbtApiService _cbtApi;
  String? _cbtApiError;

  Future<void> _openVoiceRecorder() async {
    final result = await Navigator.of(context).push<VoiceEmotionResult>(
      MaterialPageRoute(
        builder: (_) => const VoiceAnalysisScreen(saveToHistory: false),
      ),
    );
    if (!_sessionActive || result == null) return;
    setState(() {
      _voiceEmotionResult = result;
      _textController.text = result.transcript;
    });
  }

  void _onFocusChange() => setState(() {});

  @override
  void initState() {
    super.initState();
    _cbtApi = CbtApiService(baseUrl: kCbtApiBaseUrl);
    _textFocusNode.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _textFocusNode.removeListener(_onFocusChange);
    _textController.dispose();
    _textFocusNode.dispose();
    super.dispose();
  }

  double get _progress => (_step + 1) / 3.0;

  static const _moods = [
    ('😊', 'Happy'),
    ('😔', 'Low'),
    ('😌', 'Calm'),
    ('😤', 'Angry'),
    ('😰', 'Anxious'),
    ('😢', 'Sad'),
    ('😶', 'Numb'),
    ('🙂', 'Okay'),
  ];
  static const _moodLabels = [
    'happiness',
    'low',
    'calm',
    'anger',
    'anxiety',
    'sadness',
    'numb',
    'okay',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const BackTopBar(title: 'Emotion Check-In'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _StepProgressBar(progress: _progress),
                  const SizedBox(height: 8),
                  Text(
                    'Step ${_step + 1} of 3',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontSize: 11,
                      letterSpacing: 1.5,
                      color: kText3,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: _buildStepContent(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepContent() {
    switch (_step) {
      case 0:
        return _buildStep1();
      case 1:
        return _buildStep2();
      case 2:
        return _buildStep3();
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildStep1() {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'How are you feeling?',
          style: textTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: kText,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Pick the emotion that best matches your current state.',
          style: textTheme.bodyMedium?.copyWith(fontSize: 14, color: kText2),
        ),
        const SizedBox(height: 20),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 4,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.85,
          children: List.generate(
            _moods.length,
            (i) => GestureDetector(
              onTap: () => setState(
                () => _selectedMoodIndex = _selectedMoodIndex == i ? -1 : i,
              ),
              child: MoodPickItem(
                emoji: _moods[i].$1,
                label: _moods[i].$2,
                selected: _selectedMoodIndex == i,
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Intensity',
          style: textTheme.titleSmall?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: kText2,
          ),
        ),
        const SizedBox(height: 8),
        _IntensitySlider(
          value: _intensity,
          onChanged: (v) => setState(() => _intensity = v),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Mild',
              style: textTheme.bodySmall?.copyWith(fontSize: 11, color: kText3),
            ),
            Text(
              'Moderate',
              style: textTheme.bodySmall?.copyWith(fontSize: 11, color: kText3),
            ),
            Text(
              'Intense',
              style: textTheme.bodySmall?.copyWith(fontSize: 11, color: kText3),
            ),
          ],
        ),
        const SizedBox(height: 28),
        PrimaryButton(
          label: 'Continue →',
          onPressed: () {
            if (_selectedMoodIndex >= 0) {
              final label = _moodLabels[_selectedMoodIndex];
              EmotionStateService.instance.captureSelfReport(label);
              unawaited(_persistCheckin(''));
            }
            setState(() => _step = 1);
          },
        ),
      ],
    );
  }

  Widget _buildStep2() {
    final textTheme = Theme.of(context).textTheme;
    final hasFocus = _textFocusNode.hasFocus;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Add context',
          style: textTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: kText,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Type or record what’s on your mind. This helps EmoTrack understand you better.',
          style: textTheme.bodyMedium?.copyWith(fontSize: 14, color: kText2),
        ),
        const SizedBox(height: 16),
        if (_modalityIndex == 0) ...[
          _buildTextContext(textTheme: textTheme, hasFocus: hasFocus),
        ] else if (_modalityIndex == 1) ...[
          _buildVoiceContext(textTheme: textTheme),
        ] else ...[
          _buildCameraContext(textTheme: textTheme),
        ],
        const SizedBox(height: 16),
        Text(
          'Input mode',
          style: textTheme.titleSmall?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: kText2,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _ModalityChip(
              icon: Icons.text_fields_rounded,
              label: 'Text',
              selected: _modalityIndex == 0,
              onTap: () => setState(() => _modalityIndex = 0),
            ),
            const SizedBox(width: 10),
            _ModalityChip(
              icon: Icons.mic_rounded,
              label: 'Voice',
              selected: _modalityIndex == 1,
              onTap: () {
                _textFocusNode.unfocus();
                setState(() => _modalityIndex = 1);
              },
            ),
            const SizedBox(width: 10),
            _ModalityChip(
              icon: Icons.videocam_rounded,
              label: 'Camera',
              selected: _modalityIndex == 2,
              onTap: () {
                _textFocusNode.unfocus();
                setState(() => _modalityIndex = 2);
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        CheckinContextChips(
          selected: _context,
          onChanged: _isRunningTextInference
              ? null
              : (tag) => setState(() {
                  if (!_context.add(tag)) _context.remove(tag);
                }),
        ),
        if (AccountService.instance.careFollowUp case final service?)
          CareFollowUpOption(
            key: ValueKey(_accountScope),
            service: service,
            selected: _careAssignment,
            onChanged: _isRunningTextInference
                ? null
                : (value) => setState(() => _careAssignment = value),
          ),
        const SizedBox(height: 16),
        PrimaryButton(
          label: _isRunningTextInference
              ? 'Analysing...'
              : 'Analyze & Continue',
          onPressed: _isRunningTextInference ? null : _onAnalyzeAndContinue,
        ),
        if (_modalityIndex == 0 && _textModelError != null) ...[
          const SizedBox(height: 12),
          Text(
            _textModelError!,
            style: textTheme.bodySmall?.copyWith(
              color: Colors.redAccent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTextContext({
    required TextTheme textTheme,
    required bool hasFocus,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasFocus ? kAccent.withValues(alpha: 0.6) : kBorder,
          width: hasFocus ? 1.8 : 1.5,
        ),
        boxShadow: hasFocus
            ? [
                BoxShadow(
                  color: kAccent.withValues(alpha: 0.15),
                  blurRadius: 16,
                  spreadRadius: 0,
                ),
              ]
            : null,
      ),
      child: TextField(
        controller: _textController,
        focusNode: _textFocusNode,
        maxLines: 5,
        style: textTheme.bodyMedium?.copyWith(fontSize: 14, color: kText),
        decoration: InputDecoration(
          hintText: 'What’s going on?',
          hintStyle: textTheme.bodyMedium?.copyWith(
            fontSize: 14,
            color: kText3,
          ),
          contentPadding: const EdgeInsets.all(16),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }

  Widget _buildVoiceContext({required TextTheme textTheme}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: kGradPrimary,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: const Icon(Icons.mic_rounded, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Voice check-in',
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: kText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Record a short clip and we’ll extract vocal parameters.',
                      style: textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: kText2,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_voiceEmotionResult != null) ...[
            // Show captured result summary
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: kSurface3,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kAccent3.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: kAccent3,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Voice analysed: ${_voiceEmotionResult!.displayLabel}',
                          style: textTheme.titleSmall?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: kText,
                          ),
                        ),
                        Text(
                          '${(_voiceEmotionResult!.confidence * 100).toStringAsFixed(0)}% confidence',
                          style: textTheme.bodySmall?.copyWith(
                            fontSize: 12,
                            color: kText2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_voiceEmotionResult!.hasTranscript) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: kSurface3,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: kBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.record_voice_over_rounded,
                          size: 14,
                          color: kAccent3,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Transcript',
                          style: textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.8,
                            color: kAccent3,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _voiceEmotionResult!.transcript,
                      style: textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: kText,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            if (_voiceEmotionResult!.hasAcousticFeatures) ...[
              Text(
                'Vocal parameters',
                style: textTheme.titleSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kText2,
                ),
              ),
              const SizedBox(height: 10),
              _quickMetricRow(
                textTheme,
                'Pitch',
                _voiceEmotionResult!.acousticFeatures!.pitchLabel,
              ),
              const SizedBox(height: 8),
              _quickMetricRow(
                textTheme,
                'Energy',
                _voiceEmotionResult!.acousticFeatures!.energyLabel,
              ),
              const SizedBox(height: 8),
              _quickMetricRow(
                textTheme,
                'Speech rate',
                _voiceEmotionResult!.acousticFeatures!.speechRateLabel,
              ),
              const SizedBox(height: 8),
              _quickMetricRow(
                textTheme,
                'Pauses',
                _voiceEmotionResult!.acousticFeatures!.pauseLabel,
              ),
              const SizedBox(height: 10),
            ],
            PrimaryButton(label: 'Re-record', onPressed: _openVoiceRecorder),
          ] else ...[
            PrimaryButton(
              label: 'Open recorder',
              onPressed: _openVoiceRecorder,
            ),
            const SizedBox(height: 12),
            Text(
              'Vocal parameters',
              style: textTheme.titleSmall?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: kText2,
              ),
            ),
            const SizedBox(height: 10),
            _quickMetricRow(textTheme, 'Pitch stability', '-'),
            const SizedBox(height: 8),
            _quickMetricRow(textTheme, 'Energy', '-'),
            const SizedBox(height: 8),
            _quickMetricRow(textTheme, 'Speech rate', '-'),
          ],
        ],
      ),
    );
  }

  Widget _buildCameraContext({required TextTheme textTheme}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: kGradPrimary,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: const Icon(Icons.videocam_rounded, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Camera scan',
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: kText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Use the front camera for a short face & posture scan.',
                      style: textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: kText2,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_facialEmotionResult != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: kSurface3,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kAccent3.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: kAccent3,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Detected: ${_facialEmotionResult!.displayLabel} '
                      '(${(_facialEmotionResult!.confidence * 100).toStringAsFixed(0)}%)',
                      style: textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: kText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          Container(
            height: 160,
            decoration: BoxDecoration(
              color: kSurface3,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: kBorder),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.face_rounded, color: kText3, size: 36),
                const SizedBox(height: 8),
                Text(
                  'Preview opens in scanner',
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: kText2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          PrimaryButton(
            label: 'Open scanner',
            onPressed: () async {
              await Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const FaceScanScreen()));
            },
          ),
        ],
      ),
    );
  }

  Widget _quickMetricRow(TextTheme textTheme, String label, String value) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: kText2,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Text(
          value,
          style: textTheme.bodySmall?.copyWith(fontSize: 12, color: kText3),
        ),
      ],
    );
  }

  Widget _buildStep3() {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _OutcomeHeader(outcome: _checkinOutcome, emojiFor: _emojiForLabel),
        const SizedBox(height: 20),
        // ── XAI: highlighted input text + keyword summary ──────────────────
        // Show for text mode, or voice mode when a transcript was captured.
        if ((_modalityIndex == 0 ||
                (_modalityIndex == 1 &&
                    (_voiceEmotionResult?.hasTranscript ?? false))) &&
            _textController.text.trim().isNotEmpty) ...[
          Text(
            _textEmotionResult == null
                ? 'What you wrote'
                : 'What influenced the text model estimate',
            style: textTheme.titleSmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: kText2,
            ),
          ),
          const SizedBox(height: 10),
          _HighlightedTextView(
            text: _textController.text,
            wordScores: _wordScores,
            isLoading: _isLoadingExplanation,
          ),
          const SizedBox(height: 12),
          Text(
            _hasModelAttribution
                ? 'Highlighted words have positive attribution in the server text model.'
                : _usesMultipleWindows
                ? 'Long text is classified in overlapping windows. Highlights mark matching emotion cues only.'
                : 'Highlights mark matching emotion cues while model attribution is unavailable.',
          ),
          const SizedBox(height: 20),
        ],
        Text(
          'Signal breakdown',
          style: textTheme.titleSmall?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: kText2,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kSurface2,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: kBorder),
          ),
          child: Column(
            children: [
              _SignalRow(
                icon: Icons.text_fields_rounded,
                label: _modalityIndex == 1 && _textEmotionResult != null
                    ? 'Transcript · ${_textEmotionResult!.label.capitalizeFirst}'
                    : 'Text',
                value: _textEmotionResult?.confidence ?? 0.0,
                color: kAccent,
              ),
              const SizedBox(height: 12),
              _SignalRow(
                icon: Icons.mic_rounded,
                label: _voiceEmotionResult != null
                    ? 'Voice · ${_voiceEmotionResult!.displayLabel}'
                    : 'Voice',
                value: _voiceEmotionResult?.confidence ?? 0.0,
                color: kAccent3,
              ),
              const SizedBox(height: 12),
              _SignalRow(
                icon: Icons.face_rounded,
                label: _facialEmotionResult != null
                    ? 'Facial · ${_facialEmotionResult!.displayLabel}'
                    : 'Facial',
                value: _facialEmotionResult?.confidence ?? 0.0,
                color: _facialEmotionResult != null ? kAccent2 : kText3,
              ),
            ],
          ),
        ),
        // ── Acoustic features breakdown (voice modality only) ─────────────────
        if (_modalityIndex == 1 &&
            (_voiceEmotionResult?.hasAcousticFeatures ?? false)) ...[
          const SizedBox(height: 20),
          Text(
            'Vocal parameters',
            style: textTheme.titleSmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: kText2,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: kSurface2,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: kBorder),
            ),
            child: Builder(
              builder: (context) {
                final af = _voiceEmotionResult!.acousticFeatures!;
                return Column(
                  children: [
                    _AcousticRow(
                      icon: Icons.graphic_eq_rounded,
                      label: 'Pitch',
                      value: af.pitchNorm,
                      valueLabel: af.pitchLabel,
                      color: kAccent,
                      textTheme: textTheme,
                    ),
                    const SizedBox(height: 12),
                    _AcousticRow(
                      icon: Icons.speed_rounded,
                      label: 'Speech rate',
                      value: af.speechRateNorm,
                      valueLabel: af.speechRateLabel,
                      color: kAccent3,
                      textTheme: textTheme,
                    ),
                    const SizedBox(height: 12),
                    _AcousticRow(
                      icon: Icons.pause_circle_outline_rounded,
                      label: 'Pauses',
                      value: af.pausesNorm,
                      valueLabel: af.pauseLabel,
                      color: kAccent4,
                      textTheme: textTheme,
                    ),
                    const SizedBox(height: 12),
                    _AcousticRow(
                      icon: Icons.volume_up_rounded,
                      label: 'Energy',
                      value: af.energyNorm,
                      valueLabel: af.energyLabel,
                      color: kAccent2,
                      textTheme: textTheme,
                    ),
                  ],
                );
              },
            ),
          ),
        ],
        if (_textEmotionResult != null) ...[
          const SizedBox(height: 20),
          Text(
            'All emotion scores',
            style: textTheme.titleSmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: kText2,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: kSurface2,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: kBorder),
            ),
            child: Column(
              children: _textEmotionResult!.allScores.entries
                  .map(
                    (entry) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 120,
                            child: Text(
                              entry.key,
                              style: textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: kText2,
                              ),
                            ),
                          ),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: entry.value.clamp(0.0, 1.0),
                                backgroundColor: kSurface3,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  kAccent,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 56,
                            child: Text(
                              '${(entry.value * 100).toStringAsFixed(1)}%',
                              textAlign: TextAlign.right,
                              style: textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                                color: kText2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (_recommendedIntervention != null)
          XaiBox(
            title: 'Recommended next step',
            body: _recommendedIntervention!.shortDescription,
          )
        else
          const XaiBox(
            title: 'Recommended next step',
            body:
                'A short grounding exercise can help consolidate this state. Start when you’re ready.',
          ),
        if (_localAlternativeIntervention != null) ...[
          const SizedBox(height: 16),
          XaiBox(
            title: 'Alternative quick exercise',
            body: _localAlternativeIntervention!.shortDescription,
          ),
        ],
        if (_cbtApiError != null) ...[
          const SizedBox(height: 12),
          Text(
            _cbtApiError!,
            style: textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: Colors.redAccent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (_crisisAssessment != null &&
            _crisisAssessment!.shouldShowReferral) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Colors.redAccent.withValues(alpha: 0.55),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Crisis risk: ${_crisisAssessment!.levelLabel} '
                  '(${(_crisisAssessment!.score * 100).toStringAsFixed(0)}%)',
                  style: textTheme.titleSmall?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.redAccent,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _crisisAssessment!.contributors.isNotEmpty
                      ? _crisisAssessment!.contributors.take(2).join(' · ')
                      : 'Multiple signals indicate elevated emotional risk.',
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: kText2,
                  ),
                ),
                const SizedBox(height: 10),
                PrimaryButton(
                  label: 'Open Crisis Support',
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            CrisisScreen(assessment: _crisisAssessment),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 28),
        PrimaryButton(
          label: 'Start CBT Exercise',
          onPressed: () {
            if (_recommendedIntervention == null) {
              Navigator.of(context).maybePop();
              return;
            }
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    CbtExerciseScreen(intervention: _recommendedIntervention!),
              ),
            );
          },
        ),
        if (_localAlternativeIntervention != null) ...[
          const SizedBox(height: 12),
          TextButton(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CbtExerciseScreen(
                    intervention: _localAlternativeIntervention!,
                  ),
                ),
              );
            },
            child: Text(
              'Or try the quick micro‑exercise instead',
              style: textTheme.bodySmall?.copyWith(
                color: kAccent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _onAnalyzeAndContinue() async {
    if (_isRunningTextInference || !_sessionActive) return;
    final mode = _modalityIndex;
    final careAssignment = _careAssignment;
    setState(() {
      _isRunningTextInference = true;
      _textModelError = null;
      _careAssignment = null;
    });
    var text = '';
    try {
      if (mode == 1) {
        if (_voiceEmotionResult == null) await _openVoiceRecorder();
        if (!_sessionActive) return;
        final voice = _voiceEmotionResult;
        if (voice != null) {
          EmotionStateService.instance.captureVoiceEmotion(
            voice,
            saveToHistory: false,
          );
          text = voice.transcript.trim();
        }
      } else if (mode == 2) {
        final face = await Navigator.of(context).push<FacialEmotionResult>(
          MaterialPageRoute(builder: (_) => const FaceScanScreen()),
        );
        if (!_sessionActive) return;
        if (face != null) {
          _facialEmotionResult = face;
          EmotionStateService.instance.captureFacialEmotion(face);
        }
      } else {
        text = _textController.text.trim();
      }

      if (text.isNotEmpty) {
        final result = await TextEmotionRuntime.instance.classify(
          text,
          transcript: true,
          cancelled: () => !_sessionActive,
        );
        if (!_sessionActive) return;
        _textEmotionResult = result;
        EmotionStateService.instance.captureTextEmotion(
          result,
          saveToHistory: false,
          fromVoice: mode == 1,
        );
        _updateTextExplainability(text, result);
      }
    } catch (_) {
      if (!_sessionActive) return;
      _textModelError = 'Text emotion analysis is unavailable.';
    } finally {
      if (mounted) setState(() => _isRunningTextInference = false);
    }
    if (!_sessionActive) return;
    setState(() => _step = 2);
    _updateCrisisAssessment(userText: text, careAssignment: careAssignment);
    unawaited(_persistCheckin(text));
    unawaited(_updateRecommendedIntervention(userText: text));
  }

  Future<void> _persistCheckin(String text) async {
    final reported = _selectedMoodIndex < 0
        ? null
        : _moodLabels[_selectedMoodIndex];
    final voice = _modalityIndex == 1 && _voiceEmotionResult?.isReliable == true
        ? _voiceEmotionResult
        : null;
    final face = _modalityIndex == 2 && _facialEmotionResult?.isReliable == true
        ? _facialEmotionResult
        : null;
    final model =
        _textEmotionResult?.label ??
        (voice == null ? null : _mapVoiceLabel(voice.emotion)) ??
        face?.normalizedAppLabel;
    final contextTags = CheckinContext.tags(text, _context);
    if (reported == null && model == null && contextTags.isEmpty) return;
    try {
      await AccountService.instance.saveRecord(
        'checkin',
        {
          'capturedAt': _capturedAt,
          'source': reported != null
              ? 'self_report'
              : ['text', 'voice', 'face'][_modalityIndex],
          'primarySource': reported != null ? 'self_report' : 'model',
          'reportedMood': reported,
          'modelEmotion': model,
          'emotion': reported ?? model ?? 'unknown',
          'confidence': reported == null
              ? _textEmotionResult?.confidence ??
                    voice?.confidence ??
                    face?.confidence
              : null,
          'scores':
              _textEmotionResult?.allScores ??
              voice?.allScores ??
              face?.allScores ??
              <String, double>{},
          'intensity': _intensity,
          'contextTags': contextTags,
        },
        id: _recordId,
        expectedScope: _accountScope,
      );
    } catch (_) {
      if (mounted && _sessionActive) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Check-in history could not be saved.')),
        );
      }
    }
  }

  /// Maps a wav2vec SER label (e.g. "sad", "angry") to the unified label set
  /// used by both the emoji helper and the CBT intervention selector.
  static String _mapVoiceLabel(String raw) {
    switch (raw.toLowerCase()) {
      case 'happy':
        return 'happiness';
      case 'sad':
        return 'sadness';
      case 'angry':
        return 'anger';
      case 'fear':
        return 'fear';
      case 'disgust':
        return 'disgust';
      case 'surprise':
        return 'surprise';
      default:
        return raw.toLowerCase();
    }
  }

  /// The primary emotion label to use for display and CBT recommendations.
  /// Uses voice emotion when voice modality was selected, otherwise text model.
  String? get _primaryEmotionLabel {
    return primaryCheckinLabel(
      reportedMood: _selectedMoodIndex >= 0
          ? _moodLabels[_selectedMoodIndex]
          : null,
      textEstimate: _textEmotionResult?.label,
      reliableVoiceEstimate: _voiceEmotionResult?.isReliable == true
          ? _mapVoiceLabel(_voiceEmotionResult!.emotion)
          : null,
    );
  }

  CheckinOutcome get _checkinOutcome => checkinOutcome(
    reportedMood: _selectedMoodIndex >= 0
        ? _moodLabels[_selectedMoodIndex]
        : null,
    textEstimate: _textEmotionResult?.label,
    textScore: _textEmotionResult?.confidence,
    reliableVoiceEstimate: _voiceEmotionResult?.isReliable == true
        ? _mapVoiceLabel(_voiceEmotionResult!.emotion)
        : null,
    voiceScore: _voiceEmotionResult?.isReliable == true
        ? _voiceEmotionResult!.confidence
        : null,
  );

  /// Confidence for the primary emotion.
  double? get _primaryEmotionConfidence {
    if (_selectedMoodIndex >= 0) {
      return null; // Self-report is not a model score.
    }
    if (_textEmotionResult != null) return _textEmotionResult!.confidence;
    if (_voiceEmotionResult?.isReliable == true) {
      return _voiceEmotionResult!.confidence;
    }
    return _textEmotionResult?.confidence;
  }

  String? _emojiForLabel(String? label) {
    switch (label) {
      case 'happiness':
        return '😊';
      case 'sadness':
        return '😢';
      case 'anger':
        return '😤';
      case 'fear':
        return '😰';
      case 'anxiety':
        return '😟';
      case 'surprise':
        return '😮';
      case 'love':
        return '🥰';
      case 'disgust':
        return '🤢';
      case 'gratitude':
        return '🙏';
      case 'loneliness':
        return '😞';
      case 'calm':
        return '😌';
      default:
        return null;
    }
  }

  void _updateTextExplainability(String text, EmotionResult result) {
    final windows = result.documentAnalysis?['windowCount'] as int? ?? 1;
    setState(() {
      _hasModelAttribution = false;
      _usesMultipleWindows = windows > 1;
      _wordScores = {
        for (final cue in kEmotionLexicon[result.label] ?? const <String>[])
          cue: .25,
      };
      _isLoadingExplanation = !_usesMultipleWindows;
    });
    if (_usesMultipleWindows) return;
    _cbtApi.fetchExplanation(text).then((scores) {
      if (!_sessionActive || !identical(_textEmotionResult, result)) return;
      setState(() {
        _isLoadingExplanation = false;
        if (HighlightedToken.find(text, scores).isEmpty) return;
        _hasModelAttribution = true;
        _wordScores = scores;
        EmotionStateService.instance.captureTextExplanation(
          scores,
          expectedScores: result.allScores,
        );
      });
    });
  }

  CbtIntervention _selectIntervention({
    required String? emotionLabel,
    required double intensity,
  }) {
    final label = (emotionLabel ?? 'calm').toLowerCase();

    if (label == 'sadness' ||
        label == 'sad' ||
        label == 'loneliness' ||
        label == 'low') {
      return CbtIntervention(
        id: 'ba_micro',
        emotionTarget: label,
        type: 'behavioral_activation',
        title: 'One small meaningful activity',
        shortDescription:
            'Plan and do one very small, meaningful activity today to gently lift your mood.',
        estimatedDuration: const Duration(minutes: 5),
        steps: const [
          'Pick a very small activity that matters to you (e.g. a 5-minute walk, texting a friend, tidying one small area).',
          'Decide exactly when you will do it in the next 24 hours.',
          'After doing it, rate your mood before and after to notice any shift.',
        ],
      );
    }

    if (label == 'anxiety' || label == 'fear' || label == 'scared') {
      return CbtIntervention(
        id: 'worry_exposure_micro',
        emotionTarget: label,
        type: 'worry_exposure',
        title: 'Face one worry on purpose',
        shortDescription:
            'Write one clear worry and gently face it for a few minutes instead of pushing it away.',
        estimatedDuration: const Duration(minutes: 5),
        steps: const [
          'Write your biggest current worry in one sentence.',
          'Read it slowly, several times, for about 2–3 minutes (out loud or silently).',
          'Notice how your anxiety changes over time without trying to fight the thought.',
        ],
      );
    }

    if (label == 'anger' || label == 'angry' || label == 'frustration') {
      return CbtIntervention(
        id: 'anger_reappraisal',
        emotionTarget: label,
        type: 'thought_record',
        title: 'Slow down your anger',
        shortDescription:
            'Notice the trigger, your angry thought, and test if there is another way to see it.',
        estimatedDuration: const Duration(minutes: 5),
        steps: const [
          'Write what happened just before you felt angry (the trigger).',
          'Write the main angry thought you had (e.g. “This is so unfair”).',
          'Write at least one alternative, more balanced way of seeing the situation.',
        ],
      );
    }

    return CbtIntervention(
      id: 'box_breathing',
      emotionTarget: label,
      type: 'breathing',
      title: '4×4 box breathing',
      shortDescription:
          'A 4-minute breathing exercise to stabilize your body and mind.',
      estimatedDuration: const Duration(minutes: 4),
      steps: const [
        'Inhale through your nose for a count of 4.',
        'Hold your breath for a count of 4.',
        'Exhale slowly through your mouth for a count of 4.',
        'Pause for a count of 4, then repeat the cycle several times.',
      ],
    );
  }

  Future<void> _updateRecommendedIntervention({
    required String userText,
  }) async {
    // Use voice emotion as the primary driver when voice modality was selected;
    // fall back to text model otherwise.
    final primaryLabel = _primaryEmotionLabel;
    // Always compute a local, hardcoded micro‑exercise based on the same label
    // so it can be offered as an optional alternative alongside the API result.
    final localIntervention = _selectIntervention(
      emotionLabel: primaryLabel,
      intensity: _intensity,
    );

    setState(() => _recommendedIntervention = localIntervention);
    CbtIntervention? fromApi;
    String? error;
    try {
      fromApi = await _cbtApi.fetchIntervention(
        emotionLabel: primaryLabel,
        intensity: _intensity,
        userText: userText,
      );
    } catch (e) {
      error = 'CBT API error: $e';
      fromApi = null;
    }

    if (!_sessionActive) return;

    setState(() {
      _recommendedIntervention = fromApi ?? localIntervention;
      _localAlternativeIntervention = fromApi != null
          ? localIntervention
          : null;
      _cbtApiError = error;
    });
  }

  void _updateCrisisAssessment({
    required String userText,
    required CareAssignment? careAssignment,
  }) {
    final assessment = _crisisDetector.assess(
      intensity: _intensity,
      primaryEmotion: _primaryEmotionLabel,
      primaryConfidence: _primaryEmotionConfidence,
      userText: userText,
      voiceResult: _voiceEmotionResult,
      facialResult: _facialEmotionResult,
    );
    if (!_sessionActive) return;
    setState(() => _crisisAssessment = assessment);
    if (_step == 2 &&
        assessment.shouldEscalateImmediately &&
        !_hasAutoEscalatedThisSession) {
      _hasAutoEscalatedThisSession = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_sessionActive || ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => CrisisScreen(
              assessment: assessment,
              careAssignment: careAssignment,
            ),
          ),
        );
      });
    }
  }
}

extension _StringCasing on String {
  String get capitalizeFirst =>
      isEmpty ? this : '${this[0].toUpperCase()}${substring(1)}';
}

// --------------------
// Explainability + CBT
// --------------------

const Map<String, List<String>> kEmotionLexicon = {
  'sadness': [
    'sad',
    'tired',
    'drained',
    'hopeless',
    'lonely',
    'overwhelmed',
    'worthless',
  ],
  'happiness': ['happy', 'grateful', 'excited', 'joy', 'proud', 'relaxed'],
  'anger': ['angry', 'furious', 'annoyed', 'irritated', 'unfair', 'frustrated'],
  'anxiety': ['anxious', 'worried', 'panic', 'scared', 'nervous', 'stressed'],
  'fear': ['scared', 'terrified', 'unsafe', 'afraid'],
  'loneliness': ['alone', 'left out', 'isolated', 'lonely'],
};

class _StepProgressBar extends StatelessWidget {
  const _StepProgressBar({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 6,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Stack(
              children: [
                Container(
                  width: constraints.maxWidth,
                  decoration: BoxDecoration(
                    color: kSurface3,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                SizedBox(
                  width: constraints.maxWidth * p,
                  height: 6,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      gradient: kGradPrimary,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _IntensitySlider extends StatelessWidget {
  const _IntensitySlider({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        activeTrackColor: Colors.transparent,
        inactiveTrackColor: kSurface3,
        overlayColor: Colors.transparent,
        thumbColor: Colors.white,
        trackHeight: 8,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            alignment: Alignment.centerLeft,
            children: [
              SizedBox(
                height: 8,
                width: constraints.maxWidth,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: Stack(
                    children: [
                      Container(color: kSurface3),
                      SizedBox(
                        width: constraints.maxWidth * value,
                        height: 8,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            gradient: kGradPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Slider(value: value, onChanged: onChanged),
            ],
          );
        },
      ),
    );
  }
}

class _ModalityChip extends StatelessWidget {
  const _ModalityChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          gradient: selected ? kGradPrimary : null,
          color: selected ? null : kSurface2,
          borderRadius: BorderRadius.circular(50),
          border: Border.all(
            color: selected ? kAccent : kBorder,
            width: selected ? 2 : 1.5,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: kAccent.withValues(alpha: 0.35),
                    blurRadius: 12,
                    spreadRadius: 0,
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: selected ? Colors.white : kText2),
            const SizedBox(width: 8),
            Text(
              label,
              style: textTheme.titleSmall?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : kText2,
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 6),
              Icon(Icons.check_rounded, size: 16, color: Colors.white),
            ],
          ],
        ),
      ),
    );
  }
}

/// Displays the original text with LIME-scored words highlighted inline.
/// Words with higher importance scores glow more intensely.
/// While the backend is loading, shows a spinner beneath the plain text.
class _HighlightedTextView extends StatelessWidget {
  const _HighlightedTextView({
    required this.text,
    required this.wordScores,
    this.isLoading = false,
  });

  final String text;
  final Map<String, double> wordScores;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final baseStyle = textTheme.bodyMedium?.copyWith(
      fontSize: 14,
      color: kText,
      height: 1.7,
    );

    final border = Border.all(
      color: wordScores.isNotEmpty ? kAccent.withValues(alpha: 0.45) : kBorder,
      width: wordScores.isNotEmpty ? 1.8 : 1.5,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(16),
        border: border,
        boxShadow: wordScores.isNotEmpty
            ? [
                BoxShadow(
                  color: kAccent.withValues(alpha: 0.12),
                  blurRadius: 16,
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RichText(text: TextSpan(children: _buildSpans(baseStyle))),
          if (isLoading) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(strokeWidth: 1.8),
                ),
                const SizedBox(width: 8),
                Text(
                  'Identifying which words influenced this result…',
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: kText3,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<InlineSpan> _buildSpans(TextStyle? baseStyle) {
    final spans = <InlineSpan>[];
    var offset = 0;
    for (final cue in HighlightedToken.find(text, wordScores)) {
      if (cue.start > offset) {
        spans.add(
          TextSpan(text: text.substring(offset, cue.start), style: baseStyle),
        );
      }
      spans.add(
        TextSpan(
          text: text.substring(cue.start, cue.end),
          style: baseStyle?.copyWith(
            backgroundColor: kAccent4.withValues(
              alpha: (0.15 + cue.score * .55).clamp(.15, .70),
            ),
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      offset = cue.end;
    }
    if (offset < text.length) {
      spans.add(TextSpan(text: text.substring(offset), style: baseStyle));
    }
    return spans;
  }
}

/// Shows the user's own mood and the model estimate as two labelled results.
class _OutcomeHeader extends StatelessWidget {
  const _OutcomeHeader({required this.outcome, required this.emojiFor});
  final CheckinOutcome outcome;
  final String? Function(String?) emojiFor;

  @override
  Widget build(BuildContext context) {
    final report = outcome.reportedMood;
    final model = outcome.modelLabel;
    final score = outcome.modelScore;
    final tiles = <Widget>[
      if (report != null)
        _OutcomeTile(
          title: 'Your mood',
          badge: 'Saved as check-in mood',
          emoji: emojiFor(report) ?? '🙂',
          label: report.capitalizeFirst,
          detail: 'Your own answer. Not a model prediction.',
          highlighted: true,
        ),
      if (model != null)
        _OutcomeTile(
          title: outcome.modelTitle,
          badge: report == null
              ? 'Saved as check-in mood'
              : 'Saved for comparison',
          emoji: emojiFor(model) ?? '🤖',
          label: model.capitalizeFirst,
          detail: score == null
              ? 'From the ${outcome.modelSource} model.'
              : '${(score * 100).toStringAsFixed(1)}% model score. '
                    'How strongly the model leaned to this label, not certainty about how you feel.',
          highlighted: report == null,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tiles.isEmpty)
          const _OutcomeTile(
            title: 'Result',
            emoji: '😌',
            label: 'Not enough information',
            detail: 'No mood was picked and no model estimate was available.',
            highlighted: false,
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final sideBySide =
                  tiles.length == 2 &&
                  constraints.maxWidth >= 340 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 18;
              if (!sideBySide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < tiles.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      tiles[i],
                    ],
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: tiles[0]),
                    const SizedBox(width: 10),
                    Expanded(child: tiles[1]),
                  ],
                ),
              );
            },
          ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              outcome.agreement == CheckinAgreement.differ
                  ? Icons.compare_arrows_rounded
                  : Icons.info_outline_rounded,
              size: 18,
              color: kText2,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                outcome.note,
                style: const TextStyle(color: kText2, fontSize: 13),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _OutcomeTile extends StatelessWidget {
  const _OutcomeTile({
    required this.title,
    required this.emoji,
    required this.label,
    required this.detail,
    required this.highlighted,
    this.badge,
  });
  final String title, emoji, label, detail;
  final String? badge;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$title: $label. ${badge ?? ''}. $detail',
    excludeSemantics: true,
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: highlighted ? kAccent.withValues(alpha: .6) : kBorder,
          width: highlighted ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: kText2,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: kText,
                  ),
                ),
              ),
            ],
          ),
          if (badge != null) ...[
            const SizedBox(height: 6),
            Text(
              badge!,
              style: TextStyle(
                color: highlighted ? kAccent : kText2,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(detail, style: const TextStyle(color: kText2, fontSize: 12)),
        ],
      ),
    ),
  );
}

class _SignalRow extends StatelessWidget {
  const _SignalRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        SizedBox(
          width: 48,
          child: Text(
            label,
            style: textTheme.bodySmall?.copyWith(fontSize: 12, color: kText2),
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
        const SizedBox(width: 8),
        Text(
          value > 0 ? '${(value * 100).round()}%' : '-',
          style: textTheme.bodySmall?.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: kText2,
          ),
        ),
      ],
    );
  }
}

/// A progress-bar row for displaying a real acoustic parameter with a label.
class _AcousticRow extends StatelessWidget {
  const _AcousticRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.valueLabel,
    required this.color,
    required this.textTheme,
  });

  final IconData icon;
  final String label;
  final double value;
  final String valueLabel;
  final Color color;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: textTheme.bodySmall?.copyWith(fontSize: 12, color: kText2),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: value.clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: kSurface3,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 64,
          child: Text(
            valueLabel,
            textAlign: TextAlign.right,
            style: textTheme.bodySmall?.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: kText,
            ),
          ),
        ),
      ],
    );
  }
}
