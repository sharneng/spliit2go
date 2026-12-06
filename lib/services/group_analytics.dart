import '../models/expense.dart';
import '../models/group.dart';
import 'expense_shares.dart';
import 'stats_calculator.dart';

/// The Stats tab's date range filter: which calendar days of spending
/// every figure on it counts.
enum StatsRangePreset { allTime, today, last7Days, custom }

/// A [StatsRangePreset], with the first and last day for a custom one.
///
/// Days are calendar dates, as an expense's own date is (see
/// [GroupAnalytics.dayOf]): only their year, month and day are read, and both
/// ends are included. Today and the last 7 days are resolved against the
/// `today` [GroupAnalytics] is given, so they move with the clock without
/// this needing to change.
class StatsDateRange {
  const StatsDateRange.allTime()
      : preset = StatsRangePreset.allTime,
        start = null,
        end = null;

  const StatsDateRange.today()
      : preset = StatsRangePreset.today,
        start = null,
        end = null;

  const StatsDateRange.last7Days()
      : preset = StatsRangePreset.last7Days,
        start = null,
        end = null;

  /// From [start] to [end], both included, in either order.
  StatsDateRange.custom(DateTime start, DateTime end)
      : preset = StatsRangePreset.custom,
        start = _day(start.isAfter(end) ? end : start),
        end = _day(start.isAfter(end) ? start : end);

  final StatsRangePreset preset;

  /// A custom range's first day; null for the presets.
  final DateTime? start;

  /// A custom range's last day; null for the presets.
  final DateTime? end;

  /// The first and last day counted, against [today]; null for all time,
  /// which has no bounds.
  ({DateTime first, DateTime last})? boundsOn(DateTime today) {
    final day = _day(today);
    return switch (preset) {
      StatsRangePreset.allTime => null,
      StatsRangePreset.today => (first: day, last: day),
      StatsRangePreset.last7Days => (first: _addDays(day, -6), last: day),
      StatsRangePreset.custom => (first: start!, last: end!),
    };
  }

  /// The period just before this one, as long as it, that its figures are
  /// compared with: yesterday for today, the 7 days before for the last 7,
  /// and as many days before a custom range as it has. Null for all time,
  /// which has nothing before it.
  ({DateTime first, DateTime last})? previousBoundsOn(DateTime today) {
    final bounds = boundsOn(today);
    if (bounds == null) return null;
    final days = daysBetween(bounds.first, bounds.last) + 1;
    return (first: _addDays(bounds.first, -days), last: _addDays(bounds.first, -1));
  }

  /// Whether the calendar day [day] is in this range, against [today].
  bool contains(DateTime day, {required DateTime today}) {
    final bounds = boundsOn(today);
    if (bounds == null) return true;
    final d = _day(day);
    return !d.isBefore(bounds.first) && !d.isAfter(bounds.last);
  }

  @override
  bool operator ==(Object other) =>
      other is StatsDateRange && other.preset == preset && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(preset, start, end);
}

/// One calendar day's group spending, for the burn rate's chart.
class DailySpending {
  const DailySpending({required this.day, required this.totalCents, required this.expenseCount});

  /// Local midnight on the day.
  final DateTime day;
  final int totalCents;
  final int expenseCount;
}

/// One participant's side of the fair-share comparison: what they paid
/// against what they actually consumed, and where most of what they
/// consumed went.
class ParticipantFairShare {
  const ParticipantFairShare({
    required this.participantId,
    required this.name,
    required this.paidCents,
    required this.paidCount,
    required this.consumedCents,
    required this.topCategoryId,
    required this.topCategoryCents,
  });

  final String participantId;
  final String name;

  /// The total of the expenses they paid for.
  final int paidCents;

  /// How many expenses they paid for.
  final int paidCount;

  /// Their share of every expense they're in, after its split mode
  /// ([expenseShareCents]).
  final int consumedCents;

  /// The category holding the most of [consumedCents]; null when they
  /// consumed nothing.
  final int? topCategoryId;

  /// Their consumed share in [topCategoryId]; 0 when there's none.
  final int topCategoryCents;

  /// Positive when they paid more than their share, negative when less.
  int get differenceCents => paidCents - consumedCents;
}

/// The Stats tab's analytics, worked out from the local expense cache
/// alone, with no widgets and no clock of its own (the caller passes
/// `today`), so every figure is a plain function of its inputs and can be
/// unit tested.
///
/// Reimbursements ([Expense.isSettlement], Spliit's `isReimbursement`)
/// are left out of everything here, as in stats_calculator.dart: settling
/// up isn't spending. Amounts are always the group currency's minor units:
/// [Expense.amountCents] is already converted to the group's currency
/// when an expense was entered in another one, and each participant's
/// part of it comes from [expenseShareCents], the same split math as
/// Balances, so shares are never summed raw (a share is a weight in the
/// evenly, by-shares and by-percentage modes, and an amount only by
/// amount).
class GroupAnalytics {
  GroupAnalytics({
    required List<Participant> participants,
    required List<Expense> expenses,
    StatsDateRange range = const StatsDateRange.allTime(),
    required DateTime today,
  }) : this._(
            participants,
            [
              for (final e in expenses)
                if (!e.isSettlement) e
            ],
            range,
            _day(today));

  GroupAnalytics._(this._participants, this.history, this.range, this.today)
      : expenses = [
          for (final e in history)
            if (range.contains(dayOf(e), today: today)) e
        ];

  final List<Participant> _participants;

  /// Every expense of the group, whatever its date, reimbursements left
  /// out: what "typical" is measured against (stats_insights.dart).
  final List<Expense> history;

  /// The range every figure counts.
  final StatsDateRange range;

  /// The day the presets are resolved against, at local midnight.
  final DateTime today;

  /// The expenses in [range], reimbursements left out, in the order
  /// given (newest first, as the database returns them).
  final List<Expense> expenses;

  /// The calendar day of [e], compared as the expense list's sections
  /// compare it (expense_date_group.dart): an expense date is date-only
  /// (docs/decisions/date-handling.md), already read off the server's
  /// UTC midnight as a local date, and the time of day an offline-added
  /// expense carries is ignored.
  static DateTime dayOf(Expense e) => _day(e.date);

  /// Whether there's no spending in [range] at all.
  bool get isEmpty => expenses.isEmpty;

  /// The group's spending in [range].
  late final int totalCents = totalGroupSpendingCents(expenses);

  /// The same figures for the period before [range]
  /// ([StatsDateRange.previousBoundsOn]); null for all time.
  late final GroupAnalytics? previous = switch (range.previousBoundsOn(today)) {
    final bounds? => GroupAnalytics._(_participants, history, StatsDateRange.custom(bounds.first, bounds.last), today),
    null => null,
  };

  /// Whether there's a previous period with spending to compare with: the
  /// deltas below are null without one.
  bool get comparable => (previous?.totalCents ?? 0) > 0;

  /// The change in [totalCents] from the previous period, as a fraction of
  /// it (0.32 is 32% more); null when not [comparable].
  double? get totalChangeFraction => comparable ? (totalCents - previous!.totalCents) / previous!.totalCents : null;

  /// The previous period's total for [categoryId]; null when not
  /// [comparable].
  int? previousCategoryCents(int categoryId) {
    if (!comparable) return null;
    for (final c in previous!.categoryTotals) {
      if (c.categoryId == categoryId) return c.totalCents;
    }
    return 0;
  }

  /// The change in [category]'s total from the previous period, as a
  /// fraction of it; null when not [comparable], or when the category had
  /// nothing (or a refund) before, which no percentage describes.
  double? categoryChangeFraction(CategorySpending category) {
    final before = previousCategoryCents(category.categoryId);
    if (before == null || before <= 0) return null;
    return (category.totalCents - before) / before;
  }

  /// The group's spending in [range] divided evenly among its
  /// participants, rounded; 0 with none.
  int get perPersonCents => _participants.isEmpty ? 0 : (totalCents / _participants.length).round();

  /// Every expense [participantId] paid for in [range].
  List<Expense> expensesPaidBy(String participantId) => [
        for (final e in expenses)
          if (e.paidBy == participantId) e
      ];

  /// Each calendar day with at least one expense in [range], oldest
  /// first.
  late final List<DateTime> activeDays = ({for (final e in expenses) dayOf(e)}.toList()..sort());

  int get activeDayCount => activeDays.length;

  /// The average spending per active day, rounded to the nearest minor
  /// unit; 0 with no active days. Days with no expense don't dilute it:
  /// a week's trip in a month-long range averages over the trip's days.
  int get burnRateCents => activeDays.isEmpty ? 0 : (totalCents / activeDays.length).round();

  /// The first and last day the daily chart covers: [range]'s own bounds
  /// when it has them, otherwise (all time) the first and last active
  /// day; null with no bounds and no spending.
  ({DateTime first, DateTime last})? get chartBounds =>
      range.boundsOn(today) ?? (activeDays.isEmpty ? null : (first: activeDays.first, last: activeDays.last));

  /// The group's spending on every day of [chartBounds], oldest first,
  /// days with none included as zero.
  late final List<DailySpending> dailySpending = _dailySpending();

  List<DailySpending> _dailySpending() {
    final bounds = chartBounds;
    if (bounds == null) return const [];
    final totals = <DateTime, int>{};
    final counts = <DateTime, int>{};
    for (final e in expenses) {
      final day = dayOf(e);
      totals[day] = (totals[day] ?? 0) + e.amountCents;
      counts[day] = (counts[day] ?? 0) + 1;
    }
    return [
      for (var day = bounds.first; !day.isAfter(bounds.last); day = _addDays(day, 1))
        DailySpending(day: day, totalCents: totals[day] ?? 0, expenseCount: counts[day] ?? 0),
    ];
  }

  /// Spending per category in [range], highest first, zero totals left
  /// out (see [computeCategorySpending]).
  late final List<CategorySpending> categoryTotals = computeCategorySpending(expenses);

  /// The sum of the positive [categoryTotals], what a chart of them shows
  /// the whole of: a category refunded beyond its spending has no slice.
  late final int chartableCategoryCents =
      categoryTotals.where((c) => c.totalCents > 0).fold(0, (sum, c) => sum + c.totalCents);

  /// [category]'s part of [chartableCategoryCents], 0 to 1; 0 for one
  /// with no slice.
  double categoryFraction(CategorySpending category) =>
      category.totalCents <= 0 || chartableCategoryCents == 0 ? 0 : category.totalCents / chartableCategoryCents;

  /// Every expense of [categoryId] in [range], in [expenses]' order.
  List<Expense> expensesInCategory(int categoryId) => [
        for (final e in expenses)
          if (e.category == categoryId) e
      ];

  /// For each participant: what they paid, what they consumed, and their
  /// top category, sorted by amount paid, highest first, as
  /// [computeParticipantSpending] sorts them.
  late final List<ParticipantFairShare> fairShares = _fairShares();

  List<ParticipantFairShare> _fairShares() {
    final byCategory = {for (final p in _participants) p.id: <int, int>{}};
    for (final e in expenses) {
      for (final MapEntry(key: id, value: cents) in expenseShareCents(e).entries) {
        final categories = byCategory[id];
        if (categories == null) continue;
        categories[e.category] = (categories[e.category] ?? 0) + cents;
      }
    }
    return [
      for (final p in computeParticipantSpending(_participants, expenses))
        _fairShare(p, byCategory[p.participantId] ?? const {}),
    ];
  }

  static ParticipantFairShare _fairShare(ParticipantSpending p, Map<int, int> byCategory) {
    int? topId;
    var topCents = 0;
    for (final MapEntry(key: id, value: cents) in byCategory.entries) {
      // The larger share wins; a tie goes to the lower id, so the answer
      // doesn't depend on the order of the expenses.
      if (cents > topCents || (cents == topCents && cents > 0 && topId != null && id < topId)) {
        topId = id;
        topCents = cents;
      }
    }
    return ParticipantFairShare(
      participantId: p.participantId,
      name: p.name,
      paidCents: p.paidCents,
      paidCount: p.paidCount,
      consumedCents: p.shareCents,
      topCategoryId: topId,
      topCategoryCents: topCents,
    );
  }
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Whole calendar days from [from] to [to]; by UTC dates so a daylight
/// saving change between them can't make a day 23 or 25 hours long.
int daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

// By calendar fields, not a Duration, so a daylight saving change can't
// land on the wrong day.
DateTime _addDays(DateTime day, int days) => DateTime(day.year, day.month, day.day + days);
