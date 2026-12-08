import 'dart:convert';

import 'package:flutter/services.dart';

import 'insights_analytics_service.dart';

class ReportPrivacy {
  const ReportPrivacy({
    this.trends = true,
    this.triggers = true,
    this.cbt = true,
    this.notes = false,
  });

  final bool trends, triggers, cbt, notes;
  bool get hasSections => trends || triggers || cbt || notes;

  Map<String, bool> toJson() => {
    'trends': trends,
    'triggers': triggers,
    'cbt': cbt,
    'notes': notes,
  };
}

class WellnessReport {
  const WellnessReport._({
    required this.text,
    required this.range,
    required this.privacy,
    required this.recordCount,
  });

  final String text;
  final InsightsRange range;
  final ReportPrivacy privacy;
  final int recordCount;

  Map<String, dynamic> audit(DateTime exportedAt) => {
    'exportedAt': exportedAt.toUtc().toIso8601String(),
    'rangeDays': range.days,
    'recordCount': recordCount,
    'privacy': privacy.toJson(),
  };
}

class ReportSharingService {
  const ReportSharingService();

  static const channel = MethodChannel('emotrack/evaluation_export');
  static const maxFileBytes = 2 * 1024 * 1024;
  static const maxShareBytes = 100 * 1024;

  WellnessReport generate(
    Iterable<Map<String, dynamic>> records, {
    required InsightsRange range,
    required ReportPrivacy privacy,
    required bool consented,
    required DateTime now,
  }) {
    if (!consented || !privacy.hasSections) {
      throw StateError(
        'Select at least one section and confirm permission to export.',
      );
    }
    final data = const InsightsAnalyticsService().analyze(
      records,
      range: range,
      now: now,
    );
    final output = StringBuffer(
      'EmoTrack Wellness Report\n${range.exportLabel} through ${_date(now.toLocal())}\n',
    );
    if (privacy.trends) {
      output.writeln('\nEmotion trends and wellness score');
      output.writeln(
        '${data.selfReports} self-reported moods and ${data.modelEstimates} model estimates.',
      );
      output.writeln(
        data.score == null
            ? 'Insufficient history for a wellness score.'
            : 'Wellness score ${data.score!.round()}/100. Trend ${data.trend.direction.name}.',
      );
      output.writeln(InsightsAnalyticsService.trendDisclosure);
      for (final entry in data.distribution.entries) {
        output.writeln('${entry.key} - ${entry.value}');
      }
      if (data.score != null) {
        for (final day in data.daily) {
          output.writeln('${_date(day.day)} - ${day.score.round()}/100');
        }
      }
    }
    if (privacy.triggers) {
      output.writeln('\nContext categories');
      if (data.triggers.isEmpty) output.writeln('No categories logged.');
      for (final trigger in data.triggers) {
        final emotions = privacy.trends && trigger.emotions.isNotEmpty
            ? ' (${trigger.emotions.join(', ')})'
            : '';
        output.writeln(
          '${trigger.category.label} - ${trigger.count} check-ins$emotions',
        );
      }
      if (privacy.trends) {
        for (final pattern in data.recurringContexts) {
          output.writeln(
            '${pattern.category.label}: average ${pattern.taggedMean.round()}/100 '
            'on ${pattern.taggedDays} tagged days and '
            '${pattern.comparisonMean.round()}/100 on '
            '${pattern.comparisonDays} days without the tag.',
          );
        }
      }
    }
    if (privacy.cbt) {
      output.writeln(
        '\nCBT completions\n${data.completions.length} exercises completed.',
      );
    }
    if (privacy.notes) {
      output.writeln('\nMood notes and transcripts');
      var included = false;
      for (final entry in data.checkins) {
        for (final (key, label) in const [
          ('moodNote', 'Mood note'),
          ('notes', 'Notes'),
          ('transcript', 'Transcript'),
        ]) {
          final value = entry[key];
          if (value is! String || value.trim().isEmpty) continue;
          included = true;
          final date = _date(
            InsightsAnalyticsService.capturedAt(entry)!.toLocal(),
          );
          // Prefix each line so personal text cannot masquerade as a report heading.
          final lines = const LineSplitter().convert(value.trim());
          output.writeln('$date · $label');
          for (final line in lines) {
            output.writeln('  $line');
          }
        }
      }
      if (!included) {
        output.writeln('No saved notes or transcripts in this range.');
      }
    }
    final text = output.toString();
    if (utf8.encode(text).length > maxFileBytes) {
      throw const FormatException(
        'This report exceeds 2 MiB. Choose a shorter range or exclude notes and transcripts.',
      );
    }
    return WellnessReport._(
      text: text,
      range: range,
      privacy: privacy,
      recordCount:
          (privacy.trends || privacy.triggers || privacy.notes
              ? data.checkins.length
              : 0) +
          (privacy.cbt ? data.completions.length : 0),
    );
  }

  Future<bool> save(WellnessReport report, DateTime now) async =>
      await channel.invokeMethod<bool>('saveWellnessText', {
        'filename': 'emotrack_wellness_${now.millisecondsSinceEpoch}.txt',
        'content': report.text,
      }) ??
      false;

  bool canShare(WellnessReport report) =>
      utf8.encode(report.text).length <= maxShareBytes;

  Future<void> share(WellnessReport report) {
    if (!canShare(report)) {
      throw const FormatException('Save this larger report as a text file.');
    }
    return channel.invokeMethod<void>('shareWellnessText', {
      'content': report.text,
    });
  }

  static String _date(DateTime value) =>
      value.toIso8601String().split('T').first;
}
