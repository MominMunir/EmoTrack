import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../services/account_service.dart';
import '../services/checkin_context.dart';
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
  DateTime? _selectedDay;

  InsightsAnalysis _analysis() {
    final records = _account.records;
    final now = DateTime.now();
    final day = InsightsAnalyticsService.calendarDay(now);
    final scope = _account.scope;
    if (_lastScope != scope) {
      _lastScope = scope;
      _includeForecast = false;
      _selectedDay = null;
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

  void _selectRange(InsightsRange nextRange) {
    if (nextRange == _range) return;
    setState(() {
      _range = nextRange;
      final nextAnalysis = _analysis();
      if (_selectedDay != null &&
          !nextAnalysis.daily.any((point) => point.day == _selectedDay)) {
        _selectedDay = null;
      }
    });
  }

  void _toggleSelectedDay(DateTime day) {
    setState(() {
      _selectedDay = _selectedDay == day ? null : day;
    });
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final textTheme = Theme.of(context).textTheme;

    return AnimatedBuilder(
      animation: _account,
      builder: (context, _) {
        final analysis = _analysis();
        final activeSelectedDay =
            _selectedDay != null &&
                analysis.daily.any((point) => point.day == _selectedDay)
            ? _selectedDay
            : null;
        final score = analysis.score;
        final trend = analysis.trend;
        final total = analysis.selfReports + analysis.modelEstimates;
        final distribution = analysis.distribution.entries.toList()
          ..sort(
            (a, b) => a.value == b.value
                ? a.key.compareTo(b.key)
                : b.value.compareTo(a.value),
          );
        final recurringByCategory = <CheckinContext, RecurringContext>{
          for (final item in analysis.recurringContexts) item.category: item,
        };

        return Scaffold(
          backgroundColor: kBg,
          appBar: AppBar(
            backgroundColor: kBg,
            surfaceTintColor: Colors.transparent,
            title: const Text('Insights'),
            automaticallyImplyLeading: widget.showNavBar,
          ),
          body: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _RangeSelectorBar(
                    selected: _range,
                    reduceMotion: reduceMotion,
                    onSelected: _selectRange,
                  ),
                  const SizedBox(height: 16),
                  AnimatedSwitcher(
                    key: ValueKey(_account.scope),
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: (current, outgoing) => Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        for (final child in outgoing)
                          ExcludeSemantics(child: IgnorePointer(child: child)),
                        ?current,
                      ],
                    ),
                    child: Column(
                      key: ValueKey('${_account.scope}_${_range.name}'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _WellnessScoreHero(
                          range: _range,
                          analysis: analysis,
                          score: score,
                          selectedDay: activeSelectedDay,
                          reduceMotion: reduceMotion,
                          onSelectDay: _toggleSelectedDay,
                          onClearSelectedDay: () =>
                              setState(() => _selectedDay = null),
                        ),
                        const SizedBox(height: 20),
                        _TrendBanner(trend: trend),
                        const SizedBox(height: 24),
                        Text(
                          'EMOTION DISTRIBUTION',
                          style: textTheme.labelSmall?.copyWith(
                            fontSize: 11,
                            letterSpacing: 1.8,
                            color: kText2,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _EmotionDistributionSection(
                          total: total,
                          selfReports: analysis.selfReports,
                          modelEstimates: analysis.modelEstimates,
                          distribution: distribution,
                          reduceMotion: reduceMotion,
                        ),
                        const SizedBox(height: 24),
                        Text(
                          'CONTEXT PATTERNS',
                          style: textTheme.labelSmall?.copyWith(
                            fontSize: 11,
                            letterSpacing: 1.8,
                            color: kText2,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _ContextPatternsSection(
                          triggers: analysis.triggers,
                          recurringByCategory: recurringByCategory,
                        ),
                        const SizedBox(height: 24),
                        Text(
                          'NEXT-DAY ESTIMATE',
                          style: textTheme.labelSmall?.copyWith(
                            fontSize: 11,
                            letterSpacing: 1.8,
                            color: kText2,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _ForecastSection(
                          includeForecast: _includeForecast,
                          forecast: analysis.forecast,
                          onToggle: (value) => setState(() {
                            _includeForecast = value;
                            _rangeCache.clear();
                          }),
                        ),
                        const SizedBox(height: 22),
                        FilledButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const WellnessReportScreen(),
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: kAccent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 15,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.share_outlined),
                              SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Generate & Share Wellness Report',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RangeSelectorBar extends StatelessWidget {
  const _RangeSelectorBar({
    required this.selected,
    required this.reduceMotion,
    required this.onSelected,
  });

  final InsightsRange selected;
  final bool reduceMotion;
  final ValueChanged<InsightsRange> onSelected;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final range in InsightsRange.values)
          Semantics(
            button: true,
            selected: range == selected,
            label: '${range.label} history range',
            child: InkWell(
              borderRadius: BorderRadius.circular(50),
              onTap: () => onSelected(range),
              child: AnimatedContainer(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: range == selected ? kAccent : kSurface,
                  borderRadius: BorderRadius.circular(50),
                  border: Border.all(
                    color: range == selected ? kAccent : kBorder,
                  ),
                ),
                child: Text(
                  range.label,
                  style: textTheme.labelMedium?.copyWith(
                    color: range == selected ? Colors.white : kText2,
                    fontWeight: range == selected
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _WellnessScoreHero extends StatelessWidget {
  const _WellnessScoreHero({
    required this.range,
    required this.analysis,
    required this.score,
    required this.selectedDay,
    required this.reduceMotion,
    required this.onSelectDay,
    required this.onClearSelectedDay,
  });

  final InsightsRange range;
  final InsightsAnalysis analysis;
  final double? score;
  final DateTime? selectedDay;
  final bool reduceMotion;
  final ValueChanged<DateTime> onSelectDay;
  final VoidCallback onClearSelectedDay;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final selectedPoint = selectedDay == null
        ? null
        : analysis.daily.where((d) => d.day == selectedDay).firstOrNull;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: kAccent.withValues(alpha: 0.3)),
        gradient: const LinearGradient(
          colors: [Color(0xFF1A1D2E), Color(0xFF171925)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Wellness score',
                    style: textTheme.labelLarge?.copyWith(
                      color: kText2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    score == null
                        ? 'Insufficient history'
                        : '${score!.round()} / 100',
                    style: textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: kText,
                    ),
                  ),
                ],
              ),
              if (score != null && analysis.delta != null)
                _DeltaPill(delta: analysis.delta!),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${analysis.checkins.length} check-ins across ${analysis.daily.length} days with a scored mood',
            style: textTheme.bodySmall?.copyWith(color: kText2),
          ),
          if (score == null) ...[
            const SizedBox(height: 10),
            Text(
              'Log moods on at least two different days.',
              style: textTheme.bodySmall?.copyWith(color: kText),
            ),
          ] else ...[
            if (analysis.delta == null && range != InsightsRange.all) ...[
              const SizedBox(height: 6),
              Text(
                'Insufficient history for a previous-window comparison',
                style: textTheme.bodySmall?.copyWith(color: kText2),
              ),
            ],
            const SizedBox(height: 16),
            _InteractiveDailyChart(
              range: range,
              daily: analysis.daily,
              selectedDay: selectedDay,
              reduceMotion: reduceMotion,
              onSelectDay: onSelectDay,
            ),
            AnimatedSwitcher(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              child: selectedPoint == null
                  ? Padding(
                      key: const ValueKey('chart_hint'),
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        'Tap a point on the chart to inspect that day.',
                        style: textTheme.bodySmall?.copyWith(color: kText2),
                      ),
                    )
                  : _SelectedDayCallout(
                      key: ValueKey(_isoDate(selectedPoint.day)),
                      point: selectedPoint,
                      checkinCount: _countForDay(
                        analysis.checkins,
                        selectedPoint.day,
                      ),
                      onClear: onClearSelectedDay,
                    ),
            ),
            const SizedBox(height: 8),
            Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: Material(
                type: MaterialType.transparency,
                child: ExpansionTile(
                  title: Text(
                    'Daily scores',
                    style: textTheme.titleSmall?.copyWith(
                      color: kText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Text view of scored days',
                    style: textTheme.bodySmall?.copyWith(color: kText2),
                  ),
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  iconColor: kText2,
                  collapsedIconColor: kText2,
                  expansionAnimationStyle: reduceMotion
                      ? AnimationStyle.noAnimation
                      : null,
                  children: [
                    for (final point in analysis.daily.reversed.take(30))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        selected: point.day == selectedDay,
                        selectedTileColor: kAccent.withValues(alpha: 0.12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        title: Text(
                          _isoDate(point.day),
                          style: textTheme.bodyMedium?.copyWith(color: kText),
                        ),
                        trailing: Text(
                          '${point.score.round()} / 100',
                          style: textTheme.titleSmall?.copyWith(
                            color: point.day == selectedDay ? kAccent3 : kText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onTap: () => onSelectDay(point.day),
                      ),
                    if (analysis.daily.length > 30)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Showing the 30 most recent scored days.',
                          style: textTheme.bodySmall?.copyWith(color: kText2),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static int _countForDay(List<Map<String, dynamic>> checkins, DateTime day) {
    var count = 0;
    for (final entry in checkins) {
      final captured = InsightsAnalyticsService.capturedAt(entry);
      if (captured != null &&
          InsightsAnalyticsService.calendarDay(captured) == day) {
        count++;
      }
    }
    return count;
  }
}

class _DeltaPill extends StatelessWidget {
  const _DeltaPill({required this.delta});

  final double delta;

  @override
  Widget build(BuildContext context) {
    final positive = delta >= 0;
    final color = positive ? kAccent3 : kDanger;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(50),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            positive
                ? Icons.arrow_upward_rounded
                : Icons.arrow_downward_rounded,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              '${positive ? '+' : ''}${delta.toStringAsFixed(1)} pts vs previous',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InteractiveDailyChart extends StatelessWidget {
  const _InteractiveDailyChart({
    required this.range,
    required this.daily,
    required this.selectedDay,
    required this.reduceMotion,
    required this.onSelectDay,
  });

  final InsightsRange range;
  final List<DailyWellnessScore> daily;
  final DateTime? selectedDay;
  final bool reduceMotion;
  final ValueChanged<DateTime> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final today = InsightsAnalyticsService.calendarDay(DateTime.now());
    final axisLabelStyle = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: kText2, fontSize: 10);
    final firstDay = range.days == null
        ? daily.first.day
        : today.subtract(Duration(days: range.days! - 1));
    final lastDay = range.days == null ? daily.last.day : today;
    final spanDays = math.max(1, lastDay.difference(firstDay).inDays);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 168,
          child: TweenAnimationBuilder<double>(
            key: ValueKey('plot_${range.name}_${daily.length}'),
            tween: Tween(begin: reduceMotion ? 1.0 : 0.0, end: 1.0),
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 360),
            curve: Curves.easeOutCubic,
            builder: (context, progress, _) => LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, 168);
                final positions = <Offset>[
                  for (final point in daily)
                    _pointOffset(point, size, firstDay, spanDays, progress),
                ];

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Semantics(
                      label:
                          'Daily wellness score chart with ${daily.length} logged days. '
                          'Tap a point for details or expand Daily scores.',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTapUp: (details) {
                          final nearest = _nearestIndex(
                            details.localPosition,
                            positions,
                          );
                          if (nearest != null) {
                            onSelectDay(daily[nearest].day);
                          }
                        },
                        child: CustomPaint(
                          size: size,
                          painter: _DailyPlotPainter(
                            daily: daily,
                            positions: positions,
                            selectedDay: selectedDay,
                            axisLabelStyle: axisLabelStyle,
                          ),
                        ),
                      ),
                    ),
                    for (var i = 0; i < daily.length; i++)
                      _ChartPointSemantics(
                        point: daily[i],
                        offset: positions[i],
                        bounds: size,
                        selected: daily[i].day == selectedDay,
                        onTap: () => onSelectDay(daily[i].day),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                _shortDayLabel(context, firstDay),
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.labelSmall?.copyWith(color: kText2),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                _shortDayLabel(context, lastDay),
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: Theme.of(
                  context,
                ).textTheme.labelSmall?.copyWith(color: kText2),
              ),
            ),
          ],
        ),
      ],
    );
  }

  static const _leftInset = 30.0;
  static const _rightInset = 14.0;
  static const _topInset = 14.0;
  static const _bottomInset = 14.0;

  static Offset _pointOffset(
    DailyWellnessScore point,
    Size size,
    DateTime firstDay,
    int spanDays,
    double progress,
  ) {
    final plotWidth = math.max(1.0, size.width - _leftInset - _rightInset);
    final plotHeight = math.max(1.0, size.height - _topInset - _bottomInset);
    final dayOffset = point.day.difference(firstDay).inDays.clamp(0, spanDays);
    final x = _leftInset + (dayOffset / spanDays) * plotWidth;
    final y = _topInset + (1 - (point.score.clamp(0, 100) / 100)) * plotHeight;
    final baseline = size.height - _bottomInset;
    return Offset(x, baseline + (y - baseline) * progress);
  }

  static int? _nearestIndex(Offset tap, List<Offset> positions) {
    int? bestIndex;
    var bestDistance = 30.0;
    for (var i = 0; i < positions.length; i++) {
      final distance = (positions[i] - tap).distance;
      if (distance <= bestDistance) {
        bestDistance = distance;
        bestIndex = i;
      }
    }
    return bestIndex;
  }

  static String _shortDayLabel(BuildContext context, DateTime day) {
    return MaterialLocalizations.of(context).formatShortDate(day);
  }
}

class _ChartPointSemantics extends StatelessWidget {
  const _ChartPointSemantics({
    required this.point,
    required this.offset,
    required this.bounds,
    required this.selected,
    required this.onTap,
  });

  final DailyWellnessScore point;
  final Offset offset;
  final Size bounds;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const targetSize = 36.0;
    final left = (offset.dx - targetSize / 2)
        .clamp(0.0, math.max(0.0, bounds.width - targetSize))
        .toDouble();
    final top = (offset.dy - targetSize / 2)
        .clamp(0.0, math.max(0.0, bounds.height - targetSize))
        .toDouble();
    final iso = _isoDate(point.day);
    return Positioned(
      left: left,
      top: top,
      width: targetSize,
      height: targetSize,
      child: Semantics(
        key: ValueKey('chart_point_$iso'),
        container: true,
        button: true,
        selected: selected,
        label: '$iso: ${point.score.round()} out of 100',
        onTap: onTap,
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _DailyPlotPainter extends CustomPainter {
  const _DailyPlotPainter({
    required this.daily,
    required this.positions,
    required this.selectedDay,
    required this.axisLabelStyle,
  });

  final List<DailyWellnessScore> daily;
  final List<Offset> positions;
  final DateTime? selectedDay;
  final TextStyle? axisLabelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    const leftInset = _InteractiveDailyChart._leftInset;
    const rightInset = _InteractiveDailyChart._rightInset;
    const topInset = _InteractiveDailyChart._topInset;
    const bottomInset = _InteractiveDailyChart._bottomInset;
    final plotHeight = math.max(1.0, size.height - topInset - bottomInset);
    final rightX = size.width - rightInset;

    final gridPaint = Paint()
      ..color = kBorder
      ..strokeWidth = 1;

    for (final value in [100, 50, 0]) {
      final y = topInset + (1 - value / 100) * plotHeight;
      canvas.drawLine(Offset(leftInset, y), Offset(rightX, y), gridPaint);
      final painter = TextPainter(
        text: TextSpan(text: '$value', style: axisLabelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, Offset(0, y - painter.height / 2));
      painter.dispose();
    }

    final solidLine = Paint()
      ..color = kAccent
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (var i = 1; i < positions.length; i++) {
      final dayGap = daily[i].day.difference(daily[i - 1].day).inDays;
      if (dayGap == 1) {
        canvas.drawLine(positions[i - 1], positions[i], solidLine);
      }
    }

    for (var i = 0; i < positions.length; i++) {
      final pos = positions[i];
      final isSelected = daily[i].day == selectedDay;
      if (isSelected) {
        canvas.drawLine(
          Offset(pos.dx, topInset),
          Offset(pos.dx, size.height - bottomInset),
          Paint()
            ..color = kAccent3.withValues(alpha: 0.35)
            ..strokeWidth = 1.2,
        );
        canvas.drawCircle(
          pos,
          9,
          Paint()..color = kAccent3.withValues(alpha: 0.24),
        );
        canvas.drawCircle(pos, 5, Paint()..color = kAccent3);
        canvas.drawCircle(pos, 2.2, Paint()..color = kBg);
      } else {
        canvas.drawCircle(pos, 4.5, Paint()..color = kAccent);
        canvas.drawCircle(pos, 2, Paint()..color = kText);
      }
    }
  }

  @override
  bool shouldRepaint(_DailyPlotPainter oldDelegate) =>
      oldDelegate.daily != daily ||
      oldDelegate.selectedDay != selectedDay ||
      oldDelegate.axisLabelStyle != axisLabelStyle ||
      !listEquals(oldDelegate.positions, positions);
}

class _SelectedDayCallout extends StatelessWidget {
  const _SelectedDayCallout({
    super.key,
    required this.point,
    required this.checkinCount,
    required this.onClear,
  });

  final DailyWellnessScore point;
  final int checkinCount;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final iso = _isoDate(point.day);
    final pretty = MaterialLocalizations.of(
      context,
    ).formatMediumDate(point.day);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kAccent3.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: kAccent3,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$pretty ($iso)',
                  style: textTheme.labelMedium?.copyWith(
                    color: kText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${point.score.round()} / 100 · $checkinCount ${checkinCount == 1 ? 'check-in' : 'check-ins'}',
                  style: textTheme.bodySmall?.copyWith(color: kAccent3),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Clear selected day',
            onPressed: onClear,
            icon: const Icon(Icons.close_rounded, size: 18, color: kText2),
          ),
        ],
      ),
    );
  }
}

class _TrendBanner extends StatelessWidget {
  const _TrendBanner({required this.trend});

  final WellnessTrend trend;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final Color accent;
    final IconData icon;
    switch (trend.direction) {
      case TrendDirection.improving:
        accent = kAccent3;
        icon = Icons.trending_up_rounded;
      case TrendDirection.declining:
        accent = kDanger;
        icon = Icons.trending_down_rounded;
      case TrendDirection.steady:
        accent = kAccent;
        icon = Icons.trending_flat_rounded;
      case TrendDirection.insufficient:
        accent = kText2;
        icon = Icons.hourglass_empty_rounded;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: trend.earlyDecline ? kDanger.withValues(alpha: 0.45) : kBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mood trend',
                      style: textTheme.labelMedium?.copyWith(color: kText2),
                    ),
                    Text(
                      trend.direction == TrendDirection.insufficient
                          ? 'Insufficient history'
                          : '${trend.direction.name.capitalize} · ${trend.variable! ? 'variable baseline' : 'steadier baseline'}',
                      style: textTheme.titleSmall?.copyWith(
                        color: kText,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (trend.earlyDecline) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: kDanger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                trend.suddenDrop
                    ? 'Recent drop in logged scores'
                    : 'Early decline in logged scores',
                style: textTheme.bodySmall?.copyWith(
                  color: kDanger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            trend.prompt,
            style: textTheme.bodySmall?.copyWith(color: kText, height: 1.4),
          ),
          const SizedBox(height: 6),
          Text(
            InsightsAnalyticsService.trendDisclosure,
            style: textTheme.bodySmall?.copyWith(color: kText2, height: 1.35),
          ),
        ],
      ),
    );
  }
}

class _EmotionDistributionSection extends StatelessWidget {
  const _EmotionDistributionSection({
    required this.total,
    required this.selfReports,
    required this.modelEstimates,
    required this.distribution,
    required this.reduceMotion,
  });

  final int total;
  final int selfReports;
  final int modelEstimates;
  final List<MapEntry<String, int>> distribution;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (total == 0)
            Text(
              'No mood labels logged for this range.',
              style: textTheme.bodySmall?.copyWith(color: kText2),
            )
          else ...[
            Text(
              '$selfReports self-reported · $modelEstimates model estimates',
              style: textTheme.bodySmall?.copyWith(color: kText2),
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < distribution.length; i++) ...[
              _EmotionDistributionRow(
                emotion: distribution[i].key,
                count: distribution[i].value,
                total: total,
                reduceMotion: reduceMotion,
              ),
              if (i < distribution.length - 1) const SizedBox(height: 12),
            ],
          ],
        ],
      ),
    );
  }
}

class _EmotionDistributionRow extends StatelessWidget {
  const _EmotionDistributionRow({
    required this.emotion,
    required this.count,
    required this.total,
    required this.reduceMotion,
  });

  final String emotion;
  final int count;
  final int total;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final color = _emotionColor(emotion);
    final fraction = (count / total).clamp(0.0, 1.0);
    final percent = (100 * count / total).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                emotion,
                style: textTheme.bodyMedium?.copyWith(
                  color: kText,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              '$count · $percent%',
              style: textTheme.bodySmall?.copyWith(
                color: kText2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 7,
            child: LayoutBuilder(
              builder: (context, constraints) => Stack(
                children: [
                  Container(color: kSurface3),
                  AnimatedContainer(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    width: constraints.maxWidth * fraction,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ContextPatternsSection extends StatelessWidget {
  const _ContextPatternsSection({
    required this.triggers,
    required this.recurringByCategory,
  });

  final List<TriggerPattern> triggers;
  final Map<CheckinContext, RecurringContext> recurringByCategory;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: kSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: kBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: triggers.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No trigger categories logged for this range.',
                style: textTheme.bodySmall?.copyWith(color: kText2),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < triggers.length; i++) ...[
                  _ExpandableContextRow(
                    trigger: triggers[i],
                    recurring: recurringByCategory[triggers[i].category],
                  ),
                  if (i < triggers.length - 1)
                    const Divider(height: 1, thickness: 1, color: kBorder),
                ],
                if (recurringByCategory.isNotEmpty) ...[
                  const Divider(height: 1, thickness: 1, color: kBorder),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: Text(
                      'These comparisons show associations in your logs.',
                      style: textTheme.bodySmall?.copyWith(color: kText2),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _ExpandableContextRow extends StatelessWidget {
  const _ExpandableContextRow({required this.trigger, required this.recurring});

  final TriggerPattern trigger;
  final RecurringContext? recurring;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        expansionAnimationStyle:
            (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
            ? AnimationStyle.noAnimation
            : null,
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        iconColor: kText2,
        collapsedIconColor: kText2,
        leading: Icon(
          recurring != null
              ? Icons.repeat_rounded
              : Icons.label_outline_rounded,
          size: 19,
          color: recurring != null ? kAccent4 : kAccent3,
        ),
        title: Text(
          trigger.category.label,
          style: textTheme.bodyMedium?.copyWith(
            color: kText,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          recurring != null
              ? '${trigger.count} check-ins · lower score pattern'
              : '${trigger.count} ${trigger.count == 1 ? 'check-in' : 'check-ins'}',
          style: textTheme.bodySmall?.copyWith(
            color: recurring != null ? kAccent4 : kText2,
          ),
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Count: ${trigger.count} ${trigger.count == 1 ? 'check-in' : 'check-ins'}',
                  style: textTheme.bodySmall?.copyWith(color: kText),
                ),
                if (trigger.emotions.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Most common: ${trigger.emotions.join(', ')}',
                    style: textTheme.bodySmall?.copyWith(color: kText2),
                  ),
                ],
                if (recurring case final pattern?) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: kAccent4.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Average ${pattern.taggedMean.round()}/100 on '
                      '${pattern.taggedDays} days with this tag, compared with '
                      '${pattern.comparisonMean.round()}/100 on '
                      '${pattern.comparisonDays} days without it.',
                      style: textTheme.bodySmall?.copyWith(
                        color: kText,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ForecastSection extends StatelessWidget {
  const _ForecastSection({
    required this.includeForecast,
    required this.forecast,
    required this.onToggle,
  });

  final bool includeForecast;
  final WellnessForecast? forecast;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: kSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: kBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: Colors.white,
              activeTrackColor: kAccent,
              title: Text(
                'Use my saved self-reports for an estimate',
                style: textTheme.bodyMedium?.copyWith(
                  color: kText,
                  fontWeight: FontWeight.w500,
                ),
              ),
              value: includeForecast,
              onChanged: onToggle,
            ),
            if (forecast case final value?) ...[
              const SizedBox(height: 6),
              Text(
                '${value.score.round()} / 100 for ${_isoDate(value.day)}',
                style: textTheme.headlineSmall?.copyWith(
                  color: kAccent3,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Historical average error: '
                '${value.backtestError.toStringAsFixed(1)} points over '
                '${value.backtestDays} earlier days.',
                style: textTheme.bodySmall?.copyWith(color: kText),
              ),
            ] else if (includeForecast) ...[
              const SizedBox(height: 6),
              Text(
                'No estimate yet. Log today’s mood and keep logging regularly '
                'to build a history with enough reliable observations.',
                style: textTheme.bodySmall?.copyWith(color: kText),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Uses recent self-reported moods. It estimates a logged score '
              'on the app’s scale and cannot predict health outcomes.',
              style: textTheme.bodySmall?.copyWith(color: kText2, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }
}

String _isoDate(DateTime day) => day.toIso8601String().split('T').first;

Color _emotionColor(String emotion) {
  switch (emotion) {
    case 'happiness':
    case 'gratitude':
    case 'love':
      return kHappy;
    case 'calm':
      return kCalm;
    case 'sadness':
    case 'loneliness':
      return kSad;
    case 'anger':
      return kAngry;
    case 'anxiety':
    case 'fear':
      return kAnxious;
    case 'stress':
      return kAccent2;
    default:
      return kAccent;
  }
}

extension on String {
  String get capitalize => '${this[0].toUpperCase()}${substring(1)}';
}
