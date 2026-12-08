import 'checkin_context.dart';

enum InsightsRange {
  week('This Week', 'Last 7 Days', 7),
  month('Past 30 Days', 'Last 30 Days', 30),
  all('All Time', 'All History', null);

  const InsightsRange(this.label, this.exportLabel, this.days);
  final String label;
  final String exportLabel;
  final int? days;
}

enum MoodProvenance { selfReport, model }

enum TrendDirection { insufficient, improving, steady, declining }

typedef DailyWellnessScore = ({DateTime day, double score});
typedef MoodObservation = ({
  String emotion,
  MoodProvenance provenance,
  int score,
});
typedef TriggerPattern = ({
  CheckinContext category,
  int count,
  List<String> emotions,
});
typedef RecurringContext = ({
  CheckinContext category,
  int taggedDays,
  int comparisonDays,
  double taggedMean,
  double comparisonMean,
});
typedef WellnessForecast = ({
  DateTime day,
  double score,
  double backtestError,
  double baselineError,
  int backtestDays,
  bool usesTrend,
});
typedef WellnessTrend = ({
  TrendDirection direction,
  double? slope,
  bool? variable,
  double? distressRatio,
  bool suddenDrop,
  bool earlyDecline,
  String prompt,
});

class InsightsAnalysis {
  const InsightsAnalysis({
    required this.checkins,
    required this.completions,
    required this.daily,
    required this.distribution,
    required this.triggers,
    required this.recurringContexts,
    required this.forecast,
    required this.selfReports,
    required this.modelEstimates,
    required this.score,
    required this.delta,
    required this.trend,
  });

  final List<Map<String, dynamic>> checkins, completions;
  final List<DailyWellnessScore> daily;
  final Map<String, int> distribution;
  final List<TriggerPattern> triggers;
  final List<RecurringContext> recurringContexts;
  final WellnessForecast? forecast;
  final int selfReports, modelEstimates;
  final double? score, delta;
  final WellnessTrend trend;
}

/// Deterministic summaries of local calendar days and logged emotion labels.
class InsightsAnalyticsService {
  const InsightsAnalyticsService();

  static const _valence = <String, int>{
    'happiness': 90,
    'gratitude': 85,
    'love': 85,
    'calm': 75,
    'okay': 60,
    'neutral': 50,
    'surprise': 50,
    'numb': 35,
    'disgust': 35,
    'anger': 30,
    'fear': 30,
    'anxiety': 25,
    'low': 25,
    'sadness': 20,
    'loneliness': 20,
    'stress': 25,
  };
  static const trendDisclosure =
      'A statistical pattern in logged entries. It cannot predict a health outcome or diagnose a condition.';

  static DateTime calendarDay(DateTime timestamp) {
    final local = timestamp.toLocal();
    // UTC is used here only as a day index, so DST never shifts a boundary.
    return DateTime.utc(local.year, local.month, local.day);
  }

  static DateTime? capturedAt(Map<String, dynamic> data) {
    final value = data['capturedAt'];
    return value is String ? DateTime.tryParse(value) : null;
  }

  static MoodObservation? observation(Map<String, dynamic> data) {
    final reported = data['reportedMood'];
    final reportedMood = reported is String && reported.trim().isNotEmpty;
    final raw = reportedMood
        ? reported
        : data['modelEmotion'] ?? data['emotion'];
    if (raw is! String) return null;
    final label = raw.trim().toLowerCase();
    final emotion = switch (label) {
      'happy' => 'happiness',
      'sad' => 'sadness',
      'angry' => 'anger',
      'anxious' => 'anxiety',
      'stressed' => 'stress',
      _ => label,
    };
    final score = _valence[emotion];
    if (score == null) return null;
    final selfReport =
        reportedMood ||
        data['primarySource'] == 'self_report' ||
        data['source'] == 'self_report';
    return (
      emotion: emotion,
      provenance: selfReport ? MoodProvenance.selfReport : MoodProvenance.model,
      score: score,
    );
  }

  InsightsAnalysis analyze(
    Iterable<Map<String, dynamic>> records, {
    required InsightsRange range,
    required DateTime now,
    bool includeForecast = false,
  }) {
    final today = calendarDay(now);
    final days = range.days;
    final start = days == null
        ? null
        : today.subtract(Duration(days: days - 1));
    final priorStart = start?.subtract(Duration(days: days!));
    final checkins = <Map<String, dynamic>>[],
        completions = <Map<String, dynamic>>[];
    final daily = <DateTime, List<int>>{},
        previousDaily = <DateTime, List<int>>{};
    final distribution = <String, int>{};
    final tagCounts = <CheckinContext, int>{};
    final tagEmotions = <CheckinContext, Map<String, int>>{};
    final recentSelfReports = <DateTime, List<int>>{};
    final selectedSelfReports = <DateTime, List<int>>{};
    final taggedSelfReports = <CheckinContext, Map<DateTime, List<int>>>{};
    final forecastStart = today.subtract(const Duration(days: 59));
    var selfReports = 0, modelEstimates = 0, distress = 0;

    for (final record in records) {
      final kind = record['kind'];
      final data = record['data'];
      if (data is! Map<String, dynamic> ||
          !const ['checkin', 'fusion', 'cbt'].contains(kind)) {
        continue;
      }
      final captured = capturedAt(data);
      if (captured == null || captured.isAfter(now)) continue;
      final day = calendarDay(captured);
      final selected = start == null || !day.isBefore(start);
      if (kind == 'cbt') {
        if (selected) completions.add(data);
        continue;
      }
      final mood = observation(data);
      final selfReport = mood?.provenance == MoodProvenance.selfReport;
      if (includeForecast && selfReport && !day.isBefore(forecastStart)) {
        recentSelfReports.putIfAbsent(day, () => []).add(mood!.score);
      }
      if (!selected) {
        if (mood != null && priorStart != null && !day.isBefore(priorStart)) {
          previousDaily.putIfAbsent(day, () => []).add(mood.score);
        }
        continue;
      }
      checkins.add(data);
      if (selfReport) {
        selectedSelfReports.putIfAbsent(day, () => []).add(mood!.score);
      }
      if (mood != null) {
        daily.putIfAbsent(day, () => []).add(mood.score);
        distribution.update(
          mood.emotion,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
        if (mood.provenance == MoodProvenance.selfReport) {
          selfReports++;
        } else {
          modelEstimates++;
        }
        if (mood.score <= 35) distress++;
      }
      final tags = data['contextTags'];
      if (tags is! List) continue;
      for (final category in CheckinContext.values) {
        if (!tags.contains(category.name)) continue;
        tagCounts.update(category, (count) => count + 1, ifAbsent: () => 1);
        if (selfReport) {
          taggedSelfReports
              .putIfAbsent(category, () => {})
              .putIfAbsent(day, () => [])
              .add(mood!.score);
        }
        if (mood != null) {
          tagEmotions
              .putIfAbsent(category, () => {})
              .update(mood.emotion, (count) => count + 1, ifAbsent: () => 1);
        }
      }
    }
    List<DailyWellnessScore> series(Map<DateTime, List<int>> values) => [
      for (final day in values.keys.toList()..sort())
        (day: day, score: _mean(values[day]!)),
    ];
    final selectedDays = series(daily);
    final score = selectedDays.length < 2
        ? null
        : _mean(selectedDays.map((point) => point.score));
    final delta = score == null || previousDaily.length < 2
        ? null
        : score - _mean(previousDaily.values.map(_mean));
    final patterns =
        [
          for (final category in CheckinContext.values)
            if (tagCounts.containsKey(category))
              (
                category: category,
                count: tagCounts[category]!,
                emotions: _leaders(tagEmotions[category] ?? const {}),
              ),
        ]..sort(
          (a, b) => b.count == a.count
              ? a.category.index.compareTo(b.category.index)
              : b.count.compareTo(a.count),
        );
    final count = selfReports + modelEstimates;
    return InsightsAnalysis(
      checkins: List.unmodifiable(checkins),
      completions: List.unmodifiable(completions),
      daily: List.unmodifiable(selectedDays),
      distribution: Map.unmodifiable(distribution),
      triggers: List.unmodifiable(patterns),
      recurringContexts: _recurringContexts(
        selectedSelfReports,
        taggedSelfReports,
      ),
      forecast: includeForecast
          ? _forecast(series(recentSelfReports), today)
          : null,
      selfReports: selfReports,
      modelEstimates: modelEstimates,
      score: score,
      delta: delta,
      trend: _trend(selectedDays, count == 0 ? null : distress / count),
    );
  }

  static double _mean(Iterable<num> values) =>
      values.fold<double>(0, (sum, value) => sum + value) / values.length;

  static List<RecurringContext> _recurringContexts(
    Map<DateTime, List<int>> reports,
    Map<CheckinContext, Map<DateTime, List<int>>> tagged,
  ) {
    final associations = <RecurringContext>[];
    for (final entry in tagged.entries) {
      final taggedDays = entry.value;
      if (taggedDays.length < 3) continue;
      final otherDays = reports.entries
          .where((day) => !taggedDays.containsKey(day.key))
          .toList();
      if (otherDays.length < 3) continue;
      final taggedMean = _mean(taggedDays.values.map(_mean));
      final comparisonMean = _mean(otherDays.map((day) => _mean(day.value)));
      if (comparisonMean - taggedMean < 10) continue;
      associations.add((
        category: entry.key,
        taggedDays: taggedDays.length,
        comparisonDays: otherDays.length,
        taggedMean: taggedMean,
        comparisonMean: comparisonMean,
      ));
    }
    associations.sort((a, b) {
      final byDifference = (b.comparisonMean - b.taggedMean).compareTo(
        a.comparisonMean - a.taggedMean,
      );
      return byDifference == 0
          ? a.category.index.compareTo(b.category.index)
          : byDifference;
    });
    return List.unmodifiable(associations);
  }

  /// Rolling one-day evaluation trains only on days before each target day.
  /// Missing days are skipped. The estimate is withheld when errors are large.
  static WellnessForecast? _forecast(
    List<DailyWellnessScore> history,
    DateTime today,
  ) {
    const trainingMinimum = 8;
    const backtestMinimum = 5;
    if (history.length < trainingMinimum + backtestMinimum ||
        history.last.day != today) {
      return null;
    }
    var trendError = 0.0, baselineError = 0.0, backtestDays = 0;
    for (var i = trainingMinimum; i < history.length; i++) {
      final target = history[i];
      final previous = history[i - 1];
      if (target.day.difference(previous.day).inDays != 1) continue;
      final training = history.sublist(i > 14 ? i - 14 : 0, i);
      trendError += (_project(training, target.day) - target.score).abs();
      baselineError += (previous.score - target.score).abs();
      backtestDays++;
    }
    if (backtestDays < backtestMinimum) return null;
    trendError /= backtestDays;
    baselineError /= backtestDays;
    final usesTrend = trendError + 1 < baselineError;
    final error = usesTrend ? trendError : baselineError;
    if (error > 20) return null;
    final target = today.add(const Duration(days: 1));
    final recent = history.skip(history.length > 14 ? history.length - 14 : 0);
    return (
      day: target,
      score: usesTrend ? _project(recent.toList(), target) : history.last.score,
      backtestError: error,
      baselineError: baselineError,
      backtestDays: backtestDays,
      usesTrend: usesTrend,
    );
  }

  static double _project(List<DailyWellnessScore> training, DateTime target) {
    final origin = training.first.day;
    double offset(DateTime day) => day.difference(origin).inDays.toDouble();
    final x = _mean(training.map((point) => offset(point.day)));
    final y = _mean(training.map((point) => point.score));
    var covariance = 0.0, variance = 0.0;
    for (final point in training) {
      final centeredDay = offset(point.day) - x;
      covariance += centeredDay * (point.score - y);
      variance += centeredDay * centeredDay;
    }
    return (y + covariance / variance * (offset(target) - x)).clamp(0.0, 100.0);
  }

  static List<String> _leaders(Map<String, int> counts) {
    final largest = counts.values.fold(0, (a, b) => a > b ? a : b);
    return counts.keys.where((label) => counts[label] == largest).toList()
      ..sort();
  }

  static WellnessTrend _trend(List<DailyWellnessScore> series, double? ratio) {
    if (series.length < 2) {
      return (
        direction: TrendDirection.insufficient,
        slope: null,
        variable: null,
        distressRatio: ratio,
        suddenDrop: false,
        earlyDecline: false,
        prompt: 'Log moods on at least two different days to see a trend.',
      );
    }
    final recent = series
        .skip(series.length > 7 ? series.length - 7 : 0)
        .toList();
    var weightedChange = 0.0, weights = 0;
    final changes = <double>[];
    for (var i = 1; i < recent.length; i++) {
      final change = recent[i].score - recent[i - 1].score;
      changes.add(change.abs());
      weightedChange +=
          i * change / recent[i].day.difference(recent[i - 1].day).inDays;
      weights += i;
    }
    final slope = weightedChange / weights;
    final last = recent.last, prior = recent[recent.length - 2];
    final sudden =
        last.day.difference(prior.day).inDays <= 3 &&
        last.score - prior.score <= -25;
    final declining = slope <= -3;
    final earlyDecline = sudden || (declining && ratio != null && ratio >= .4);
    return (
      direction: declining
          ? TrendDirection.declining
          : slope >= 3
          ? TrendDirection.improving
          : TrendDirection.steady,
      slope: slope,
      variable: _mean(changes) >= 20,
      distressRatio: ratio,
      suddenDrop: sudden,
      earlyDecline: earlyDecline,
      prompt: earlyDecline
          ? 'Consider a check-in, a grounding exercise, or reaching out to someone you trust.'
          : 'Keep logging when you can to see how this pattern changes.',
    );
  }
}
