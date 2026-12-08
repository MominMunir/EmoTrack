import 'package:flutter/material.dart';

import '../services/account_service.dart';
import '../services/care_follow_up_service.dart';

class CareFollowUpScreen extends StatefulWidget {
  const CareFollowUpScreen({super.key, required this.service});

  final CareFollowUpService service;

  @override
  State<CareFollowUpScreen> createState() => _CareFollowUpScreenState();
}

class _CareFollowUpScreenState extends State<CareFollowUpScreen> {
  final _account = AccountService.instance;
  late final _scope = _account.scope;
  late var _settings = widget.service.settings();
  late final _inbox = widget.service.inbox();
  bool _busy = false;

  void _reload() => setState(() => _settings = widget.service.settings());

  Future<void> _changeConsent(CareAssignment? assignment, bool enable) async {
    setState(() => _busy = true);
    try {
      await widget.service.setConsent(assignment, enable);
      if (mounted) _reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update permission. Try again online.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _acknowledge(String patient) async {
    setState(() => _busy = true);
    try {
      await widget.service.acknowledge(patient);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not acknowledge the request. Try again online.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Care follow-up')),
    body: AnimatedBuilder(
      animation: _account,
      builder: (context, _) {
        if (_account.scope != _scope || _account.careFollowUp == null) {
          return const Center(
            child: Text('Sign in to the original account to continue.'),
          );
        }
        return FutureBuilder<CareSettings>(
          future: _settings,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final settings = snapshot.data;
            if (settings == null) {
              return Center(
                child: TextButton(
                  onPressed: _reload,
                  child: const Text(
                    'Care follow-up is unavailable. Retry online',
                  ),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'A follow-up request goes to an assigned clinician’s private inbox. '
                  'It contains your care account reference and request time. '
                  'The inbox is for routine follow-up. Use immediate support options '
                  'on the support screen if you need urgent help.',
                ),
                const SizedBox(height: 12),
                if (settings.assignment case final assignment?)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Allow requests to ${assignment.label}'),
                    subtitle: const Text(
                      'You choose separately for each check-in. Turning this off '
                      'also removes your current request from the inbox.',
                    ),
                    value: settings.consentEnabled,
                    onChanged: _busy
                        ? null
                        : (value) => _changeConsent(assignment, value),
                  )
                else
                  const Text(
                    'Your care provider has yet to assign a clinician.',
                  ),
                if (settings.canRemove && !settings.consentEnabled)
                  TextButton(
                    onPressed: _busy ? null : () => _changeConsent(null, false),
                    child: const Text('Remove previous permission and request'),
                  ),
                if (settings.clinician) ...[
                  const Divider(height: 32),
                  Text(
                    'Clinician inbox',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  StreamBuilder<CareInbox>(
                    stream: _inbox,
                    builder: (context, inbox) {
                      if (inbox.hasError) {
                        return const Text('Could not load the inbox.');
                      }
                      final data = inbox.data;
                      if (data == null) return const LinearProgressIndicator();
                      if (!data.online) {
                        return const Text(
                          'Connect to check for care requests.',
                        );
                      }
                      final requests = data.requests;
                      if (requests.isEmpty) {
                        return const Text('No requests to show.');
                      }
                      return Column(
                        children: [
                          for (final request in requests)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text('Care account ${request.patient}'),
                              subtitle: Text(
                                MaterialLocalizations.of(
                                  context,
                                ).formatMediumDate(
                                  request.requestedAt.toLocal(),
                                ),
                              ),
                              trailing: request.acknowledged
                                  ? const Text('Acknowledged')
                                  : TextButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _acknowledge(request.patient),
                                      child: const Text('Acknowledge'),
                                    ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            );
          },
        );
      },
    ),
  );
}
