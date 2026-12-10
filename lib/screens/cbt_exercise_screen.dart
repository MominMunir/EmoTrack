import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/cbt_models.dart';
import '../services/account_local_store.dart';
import '../services/account_service.dart';
import '../theme/colors.dart';
import '../widgets/back_top_bar.dart';

class CbtExerciseScreen extends StatefulWidget {
  const CbtExerciseScreen({super.key, required this.intervention});

  final CbtIntervention intervention;

  @override
  State<CbtExerciseScreen> createState() => _CbtExerciseScreenState();
}

class _CbtExerciseScreenState extends State<CbtExerciseScreen>
    with SingleTickerProviderStateMixin {
  static const _totalSeconds = 240;
  static const _phases = ['Inhale', 'Hold', 'Exhale', 'Pause'];
  static const _reflectionTypes = {
    'thought_record',
    'journaling',
    'worry_exposure',
  };

  final _scope = AccountService.instance.scope;
  final _id = AccountLocalStore.newId();
  final _checked = <int>{};
  late final TextEditingController _reflectionController =
      TextEditingController();
  late final AnimationController _successController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );

  Timer? _timer;
  int _elapsed = 0;
  int _activeStep = 0;
  bool _hasStarted = false;
  bool _saving = false;
  bool _saved = false;
  String? _saveError;

  bool get _isRunning => _timer != null;
  bool get _isCompleted => _elapsed >= _totalSeconds;
  bool get _isPaused => _hasStarted && !_isRunning && !_isCompleted;

  @override
  void initState() {
    super.initState();
    _successController.addStatusListener((status) {
      if (status == AnimationStatus.completed &&
          mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _reflectionController.dispose();
    _successController.dispose();
    super.dispose();
  }

  void _startOrResume() {
    if (_isRunning) return;
    if (_isCompleted) {
      _elapsed = 0;
    }
    final start = _elapsed;
    setState(() {
      _hasStarted = true;
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() {
          _elapsed = (start + timer.tick).clamp(0, _totalSeconds);
          if (_elapsed >= _totalSeconds) {
            timer.cancel();
            _timer = null;
          }
        });
      });
    });
  }

  void _pause() {
    if (!_isRunning) return;
    _timer?.cancel();
    setState(() {
      _timer = null;
    });
  }

  void _resetBreathing() {
    _timer?.cancel();
    setState(() {
      _timer = null;
      _elapsed = 0;
      _hasStarted = false;
    });
  }

  void _selectStep(int index) {
    final steps = widget.intervention.steps;
    if (steps.isEmpty) return;
    setState(() {
      _activeStep = index.clamp(0, steps.length - 1);
    });
  }

  void _toggleStepChecked(int index, bool checked) {
    final steps = widget.intervention.steps;
    if (steps.isEmpty) return;
    setState(() {
      if (checked) {
        _checked.add(index);
        if (index == _activeStep) {
          final next = _nextUncheckedStep(after: index, total: steps.length);
          if (next != null) {
            _activeStep = next;
          }
        }
      } else {
        _checked.remove(index);
      }
    });
  }

  void _completeActiveAndAdvance() {
    final steps = widget.intervention.steps;
    if (steps.isEmpty) return;
    setState(() {
      _checked.add(_activeStep);
      final next = _nextUncheckedStep(after: _activeStep, total: steps.length);
      if (next != null) {
        _activeStep = next;
      } else if (_activeStep < steps.length - 1) {
        _activeStep++;
      }
    });
  }

  int? _nextUncheckedStep({required int after, required int total}) {
    for (var i = after + 1; i < total; i++) {
      if (!_checked.contains(i)) return i;
    }
    for (var i = 0; i < after; i++) {
      if (!_checked.contains(i)) return i;
    }
    return null;
  }

  Future<void> _complete() async {
    if (_saving || _saved) return;
    final exercise = widget.intervention;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await AccountService.instance.saveRecord(
        'cbt',
        {
          'capturedAt': DateTime.now().toUtc().toIso8601String(),
          'interventionId': exercise.id,
          'title': exercise.title,
          'type': exercise.type,
          'emotionTarget': exercise.emotionTarget,
          'stepsCompleted': _checked.length,
        },
        id: _id,
        expectedScope: _scope,
      );
      if (!mounted) return;
      _timer?.cancel();
      setState(() {
        _timer = null;
        _saving = false;
        _saved = true;
      });
      _successController.duration = reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 400);
      unawaited(_successController.forward(from: 0));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = AccountService.errorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final exercise = widget.intervention;
    final steps = exercise.steps;
    final safeActiveStep = steps.isEmpty
        ? 0
        : _activeStep.clamp(0, steps.length - 1);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final textTheme = Theme.of(context).textTheme;
    final isBreathing = exercise.type == 'breathing';
    final hasReflection = _reflectionTypes.contains(exercise.type);

    return Scaffold(
      backgroundColor: kBg,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            const BackTopBar(title: 'CBT Exercise'),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exercise.title,
                      style: textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: kText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      exercise.shortDescription,
                      style: textTheme.bodyMedium?.copyWith(
                        color: kText2,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _MetaChip(
                          icon: Icons.schedule_rounded,
                          label: '${exercise.estimatedDuration.inMinutes} min',
                        ),
                        if (exercise.emotionTarget.trim().isNotEmpty)
                          _MetaChip(
                            icon: Icons.favorite_outline_rounded,
                            label: 'Focus: ${exercise.emotionTarget}',
                          ),
                      ],
                    ),
                    if (isBreathing) ...[
                      const SizedBox(height: 20),
                      _BreathingGuidePanel(
                        elapsed: _elapsed,
                        totalSeconds: _totalSeconds,
                        hasStarted: _hasStarted,
                        isRunning: _isRunning,
                        isPaused: _isPaused,
                        isCompleted: _isCompleted,
                        phases: _phases,
                        reduceMotion: reduceMotion,
                        onStart: _startOrResume,
                        onPause: _pause,
                        onResume: _startOrResume,
                        onReset: _resetBreathing,
                      ),
                    ],
                    if (steps.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      _StepProgressHeader(
                        activeStep: safeActiveStep,
                        totalSteps: steps.length,
                        checkedSteps: _checked,
                        onSelectStep: _selectStep,
                      ),
                      const SizedBox(height: 12),
                      AnimatedSwitcher(
                        duration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: _ActiveStepSpotlight(
                          key: ValueKey(safeActiveStep),
                          stepIndex: safeActiveStep,
                          totalSteps: steps.length,
                          stepText: steps[safeActiveStep],
                          isChecked: _checked.contains(safeActiveStep),
                          disabled: _saving || _saved,
                          onPrevious: safeActiveStep > 0
                              ? () => _selectStep(safeActiveStep - 1)
                              : null,
                          onCompleteOrNext: () {
                            if (!_checked.contains(safeActiveStep)) {
                              _completeActiveAndAdvance();
                            } else if (safeActiveStep < steps.length - 1) {
                              _selectStep(safeActiveStep + 1);
                            }
                          },
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'ALL STEPS',
                        style: textTheme.labelSmall?.copyWith(
                          fontSize: 11,
                          letterSpacing: 1.8,
                          color: kText2,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final (index, step) in steps.indexed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _StepChecklistItem(
                            index: index,
                            text: step,
                            isActive: index == safeActiveStep,
                            isChecked: _checked.contains(index),
                            reduceMotion: reduceMotion,
                            disabled: _saving || _saved,
                            onCheckedChanged: (value) {
                              if (value != null) {
                                _toggleStepChecked(index, value);
                              }
                            },
                            onFocusStep: () => _selectStep(index),
                          ),
                        ),
                    ],
                    if (hasReflection) ...[
                      const SizedBox(height: 16),
                      Text(
                        'PRIVATE REFLECTION',
                        style: textTheme.labelSmall?.copyWith(
                          fontSize: 11,
                          letterSpacing: 1.8,
                          color: kText2,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _reflectionController,
                        enabled: !_saving && !_saved,
                        minLines: 4,
                        maxLines: 6,
                        autocorrect: false,
                        enableSuggestions: false,
                        scrollPadding: const EdgeInsets.only(bottom: 140),
                        style: textTheme.bodyMedium?.copyWith(color: kText),
                        decoration: InputDecoration(
                          labelText: 'Private reflection (optional)',
                          hintText:
                              'Write freely. Nothing entered here is saved to your history.',
                          hintStyle: textTheme.bodySmall?.copyWith(
                            color: kText2,
                          ),
                          helperText: 'Cleared when you leave this exercise.',
                          helperStyle: textTheme.bodySmall?.copyWith(
                            color: kText2,
                          ),
                          filled: true,
                          fillColor: kSurface2,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: kBorder),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: kAccent,
                              width: 1.6,
                            ),
                          ),
                          disabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: kBorder),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            _CompletionFooter(
              saving: _saving,
              saved: _saved,
              errorMessage: _saveError,
              onComplete: _complete,
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(50),
        border: Border.all(color: kBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: kAccent3),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: kText2),
            ),
          ),
        ],
      ),
    );
  }
}

class _BreathingGuidePanel extends StatelessWidget {
  const _BreathingGuidePanel({
    required this.elapsed,
    required this.totalSeconds,
    required this.hasStarted,
    required this.isRunning,
    required this.isPaused,
    required this.isCompleted,
    required this.phases,
    required this.reduceMotion,
    required this.onStart,
    required this.onPause,
    required this.onResume,
    required this.onReset,
  });

  final int elapsed;
  final int totalSeconds;
  final bool hasStarted;
  final bool isRunning;
  final bool isPaused;
  final bool isCompleted;
  final List<String> phases;
  final bool reduceMotion;
  final VoidCallback onStart;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final phaseIndex = (elapsed ~/ 4) % 4;
    final phaseStep = elapsed % 4;
    final countdown = 4 - phaseStep;
    final phaseName = phases[phaseIndex];
    final remaining = (totalSeconds - elapsed).clamp(0, totalSeconds);
    final mins = (remaining ~/ 60).toString().padLeft(2, '0');
    final secs = (remaining % 60).toString().padLeft(2, '0');
    final cycle = (elapsed ~/ 16) + 1;

    final Color phaseColor;
    final double targetRatio;
    if (isCompleted) {
      phaseColor = kAccent3;
      targetRatio = 0.84;
    } else if (!hasStarted) {
      phaseColor = kAccent;
      targetRatio = 0.72;
    } else {
      switch (phaseIndex) {
        case 0: // Inhale
          phaseColor = kAccent3;
          targetRatio = 0.72 + 0.28 * ((phaseStep + 1) / 4);
        case 1: // Hold
          phaseColor = kAccent;
          targetRatio = 1.0;
        case 2: // Exhale
          phaseColor = kAnxious;
          targetRatio = 1.0 - 0.28 * ((phaseStep + 1) / 4);
        default: // Pause
          phaseColor = kText2;
          targetRatio = 0.72;
      }
    }

    final statusTitle = isCompleted
        ? 'Four-minute timer complete'
        : hasStarted
        ? '$phaseName · $countdown'
        : 'Ready · 4s rhythm';

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: phaseColor.withValues(alpha: 0.32)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxCircle = math.min(204.0, constraints.maxWidth * 0.62);
          final innerSize = reduceMotion
              ? maxCircle * 0.84
              : maxCircle * targetRatio;
          final animDuration = reduceMotion
              ? Duration.zero
              : isRunning
              ? const Duration(milliseconds: 600)
              : const Duration(milliseconds: 220);

          return Column(
            children: [
              Semantics(
                liveRegion: true,
                label: isCompleted
                    ? 'Four-minute breathing cycle complete'
                    : hasStarted
                    ? '$phaseName, $countdown seconds, $mins minutes $secs seconds remaining'
                    : 'Box breathing guide ready. Four second inhale, hold, exhale, and pause.',
                child: SizedBox(
                  height: maxCircle + 12,
                  child: Center(
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: maxCircle,
                          height: maxCircle,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: kSurface2,
                            border: Border.all(
                              color: phaseColor.withValues(alpha: 0.22),
                              width: 2,
                            ),
                          ),
                        ),
                        AnimatedContainer(
                          duration: animDuration,
                          curve: Curves.easeInOut,
                          width: innerSize,
                          height: innerSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                phaseColor.withValues(alpha: 0.34),
                                phaseColor.withValues(alpha: 0.12),
                              ],
                            ),
                            border: Border.all(
                              color: phaseColor.withValues(alpha: 0.85),
                              width: 2.5,
                            ),
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isCompleted
                                  ? 'Done'
                                  : hasStarted
                                  ? '$countdown'
                                  : '4s',
                              style: textTheme.displaySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: kText,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              statusTitle,
                              textAlign: TextAlign.center,
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: phaseColor,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                isCompleted
                    ? '15 of 15 cycles completed'
                    : hasStarted
                    ? 'Cycle ${cycle.clamp(1, 15)} of 15 · $mins:$secs remaining'
                    : 'Inhale, hold, exhale, and pause for 4 seconds each',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(color: kText2),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  if (!hasStarted || isCompleted)
                    FilledButton.icon(
                      onPressed: onStart,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(isCompleted ? 'Start again' : 'Start'),
                      style: FilledButton.styleFrom(
                        backgroundColor: kAccent,
                        foregroundColor: Colors.white,
                      ),
                    )
                  else if (isRunning)
                    FilledButton.icon(
                      onPressed: onPause,
                      icon: const Icon(Icons.pause_rounded),
                      label: const Text('Pause'),
                      style: FilledButton.styleFrom(
                        backgroundColor: kAccent,
                        foregroundColor: Colors.white,
                      ),
                    )
                  else if (isPaused)
                    FilledButton.icon(
                      onPressed: onResume,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Resume'),
                      style: FilledButton.styleFrom(
                        backgroundColor: kAccent,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  if (hasStarted || elapsed > 0)
                    OutlinedButton.icon(
                      onPressed: onReset,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Reset'),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StepProgressHeader extends StatelessWidget {
  const _StepProgressHeader({
    required this.activeStep,
    required this.totalSteps,
    required this.checkedSteps,
    required this.onSelectStep,
  });

  final int activeStep;
  final int totalSteps;
  final Set<int> checkedSteps;
  final ValueChanged<int> onSelectStep;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                '${activeStep + 1} of $totalSteps steps',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: kText,
                ),
              ),
              Text(
                '${checkedSteps.length} of $totalSteps done',
                style: textTheme.bodySmall?.copyWith(
                  color: checkedSteps.length == totalSteps ? kAccent3 : kText2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < totalSteps; i++) ...[
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == activeStep,
                  label:
                      'Step ${i + 1}${checkedSteps.contains(i) ? ', completed' : ''}',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => onSelectStep(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: AnimatedContainer(
                        duration:
                            MediaQuery.maybeDisableAnimationsOf(context) ??
                                false
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        height: i == activeStep ? 7 : 5,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: i == activeStep
                              ? kAccent
                              : checkedSteps.contains(i)
                              ? kAccent3
                              : kSurface3,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (i < totalSteps - 1) const SizedBox(width: 6),
            ],
          ],
        ),
      ],
    );
  }
}

class _ActiveStepSpotlight extends StatelessWidget {
  const _ActiveStepSpotlight({
    super.key,
    required this.stepIndex,
    required this.totalSteps,
    required this.stepText,
    required this.isChecked,
    required this.disabled,
    required this.onPrevious,
    required this.onCompleteOrNext,
  });

  final int stepIndex;
  final int totalSteps;
  final String stepText;
  final bool isChecked;
  final bool disabled;
  final VoidCallback? onPrevious;
  final VoidCallback onCompleteOrNext;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final borderColor = isChecked ? kAccent3 : kAccent;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: borderColor.withValues(alpha: 0.65),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: borderColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(50),
                ),
                child: Text(
                  'Step ${stepIndex + 1}',
                  style: textTheme.labelMedium?.copyWith(
                    color: borderColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              if (isChecked)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: kAccent3,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Checked',
                      style: textTheme.labelMedium?.copyWith(color: kAccent3),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            stepText,
            style: textTheme.titleMedium?.copyWith(
              color: kText,
              height: 1.4,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            children: [
              if (onPrevious != null)
                TextButton.icon(
                  onPressed: disabled ? null : onPrevious,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Previous step'),
                ),
              if (!isChecked || stepIndex < totalSteps - 1)
                FilledButton.tonalIcon(
                  onPressed: disabled ? null : onCompleteOrNext,
                  icon: Icon(
                    isChecked
                        ? Icons.arrow_forward_rounded
                        : Icons.check_rounded,
                    size: 18,
                  ),
                  label: Text(
                    isChecked
                        ? 'Next step'
                        : stepIndex == totalSteps - 1
                        ? 'Check step'
                        : 'Check & continue',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepChecklistItem extends StatelessWidget {
  const _StepChecklistItem({
    required this.index,
    required this.text,
    required this.isActive,
    required this.isChecked,
    required this.reduceMotion,
    required this.disabled,
    required this.onCheckedChanged,
    required this.onFocusStep,
  });

  final int index;
  final String text;
  final bool isActive;
  final bool isChecked;
  final bool reduceMotion;
  final bool disabled;
  final ValueChanged<bool?> onCheckedChanged;
  final VoidCallback onFocusStep;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AnimatedContainer(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: isActive ? kAccent.withValues(alpha: 0.1) : kSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isActive
              ? kAccent.withValues(alpha: 0.7)
              : isChecked
              ? kAccent3.withValues(alpha: 0.35)
              : kBorder,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: CheckboxListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 2,
                ),
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: kAccent3,
                checkColor: kBg,
                value: isChecked,
                onChanged: disabled ? null : onCheckedChanged,
                title: Text(
                  text,
                  style: textTheme.bodyMedium?.copyWith(
                    color: kText,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
            if (!isActive)
              IconButton(
                tooltip: 'Focus step ${index + 1}',
                onPressed: disabled ? null : onFocusStep,
                icon: const Icon(
                  Icons.visibility_outlined,
                  size: 18,
                  color: kText2,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CompletionFooter extends StatelessWidget {
  const _CompletionFooter({
    required this.saving,
    required this.saved,
    required this.errorMessage,
    required this.onComplete,
  });

  final bool saving;
  final bool saved;
  final String? errorMessage;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: const BoxDecoration(
        color: kSurface,
        border: Border(top: BorderSide(color: kBorder)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (errorMessage != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: kDanger.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kDanger.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: kDanger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      errorMessage!,
                      style: textTheme.bodySmall?.copyWith(color: kText),
                    ),
                  ),
                ],
              ),
            ),
          ],
          FilledButton.icon(
            onPressed: (saving || saved) ? null : onComplete,
            style: FilledButton.styleFrom(
              backgroundColor: saved ? kAccent3 : kAccent,
              foregroundColor: saved ? kBg : Colors.white,
              disabledBackgroundColor: saved
                  ? kAccent3
                  : kAccent.withValues(alpha: 0.55),
              disabledForegroundColor: saved ? kBg : Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: Icon(
              saving
                  ? Icons.hourglass_top_rounded
                  : saved
                  ? Icons.check_circle_rounded
                  : errorMessage != null
                  ? Icons.refresh_rounded
                  : Icons.done_all_rounded,
            ),
            label: Text(
              saved
                  ? 'Saved to wellness history'
                  : saving
                  ? 'Saving...'
                  : errorMessage != null
                  ? 'Retry saving'
                  : 'Mark exercise as done',
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: saved ? kBg : Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
