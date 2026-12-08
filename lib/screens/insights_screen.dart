import 'package:flutter/material.dart';

import '../services/account_service.dart';
import '../services/insights_analytics_service.dart';
import '../theme/colors.dart';
import 'wellness_report_screen.dart';

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key, this.showNavBar = true});

  /// The standalone route shows a back button. MainShell owns the tab bar.
  final bool showNavBar;

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  final _account = AccountService.instance;
  InsightsRange _range = InsightsRange.week;
  final _rangeCache = <InsightsRange, InsightsAnalysis>{};
  List<Map<String, dynamic>>? _lastRecords;
  DateTime? _lastDay;
  String? _lastScope;
  bool _includeForecast = false;

  InsightsAnalysis _analysis() {
    final records = _account.records;
    final now = DateTime.now();
    final day = InsightsAnalyticsService.calendarDay(now);
    final scope = _account.scope;
    if (_lastScope != scope) {
      _lastScope = scope;
      _includeForecast = false;
      _rangeCache.clear();
    }
    if (!identical(records, _lastRecords) || day != _lastDay) {
      _rangeCache.clear();
      _lastRecords = records;
      _lastDay = day;
    }
    return _rangeCache.putIfAbsent(
      _range,
      () => const InsightsAnalyticsService().analyze(
        records,
        range: _range,
        now: now,
        includeForecast: _includeForecast,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _account,
    builder: (context, _) {
      final analysis = _analysis();
      final score = analysis.score;
      final trend = analysis.trend;
      final total = analysis.selfReports + analysis.modelEstimates;
      final distribution = analysis.distribution.entries.toList()
        ..sort(
          (a, b) => a.value == b.value
              ? a.key.compareTo(b.key)
              : b.value.compareTo(a.value),
        );
      return Scaffold(
        backgroundColor: kBg,
        appBar: AppBar(
          title: const Text('Insights'),
          automaticallyImplyLeading: widget.showNavBar,
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            DropdownButtonFormField<InsightsRange>(
              initialValue: _range,
              decoration: const InputDecoration(labelText: 'History range'),
              items: [
                for (final range in InsightsRange.values)
                  DropdownMenuItem(value: range, child: Text(range.label)),
              ],
              onChanged: (range) {
                if (range != null) setState(() => _range = range);
              },
            ),
            const SizedBox(height: 14),
            _InsightCard(
              title: 'Wellness score',
              children: [
                Text(
                  score == null
                      ? 'Insufficient history'
                      : '${score.round()} / 100',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                Text(
                  '${analysis.checkins.length} check-ins across ${analysis.daily.length} days with a scored mood',
                ),
                if (score == null)
                  const Text('Log moods on at least two different days.')
                else ...[
                  if (analysis.delta case final delta?)
                    Text(
                      '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)} points vs. the previous window',
                    )
                  else if (_range != InsightsRange.all)
                    const Text(
                      'Insufficient history for a previous-window comparison',
                    ),
                  const SizedBox(height: 12),
                  Semantics(
                    label:
                        'Daily wellness scores. Expand Daily scores for values.',
                    child: SizedBox(
                      height: 96,
                      width: double.infinity,
                      child: CustomPaint(painter: _DailyPlot(analysis.daily)),
                    ),
                  ),
                  ExpansionTile(
                    title: const Text('Daily scores'),
                    tilePadding: EdgeInsets.zero,
                    children: [
                      for (final point in analysis.daily.reversed.take(30))
                        ListTile(
                          dense: true,
                          title: Text(
                            point.day.toIso8601String().split('T').first,
                          ),
                          trailing: Text('${point.score.round()} / 100'),
                        ),
                      if (analysis.daily.length > 30)
                        const Text('Showing the 30 most recent scored days.'),
                    ],
                  ),
                ],
              ],
            ),
            _InsightCard(
              title: 'Emotion distribution',
              children: [
                if (total == 0)
                  const Text('No mood labels logged for this range.')
                else ...[
                  Text(
                    '${analysis.selfReports} self-reported · ${analysis.modelEstimates} model estimates',
                  ),
                  for (final entry in distribution)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(entry.key),
                      subtitle: LinearProgressIndicator(
                        value: entry.value / total,
                      ),
                      trailing: Text(
                        '${entry.value} · ${(100 * entry.value / total).round()}%',
                      ),
                    ),
                ],
              ],
            ),
            _InsightCard(
              title: 'Mood trend',
              children: [
                Text(
                  trend.direction == TrendDirection.insufficient
                      ? 'Insufficient history'
                      : '${trend.direction.name.capitalize} · ${trend.variable! ? 'variable baseline' : 'steadier baseline'}',
                ),
                if (trend.earlyDecline)
                  Text(
                    trend.suddenDrop
                        ? 'Recent drop in logged scores'
                        : 'Early decline in logged scores',
                  ),
                Text(trend.prompt),
                const Text(InsightsAnalyticsService.trendDisclosure),
              ],
            ),
            _InsightCard(
              title: 'Next-day wellness estimate',
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Use my saved self-reports for an estimate',
                  ),
                  value: _includeForecast,
                  onChanged: (value) => setState(() {
                    _includeForecast = value;
                    _rangeCache.clear();
                  }),
                ),
                if (analysis.forecast case final forecast?) ...[
                  Text(
                    '${forecast.score.round()} / 100 for '
                    '${forecast.day.toIso8601String().split('T').first}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(
                    'Historical average error: '
                    '${forecast.backtestError.toStringAsFixed(1)} points over '
                    '${forecast.backtestDays} earlier days.',
                  ),
                ] else if (_includeForecast)
                  const Text(
                    'No estimate yet. Log today’s mood and keep logging regularly '
                    'to build a history with enough reliable observations.',
                  ),
                const Text(
                  'Uses recent self-reported moods. It estimates a logged score '
                  'on the app’s scale and cannot predict health outcomes.',
                ),
              ],
            ),
            _InsightCard(
              title: 'Context patterns',
              children: [
                if (analysis.triggers.isEmpty)
                  const Text('No trigger categories logged for this range.'),
                for (final trigger in analysis.triggers)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(trigger.category.label),
                    subtitle: Text(
                      '${trigger.count} check-ins'
                      '${trigger.emotions.isEmpty ? '' : ' · most common: ${trigger.emotions.join(', ')}'}',
                    ),
                  ),
                for (final pattern in analysis.recurringContexts)
                  ListTile(
                    leading: const Icon(Icons.repeat),
                    contentPadding: EdgeInsets.zero,
                    title: Text('${pattern.category.label} and lower scores'),
                    subtitle: Text(
                      'Average ${pattern.taggedMean.round()}/100 on '
                      '${pattern.taggedDays} days with this tag, compared with '
                      '${pattern.comparisonMean.round()}/100 on '
                      '${pattern.comparisonDays} days without it.',
                    ),
                  ),
                if (analysis.recurringContexts.isNotEmpty)
                  const Text(
                    'These comparisons show associations in your logs.',
                  ),
              ],
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const WellnessReportScreen()),
              ),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Generate & Share Wellness Report'),
            ),
          ],
        ),
      );
    },
  );
}

extension on String {
  String get capitalize => '${this[0].toUpperCase()}${substring(1)}';
}

class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    ),
  );
}

class _DailyPlot extends CustomPainter {
  const _DailyPlot(this.daily);
  final List<DailyWellnessScore> daily;

  @override
  void paint(Canvas canvas, Size size) {
    final first = daily.first.day;
    final span = daily.last.day.difference(first).inDays;
    const padding = 4.0;
    final path = Path();
    final dot = Paint()..color = kAccent;
    for (var i = 0; i < daily.length; i++) {
      final point = daily[i];
      final x =
          padding +
          point.day.difference(first).inDays /
              span *
              (size.width - 2 * padding);
      final y = padding + (1 - point.score / 100) * (size.height - 2 * padding);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
      canvas.drawCircle(Offset(x, y), 3, dot);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = kAccent
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_DailyPlot oldDelegate) => oldDelegate.daily != daily;
}
