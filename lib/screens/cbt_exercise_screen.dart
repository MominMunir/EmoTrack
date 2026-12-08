import 'dart:async';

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

class _CbtExerciseScreenState extends State<CbtExerciseScreen> {
  final _scope = AccountService.instance.scope;
  final _id = AccountLocalStore.newId();
  final _checked = <int>{};
  final _clock = Stopwatch();
  Timer? _timer;
  int _elapsed = 0;
  bool _saving = false;
  static const _phases = ['Inhale', 'Hold', 'Exhale', 'Pause'];

  void _toggleTimer() {
    if (_timer != null) {
      _timer!.cancel();
      _clock.stop();
      setState(() => _timer = null);
      return;
    }
    if (_elapsed >= 240) {
      _clock.reset();
      _elapsed = 0;
    }
    _clock.start();
    setState(() {
      _timer = Timer.periodic(const Duration(milliseconds: 250), (timer) {
        final seconds = _clock.elapsed.inSeconds;
        if (seconds == _elapsed) return;
        setState(() {
          _elapsed = seconds.clamp(0, 240);
          if (_elapsed == 240) {
            timer.cancel();
            _timer = null;
            _clock.stop();
          }
        });
      });
    });
  }

  Future<void> _complete() async {
    if (_saving) return;
    final exercise = widget.intervention;
    setState(() => _saving = true);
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
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AccountService.errorMessage(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clock.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final exercise = widget.intervention;
    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Column(
          children: [
            const BackTopBar(title: 'CBT Exercise'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    exercise.title,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(exercise.shortDescription),
                  const SizedBox(height: 12),
                  for (final (index, step) in exercise.steps.indexed)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _checked.contains(index),
                      title: Text(step),
                      onChanged: _saving
                          ? null
                          : (value) => setState(() {
                              if (value == true) {
                                _checked.add(index);
                              } else {
                                _checked.remove(index);
                              }
                            }),
                    ),
                  if (exercise.type == 'breathing') ...[
                    if (_timer != null || _elapsed > 0)
                      Text(
                        _elapsed >= 240
                            ? 'Four-minute timer complete'
                            : '${_phases[_elapsed ~/ 4 % 4]} · ${4 - _elapsed % 4}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    OutlinedButton(
                      onPressed: _toggleTimer,
                      child: Text(
                        _timer != null
                            ? 'Pause breathing timer'
                            : _elapsed > 0 && _elapsed < 240
                            ? 'Resume breathing timer'
                            : 'Start breathing timer',
                      ),
                    ),
                  ],
                  if (const [
                    'thought_record',
                    'journaling',
                    'worry_exposure',
                  ].contains(exercise.type))
                    const TextField(
                      maxLines: 4,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: 'Private reflection (optional)',
                        helperText: 'Cleared when you leave this exercise.',
                      ),
                    ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _saving ? null : _complete,
                    child: Text(_saving ? 'Saving…' : 'Mark exercise as done'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
