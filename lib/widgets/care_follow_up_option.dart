import 'package:flutter/material.dart';

import '../services/care_follow_up_service.dart';

/// The selected assignment travels only with the current check-in.
class CareFollowUpOption extends StatefulWidget {
  const CareFollowUpOption({
    super.key,
    required this.service,
    required this.selected,
    required this.onChanged,
  });

  final CareFollowUpService service;
  final CareAssignment? selected;
  final ValueChanged<CareAssignment?>? onChanged;

  @override
  State<CareFollowUpOption> createState() => _CareFollowUpOptionState();
}

class _CareFollowUpOptionState extends State<CareFollowUpOption> {
  late final _settings = widget.service.settings();

  @override
  Widget build(BuildContext context) => FutureBuilder<CareSettings>(
    future: _settings,
    builder: (context, snapshot) {
      final assignment = snapshot.data?.assignment;
      if (assignment == null || snapshot.data?.consentEnabled != true) {
        return const SizedBox.shrink();
      }
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: widget.selected == assignment,
        title: Text(
          'Ask ${assignment.label} to follow up if urgent support opens',
        ),
        subtitle: const Text(
          'Applies to this check-in and shares a private inbox request.',
        ),
        onChanged: widget.onChanged == null
            ? null
            : (enabled) =>
                  widget.onChanged!(enabled == true ? assignment : null),
      );
    },
  );
}

class CareDeliveryStatus extends StatefulWidget {
  const CareDeliveryStatus({
    super.key,
    required this.service,
    required this.assignment,
  });

  final CareFollowUpService service;
  final CareAssignment assignment;

  @override
  State<CareDeliveryStatus> createState() => _CareDeliveryStatusState();
}

class _CareDeliveryStatusState extends State<CareDeliveryStatus> {
  late var _delivery = widget.service.request(widget.assignment);

  @override
  Widget build(BuildContext context) => FutureBuilder<CareDelivery>(
    future: _delivery,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Text('Submitting your follow-up request…');
      }
      if (snapshot.hasError) {
        return Column(
          children: [
            const Text('The follow-up request could not be confirmed.'),
            TextButton(
              onPressed: () => setState(() {
                _delivery = widget.service.request(widget.assignment);
              }),
              child: const Text('Retry online'),
            ),
          ],
        );
      }
      return Text(switch (snapshot.data) {
        CareDelivery.submitted =>
          'Follow-up request submitted to your clinician’s inbox.',
        CareDelivery.alreadyPending =>
          'Your earlier follow-up request is still in the inbox.',
        CareDelivery.recent =>
          'Your clinician already acknowledged a recent request.',
        _ => 'Follow-up permission or the assigned clinician changed.',
      });
    },
  );
}
