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
    return Scaffold(
      appBar: AppBar(title: const Text('Multimodal Analysis')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          FilledButton.icon(
            onPressed: () => _collect(const VideoCheckinScreen()),
            icon: const Icon(Icons.video_camera_front),
            label: const Text('One recording · Video check-in'),
          ),
          OutlinedButton.icon(
            onPressed: () => _collect(const VideoCheckinScreen()),
            icon: const Icon(Icons.video_library),
            label: const Text('Upload video · up to 35 seconds'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Collect signals about the same moment. Evidence expires after five minutes.',
          ),
          Wrap(
            spacing: 8,
            children: [
              ActionChip(
                label: const Text('Text check-in'),
                onPressed: () => _collect(const EmotionCheckInScreen()),
              ),
              ActionChip(
                label: const Text('Voice'),
                onPressed: () => _collect(const VoiceAnalysisScreen()),
              ),
              ActionChip(
                label: const Text('Face'),
                onPressed: () => _collect(const FaceScanScreen()),
              ),
              ActionChip(
                label: const Text('Eye & head'),
                onPressed: () => _collect(const EyeHeadTrackingScreen()),
              ),
            ],
          ),
          ..._state.evidence.map(
            (e) => ListTile(
              title: Text(e.modality),
              subtitle: Text('Captured ${e.capturedAt.toLocal()}'),
            ),
          ),
          OutlinedButton(
            onPressed: () => setState(_refresh),
            child: const Text('Refresh analysis'),
          ),
          if (result == null)
            const Text('Collect a valid text, voice or face signal to begin.')
          else ...[
            const SizedBox(height: 16),
            FusionSummary(result: result, showObservations: true),
            for (final signal in result.modalityLeaders.entries)
              ListTile(
                title: Text(
                  signal.key == 'text'
                      ? 'Emotion in your words'
                      : signal.key == 'voice'
                      ? 'Voice expression'
                      : 'Facial expression',
                ),
                subtitle: Text(signal.value),
              ),
            ExpansionTile(
              title: const Text('Detailed observations (debug)'),
              children: [
                for (final evidence in _state.evidence)
                  if (result.weights.containsKey(evidence.modality))
                    for (final observation in evidence.observations)
                      Text('${evidence.modality}: $observation'),
              ],
            ),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save Fusion Report'),
            ),
          ],
          const SizedBox(height: 20),
          Text('Saved reports · ${AccountService.instance.displayName}'),
          Text(AccountService.instance.syncLabel),
          ..._saved.map(
            (report) => ListTile(
              title: Text('${report['emotion']}'),
              subtitle: Text('${report['capturedAt']}'),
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
          ),
        ],
      ),
    );
  }
}
