import 'package:EmoTrack/services/account_local_store.dart';
import 'package:EmoTrack/services/account_service.dart';
import 'package:EmoTrack/services/checkin_context.dart';
import 'package:EmoTrack/services/insights_analytics_service.dart';
import 'package:EmoTrack/services/report_sharing_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 12, 5, 15);

Map<String, dynamic> _record(
  int daysAgo,
  String kind,
  Map<String, dynamic> data,
) => {
  'kind': kind,
  'data': {
    'capturedAt': _now
        .subtract(Duration(days: daysAgo))
        .toUtc()
        .toIso8601String(),
    ...data,
  },
};

InsightsAnalysis _analyze(
  List<Map<String, dynamic>> records, [
  InsightsRange range = InsightsRange.week,
]) => const InsightsAnalyticsService().analyze(
  records,
  range: range,
  now: _now,
  includeForecast: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'next-day estimate backtests self-reports against last-value baseline',
    () {
      final history = [
        for (var day = 16; day >= 0; day--)
          _record(day, 'checkin', {'reportedMood': 'calm'}),
        _record(0, 'fusion', {'modelEmotion': 'anger'}),
      ];
      final forecast = _analyze(history).forecast!;
      expect(forecast.score, 75);
      expect(forecast.day, DateTime.utc(2026, 12, 6));
      expect(forecast.backtestDays, 9);
      expect(forecast.backtestError, 0);
      expect(forecast.baselineError, 0);
      expect(forecast.usesTrend, isFalse);
      expect(
        const InsightsAnalyticsService()
            .analyze(history, range: InsightsRange.all, now: _now)
            .forecast,
        isNull,
      );
      expect(_analyze(history, InsightsRange.month).forecast, forecast);
      expect(_analyze(history.take(15).toList()).forecast, isNull);
    },
  );

  test(
    'next-day estimate withholds forecasts for noisy or model-only data',
    () {
      final noisy = [
        for (var day = 17; day >= 0; day--)
          _record(day, 'checkin', {
            'reportedMood': day.isEven ? 'calm' : 'sad',
          }),
      ];
      final modelOnly = [
        for (var day = 17; day >= 0; day--)
          _record(day, 'fusion', {'modelEmotion': 'calm'}),
      ];
      expect(_analyze(noisy).forecast, isNull);
      expect(_analyze(modelOnly).forecast, isNull);
    },
  );

  test(
    'a consistent trend beats the carry-forward estimate on earlier days',
    () {
      final records = [
        for (var day = 15; day >= 0; day--)
          for (var entry = 0; entry < 20; entry++)
            _record(day, 'checkin', {
              'reportedMood': entry < 15 - day ? 'happiness' : 'sadness',
            }),
      ];
      final forecast = _analyze(records).forecast!;
      expect(forecast.usesTrend, isTrue);
      expect(forecast.backtestError, closeTo(0, 1e-9));
      expect(forecast.baselineError, 3.5);
      expect(forecast.score, closeTo(76, 1e-9));
    },
  );

  test(
    'recurring context uses distinct self-reported days and a comparison',
    () {
      final history = [
        for (var day = 0; day < 3; day++)
          _record(day, 'checkin', {
            'reportedMood': 'sad',
            'contextTags': ['work'],
          }),
        _record(0, 'checkin', {
          'reportedMood': 'sad',
          'contextTags': ['work', 'work'],
        }),
        _record(0, 'checkin', {'reportedMood': 'happiness'}),
        for (var day = 3; day < 6; day++)
          _record(day, 'checkin', {'reportedMood': 'calm'}),
        _record(6, 'fusion', {
          'modelEmotion': 'sad',
          'contextTags': ['sleep'],
        }),
      ];
      final pattern = _analyze(history).recurringContexts.single;
      expect(pattern.category, CheckinContext.work);
      expect(pattern.taggedDays, 3);
      expect(pattern.comparisonDays, 3);
      expect(pattern.taggedMean, 20);
      expect(pattern.comparisonMean, 75);
      expect(_analyze(history.take(7).toList()).recurringContexts, isEmpty);
      final report = const ReportSharingService().generate(
        history,
        range: InsightsRange.week,
        privacy: const ReportPrivacy(trends: false),
        consented: true,
        now: _now,
      );
      expect(report.text, isNot(contains('tagged days')));
    },
  );

  test('empty, malformed and unsupported moods do not produce scores', () {
    final empty = _analyze([]);
    expect(empty.daily, isEmpty);
    expect(empty.trend.direction, TrendDirection.insufficient);
    expect(empty.score, isNull);
    final unknown = _analyze([
      _record(0, 'checkin', {'emotion': 'unknown'}),
      _record(0, 'fusion', {'capturedAt': 'invalid', 'emotion': 'happy'}),
      _record(-1, 'checkin', {'emotion': 'happy'}),
      _record(0, 'cbt', {'emotionTarget': 'happy'}),
    ]);
    expect(unknown.checkins, hasLength(1));
    expect(unknown.completions, hasLength(1));
    expect(unknown.distribution, isEmpty);
    expect(unknown.trend.earlyDecline, isFalse);
  });

  test(
    'calendar windows include the boundary day and compute a previous-window delta',
    () {
      final records = [
        _record(0, 'checkin', {
          'reportedMood': 'happiness',
          'modelEmotion': 'anger',
        }),
        _record(6, 'fusion', {'modelEmotion': 'calm'}),
        _record(7, 'checkin', {'emotion': 'sad'}),
        _record(13, 'checkin', {'emotion': 'sadness'}),
        _record(29, 'checkin', {'emotion': 'neutral'}),
        _record(30, 'checkin', {'emotion': 'happy'}),
        _record(31, 'cbt', {'title': 'Grounding'}),
      ];
      final weekly = _analyze(records);
      expect(weekly.checkins, hasLength(2));
      expect(weekly.daily.map((d) => d.score), [75, 90]);
      expect(weekly.score, 82.5);
      expect(weekly.delta, 62.5);
      expect(weekly.selfReports, 1);
      expect(weekly.modelEstimates, 1);
      final monthly = _analyze(records, InsightsRange.month);
      expect(monthly.checkins, hasLength(5));
      expect(monthly.distribution['neutral'], 1);
      expect(monthly.delta, isNull);
      final all = _analyze(records, InsightsRange.all);
      expect(all.checkins, hasLength(6));
      expect(all.completions, hasLength(1));
      expect(all.delta, isNull);
    },
  );

  test('averages entries per active day before weighting days equally', () {
    final result = _analyze([
      _record(1, 'checkin', {'emotion': 'happiness'}),
      _record(1, 'checkin', {'emotion': 'sadness'}),
      _record(0, 'checkin', {'emotion': 'calm', 'source': 'self_report'}),
    ]);
    expect(result.daily.map((day) => day.score), [55, 75]);
    expect(result.score, 65);
    expect(result.selfReports, 1);
    expect(result.modelEstimates, 2);
    expect(
      _analyze([
        _record(0, 'checkin', {'emotion': 'calm'}),
        _record(0, 'checkin', {'emotion': 'happiness'}),
      ]).score,
      isNull,
    );
  });

  test(
    'recent drop and sustained decline are flagged without implying clinical risk',
    () {
      final result = _analyze([
        _record(4, 'checkin', {'emotion': 'happy'}),
        _record(1, 'checkin', {'emotion': 'calm'}),
        _record(0, 'checkin', {'emotion': 'sad'}),
      ]);
      expect(result.trend.direction, TrendDirection.declining);
      expect(result.trend.variable, isTrue);
      expect(result.trend.suddenDrop, isTrue);
      expect(result.trend.earlyDecline, isTrue);
      expect(result.trend.distressRatio, closeTo(1 / 3, 1e-12));
      expect(InsightsAnalyticsService.trendDisclosure, contains('diagnose'));
    },
  );

  test(
    'coarse context tags are bounded, deduplicated and aggregated with associated moods',
    () {
      final tags = CheckinContext.tags(
        'Worried about my deadline, deadlines and rent.',
        [CheckinContext.family, CheckinContext.work],
      );
      expect(tags, ['work', 'finances', 'family']);
      expect(CheckinContext.tags('A network connection', []), isEmpty);
      final result = _analyze([
        _record(0, 'checkin', {
          'emotion': 'anxiety',
          'contextTags': ['work', 'work', 'personal phrase'],
        }),
        _record(1, 'fusion', {'reportedMood': 'anxiety', 'contextTags': tags}),
        _record(2, 'checkin', {
          'emotion': 'neutral',
          'contextTags': ['work'],
        }),
      ]);
      expect(result.triggers.first.category, CheckinContext.work);
      expect(result.triggers.first.count, 3);
      expect(result.triggers.first.emotions, ['anxiety']);
      expect(result.triggers, hasLength(3));
    },
  );

  test('export requires consent and excludes transcripts by default', () {
    const service = ReportSharingService();
    final records = [
      _record(0, 'checkin', {
        'emotion': 'sadness',
        'transcript': 'SYNTHETIC PRIVATE TRANSCRIPT',
        'contextTags': ['family'],
      }),
      _record(1, 'fusion', {
        'emotion': 'happiness',
        'notes': 'SYNTHETIC PRIVATE NOTE',
      }),
      _record(0, 'cbt', {'title': 'Grounding'}),
    ];
    WellnessReport generate({
      bool consent = true,
      ReportPrivacy privacy = const ReportPrivacy(),
    }) => service.generate(
      records,
      range: InsightsRange.week,
      privacy: privacy,
      consented: consent,
      now: _now,
    );
    expect(() => generate(consent: false), throwsStateError);
    final normal = generate();
    expect(normal.text, contains('Wellness score 55/100'));
    expect(normal.text, contains('Family'));
    expect(normal.text, contains('1 exercises completed'));
    expect(normal.text, isNot(contains('SYNTHETIC PRIVATE')));
    expect(normal.audit(_now)['privacy'], {
      'trends': true,
      'triggers': true,
      'cbt': true,
      'notes': false,
    });
    expect(normal.audit(_now)['recordCount'], 3);

    final selected = generate(
      privacy: const ReportPrivacy(
        trends: false,
        triggers: false,
        cbt: false,
        notes: true,
      ),
    );
    expect(selected.text, contains('SYNTHETIC PRIVATE TRANSCRIPT'));
    expect(selected.text, contains('SYNTHETIC PRIVATE NOTE'));
    expect(selected.text, isNot(contains('Wellness score')));
    expect(selected.text, isNot(contains('Family')));
    expect(selected.text, isNot(contains('exercises completed')));
    final categoriesOnly = generate(
      privacy: const ReportPrivacy(trends: false, cbt: false),
    );
    expect(categoriesOnly.text, contains('Family'));
    expect(categoriesOnly.text, isNot(contains('sadness')));
  });

  test(
    'trusted contact and export audit are UID-local and never enter the outbox',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = AccountLocalStore(prefs);
      final contact = TrustedContact(
        name: 'Test Contact',
        phone: '+92 (300) 123-4567',
      );
      await store.saveTrustedContact('account-a', contact);
      await store.saveReportAudit('account-a', {'rangeDays': 7});
      final reopened = AccountLocalStore(prefs);
      expect(reopened.readTrustedContact('account-a')?.phone, '+923001234567');
      expect(reopened.readTrustedContact('account-b'), isNull);
      expect(reopened.read('account-b')['lastWellnessExport'], isNull);
      expect(reopened.read('account-a')['pending'], isEmpty);
      expect(reopened.read('account-a')['profile'], isEmpty);
      await reopened.saveTrustedContact('account-a', null);
      expect(reopened.readTrustedContact('account-a'), isNull);
      expect(
        () => TrustedContact(name: 'Test', phone: '1;extension'),
        throwsFormatException,
      );
    },
  );

  test(
    'ofKind index is sorted, stable between history changes and immutable',
    () async {
      SharedPreferences.setMockInitialValues({});
      final account = AccountService.instance;
      await account.useLocalStoreForTesting(
        await SharedPreferences.getInstance(),
      );
      await account.saveRecord('checkin', {
        'capturedAt': '2026-12-05T02:00:00+05:00',
        'contextTags': ['work'],
      });
      await account.saveRecord('checkin', {
        'capturedAt': '2026-12-04T22:00:00Z',
        'emotion': 'neutral',
      });
      final index = account.ofKind('checkin');
      expect(index.first['emotion'], 'neutral');
      expect(identical(index, account.ofKind('checkin')), isTrue);
      expect(() => index.add({}), throwsUnsupportedError);
      expect(() => index.first['emotion'] = 'calm', throwsUnsupportedError);
      expect(
        () => (index.last['contextTags'] as List).clear(),
        throwsUnsupportedError,
      );
      await account.updateProfile({'remindersEnabled': true});
      expect(identical(index, account.ofKind('checkin')), isTrue);
      await account.saveRecord('checkin', {
        'capturedAt': '2026-12-05T11:00:00Z',
        'emotion': 'sadness',
      });
      expect(account.ofKind('checkin').first['emotion'], 'sadness');
      expect(index, hasLength(2));
      expect(account.ofKind('cbt'), isEmpty);
    },
  );
}
