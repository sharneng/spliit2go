import '../models/expense.dart';
import 'group_analytics.dart';

/// The Stats tab's Highlights: the few things about a date range worth
/// bringing up in the group chat, each as data the screen words in the
/// app's language, and each pointing at the expenses behind it.
///
/// Plain rules over [GroupAnalytics], with fixed thresholds below, so
/// they're predictable and unit tested: a highlight appears only when
/// it's notable, and the list is short ([maxHighlights]) and always in the
/// same order of usefulness: who's carrying the group, what changed,
/// what one expense dominates, what's unusual, what's unfiled.
sealed class StatsHighlight {
  const StatsHighlight();
}

/// [participantId] has paid [cents] more than their share in the range.
class OverShareHighlight extends StatsHighlight {
  const OverShareHighlight({required this.participantId, required this.cents});
  final String participantId;
  final int cents;
}

/// [categoryId]'s total moved by [deltaCents] from the previous period:
/// up when positive. [fraction] is that change against what it was
/// before; null when it had nothing before (a new category this period).
class CategoryChangeHighlight extends StatsHighlight {
  const CategoryChangeHighlight({required this.categoryId, required this.deltaCents, required this.fraction});
  final int categoryId;
  final int deltaCents;
  final double? fraction;
}

/// One expense is [fraction] of the range's spending.
class BigExpenseHighlight extends StatsHighlight {
  const BigExpenseHighlight({required this.expense, required this.fraction});
  final Expense expense;
  final double fraction;
}

/// [expense] is [times] the typical (median) expense of its category,
/// across the group's whole history.
class OutlierHighlight extends StatsHighlight {
  const OutlierHighlight({required this.expense, required this.times});
  final Expense expense;
  final int times;
}

/// [cents] of the range's spending, [fraction] of it, is filed under the
/// default category ([generalCategoryId]), so the breakdown can't say
/// where it went.
class UncategorizedHighlight extends StatsHighlight {
  const UncategorizedHighlight({required this.cents, required this.fraction});
  final int cents;
  final double fraction;
}

/// Spliit's default category, "General" (id 0).
const generalCategoryId = 0;

/// At most this many highlights at once.
const maxHighlights = 4;

/// Someone over their share by at least this part of the range's
/// spending; less is the noise of who happened to pay.
const overShareMinFraction = 0.10;

/// A category change counts when it's at least this part of the larger
/// of the two periods' totals...
const categoryChangeMinFraction = 0.10;

/// ...and, for a category that had spending before, at least this much
/// of what it was.
const categoryChangeMinRelative = 0.20;

/// One expense dominates at this part of the range's spending, among at
/// least [bigExpenseMinCount] expenses.
const bigExpenseMinFraction = 0.25;
const bigExpenseMinCount = 3;

/// An expense is unusual at this many times its category's median, with
/// at least [outlierMinBaseline] other expenses in the category to judge by.
const outlierMinTimes = 3;
const outlierMinBaseline = 4;

/// The default category is worth fixing at this part of the spending.
const uncategorizedMinFraction = 0.05;

/// The highlights for [analytics]'s range, most useful first.
List<StatsHighlight> computeHighlights(GroupAnalytics analytics) {
  final total = analytics.totalCents;
  if (analytics.isEmpty || total <= 0) return const [];
  final big = _bigExpense(analytics, total);
  final candidates = <StatsHighlight?>[
    _overShare(analytics, total),
    _categoryChange(analytics),
    big,
    _outlier(analytics, except: big?.expense),
    _uncategorized(analytics, total),
  ];
  return candidates.whereType<StatsHighlight>().take(maxHighlights).toList();
}

OverShareHighlight? _overShare(GroupAnalytics a, int total) {
  ParticipantFairShare? top;
  for (final p in a.fairShares) {
    if (top == null || p.differenceCents > top.differenceCents) top = p;
  }
  if (top == null || top.differenceCents <= 0 || top.differenceCents < total * overShareMinFraction) return null;
  return OverShareHighlight(participantId: top.participantId, cents: top.differenceCents);
}

CategoryChangeHighlight? _categoryChange(GroupAnalytics a) {
  final previous = a.previous;
  if (previous == null || !a.comparable) return null;
  final before = {for (final c in previous.categoryTotals) c.categoryId: c.totalCents};
  final now = {for (final c in a.categoryTotals) c.categoryId: c.totalCents};
  final larger = a.totalCents > previous.totalCents ? a.totalCents : previous.totalCents;
  CategoryChangeHighlight? best;
  // Ids in order, so a tie goes the same way every time.
  for (final id in ({...before.keys, ...now.keys}.toList()..sort())) {
    final was = before[id] ?? 0, current = now[id] ?? 0;
    final delta = current - was;
    if (delta.abs() < categoryChangeMinFraction * larger) continue;
    final fraction = was > 0 ? delta / was : null;
    if (fraction != null && fraction.abs() < categoryChangeMinRelative) continue;
    // A category that vanished isn't a highlight: there's nothing in this
    // range to open.
    if (current <= 0) continue;
    if (best == null || delta.abs() > best.deltaCents.abs()) {
      best = CategoryChangeHighlight(categoryId: id, deltaCents: delta, fraction: fraction);
    }
  }
  return best;
}

BigExpenseHighlight? _bigExpense(GroupAnalytics a, int total) {
  if (a.expenses.length < bigExpenseMinCount) return null;
  Expense? top;
  for (final e in a.expenses) {
    if (top == null || e.amountCents > top.amountCents) top = e;
  }
  final fraction = top!.amountCents / total;
  return fraction >= bigExpenseMinFraction ? BigExpenseHighlight(expense: top, fraction: fraction) : null;
}

OutlierHighlight? _outlier(GroupAnalytics a, {Expense? except}) {
  OutlierHighlight? best;
  double bestRatio = 0;
  for (final e in a.expenses) {
    if (e.id == except?.id || e.amountCents <= 0) continue;
    final others = [
      for (final h in a.history)
        if (h.category == e.category && h.id != e.id && h.amountCents > 0) h.amountCents,
    ];
    if (others.length < outlierMinBaseline) continue;
    final median = _median(others);
    if (median <= 0) continue;
    final ratio = e.amountCents / median;
    if (ratio >= outlierMinTimes && ratio > bestRatio) {
      bestRatio = ratio;
      best = OutlierHighlight(expense: e, times: ratio.floor());
    }
  }
  return best;
}

UncategorizedHighlight? _uncategorized(GroupAnalytics a, int total) {
  final cents = a.expensesInCategory(generalCategoryId).fold(0, (sum, e) => sum + e.amountCents);
  final fraction = cents / total;
  return cents > 0 && fraction >= uncategorizedMinFraction
      ? UncategorizedHighlight(cents: cents, fraction: fraction)
      : null;
}

double _median(List<int> values) {
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd ? sorted[mid].toDouble() : (sorted[mid - 1] + sorted[mid]) / 2;
}
