import 'package:EmoTrack/screens/cbt_exercise_screen.dart';
import 'package:EmoTrack/screens/crisis_screen.dart';
import 'package:EmoTrack/screens/insights_screen.dart';
import 'package:EmoTrack/screens/main_shell_screen.dart';
import 'package:EmoTrack/screens/wellness_report_screen.dart';
import 'package:EmoTrack/screens/wellness_screen.dart';
import 'package:EmoTrack/services/account_local_store.dart';
import 'package:EmoTrack/services/account_service.dart';
import 'package:EmoTrack/services/report_sharing_service.dart';
import 'package:EmoTrack/services/wellness_exercises.dart';
import 'package:EmoTrack/widgets/bottom_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _app(WidgetTester tester, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(800, 1100));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _mood(
  AccountService account,
  int days,
  String mood, {
  List<String>? tags,
}) => account.saveRecord('checkin', {
  'capturedAt': DateTime.now()
      .subtract(Duration(days: days))
      .toUtc()
      .toIso8601String(),
  'reportedMood': mood,
  'contextTags': ?tags,
});

void main() {
  final account = AccountService.instance;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await account.useLocalStoreForTesting(
      await SharedPreferences.getInstance(),
    );
  });

  testWidgets(
    'Insights renders history, switches ranges and updates after saves',
    (tester) async {
      await tester.runAsync(() async {
        await _mood(account, 1, 'calm', tags: ['work']);
        await _mood(account, 10, 'sadness');
      });
      await _app(tester, const InsightsScreen());
      expect(find.text('Insufficient history'), findsWidgets);
      expect(find.text('Work & Deadlines'), findsOneWidget);
      expect(find.text('sadness'), findsNothing);
      await _tap(tester, find.text('This Week'));
      await _tap(tester, find.text('Past 30 Days').last);
      expect(find.text('48 / 100'), findsOneWidget);
      expect(find.text('sadness'), findsOneWidget);
      expect(find.text('2 self-reported · 0 model estimates'), findsOneWidget);
      await tester.runAsync(() => _mood(account, 0, 'happiness'));
      await tester.pumpAndSettle();
      expect(find.text('62 / 100'), findsOneWidget);
      expect(find.byType(BottomNavBar), findsNothing);
    },
  );

  testWidgets(
    'every exercise opens and completing a journal logs only completion metadata',
    (tester) async {
      await tester.runAsync(() => _mood(account, 0, 'anxiety'));
      await _app(tester, const WellnessScreen());
      expect(find.text('5-4-3-2-1 Grounding'), findsOneWidget);
      for (final exercise in WellnessExercise.values) {
        final card = find.text(exercise.label);
        await tester.scrollUntilVisible(card, 160);
        await _tap(tester, card);
        expect(find.byType(CbtExerciseScreen), findsOneWidget);
        expect(find.text(exercise.title), findsOneWidget);
        if (exercise == WellnessExercise.gratitude) {
          await tester.tap(find.byType(CheckboxListTile).first);
          await tester.enterText(
            find.byType(TextField),
            'SYNTHETIC PRIVATE REFLECTION',
          );
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          await _tap(tester, find.text('Mark exercise as done'));
          // The mock preferences outbox was initialized in the real async zone.
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          await tester.pumpAndSettle();
          expect(account.ofKind('cbt'), hasLength(1));
        } else {
          await _tap(tester, find.byIcon(Icons.arrow_back_rounded));
        }
        expect(
          find.byType(CbtExerciseScreen),
          findsNothing,
          reason: 'Returned from ${exercise.label}',
        );
      }
      final completion = account.ofKind('cbt').single;
      expect(completion['interventionId'], 'gratitude');
      expect(completion['stepsCompleted'], 1);
      expect(
        completion.values,
        isNot(contains('SYNTHETIC PRIVATE REFLECTION')),
      );
    },
  );

  testWidgets(
    'box breathing timer starts at four and can pause, resume, and reset',
    (tester) async {
      await _app(
        tester,
        CbtExerciseScreen(
          intervention: WellnessExercise.breathing.intervention(),
        ),
      );
      expect(find.text('Ready · 4s rhythm'), findsOneWidget);
      await _tap(tester, find.text('Start'));
      expect(find.text('Inhale · 4'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Inhale · 2'), findsOneWidget);
      await _tap(tester, find.text('Pause'));
      expect(find.text('Resume'), findsOneWidget);
      expect(find.text('Reset'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Inhale · 2'), findsOneWidget);
      await _tap(tester, find.text('Resume'));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Hold · 4'), findsOneWidget);
      await _tap(tester, find.text('Reset'));
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('Ready · 4s rhythm'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Home quick actions open back routes and the shared tab bar still switches tabs',
    (tester) async {
      await tester.runAsync(
        () => account.updateProfile({'remindersEnabled': true}),
      );
      await _app(tester, const MainShellScreen());
      expect(find.byType(BottomNavBar), findsOneWidget);
      expect(find.text('Take a moment to check in today'), findsOneWidget);
      await _tap(tester, find.text('Breathing'));
      expect(find.byType(WellnessScreen), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.byType(BottomNavBar), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.runAsync(() => _mood(account, 0, 'calm'));
      await tester.pumpAndSettle();
      expect(find.text('Take a moment to check in today'), findsNothing);
      final nav = find.byType(BottomNavBar);
      await _tap(
        tester,
        find.descendant(of: nav, matching: find.text('Insights')),
      );
      expect(find.byType(InsightsScreen), findsOneWidget);
      expect(find.byType(BottomNavBar), findsOneWidget);
    },
  );

  testWidgets(
    'report preview requires consent and SAF receives only selected sections',
    (tester) async {
      await tester.runAsync(
        () => account.saveRecord('checkin', {
          'capturedAt': DateTime.now().toUtc().toIso8601String(),
          'emotion': 'sadness',
          'transcript': 'SYNTHETIC PRIVATE TRANSCRIPT',
        }),
      );
      MethodCall? saveCall;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ReportSharingService.channel,
        (call) async {
          saveCall = call;
          return true;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          ReportSharingService.channel,
          null,
        ),
      );
      await _app(tester, const WellnessReportScreen());
      final notes = find.widgetWithText(
        CheckboxListTile,
        'Include mood notes / transcripts',
      );
      expect(tester.widget<CheckboxListTile>(notes).value, isFalse);
      final preview = find.widgetWithText(FilledButton, 'Preview report');
      expect(tester.widget<FilledButton>(preview).onPressed, isNull);
      await _tap(
        tester,
        find.text('I agree to export the sections I selected'),
      );
      await _tap(tester, preview);
      await _tap(tester, find.text('Save text file'));
      expect(saveCall?.method, 'saveWellnessText');
      expect(
        (saveCall?.arguments as Map)['filename'],
        matches(r'^emotrack_wellness_\d+\.txt$'),
      );
      expect(
        (saveCall?.arguments as Map)['content'],
        isNot(contains('SYNTHETIC PRIVATE')),
      );
      final store = await tester.runAsync(() async {
        return AccountLocalStore(await SharedPreferences.getInstance());
      });
      final audit = store!.read(account.scope)['lastWellnessExport'] as Map;
      expect(audit['recordCount'], 1);
      expect((audit['privacy'] as Map)['notes'], isFalse);
    },
  );

  testWidgets(
    'crisis support buttons dial the same configured line and open the trusted SMS',
    (tester) async {
      await tester.runAsync(
        () => account.saveTrustedContact(
          TrustedContact(name: 'Test Contact', phone: '+923001234567'),
          scope: account.scope,
        ),
      );
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final urls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        urls.add((call.arguments as Map)['url'] as String);
        return true;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await _app(tester, const CrisisScreen());
      await _tap(tester, find.text('Call Umang Helpline (Pakistan) now'));
      await _tap(tester, find.text('Umang Helpline (Pakistan)'));
      await _tap(tester, find.text('Call Test Contact'));
      await _tap(tester, find.text('Text Test Contact'));
      expect(urls.take(2), ['tel:03117786264', 'tel:03117786264']);
      expect(urls[2], 'tel:+923001234567');
      expect(urls[3], startsWith('sms:+923001234567?body='));
    },
  );
}
