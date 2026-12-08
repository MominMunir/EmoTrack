import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:EmoTrack/screens/auth_screen.dart';
import 'package:EmoTrack/services/account_service.dart';
import 'package:EmoTrack/widgets/primary_button.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AccountService.instance.useLocalStoreForTesting(
      await SharedPreferences.getInstance(),
    );
  });
  test('credential and connection failures return usable messages', () {
    expect(
      AccountService.errorMessage(
        FirebaseAuthException(code: 'invalid-credential'),
      ),
      contains('incorrect'),
    );
    expect(
      AccountService.errorMessage(
        FirebaseAuthException(code: 'network-request-failed'),
      ),
      contains('Internet'),
    );
    expect(
      AccountService.errorMessage(
        FirebaseAuthException(code: 'email-already-in-use'),
      ),
      contains('reset'),
    );
  });
  testWidgets('login rejects invalid input without navigating', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AuthScreen()));
    await tester.tap(find.byType(PrimaryButton));
    await tester.pump();
    expect(find.text('Please enter a valid email address.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('missing Firebase config gives a recoverable login error', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AuthScreen()));
    await tester.enterText(find.byType(TextField).at(0), 'user@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'password123');
    await tester.ensureVisible(find.byType(PrimaryButton));
    await tester.tap(find.byType(PrimaryButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('Configure Firebase first'), findsOneWidget);
    expect(find.text('Please wait…'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
