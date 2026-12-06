import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../l10n/context_l10n.dart';
import '../services/group_analytics.dart';
import '../utils/date_format.dart';
import 'text_scaled.dart';

/// The Stats tab's charts (fl_chart), drawn from [GroupAnalytics]'s
/// figures and nothing else: no sums of their own, so what a chart shows
/// is always what the list beside it says.
///
/// Each takes the screen's own money formatter, so amounts are in the
/// group's currency and the app's locale as everywhere else.

/// The width a day's bar gets before the chart scrolls sideways.
const double _minDaySlot = 14;

/// The group's spending each day, oldest on the left. Every day of
/// [days] has a slot, so gaps read as quiet days; when they don't fit
/// the card's width the chart scrolls, opening on the latest day.
class DailySpendingChart extends StatelessWidget {
  const DailySpendingChart({super.key, required this.days, required this.money, this.height = 160});

  final List<DailySpending> days;
  final String Function(int cents) money;

  /// The bars' height, without the date labels under them.
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = context.regionalDateLocale;
    final labelStyle = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final labelHeight = context.textScaled(24);
    return Semantics(
      label: context.l10n.statsDailyChartLabel,
      child: SizedBox(
        height: height + labelHeight,
        child: LayoutBuilder(builder: (context, constraints) {
          final slot = math.max(_minDaySlot, constraints.maxWidth / math.max(days.length, 1));
          final width = slot * days.length;
          // A date label every few days, far enough apart not to collide,
          // counted back from the latest.
          final labelEvery = math.max(1, (context.textScaled(64) / slot).ceil());
          final chart = SizedBox(
            width: math.max(width, constraints.maxWidth),
            child: BarChart(BarChartData(
              alignment: BarChartAlignment.spaceAround,
              maxY: _maxY(days.map((d) => d.totalCents)),
              minY: _minY(days.map((d) => d.totalCents)),
              barGroups: [
                for (final (i, d) in days.indexed)
                  BarChartGroupData(x: i, barRods: [
                    BarChartRodData(
                      toY: d.totalCents.toDouble(),
                      width: math.min(slot * 0.6, 24),
                      color: theme.colorScheme.primary,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                    ),
                  ]),
              ],
              gridData: _grid(context),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                topTitles: const AxisTitles(),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: labelHeight,
                    getTitlesWidget: (value, meta) {
                      final i = value.toInt();
                      if (i < 0 || i >= days.length || (days.length - 1 - i) % labelEvery != 0) {
                        return const SizedBox.shrink();
                      }
                      return SideTitleWidget(
                        meta: meta,
                        child: Text(formatDate(days[i].day, locale: locale, withYear: false),
                            style: labelStyle, maxLines: 1, softWrap: false),
                      );
                    },
                  ),
                ),
              ),
              barTouchData: BarTouchData(
                touchTooltipData: _tooltip(
                  context,
                  (groupIndex, rodIndex) =>
                      '${formatDate(days[groupIndex].day, locale: locale)}\n${money(days[groupIndex].totalCents)}',
                ),
              ),
            )),
          );
          if (width <= constraints.maxWidth) return chart;
          return SingleChildScrollView(scrollDirection: Axis.horizontal, reverse: true, child: chart);
        }),
      ),
    );
  }
}

/// One slice of [CategoryDonutChart].
class DonutSlice {
  const DonutSlice({required this.categoryId, required this.fraction, required this.color});

  final int categoryId;

  /// Of the whole donut, 0 to 1.
  final double fraction;
  final Color color;
}

/// The categories' parts of the group's spending, as a donut. Tapping a
/// slice calls [onTap] with its category; the list under it does the
/// same, and is what a screen reader reads, so the donut itself is left
/// out of semantics.
class CategoryDonutChart extends StatefulWidget {
  const CategoryDonutChart({super.key, required this.slices, required this.onTap});

  final List<DonutSlice> slices;
  final ValueChanged<int> onTap;

  @override
  State<CategoryDonutChart> createState() => _CategoryDonutChartState();
}

class _CategoryDonutChartState extends State<CategoryDonutChart> {
  /// The slice under a finger, drawn a little larger until it lifts.
  int? _pressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = context.appLocale;
    final titleStyle = theme.textTheme.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w600);
    final size = context.textScaled(200).clamp(180.0, 280.0);
    final ring = size * 0.22;
    return ExcludeSemantics(
      child: SizedBox(
        height: size,
        child: PieChart(PieChartData(
          sectionsSpace: 2,
          centerSpaceRadius: size / 2 - ring - 8,
          startDegreeOffset: -90,
          sections: [
            for (final (i, s) in widget.slices.indexed)
              PieChartSectionData(
                value: s.fraction,
                color: s.color,
                radius: i == _pressed ? ring + 6 : ring,
                // A label only where it fits inside its slice.
                showTitle: s.fraction >= 0.06,
                title: formatPercent(s.fraction, locale: locale),
                titleStyle: titleStyle,
              ),
          ],
          pieTouchData: PieTouchData(touchCallback: (event, response) {
            final index = response?.touchedSection?.touchedSectionIndex ?? -1;
            final slice = index >= 0 && index < widget.slices.length ? index : null;
            if (event is FlTapUpEvent && slice != null) {
              setState(() => _pressed = null);
              widget.onTap(widget.slices[slice].categoryId);
              return;
            }
            final pressed = event.isInterestedForInteractions ? slice : null;
            if (pressed != _pressed) setState(() => _pressed = pressed);
          }),
        )),
      ),
    );
  }
}

/// [fraction] (0 to 1) as a whole-number percentage in [locale]'s own
/// style: `42%` in en, `42 %` in fr. [locale] is the resolved app locale,
/// as `formatMoney`'s is.
String formatPercent(double fraction, {required Locale locale}) =>
    NumberFormat.percentPattern(locale.toString()).format(fraction);

/// [count] with [locale]'s digit grouping: `1,234`, `1 234`.
String formatCount(int count, {required Locale locale}) => NumberFormat.decimalPattern(locale.toString()).format(count);

// Headroom over the tallest bar, and a floor of 1 so an all-zero range
// still draws an axis.
double _maxY(Iterable<int> values) => math.max(1, values.fold(0, math.max)) * 1.1;

// Below zero only when something is (a refund larger than the day's
// spending).
double _minY(Iterable<int> values) {
  final least = values.fold(0, math.min);
  return least < 0 ? least * 1.1 : 0;
}

FlGridData _grid(BuildContext context) => FlGridData(
      drawVerticalLine: false,
      getDrawingHorizontalLine: (_) =>
          FlLine(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5), strokeWidth: 1),
    );

BarTouchTooltipData _tooltip(BuildContext context, String Function(int groupIndex, int rodIndex) text) {
  final theme = Theme.of(context);
  return BarTouchTooltipData(
    fitInsideHorizontally: true,
    fitInsideVertically: true,
    tooltipBorderRadius: BorderRadius.circular(8),
    getTooltipColor: (_) => theme.colorScheme.inverseSurface,
    getTooltipItem: (group, groupIndex, rod, rodIndex) => BarTooltipItem(
      text(groupIndex, rodIndex),
      theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onInverseSurface),
    ),
  );
}
