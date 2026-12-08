import 'package:flutter/material.dart';

import '../services/account_service.dart';
import '../services/insights_analytics_service.dart';
import '../services/report_sharing_service.dart';

class WellnessReportScreen extends StatefulWidget {
  const WellnessReportScreen({super.key});

  @override
  State<WellnessReportScreen> createState() => _WellnessReportScreenState();
}

class _WellnessReportScreenState extends State<WellnessReportScreen> {
  final _account = AccountService.instance;
  final _service = const ReportSharingService();
  late final _scope = _account.scope;
  InsightsRange _range = InsightsRange.week;
  bool _trends = true, _triggers = true, _cbt = true, _notes = false;
  bool _consent = false, _busy = false;
  WellnessReport? _report;
  String? _error;

  void _edit(VoidCallback change) => setState(() {
    change();
    _consent = false;
    _report = null;
    _error = null;
  });

  bool get _validScope => _account.scope == _scope && !_account.switching;

  void _preview() {
    try {
      final report = _service.generate(
        _account.records,
        range: _range,
        now: DateTime.now(),
        consented: _consent,
        privacy: ReportPrivacy(
          trends: _trends,
          triggers: _triggers,
          cbt: _cbt,
          notes: _notes,
        ),
      );
      setState(() {
        _report = report;
        _error = null;
      });
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> _send(WellnessReport report, {required bool share}) async {
    if (!_validScope || !_consent || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (share) {
        await _service.share(report);
      } else {
        final saved = await _service.save(report, DateTime.now());
        if (saved) {
          try {
            await _account.saveReportAudit(
              report.audit(DateTime.now()),
              scope: _scope,
            );
          } catch (_) {
            if (mounted) {
              setState(
                () => _error =
                    'Report saved. The local export log could not be updated.',
              );
            }
            return;
          }
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Wellness report saved.')),
            );
          }
        }
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not open ${share ? 'the share sheet' : 'the file picker'} on this device.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _account,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Generate & Share Wellness Report')),
      body: !_validScope
          ? const Center(
              child: Text(
                'Account changed. Reopen the report from your current account.',
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                DropdownButtonFormField<InsightsRange>(
                  initialValue: _range,
                  decoration: const InputDecoration(labelText: 'Report range'),
                  items: [
                    for (final range in InsightsRange.values)
                      DropdownMenuItem(
                        value: range,
                        child: Text(range.exportLabel),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (range) {
                          if (range != null) _edit(() => _range = range);
                        },
                ),
                CheckboxListTile(
                  title: const Text('Include emotion trends & wellness score'),
                  value: _trends,
                  onChanged: _busy ? null : (v) => _edit(() => _trends = v!),
                ),
                CheckboxListTile(
                  title: const Text('Include trigger categories'),
                  value: _triggers,
                  onChanged: _busy ? null : (v) => _edit(() => _triggers = v!),
                ),
                CheckboxListTile(
                  title: const Text('Include CBT completions'),
                  value: _cbt,
                  onChanged: _busy ? null : (v) => _edit(() => _cbt = v!),
                ),
                CheckboxListTile(
                  title: const Text('Include mood notes / transcripts'),
                  value: _notes,
                  onChanged: _busy ? null : (v) => _edit(() => _notes = v!),
                ),
                CheckboxListTile(
                  title: const Text(
                    'I agree to export the sections I selected',
                  ),
                  subtitle: const Text(
                    'Review the preview before choosing where to save or whom to share it with.',
                  ),
                  value: _consent,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() {
                          _consent = v!;
                          _report = null;
                        }),
                ),
                FilledButton(
                  onPressed:
                      _consent &&
                          !_busy &&
                          (_trends || _triggers || _cbt || _notes)
                      ? _preview
                      : null,
                  child: const Text('Preview report'),
                ),
                if (_error != null) Text(_error!),
                if (_report case final report?) ...[
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _send(report, share: false),
                    icon: const Icon(Icons.save_alt),
                    label: const Text('Save text file'),
                  ),
                  if (_service.canShare(report))
                    FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _send(report, share: true),
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share summary'),
                    )
                  else
                    const Text(
                      'This report is too large for the share sheet. Save it as a text file.',
                    ),
                  SelectableText(report.text),
                ],
              ],
            ),
    ),
  );
}
