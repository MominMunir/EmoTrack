import 'package:flutter/material.dart';

import '../services/video_checkin_service.dart';
import '../theme/colors.dart';
import 'fusion_summary.dart';

/// Presentation helpers for the video check-in screen.
///
/// Everything here reads existing [VideoCheckinResult] and progress values.
/// Nothing re-runs analysis, changes thresholds or invents missing values.

bool reduceMotionOf(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

Duration motion(BuildContext context, int milliseconds) =>
    reduceMotionOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

/// Rounded surface used by every section of the redesigned screen.
class CheckinSection extends StatelessWidget {
  const CheckinSection({
    super.key,
    required this.child,
    this.accent,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final Color? accent;
  final EdgeInsets padding;

  /// A Material surface, so list tiles, switches and checkboxes inside keep
  /// their ink effects.
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Material(
      color: kSurface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: accent?.withValues(alpha: .38) ?? kBorder,
          width: accent == null ? 1 : 1.4,
        ),
      ),
      child: Padding(padding: padding, child: child),
    ),
  );
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: kText2),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: kText2,
                letterSpacing: .3,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

// Step strip: Set up, Record, Review.

enum CheckinStep { setup, record, review }

class CheckinStepStrip extends StatelessWidget {
  const CheckinStepStrip({super.key, required this.step});
  final CheckinStep step;

  @override
  Widget build(BuildContext context) {
    const labels = ['Set up', 'Record', 'Review'];
    final current = step.index;
    return Semantics(
      label: 'Step ${current + 1} of 3: ${labels[current]}',
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedContainer(
                    duration: motion(context, 220),
                    height: 4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      color: i < current
                          ? kAccent3
                          : i == current
                          ? kAccent
                          : kSurface3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: i == current
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: i == current ? kText : kText2,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// Analysis progress, parsed from the service's existing progress messages.

enum StageState { waiting, active, done }

class AnalysisStage {
  const AnalysisStage(this.title, this.state, {this.detail, this.fraction});
  final String title;
  final StageState state;
  final String? detail;
  final double? fraction;
}

/// Converts the service's progress text into four readable stages.
///
/// The service reports "Preparing...", then a voice line and a face line
/// joined by a newline, then "Combining...". Unknown text becomes detail.
List<AnalysisStage> analysisStages(String progress) {
  final text = progress.trim();
  const prepare = 'Preparing video';
  const voice = 'Voice and words';
  const face = 'Face and head movement';
  const combine = 'Combining results';
  if (text.isEmpty || text.startsWith('Preparing')) {
    return const [
      AnalysisStage(
        prepare,
        StageState.active,
        detail: 'Separating audio and video frames',
      ),
      AnalysisStage(voice, StageState.waiting),
      AnalysisStage(face, StageState.waiting),
      AnalysisStage(combine, StageState.waiting),
    ];
  }
  if (text.startsWith('Combining')) {
    return const [
      AnalysisStage(prepare, StageState.done),
      AnalysisStage(voice, StageState.done),
      AnalysisStage(face, StageState.done),
      AnalysisStage(
        combine,
        StageState.active,
        detail: 'Checking which results can be combined',
      ),
    ];
  }
  final lines = text.split('\n');
  final audioLine = lines.first.trim();
  final faceLine = lines.length > 1 ? lines[1].trim() : '';

  AnalysisStage branch(String title, String line) {
    if (line.isEmpty || line == 'starting') {
      return AnalysisStage(
        title,
        StageState.waiting,
        detail: 'Waiting for prepared media',
      );
    }
    if (line.contains('finished') || line.contains('complete')) {
      return AnalysisStage(title, StageState.done);
    }
    final percent = RegExp(r'(\d{1,3})%').firstMatch(line);
    return AnalysisStage(
      title,
      StageState.active,
      detail: line.replaceAll('…', '').replaceAll(' · ', ', '),
      fraction: percent == null
          ? null
          : (int.parse(percent[1]!) / 100).clamp(0, 1).toDouble(),
    );
  }

  return [
    const AnalysisStage(prepare, StageState.done),
    branch(voice, audioLine),
    branch(face, faceLine),
    const AnalysisStage(combine, StageState.waiting),
  ];
}

class AnalysisProgressCard extends StatelessWidget {
  const AnalysisProgressCard({super.key, required this.progress, this.footer});
  final String progress;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final stages = analysisStages(progress);
    final done = stages.where((s) => s.state == StageState.done).length;
    return CheckinSection(
      accent: kAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            label:
                'Analysing your check-in. $done of ${stages.length} stages done.',
            excludeSemantics: true,
            child: Row(
              children: [
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Analysing your check-in',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  '$done / ${stages.length}',
                  style: const TextStyle(color: kText2),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Voice and face run at the same time. This can take a minute.',
            style: TextStyle(color: kText2, fontSize: 13),
          ),
          const SizedBox(height: 12),
          for (final stage in stages) _StageRow(stage: stage),
          ?footer,
        ],
      ),
    );
  }
}

class _StageRow extends StatelessWidget {
  const _StageRow({required this.stage});
  final AnalysisStage stage;

  @override
  Widget build(BuildContext context) {
    final (icon, color, status) = switch (stage.state) {
      StageState.done => (Icons.check_circle_rounded, kAccent3, 'done'),
      StageState.active => (Icons.timelapse_rounded, kAccent, 'in progress'),
      StageState.waiting => (Icons.radio_button_unchecked, kText3, 'waiting'),
    };
    return Semantics(
      label:
          '${stage.title}: $status${stage.detail == null ? '' : '. ${stage.detail}'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedSwitcher(
              duration: motion(context, 200),
              child: Icon(
                icon,
                key: ValueKey(stage.state),
                size: 20,
                color: color,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stage.title,
                    style: TextStyle(
                      color: stage.state == StageState.waiting ? kText2 : kText,
                      fontWeight: stage.state == StageState.active
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                  if (stage.state == StageState.active && stage.detail != null)
                    Text(
                      stage.detail!,
                      style: const TextStyle(color: kText2, fontSize: 12.5),
                    ),
                  if (stage.state == StageState.active)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          minHeight: 4,
                          value: stage.fraction,
                          backgroundColor: kSurface3,
                        ),
                      ),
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

// Recording indicator.

class RecordingStatusCard extends StatefulWidget {
  const RecordingStatusCard({
    super.key,
    required this.elapsedSeconds,
    required this.totalSeconds,
  });
  final int elapsedSeconds, totalSeconds;

  @override
  State<RecordingStatusCard> createState() => _RecordingStatusCardState();
}

class _RecordingStatusCardState extends State<RecordingStatusCard>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotionOf(context)) {
      _pulse.stop();
      _pulse.value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.totalSeconds;
    final elapsed = widget.elapsedSeconds.clamp(0, total);
    final remaining = total - elapsed;
    return CheckinSection(
      accent: kDanger,
      child: Semantics(
        liveRegion: true,
        label:
            'Recording. $elapsed of $total seconds. $remaining seconds left.',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FadeTransition(
                  opacity: Tween(begin: .35, end: 1.0).animate(_pulse),
                  child: const Icon(Icons.circle, size: 12, color: kDanger),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Recording',
                    style: TextStyle(
                      color: kDanger,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  '$elapsed / $total s',
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                minHeight: 6,
                value: total == 0 ? null : elapsed / total,
                color: kDanger,
                backgroundColor: kSurface3,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Speak naturally and keep one face in view. Analysis starts when you stop or time runs out.',
              style: TextStyle(color: kText2, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

// Per-modality status.

enum ModalityState { used, notUsed, lowQuality, unavailable }

class ModalityStatus {
  const ModalityStatus({
    required this.channel,
    required this.title,
    required this.state,
    required this.detail,
    this.label,
  });
  final String channel, title, detail;
  final ModalityState state;
  final String? label;

  String get stateText => switch (state) {
    ModalityState.used => 'Used in combined check',
    ModalityState.notUsed => 'Analysed, not combined',
    ModalityState.lowQuality => 'Quality too low',
    ModalityState.unavailable => 'Unavailable',
  };

  /// Reads the statuses from existing result fields only.
  static List<ModalityStatus> fromResult(VideoCheckinResult result) {
    final weights = result.fusion?.weights ?? const <String, double>{};
    ModalityState included(String channel) => weights.containsKey(channel)
        ? ModalityState.used
        : ModalityState.notUsed;

    final voice = result.voice;
    final text = result.text;
    final ModalityStatus textStatus;
    if (text != null) {
      textStatus = ModalityStatus(
        channel: 'text',
        title: 'Text analysis',
        state: included('text'),
        label: text.label,
        detail: 'Emotion estimated from the words in your transcript.',
      );
    } else if (voice?.hasTranscript == true) {
      textStatus = const ModalityStatus(
        channel: 'text',
        title: 'Text analysis',
        state: ModalityState.unavailable,
        detail:
            'A transcript was made, but the text model could not run. Your words were not used.',
      );
    } else {
      textStatus = const ModalityStatus(
        channel: 'text',
        title: 'Text analysis',
        state: ModalityState.unavailable,
        detail:
            'No transcript. Speech may have been too quiet, or transcription needs sign-in and internet.',
      );
    }

    final ModalityStatus voiceStatus;
    if (voice == null || voice.status == 'unavailable') {
      voiceStatus = const ModalityStatus(
        channel: 'voice',
        title: 'Voice analysis',
        state: ModalityState.unavailable,
        detail:
            'Voice analysis did not return a result. It needs sign-in and a working connection.',
      );
    } else if (!voice.isReliable) {
      voiceStatus = const ModalityStatus(
        channel: 'voice',
        title: 'Voice analysis',
        state: ModalityState.lowQuality,
        detail:
            'The voice model was not confident enough, so its result was left out.',
      );
    } else {
      voiceStatus = ModalityStatus(
        channel: 'voice',
        title: 'Voice analysis',
        state: included('voice'),
        label: voice.displayLabel,
        detail: 'Emotion estimated from how you spoke.',
      );
    }

    final face = result.evidence.where((e) => e.modality == 'face').firstOrNull;
    final diagnostics = result.faceDiagnostics;
    final ModalityStatus faceStatus;
    if (face != null && face.scores.isNotEmpty) {
      final top = face.scores.entries.reduce(
        (a, b) => a.value >= b.value ? a : b,
      );
      faceStatus = ModalityStatus(
        channel: 'face',
        title: 'Face analysis',
        state: included('face'),
        label: top.key,
        detail:
            'Expression estimated from face frames that passed quality checks.',
      );
    } else if (diagnostics != null && diagnostics.attempted > 0) {
      faceStatus = ModalityStatus(
        channel: 'face',
        title: 'Face analysis',
        state: ModalityState.lowQuality,
        detail:
            '${diagnostics.accepted} of ${diagnostics.attempted} face checks passed. '
            'Try brighter, even light with one face toward the camera.',
      );
    } else {
      faceStatus = const ModalityStatus(
        channel: 'face',
        title: 'Face analysis',
        state: ModalityState.unavailable,
        detail: 'No usable face was found in the video frames.',
      );
    }
    return [textStatus, voiceStatus, faceStatus];
  }
}

const _channelIcons = {
  'text': Icons.notes_rounded,
  'voice': Icons.graphic_eq_rounded,
  'face': Icons.face_retouching_natural,
};

const channelNames = {'text': 'Text', 'voice': 'Voice', 'face': 'Face'};

class ModalityStatusTile extends StatelessWidget {
  const ModalityStatusTile({super.key, required this.status});
  final ModalityStatus status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status.state) {
      ModalityState.used => kAccent3,
      ModalityState.notUsed => kAccent,
      ModalityState.lowQuality => kAccent4,
      ModalityState.unavailable => kText3,
    };
    final value = status.label ?? 'No estimate';
    return Semantics(
      container: true,
      label:
          '${status.title}. ${status.stateText}. Result: $value. ${status.detail}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: kSurface2,
          borderRadius: BorderRadius.circular(16),
          border: Border(left: BorderSide(color: color, width: 3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(_channelIcons[status.channel], color: color, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        status.title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      _Pill(text: status.stateText, color: color),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: status.label == null ? kText2 : kText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    status.detail,
                    style: const TextStyle(color: kText2, fontSize: 12.5),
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

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

// Combined (late fusion) result.

class CombinedResultCard extends StatelessWidget {
  const CombinedResultCard({super.key, required this.result});
  final VideoCheckinResult result;

  @override
  Widget build(BuildContext context) {
    final fusion = result.fusion;
    final statuses = ModalityStatus.fromResult(result);
    final missing = statuses
        .where((s) => s.state != ModalityState.used)
        .map((s) => channelNames[s.channel]!)
        .toList();
    return CheckinSection(
      accent: fusion?.hasEstimate == true ? kAccent3 : kAccent4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('Combined result', icon: Icons.merge_type_rounded),
          if (fusion != null)
            FusionSummary(result: fusion, showDebug: false)
          else ...[
            Text(
              'Not enough evidence',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text(
              'No signal passed the quality checks, so no combined result is given. '
              'Try again with clear speech and one well-lit face.',
            ),
          ],
          if (fusion != null && fusion.weights.isNotEmpty) ...[
            const SizedBox(height: 14),
            WeightBar(weights: fusion.weights),
          ],
          if (missing.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Not in the combined check: ${missing.join(', ')}. '
              'Missing signals are left out, not guessed.',
              style: const TextStyle(color: kText2, fontSize: 13),
            ),
          ],
          const SizedBox(height: 10),
          const Text(
            'How it works: the text, voice and face models each give their own result. '
            'The app then combines the usable ones using quality and confidence checks.',
            style: TextStyle(color: kText2, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}

/// Share of the fusion calculation per channel, with a text equivalent.
class WeightBar extends StatelessWidget {
  const WeightBar({super.key, required this.weights});
  final Map<String, double> weights;

  static const _colors = {'text': kAccent, 'voice': kAccent2, 'face': kAccent3};

  @override
  Widget build(BuildContext context) {
    final entries = weights.entries.where((e) => e.value > 0).toList();
    final total = entries.fold(0.0, (sum, e) => sum + e.value);
    if (total <= 0) return const SizedBox.shrink();
    String pct(double v) => '${(v / total * 100).round()}%';
    final description = entries
        .map((e) => '${channelNames[e.key] ?? e.key} ${pct(e.value)}')
        .join(', ');
    return Semantics(
      label:
          'Share of the combined calculation: $description. This is weighting, not accuracy.',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Share of the calculation',
            style: TextStyle(fontSize: 12.5, color: kText2),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 8,
              child: Row(
                children: [
                  for (final e in entries)
                    Expanded(
                      flex: (e.value / total * 1000).round().clamp(1, 1000),
                      child: ColoredBox(color: _colors[e.key] ?? kText2),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final e in entries)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.circle,
                      size: 8,
                      color: _colors[e.key] ?? kText2,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${channelNames[e.key] ?? e.key} ${pct(e.value)}',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Weighting, not accuracy.',
            style: TextStyle(fontSize: 11.5, color: kText3),
          ),
        ],
      ),
    );
  }
}

// Research comparison (feature-level fusion).

class ResearchFusionCard extends StatelessWidget {
  const ResearchFusionCard({super.key, required this.result});
  final VideoCheckinResult result;

  @override
  Widget build(BuildContext context) {
    final label = result.researchFusionLabel;
    final statuses = {
      for (final s in ModalityStatus.fromResult(result)) s.channel: s,
    };
    bool usable(String c) =>
        statuses[c]!.label != null &&
        statuses[c]!.state != ModalityState.lowQuality;
    final seconds = result.durationMs / 1000;
    final checks = <(String, bool)>[
      (
        'Clip length 3 to 14 seconds (${seconds.toStringAsFixed(1)} s)',
        result.durationMs >= 3000 && result.durationMs <= 14000,
      ),
      ('Usable words', usable('text')),
      ('Usable voice', usable('voice')),
      ('Usable face', usable('face')),
    ];
    return CheckinSection(
      accent: kAccent2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel(
            'Trained feature fusion research comparison',
            icon: Icons.science_outlined,
          ),
          if (label != null) ...[
            Text(
              'Research estimate: $label',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              'One small trained model read word, voice and face features from this clip together. '
              'It is shown for comparison only. It does not change the combined result above, '
              'your saved check-in or any support suggestion, and it has not been shown to be more accurate.',
              style: TextStyle(color: kText2, fontSize: 13),
            ),
          ] else ...[
            Text(
              'Not available for this clip',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              'The research model only runs when all three inputs are usable. No score is shown instead of a guess.',
              style: TextStyle(color: kText2, fontSize: 13),
            ),
            const SizedBox(height: 8),
            for (final (text, ok) in checks)
              Semantics(
                label: '$text: ${ok ? 'met' : 'not met'}',
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Icon(
                        ok ? Icons.check_rounded : Icons.close_rounded,
                        size: 18,
                        color: ok ? kAccent3 : kAccent4,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(text, style: const TextStyle(fontSize: 13)),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 4),
            const Text(
              'It also needs the voice measurements and the bundled research model.',
              style: TextStyle(color: kText3, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

// Error state.

class CheckinErrorCard extends StatelessWidget {
  const CheckinErrorCard({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = 'Try again',
  });
  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) => CheckinSection(
    accent: kDanger,
    child: Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, color: kDanger),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message),
                if (onRetry != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(retryLabel),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
