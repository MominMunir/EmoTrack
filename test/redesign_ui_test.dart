import 'package:EmoTrack/screens/cbt_exercise_screen.dart';
import 'package:EmoTrack/screens/insights_screen.dart';
import 'package:EmoTrack/screens/multimodal_fusion_screen.dart';
import 'package:EmoTrack/screens/profile_screen.dart';
import 'package:EmoTrack/screens/wellness_screen.dart';
import 'package:EmoTrack/services/account_service.dart';
import 'package:EmoTrack/services/insights_analytics_service.dart';
import 'package:EmoTrack/services/wellness_exercises.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _VerifiedDemoUser extends Fake implements User {
  @override
  String get uid => 'demo-user';

  @override
  String get email => 'demo@example.test';

  @override
  String get displayName => 'Demo';

  @override
  bool get emailVerified => true;

  @override
  List<UserInfo> get providerData => const [];
}

Future<void> _pumpApp(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(412, 892),
  double textScale = 1.0,
  bool disableAnimations = false,
  EdgeInsets viewInsets = EdgeInsets.zero,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          size: size,
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
          viewInsets: viewInsets,
        ),
        child: child!,
      ),
      home: child,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _saveMood(
  AccountService account,
  int daysAgo,
  String mood, {
  List<String>? tags,
}) => account.saveRecord('checkin', {
  'capturedAt': DateTime.now()
      .subtract(Duration(days: daysAgo))
      .toUtc()
      .toIso8601String(),
  'reportedMood': mood,
  'contextTags': ?tags,
});

String _isoDay(int daysAgo) {
  final day = InsightsAnalyticsService.calendarDay(
    DateTime.now().subtract(Duration(days: daysAgo)),
  );
  return day.toIso8601String().split('T').first;
}

void main() {
  final account = AccountService.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await account.useLocalStoreForTesting(
      await SharedPreferences.getInstance(),
    );
  });

  group('CBT Exercise redesign', () {
    testWidgets(
      'guides one step at a time, lets user revisit earlier steps, and prevents duplicate saves on double tap',
      (tester) async {
        await _pumpApp(
          tester,
          CbtExerciseScreen(
            intervention: WellnessExercise.reframing.intervention(
              emotion: 'sadness',
            ),
          ),
        );

        expect(find.text('1 of 3 steps'), findsOneWidget);
        expect(find.text('0 of 3 done'), findsOneWidget);

        await _tap(tester, find.text('Check & continue'));
        expect(find.text('2 of 3 steps'), findsOneWidget);
        expect(find.text('1 of 3 done'), findsOneWidget);

        await _tap(tester, find.text('Previous step'));
        expect(find.text('1 of 3 steps'), findsOneWidget);
        expect(find.text('Checked'), findsOneWidget);

        await tester.enterText(
          find.byType(TextField),
          'Session reflection note',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(find.text('Session reflection note'), findsOneWidget);

        // Rapid double-tap on Mark exercise as done must save only once.
        final doneButton = find.text('Mark exercise as done');
        await tester.ensureVisible(doneButton);
        await tester.tap(doneButton);
        await tester.tap(doneButton);
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();

        expect(account.ofKind('cbt'), hasLength(1));
        expect(find.text('Saved to wellness history'), findsOneWidget);
      },
    );

    testWidgets(
      'shows retry state when completion save fails due to account scope change',
      (tester) async {
        await _pumpApp(
          tester,
          CbtExerciseScreen(
            intervention: WellnessExercise.grounding.intervention(),
          ),
        );
        account.switching = true;
        addTearDown(() => account.switching = false);
        await _tap(tester, find.text('Mark exercise as done'));
        expect(find.text('Retry saving'), findsOneWidget);
        expect(find.textContaining('account changed'), findsOneWidget);

        account.switching = false;
        await _tap(tester, find.text('Retry saving'));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
        expect(account.ofKind('cbt'), hasLength(1));
        expect(find.text('Saved to wellness history'), findsOneWidget);
      },
    );

    testWidgets(
      'supports narrow layout, large text, reduced motion, and open keyboard',
      (tester) async {
        await _pumpApp(
          tester,
          CbtExerciseScreen(
            intervention: WellnessExercise.reframing.intervention(),
          ),
          size: const Size(320, 640),
          textScale: 1.5,
          disableAnimations: true,
          viewInsets: const EdgeInsets.only(bottom: 220),
        );
        final reflection = find.byType(TextField);
        final media = MediaQuery.of(tester.element(reflection));
        expect(media.disableAnimations, isTrue);
        expect(media.textScaler.scale(20), 30);
        final scaffoldMedia = MediaQuery.of(
          tester.element(find.byType(Scaffold)),
        );
        expect(scaffoldMedia.viewInsets.bottom, 220);
        expect(
          tester.getBottomLeft(find.byType(SingleChildScrollView)).dy,
          lessThanOrEqualTo(420),
        );
        await tester.ensureVisible(reflection);
        await tester.enterText(reflection, 'Checking keyboard fit');
        await tester.pumpAndSettle();
        expect(find.text('Checking keyboard fit'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Profile redesign', () {
    testWidgets(
      'displays guest status, updates preferences and profile, and opens real count shortcuts',
      (tester) async {
        await tester.runAsync(() async {
          await _saveMood(account, 0, 'calm');
          await _saveMood(account, 1, 'happiness');
          await account.saveRecord('cbt', {
            'capturedAt': DateTime.now().toUtc().toIso8601String(),
            'interventionId': 'breathing',
            'title': 'Box Breathing',
            'type': 'breathing',
            'emotionTarget': 'general wellness',
            'stepsCompleted': 3,
          });
        });

        await _pumpApp(tester, const ProfileScreen());
        expect(find.text('Local only · guest'), findsOneWidget);
        expect(find.text('Delete account'), findsNothing);
        expect(find.text('Care follow-up'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Sign in / create account'),
          160,
        );
        expect(find.text('Sign in / create account'), findsOneWidget);

        // Toggle a real preference and verify saved state.
        await _tap(tester, find.text('Daily in-app check-in reminder'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(account.profile['remindersEnabled'], isTrue);
        expect(find.text('Saved'), findsOneWidget);

        // Edit profile name and goals.
        await _tap(tester, find.text('Edit profile'));
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), 'Samira');
        await tester.enterText(fields.at(1), 'Steadier sleep schedule');
        await _tap(tester, find.text('Save'));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
        expect(find.text('Samira'), findsOneWidget);
        expect(find.text('Steadier sleep schedule'), findsOneWidget);

        // Tappable shortcuts open real destinations.
        await _tap(tester, find.text('Check-ins'));
        expect(find.byType(InsightsScreen), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        await _tap(tester, find.text('Exercises'));
        expect(find.byType(WellnessScreen), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        await _tap(tester, find.text('Reports'));
        expect(find.byType(MultimodalFusionScreen), findsOneWidget);
      },
    );

    testWidgets('renders cleanly on narrow screen with large text', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        const ProfileScreen(),
        size: const Size(320, 640),
        textScale: 1.5,
        disableAnimations: true,
      );
      await tester.scrollUntilVisible(find.text('PREFERENCES'), 120);
      expect(find.text('Preferences'), findsNothing); // Uppercase heading
      expect(find.text('PREFERENCES'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps the saved preference when a retry is needed', (
      tester,
    ) async {
      await _pumpApp(tester, const ProfileScreen());
      final reminder = find.text('Daily in-app check-in reminder');
      account.switching = true;
      addTearDown(() => account.switching = false);

      await _tap(tester, reminder);
      expect(account.profile['remindersEnabled'], isNot(true));
      expect(
        find.textContaining('Could not save Daily in-app'),
        findsOneWidget,
      );

      account.switching = false;
      await _tap(tester, find.text('Retry'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(account.profile['remindersEnabled'], isTrue);
      expect(find.textContaining('Could not save Daily in-app'), findsNothing);
    });

    testWidgets('signed-in layout keeps account deletion behind confirmation', (
      tester,
    ) async {
      account.user = _VerifiedDemoUser();
      addTearDown(() => account.user = null);
      await _pumpApp(
        tester,
        const ProfileScreen(),
        size: const Size(320, 640),
        textScale: 1.5,
        disableAnimations: true,
      );
      expect(find.text('demo@example.test'), findsOneWidget);
      expect(find.text('Sign in / create account'), findsNothing);
      await _tap(tester, find.text('Delete account'));
      expect(find.text('Delete your account?'), findsOneWidget);
      await _tap(tester, find.text('Cancel'));
      expect(find.text('Delete your account?'), findsNothing);
      expect(account.user, isNotNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('Insights redesign', () {
    testWidgets('renders clean empty history screen', (tester) async {
      await _pumpApp(tester, const InsightsScreen());
      expect(find.text('Insufficient history'), findsNWidgets(2));
      expect(
        find.text('Log moods on at least two different days.'),
        findsOneWidget,
      );
      expect(
        find.text('No mood labels logged for this range.'),
        findsOneWidget,
      );
      expect(
        find.text('No trigger categories logged for this range.'),
        findsOneWidget,
      );
      expect(find.text('Generate & Share Wellness Report'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'selects chart points, clears out-of-range selections on range switch, and expands context comparison details',
      (tester) async {
        await tester.runAsync(() async {
          await _saveMood(account, 0, 'sadness', tags: ['work']);
          await _saveMood(account, 1, 'sadness', tags: ['work']);
          await _saveMood(account, 2, 'sadness', tags: ['work']);
          await _saveMood(account, 3, 'calm');
          await _saveMood(account, 4, 'calm');
          await _saveMood(account, 5, 'calm');
          await _saveMood(account, 14, 'happiness');
        });

        await _pumpApp(tester, const InsightsScreen());

        // Switch to Past 30 Days so day 14 appears on chart.
        await _tap(tester, find.text('Past 30 Days'));
        final oldIso = _isoDay(14);
        final oldPoint = find.byKey(ValueKey('chart_point_$oldIso'));
        await tester.ensureVisible(oldPoint);
        await tester.tapAt(tester.getCenter(oldPoint));
        await tester.pumpAndSettle();
        expect(find.textContaining('($oldIso)'), findsOneWidget);
        expect(find.textContaining('90 / 100 · 1 check-in'), findsOneWidget);

        // Switching back to This Week clears the out-of-range point selection.
        await _tap(tester, find.text('This Week'));
        expect(find.textContaining('($oldIso)'), findsNothing);
        expect(
          find.text('Tap a point on the chart to inspect that day.'),
          findsOneWidget,
        );

        // Expand Work & Deadlines context row to inspect count & comparison.
        await _tap(tester, find.text('Work & Deadlines'));
        expect(find.text('Count: 3 check-ins'), findsOneWidget);
        expect(find.text('Most common: sadness'), findsOneWidget);
        expect(
          find.textContaining('Average 20/100 on 3 days with this tag'),
          findsOneWidget,
        );
      },
    );

    testWidgets('selects the nearest point when chart targets overlap', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await _saveMood(account, 8, 'calm');
        await _saveMood(account, 9, 'calm');
        await _saveMood(account, 10, 'calm');
      });
      await _pumpApp(tester, const InsightsScreen());
      await _tap(tester, find.text('Past 30 Days'));

      final day = _isoDay(9);
      final point = find.byKey(ValueKey('chart_point_$day'));
      await tester.ensureVisible(point);
      await tester.tapAt(tester.getCenter(point));
      await tester.pumpAndSettle();
      expect(find.textContaining('($day)'), findsOneWidget);
    });

    testWidgets(
      'wraps range selector on narrow screens with large text without overflow',
      (tester) async {
        await tester.runAsync(() async {
          await _saveMood(account, 0, 'calm');
          await _saveMood(account, 2, 'happiness');
        });
        await _pumpApp(
          tester,
          const InsightsScreen(),
          size: const Size(320, 640),
          textScale: 1.5,
          disableAnimations: true,
        );
        expect(find.text('This Week'), findsOneWidget);
        expect(find.text('Past 30 Days'), findsOneWidget);
        expect(find.text('All Time'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
