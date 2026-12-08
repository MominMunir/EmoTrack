import 'package:EmoTrack/services/care_follow_up_service.dart';
import 'package:EmoTrack/widgets/care_follow_up_option.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _assignment = (
  id: 'test-assignment',
  clinicianUid: 'fixture-clinician',
  label: 'Test clinician',
);

class _CareService implements CareFollowUpService {
  _CareService({required this.enabled, this.failFirst = false});

  final bool enabled, failFirst;
  final submitted = <CareAssignment>[];

  @override
  Future<CareSettings> settings() async => (
    assignment: _assignment,
    consentEnabled: enabled,
    clinician: false,
    canRemove: enabled,
  );

  @override
  Future<CareDelivery> request(CareAssignment intended) async {
    submitted.add(intended);
    if (failFirst && submitted.length == 1) throw StateError('Offline');
    return CareDelivery.submitted;
  }

  @override
  Future<void> acknowledge(String patient) async {}

  @override
  Stream<CareInbox> inbox() => const Stream.empty();

  @override
  Future<void> setConsent(CareAssignment? assignment, bool enabled) async {}
}

void main() {
  testWidgets('check-in permission requires enrollment and starts unchecked', (
    tester,
  ) async {
    CareAssignment? selected;
    Future<void> show(_CareService service) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CareFollowUpOption(
              key: ValueKey(service.enabled),
              service: service,
              selected: null,
              onChanged: (value) => selected = value,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(_CareService(enabled: false));
    expect(find.byType(CheckboxListTile), findsNothing);
    final service = _CareService(enabled: true);
    await show(service);
    final option = find.byType(CheckboxListTile);
    expect(tester.widget<CheckboxListTile>(option).value, isFalse);
    await tester.tap(option);
    expect(selected, _assignment);
    expect(service.submitted, isEmpty);
  });

  testWidgets(
    'a failed delivery reports uncertainty and retries the same assignment',
    (tester) async {
      final service = _CareService(enabled: true, failFirst: true);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CareDeliveryStatus(service: service, assignment: _assignment),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be confirmed'), findsOneWidget);
      await tester.tap(find.text('Retry online'));
      await tester.pumpAndSettle();
      expect(find.textContaining('submitted'), findsOneWidget);
      expect(service.submitted, [_assignment, _assignment]);
    },
  );
}
