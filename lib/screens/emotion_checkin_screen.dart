import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../widgets/back_top_bar.dart';
import '../widgets/mood_pick_item.dart';
import '../widgets/primary_button.dart';
import '../widgets/xai_box.dart';
import 'face_scan_screen.dart';
import 'voice_analysis_screen.dart';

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
  final _textController = TextEditingController(
    text: 'Today was overwhelming. I felt stressed about the deadline and couldn’t focus. Still a bit tired.',
  );
  final _textFocusNode = FocusNode();

  void _onFocusChange() => setState(() {});

  @override
  void initState() {
    super.initState();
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
          style: textTheme.bodyMedium?.copyWith(
            fontSize: 14,
            color: kText2,
          ),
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
            Text('Mild', style: textTheme.bodySmall?.copyWith(fontSize: 11, color: kText3)),
            Text('Moderate', style: textTheme.bodySmall?.copyWith(fontSize: 11, color: kText3)),
            Text('Intense', style: textTheme.bodySmall?.copyWith(fontSize: 11, color: kText3)),
          ],
        ),
        const SizedBox(height: 28),
        PrimaryButton(
          label: 'Continue →',
          onPressed: () => setState(() => _step = 1),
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
          'Add context (optional)',
          style: textTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: kText,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Type or record what’s on your mind. This helps EmoTrack understand you better.',
          style: textTheme.bodyMedium?.copyWith(
            fontSize: 14,
            color: kText2,
          ),
        ),
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: kSurface2,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: hasFocus ? kAccent.withOpacity(0.6) : kBorder,
              width: hasFocus ? 1.8 : 1.5,
            ),
            boxShadow: hasFocus
                ? [
                    BoxShadow(
                      color: kAccent.withOpacity(0.15),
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
            style: textTheme.bodyMedium?.copyWith(
              fontSize: 14,
              color: kText,
            ),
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
        ),
        const SizedBox(height: 16),
        _XaiBoxWithKeywords(
          title: 'We notice',
          body: 'Your words often mention ',
          keywords: const ['stress', 'tired'],
          bodyAfter: '. Sharing more helps us tailor suggestions.',
        ),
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
              onTap: () => setState(() => _modalityIndex = 1),
            ),
            const SizedBox(width: 10),
            _ModalityChip(
              icon: Icons.videocam_rounded,
              label: 'Camera',
              selected: _modalityIndex == 2,
              onTap: () => setState(() => _modalityIndex = 2),
            ),
          ],
        ),
        const SizedBox(height: 28),
        PrimaryButton(
          label: 'Analyze & Continue →',
          onPressed: () {
            if (_modalityIndex == 1) {
              Navigator.of(context)
                  .push(
                    MaterialPageRoute(
                      builder: (_) => const VoiceAnalysisScreen(),
                    ),
                  )
                  .then((_) {
                if (mounted) setState(() => _step = 2);
              });
            } else if (_modalityIndex == 2) {
              Navigator.of(context)
                  .push(
                    MaterialPageRoute(
                      builder: (_) => const FaceScanScreen(),
                    ),
                  )
                  .then((_) {
                if (mounted) setState(() => _step = 2);
              });
            } else {
              setState(() => _step = 2);
            }
          },
        ),
      ],
    );
  }

  Widget _buildStep3() {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Column(
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  gradient: kGradPrimary,
                  borderRadius: BorderRadius.circular(24),
                ),
                alignment: Alignment.center,
                child: const Text('😌', style: TextStyle(fontSize: 40)),
              ),
              const SizedBox(height: 12),
              Text(
                'Calm',
                style: textTheme.headlineSmall?.copyWith(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: kText,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '78% confidence',
                style: textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  color: kText2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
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
                label: 'Text',
                value: 0.82,
                color: kAccent,
              ),
              const SizedBox(height: 12),
              _SignalRow(
                icon: Icons.mic_rounded,
                label: 'Voice',
                value: 0.71,
                color: kAccent3,
              ),
              const SizedBox(height: 12),
              _SignalRow(
                icon: Icons.face_rounded,
                label: 'Facial',
                value: 0.0,
                color: kText3,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const XaiBox(
          title: 'Recommended next step',
          body: 'A short 4-minute box breathing exercise can help consolidate this calmer state. Start when you’re ready.',
        ),
        const SizedBox(height: 28),
        PrimaryButton(
          label: 'Start CBT Exercise',
          onPressed: () {
            Navigator.of(context).maybePop();
          },
        ),
      ],
    );
  }
}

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
  const _IntensitySlider({
    required this.value,
    required this.onChanged,
  });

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
              Slider(
                value: value,
                onChanged: onChanged,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _XaiBoxWithKeywords extends StatelessWidget {
  const _XaiBoxWithKeywords({
    required this.title,
    required this.body,
    required this.keywords,
    required this.bodyAfter,
  });

  final String title;
  final String body;
  final List<String> keywords;
  final String bodyAfter;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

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
                Text(
                  title,
                  style: const TextStyle(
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
                      TextSpan(text: body),
                      ...keywords.expand((k) => [
                            TextSpan(
                              text: k,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: kAccent4,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                            if (k != keywords.last)
                              const TextSpan(text: ', '),
                          ]),
                      TextSpan(text: bodyAfter),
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
            Icon(
              icon,
              size: 18,
              color: selected ? Colors.white : kText2,
            ),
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
        const SizedBox(width: 8),
        Text(
          value > 0 ? '${(value * 100).round()}%' : '—',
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
