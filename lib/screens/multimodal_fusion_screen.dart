import 'dart:async';
import 'package:flutter/material.dart';
import '../services/account_service.dart';
import '../models/multimodal_models.dart';
import '../services/emotion_state_service.dart';
import 'emotion_checkin_screen.dart';
import 'voice_analysis_screen.dart';
import 'face_scan_screen.dart';
import 'eye_head_tracking_screen.dart';
import 'video_checkin_screen.dart';
import '../widgets/fusion_summary.dart';
import '../widgets/video_checkin_parts.dart';
import '../services/multimodal_fusion_service.dart';
import '../theme/colors.dart';

class MultimodalFusionScreen extends StatefulWidget {
  const MultimodalFusionScreen({super.key});
  @override
  State<MultimodalFusionScreen> createState() => _MultimodalFusionScreenState();
}

class _MultimodalFusionScreenState extends State<MultimodalFusionScreen> {
  final _state = EmotionStateService.instance;
  FusionResult? _result;
  bool _saving = false;
  Timer? _refreshTimer;
  List<Map<String, dynamic>> _saved = [];
  @override
  void initState() {
    super.initState();
    _refresh();
    _load();
    AccountService.instance.addListener(_accountChanged);
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(_refresh);
    });
  }

  @override
  void dispose() {
    AccountService.instance.removeListener(_accountChanged);
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _refresh() {
    _result = _state.generateFusion();
  }

  Future<void> _load() async {
    try {
      final saved = AccountService.instance.ofKind('fusion');
      if (mounted) setState(() => _saved = saved);
    } catch (_) {
      if (mounted) _message('Saved reports could not be loaded.');
    }
  }

  void _accountChanged() {
    if (mounted) unawaited(_load());
  }

  Future<void> _collect(Widget screen) async {
    final settings = AccountService.instance.profile;
    if ((screen is VoiceAnalysisScreen && settings['voiceEnabled'] == false) ||
        (screen is VideoCheckinScreen &&
            (settings['cameraEnabled'] == false ||
                settings['voiceEnabled'] == false)) ||
        ((screen is FaceScanScreen || screen is EyeHeadTrackingScreen) &&
            settings['cameraEnabled'] == false)) {
      _message('Enable this analysis in Profile first.');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(_refresh);
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  Future<void> _save() async {
    final result = _result;
    if (result == null || _saving) return;
    setState(() => _saving = true);
    try {
      await AccountService.instance.saveRecord(
        'fusion',
        result.toJson(),
        id: 'fusion_${result.capturedAt.microsecondsSinceEpoch}',
      );
      await _load();
      if (mounted) _message(AccountService.instance.syncLabel);
    } catch (_) {
      if (mounted) _message('Could not save the report. Please retry.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final now = DateTime.now();
    final byChannel = {for (final e in _state.evidence) e.modality: e};
    final behavior = _state.latestBehavior;
    return Scaffold(
      appBar: AppBar(
        surfaceTintColor: Colors.transparent,
        title: const Text('Multimodal Analysis'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            const Text(
              'See what your words, voice and face suggest about the same moment.',
              style: TextStyle(color: kText2),
            ),
            const SizedBox(height: 16),
            _videoCard(),
            const SizedBox(height: 24),
            const SectionLabel(
              'Or collect signals one at a time',
              icon: Icons.dashboard_customize_outlined,
            ),
            Text(
              'Each signal counts for ${MultimodalFusionService.maxAge.inMinutes} minutes, so collect them close together.',
              style: const TextStyle(color: kText2, fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns =
                    constraints.maxWidth >= 340 &&
                        MediaQuery.textScalerOf(context).scale(14) <= 18
                    ? 2
                    : 1;
                final tiles = [
                  SignalSourceTile(
                    icon: Icons.notes_rounded,
                    title: 'Text check-in',
                    status: signalAge(byChannel['text']?.capturedAt, now),
                    onTap: () => _collect(const EmotionCheckInScreen()),
                  ),
                  SignalSourceTile(
                    icon: Icons.graphic_eq_rounded,
                    title: 'Voice',
                    status: signalAge(byChannel['voice']?.capturedAt, now),
                    onTap: () => _collect(const VoiceAnalysisScreen()),
                  ),
                  SignalSourceTile(
                    icon: Icons.face_retouching_natural,
                    title: 'Face',
                    status: signalAge(byChannel['face']?.capturedAt, now),
                    onTap: () => _collect(const FaceScanScreen()),
                  ),
                  SignalSourceTile(
                    icon: Icons.remove_red_eye_outlined,
                    title: 'Eye & head',
                    status: signalAge(behavior?.capturedAt, now),
                    note: 'Movement only, not an emotion',
                    onTap: () => _collect(const EyeHeadTrackingScreen()),
                  ),
                ];
                final width =
                    (constraints.maxWidth - (columns - 1) * 10) / columns;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final tile in tiles)
                      SizedBox(width: width, child: tile),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                const Expanded(
                  child: SectionLabel(
                    'Combined result',
                    icon: Icons.merge_type_rounded,
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh combined result',
                  onPressed: () => setState(_refresh),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            AnimatedSwitcher(
              duration: motion(context, 220),
              child: result == null
                  ? CheckinSection(
                      key: const ValueKey('empty'),
                      child: Row(
                        children: const [
                          Icon(Icons.hourglass_empty_rounded, color: kText2),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'No combined result yet. Collect a text, voice or face signal above, or record a video check-in.',
                            ),
                          ),
                        ],
                      ),
                    )
                  : _resultCard(result),
            ),
            const SizedBox(height: 24),
            _savedSection(),
          ],
        ),
      ),
    );
  }

  Widget _videoCard() => CheckinSection(
    accent: kAccent,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: kAccent.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.video_camera_front, color: kAccent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Video check-in',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Text(
                    'Recommended. One recording gives words, voice and face together.',
                    style: TextStyle(color: kText2, fontSize: 12.5),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => _collect(const VideoCheckinScreen()),
          icon: const Icon(Icons.videocam_rounded),
          label: const Text('Record a video check-in'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(46),
          ),
          onPressed: () => _collect(const VideoCheckinScreen()),
          icon: const Icon(Icons.video_library_outlined),
          label: const Text('Upload a video (up to 35 seconds)'),
        ),
      ],
    ),
  );

  Widget _resultCard(FusionResult result) => CheckinSection(
    key: const ValueKey('result'),
    accent: result.hasEstimate ? kAccent3 : kAccent4,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FusionSummary(result: result, showObservations: true),
        if (result.weights.isNotEmpty) ...[
          const SizedBox(height: 12),
          WeightBar(weights: result.weights),
        ],
        if (result.modalityLeaders.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final signal in result.modalityLeaders.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(switch (signal.key) {
                      'text' => 'Text analysis',
                      'voice' => 'Voice analysis',
                      _ => 'Face analysis',
                    }, style: const TextStyle(color: kText2)),
                  ),
                  Flexible(
                    child: Text(
                      signal.value,
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
        ],
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Detailed observations (debug)'),
          children: [
            for (final evidence in _state.evidence)
              if (result.weights.containsKey(evidence.modality))
                for (final observation in evidence.observations)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text('${evidence.modality}: $observation'),
                  ),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_alt_rounded),
            label: Text(_saving ? 'Saving…' : 'Save Fusion Report'),
          ),
        ),
      ],
    ),
  );

  Widget _savedSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SectionLabel('Saved reports', icon: Icons.history_rounded),
      Text(
        '${AccountService.instance.displayName} · ${AccountService.instance.syncLabel}',
        style: const TextStyle(color: kText2, fontSize: 12.5),
      ),
      const SizedBox(height: 10),
      if (_saved.isEmpty)
        const CheckinSection(
          child: Text(
            'No saved fusion reports yet. Save a combined result to see it here.',
            style: TextStyle(color: kText2),
          ),
        )
      else
        CheckinSection(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              for (final report in _saved)
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: Text('${report['emotion']}'),
                  subtitle: Text(readableTime('${report['capturedAt']}')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: Text('${report['emotion']}'),
                      content: SingleChildScrollView(
                        child: Text(
                          (report['explanations'] as List? ?? []).join('\n\n'),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
    ],
  );
}

/// Status line for a collected signal, using the fusion expiry window.
String signalAge(DateTime? capturedAt, DateTime now) {
  if (capturedAt == null) return 'Not collected';
  final age = now.difference(capturedAt);
  if (age > MultimodalFusionService.maxAge) return 'Expired, collect again';
  final minutes = age.inMinutes;
  return minutes < 1 ? 'Collected just now' : 'Collected $minutes min ago';
}

/// Local date and time without seconds, for saved report lists.
String readableTime(String iso) {
  final time = DateTime.tryParse(iso)?.toLocal();
  if (time == null) return iso;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}

class SignalSourceTile extends StatelessWidget {
  const SignalSourceTile({
    super.key,
    required this.icon,
    required this.title,
    required this.status,
    required this.onTap,
    this.note,
  });
  final IconData icon;
  final String title, status;
  final String? note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final collected = status.startsWith('Collected');
    final color = collected
        ? kAccent3
        : status.startsWith('Expired')
        ? kAccent4
        : kText2;
    return Semantics(
      button: true,
      label: 'Open $title. $status.${note == null ? '' : ' $note.'}',
      excludeSemantics: true,
      child: Material(
        color: kSurface2,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 96),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: collected ? kAccent3.withValues(alpha: .5) : kBorder,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, color: collected ? kAccent3 : kText, size: 22),
                    const Spacer(),
                    Icon(
                      collected
                          ? Icons.check_circle_rounded
                          : Icons.add_circle_outline_rounded,
                      size: 18,
                      color: color,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(status, style: TextStyle(color: color, fontSize: 12)),
                if (note != null)
                  Text(
                    note!,
                    style: const TextStyle(color: kText3, fontSize: 11.5),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
