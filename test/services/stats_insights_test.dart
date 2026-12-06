import 'package:flutter_test/flutter_test.dart';
import 'package:spliit2go/models/expense.dart';
import 'package:spliit2go/models/group.dart';
import 'package:spliit2go/services/group_analytics.dart';
import 'package:spliit2go/services/stats_insights.dart';

void main() {
  const participants = [
    Participant(id: 'alex', name: 'Alex'),
    Participant(id: 'bea', name: 'Bea'),
    Participant(id: 'cid', name: 'Cid'),
    Participant(id: 'dee', name: 'Dee'),
  ];
  final today = DateTime(2026, 9, 20);

  Expense expense(
    String id,
    int cents, {
    String paidBy = 'alex',
    DateTime? date,
    int category = 8,
    List<String> forIds = const ['alex', 'bea', 'cid', 'dee'],
    bool reimbursement = false,
  }) =>
      Expense(
        id: id,
        groupId: 'g1',
        title: 'Expense $id',
        amountCents: cents,
        paidBy: paidBy,
        paidFor: [for (final p in forIds) ExpenseShare(participantId: p, shares: 1)],
        category: category,
        date: date ?? DateTime(2026, 9, 20),
        isSettlement: reimbursement,
      );

  List<StatsHighlight> highlights(List<Expense> expenses, {StatsDateRange range = const StatsDateRange.allTime()}) =>
      computeHighlights(GroupAnalytics(participants: participants, expenses: expenses, range: range, today: today));

  // Payers rotate so no one is over their share, and amounts are equal so
  // nothing dominates or stands out: a quiet baseline (8 x 1000) each
  // rule is added to.
  List<Expense> quiet({DateTime? date, int category = 8}) => [
        for (var i = 0; i < 8; i++)
          expense('q$i-$category-${date?.day ?? 20}', 1000,
              paidBy: ['alex', 'bea', 'cid', 'dee'][i % 4], date: date, category: category),
      ];

  test('a quiet range has no highlights', () {
    expect(highlights(quiet()), isEmpty);
    expect(highlights(const []), isEmpty);
  });

  group('over their share', () {
    test('names whoever paid most beyond their share', () {
      final result = highlights([...quiet(), expense('big', 2000, paidBy: 'bea')]);
      final h = result.whereType<OverShareHighlight>().single;
      expect(h.participantId, 'bea');
      // Bea paid 2000 + 2000 against a share of 10000 / 4.
      expect(h.cents, 1500);
    });

    test('ignores small imbalances', () {
      // Alex pays 400 more, so he's 300 over his share: 3.6% of 8400,
      // under the 10% it takes.
      expect(highlights([...quiet(), expense('small', 400)]).whereType<OverShareHighlight>(), isEmpty);
    });
  });

  group('category change', () {
    const range = StatsDateRange.last7Days();
    List<Expense> before({int dining = 4000}) => [
          expense('b1', dining ~/ 2, paidBy: 'bea', date: DateTime(2026, 9, 10)),
          expense('b2', dining - dining ~/ 2, paidBy: 'cid', date: DateTime(2026, 9, 9)),
          expense('b3', 4000, paidBy: 'dee', category: 32, date: DateTime(2026, 9, 8)),
        ];

    test('finds the biggest change on the previous period', () {
      final now = [
        expense('n1', 3000, paidBy: 'bea', date: DateTime(2026, 9, 18)),
        expense('n2', 3000, paidBy: 'cid', date: DateTime(2026, 9, 17)),
        expense('n3', 4100, paidBy: 'dee', category: 32, date: DateTime(2026, 9, 16)),
      ];
      final h = highlights([...now, ...before()], range: range).whereType<CategoryChangeHighlight>().single;
      expect(h.categoryId, 8);
      expect(h.deltaCents, 2000);
      expect(h.fraction, closeTo(0.5, 1e-9));
    });

    test('a category new this period has no percentage', () {
      final now = [
        expense('n1', 2000, paidBy: 'bea', date: DateTime(2026, 9, 18)),
        expense('n2', 2000, paidBy: 'cid', date: DateTime(2026, 9, 17)),
        expense('n3', 4000, paidBy: 'dee', category: 32, date: DateTime(2026, 9, 16)),
        expense('n4', 2500, paidBy: 'alex', category: 2, date: DateTime(2026, 9, 15)),
      ];
      final h = highlights([...now, ...before()], range: range).whereType<CategoryChangeHighlight>().single;
      expect(h.categoryId, 2);
      expect(h.deltaCents, 2500);
      expect(h.fraction, isNull);
    });

    test('ignores small changes, and all time', () {
      final now = [
        expense('n1', 2100, paidBy: 'bea', date: DateTime(2026, 9, 18)),
        expense('n2', 2000, paidBy: 'cid', date: DateTime(2026, 9, 17)),
        expense('n3', 4000, paidBy: 'dee', category: 32, date: DateTime(2026, 9, 16)),
      ];
      expect(highlights([...now, ...before()], range: range).whereType<CategoryChangeHighlight>(), isEmpty);
      expect(highlights([...now, ...before(dining: 1000)]).whereType<CategoryChangeHighlight>(), isEmpty);
    });
  });

  group('one big expense', () {
    test('when it is a quarter or more of the spending', () {
      final big = expense('big', 3000, paidBy: 'dee', forIds: const ['alex', 'bea', 'cid', 'dee']);
      final h = highlights([...quiet(), big]).whereType<BigExpenseHighlight>().single;
      expect(h.expense.id, 'big');
      expect(h.fraction, closeTo(3000 / 11000, 1e-9));
    });

    test('not among fewer than 3 expenses', () {
      expect(
          highlights([expense('a', 5000), expense('b', 100, paidBy: 'bea')]).whereType<BigExpenseHighlight>(), isEmpty);
    });
  });

  group('unusual expense', () {
    // A history of ordinary dinners, most of them before the range.
    final history = [
      for (var i = 0; i < 6; i++)
        expense('h$i', 1000, paidBy: ['alex', 'bea', 'cid', 'dee'][i % 4], date: DateTime(2026, 8, 1 + i)),
    ];

    test('is several times its category\'s median, across all history', () {
      final range = StatsDateRange.custom(DateTime(2026, 9, 1), DateTime(2026, 9, 30));
      final inRange = [
        ...quiet(category: 32),
        ...quiet(category: 2, date: DateTime(2026, 9, 19)),
        expense('steak', 4200, paidBy: 'cid', date: DateTime(2026, 9, 12)),
        expense('extra', 1500, paidBy: 'dee', category: 32, date: DateTime(2026, 9, 13)),
      ];
      final result = highlights([...inRange, ...history], range: range);
      final h = result.whereType<OutlierHighlight>().single;
      expect(h.expense.id, 'steak');
      expect(h.times, 4);
    });

    test('needs enough of its category to judge by', () {
      final few = [expense('a', 1000), expense('b', 1000, paidBy: 'bea'), expense('c', 9000, paidBy: 'cid')];
      expect(highlights([...quiet(category: 32), ...few]).whereType<OutlierHighlight>(), isEmpty);
    });

    test('is not repeated when it is already the big expense', () {
      final big = expense('big', 9000, paidBy: 'dee');
      final result = highlights([...quiet(), big, ...history]);
      expect(result.whereType<BigExpenseHighlight>().single.expense.id, 'big');
      expect(result.whereType<OutlierHighlight>(), isEmpty);
    });
  });

  group('uncategorized', () {
    test('when the default category holds 5% or more', () {
      final h = highlights([...quiet(), expense('g', 500, paidBy: 'bea', category: generalCategoryId)])
          .whereType<UncategorizedHighlight>()
          .single;
      expect(h.cents, 500);
      expect(h.fraction, closeTo(500 / 8500, 1e-9));
    });

    test('not below 5%', () {
      expect(
        highlights([...quiet(), expense('g', 100, paidBy: 'bea', category: generalCategoryId)])
            .whereType<UncategorizedHighlight>(),
        isEmpty,
      );
    });
  });

  test('reimbursements never make a highlight', () {
    final result = highlights([
      ...quiet(),
      expense('r1', 50000, paidBy: 'bea', forIds: const ['alex'], category: generalCategoryId, reimbursement: true),
    ]);
    expect(result, isEmpty);
  });

  test('at most 4, in a fixed order of usefulness', () {
    const range = StatsDateRange.last7Days();
    final result = highlights([
      // Before: ordinary dinners.
      for (var i = 0; i < 6; i++) expense('h$i', 1000, paidBy: 'bea', date: DateTime(2026, 9, 7 + i)),
      // Now: Alex pays a dominating hotel, a dinner far above the usual,
      // and a lot under General.
      expense('hotel', 20000, category: 32, date: DateTime(2026, 9, 18)),
      expense('feast', 5000, date: DateTime(2026, 9, 17)),
      expense('misc', 4000, category: generalCategoryId, date: DateTime(2026, 9, 16)),
    ], range: range);
    expect(result, hasLength(maxHighlights));
    expect(result.map((h) => h.runtimeType).toList(),
        [OverShareHighlight, CategoryChangeHighlight, BigExpenseHighlight, OutlierHighlight]);
  });
}
