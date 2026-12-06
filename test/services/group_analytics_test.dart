import 'package:flutter_test/flutter_test.dart';
import 'package:spliit2go/models/expense.dart';
import 'package:spliit2go/models/group.dart';
import 'package:spliit2go/services/group_analytics.dart';

void main() {
  const alex = Participant(id: 'alex', name: 'Alex');
  const bea = Participant(id: 'bea', name: 'Bea');
  const cid = Participant(id: 'cid', name: 'Cid');
  final participants = [alex, bea, cid];
  final today = DateTime(2026, 9, 20, 15, 30);

  Expense expense(
    String id,
    int amountCents, {
    String paidBy = 'alex',
    DateTime? date,
    int category = 0,
    SplitMode splitMode = SplitMode.evenly,
    List<ExpenseShare>? paidFor,
    bool reimbursement = false,
  }) =>
      Expense(
        id: id,
        groupId: 'g1',
        title: 'Expense $id',
        amountCents: amountCents,
        paidBy: paidBy,
        splitMode: splitMode,
        paidFor: paidFor ??
            const [
              ExpenseShare(participantId: 'alex', shares: 1),
              ExpenseShare(participantId: 'bea', shares: 1),
              ExpenseShare(participantId: 'cid', shares: 1),
            ],
        date: date ?? DateTime(2026, 9, 20),
        category: category,
        isSettlement: reimbursement,
      );

  GroupAnalytics analytics(List<Expense> expenses, {StatsDateRange range = const StatsDateRange.allTime()}) =>
      GroupAnalytics(participants: participants, expenses: expenses, range: range, today: today);

  group('burn rate', () {
    test('averages over active days only, not the days between them', () {
      final a = analytics([
        expense('e1', 3000, date: DateTime(2026, 9, 1)),
        expense('e2', 1000, date: DateTime(2026, 9, 1)),
        expense('e3', 5000, date: DateTime(2026, 9, 10)),
      ]);
      expect(a.totalCents, 9000);
      expect(a.activeDayCount, 2);
      expect(a.activeDays, [DateTime(2026, 9, 1), DateTime(2026, 9, 10)]);
      expect(a.burnRateCents, 4500);
    });

    test('rounds to the nearest minor unit', () {
      final a = analytics([
        expense('e1', 1000, date: DateTime(2026, 9, 1)),
        expense('e2', 0, date: DateTime(2026, 9, 2)),
        expense('e3', 1, date: DateTime(2026, 9, 3)),
      ]);
      // 1001 / 3 = 333.67
      expect(a.burnRateCents, 334);
    });

    test('a day with only a reimbursement is not active', () {
      final a = analytics([
        expense('e1', 6000, date: DateTime(2026, 9, 1)),
        expense('r1', 2500, date: DateTime(2026, 9, 2), reimbursement: true),
      ]);
      expect(a.activeDayCount, 1);
      expect(a.burnRateCents, 6000);
    });

    test('is 0 with no spending', () {
      final a = analytics(const []);
      expect(a.isEmpty, isTrue);
      expect(a.burnRateCents, 0);
      expect(a.dailySpending, isEmpty);
      expect(a.chartBounds, isNull);
    });

    test('the daily series covers every day from the first to the last, zeros included', () {
      final a = analytics([
        expense('e2', 500, date: DateTime(2026, 9, 3)),
        expense('e1', 1200, date: DateTime(2026, 9, 1)),
        expense('e3', 300, date: DateTime(2026, 9, 1)),
      ]);
      expect(
          [for (final d in a.dailySpending) d.day], [DateTime(2026, 9, 1), DateTime(2026, 9, 2), DateTime(2026, 9, 3)]);
      expect([for (final d in a.dailySpending) d.totalCents], [1500, 0, 500]);
      expect([for (final d in a.dailySpending) d.expenseCount], [2, 0, 1]);
    });

    test('the daily series spans a bounded range in full', () {
      final a = analytics([expense('e1', 700, date: DateTime(2026, 9, 18))], range: const StatsDateRange.last7Days());
      expect(a.dailySpending, hasLength(7));
      expect(a.dailySpending.first.day, DateTime(2026, 9, 14));
      expect(a.dailySpending.last.day, DateTime(2026, 9, 20));
      expect(a.dailySpending[4].totalCents, 700);
    });

    test('the time of day an offline expense carries is ignored', () {
      final a = analytics([
        expense('e1', 100, date: DateTime(2026, 9, 1, 8)),
        expense('e2', 100, date: DateTime(2026, 9, 1, 22, 15)),
      ]);
      expect(a.activeDayCount, 1);
      expect(a.dailySpending.single.totalCents, 200);
    });
  });

  group('per-category totals', () {
    test('sums each category, highest first, and drops zero totals', () {
      final a = analytics([
        expense('e1', 4000, category: 9),
        expense('e2', 1500, category: 4),
        expense('e3', 2000, category: 9),
        expense('e4', 300, category: 2),
        expense('e5', -300, category: 2),
      ]);
      expect([for (final c in a.categoryTotals) (c.categoryId, c.totalCents)], [(9, 6000), (4, 1500)]);
    });

    test('fractions are of the positive totals only', () {
      final a = analytics([
        expense('e1', 3000, category: 1),
        expense('e2', 1000, category: 2),
        expense('e3', -500, category: 3),
      ]);
      expect(a.chartableCategoryCents, 4000);
      final byId = {for (final c in a.categoryTotals) c.categoryId: c};
      expect(a.categoryFraction(byId[1]!), 0.75);
      expect(a.categoryFraction(byId[2]!), 0.25);
      expect(a.categoryFraction(byId[3]!), 0);
    });

    test('drill-down lists every expense of a category in the range, in order', () {
      final a = analytics([
        expense('e3', 100, category: 9, date: DateTime(2026, 9, 19)),
        expense('e2', 200, category: 4, date: DateTime(2026, 9, 18)),
        expense('e1', 300, category: 9, date: DateTime(2026, 9, 1)),
        expense('r1', 50, category: 9, date: DateTime(2026, 9, 19), reimbursement: true),
      ], range: const StatsDateRange.last7Days());
      expect([for (final e in a.expensesInCategory(9)) e.id], ['e3']);
      expect(analytics([expense('e1', 300, category: 9)]).expensesInCategory(4), isEmpty);
    });
  });

  group('paid vs consumed', () {
    ParticipantFairShare of(GroupAnalytics a, String id) => a.fairShares.firstWhere((p) => p.participantId == id);

    test('evenly ignores the stored share weights', () {
      final a = analytics([
        expense('e1', 9000, paidFor: const [
          ExpenseShare(participantId: 'alex', shares: 100),
          ExpenseShare(participantId: 'bea', shares: 100),
          ExpenseShare(participantId: 'cid', shares: 200),
        ]),
      ]);
      expect(of(a, 'alex').paidCents, 9000);
      expect(of(a, 'alex').paidCount, 1);
      expect([
        for (final id in ['alex', 'bea', 'cid']) of(a, id).consumedCents
      ], [
        3000,
        3000,
        3000
      ]);
      expect(of(a, 'alex').differenceCents, 6000);
      expect(of(a, 'bea').differenceCents, -3000);
    });

    test('by shares weighs each share', () {
      final a = analytics([
        expense('e1', 1000, paidBy: 'bea', splitMode: SplitMode.byShares, paidFor: const [
          ExpenseShare(participantId: 'alex', shares: 1),
          ExpenseShare(participantId: 'bea', shares: 3),
        ]),
      ]);
      expect(of(a, 'alex').consumedCents, 250);
      expect(of(a, 'bea').consumedCents, 750);
      expect(of(a, 'bea').paidCents, 1000);
      expect(of(a, 'cid').consumedCents, 0);
    });

    test('by percentage splits proportionally, whatever scale it is stored on', () {
      final a = analytics([
        expense('e1', 20000, splitMode: SplitMode.byPercentage, paidFor: const [
          ExpenseShare(participantId: 'alex', shares: 2500),
          ExpenseShare(participantId: 'cid', shares: 7500),
        ]),
      ]);
      expect(of(a, 'alex').consumedCents, 5000);
      expect(of(a, 'cid').consumedCents, 15000);
    });

    test('by amount uses the exact minor units, not weights', () {
      final a = analytics([
        expense('e1', 10000, paidBy: 'cid', splitMode: SplitMode.byAmount, paidFor: const [
          ExpenseShare(participantId: 'alex', shares: 1234),
          ExpenseShare(participantId: 'bea', shares: 8766),
        ]),
      ]);
      expect(of(a, 'alex').consumedCents, 1234);
      expect(of(a, 'bea').consumedCents, 8766);
      expect(of(a, 'cid').paidCents, 10000);
      expect(of(a, 'cid').consumedCents, 0);
    });

    test('consumed shares add up to the total, remainders included', () {
      final a = analytics([expense('e1', 100), expense('e2', 1001, paidBy: 'bea')]);
      expect(a.fairShares.fold(0, (sum, p) => sum + p.consumedCents), 1101);
      expect(a.fairShares.fold(0, (sum, p) => sum + p.paidCents), 1101);
    });

    test('top category is where most of their share went, ties to the lower id', () {
      final a = analytics([
        expense('e1', 3000, category: 9),
        expense('e2', 6000, category: 4, splitMode: SplitMode.byAmount, paidFor: const [
          ExpenseShare(participantId: 'bea', shares: 5000),
          ExpenseShare(participantId: 'cid', shares: 1000),
        ]),
        expense('e3', 1000, category: 7, paidFor: const [ExpenseShare(participantId: 'cid', shares: 1)]),
      ]);
      expect(of(a, 'alex').topCategoryId, 9);
      expect(of(a, 'alex').topCategoryCents, 1000);
      expect(of(a, 'bea').topCategoryId, 4);
      expect(of(a, 'bea').topCategoryCents, 5000);
      // 1000 each in 4, 7 and 9.
      expect(of(a, 'cid').topCategoryId, 4);
    });

    test('someone who consumed nothing has no top category', () {
      final a = analytics([
        expense('e1', 500, paidFor: const [ExpenseShare(participantId: 'alex', shares: 1)]),
      ]);
      expect(of(a, 'bea').topCategoryId, isNull);
      expect(of(a, 'bea').topCategoryCents, 0);
    });

    test('sorted by amount paid, highest first', () {
      final a = analytics([expense('e1', 100), expense('e2', 900, paidBy: 'cid')]);
      expect([for (final p in a.fairShares) p.participantId], ['cid', 'alex', 'bea']);
    });
  });

  group('date filtering', () {
    final expenses = [
      expense('future', 1, date: DateTime(2026, 9, 25)),
      expense('today', 10, date: DateTime(2026, 9, 20)),
      expense('sixDaysAgo', 100, date: DateTime(2026, 9, 14)),
      expense('sevenDaysAgo', 1000, date: DateTime(2026, 9, 13)),
      expense('lastMonth', 10000, date: DateTime(2026, 8, 31)),
    ];

    test('all time counts everything', () {
      expect(analytics(expenses).totalCents, 11111);
    });

    test('today counts only today', () {
      final a = analytics(expenses, range: const StatsDateRange.today());
      expect([for (final e in a.expenses) e.id], ['today']);
      expect(a.chartBounds, (first: DateTime(2026, 9, 20), last: DateTime(2026, 9, 20)));
    });

    test('the last 7 days are today and the 6 before it', () {
      final a = analytics(expenses, range: const StatsDateRange.last7Days());
      expect([for (final e in a.expenses) e.id], ['today', 'sixDaysAgo']);
      expect(a.totalCents, 110);
    });

    test('a custom range includes both ends, given in either order', () {
      final range = StatsDateRange.custom(DateTime(2026, 9, 14, 23, 59), DateTime(2026, 8, 31));
      expect(range.start, DateTime(2026, 8, 31));
      expect(range.end, DateTime(2026, 9, 14));
      final a = analytics(expenses, range: range);
      expect([for (final e in a.expenses) e.id], ['sixDaysAgo', 'sevenDaysAgo', 'lastMonth']);
      expect(a.dailySpending, hasLength(15));
    });

    test('a range with no spending is empty', () {
      final a = analytics(expenses, range: StatsDateRange.custom(DateTime(2025, 1, 1), DateTime(2025, 1, 31)));
      expect(a.isEmpty, isTrue);
      expect(a.totalCents, 0);
      expect(a.categoryTotals, isEmpty);
      expect(a.fairShares.every((p) => p.paidCents == 0 && p.consumedCents == 0), isTrue);
      // The chart still spans the range, all zeros.
      expect(a.dailySpending, hasLength(31));
    });

    test('ranges compare by value', () {
      expect(const StatsDateRange.today(), const StatsDateRange.today());
      expect(StatsDateRange.custom(DateTime(2026, 1, 1), DateTime(2026, 1, 2)),
          StatsDateRange.custom(DateTime(2026, 1, 1, 12), DateTime(2026, 1, 2)));
      expect(const StatsDateRange.today() == const StatsDateRange.last7Days(), isFalse);
    });
  });

  group('reimbursements are excluded', () {
    final expenses = [
      expense('e1', 9000, category: 9, date: DateTime(2026, 9, 1)),
      expense('r1', 3000,
          paidBy: 'bea',
          category: 9,
          date: DateTime(2026, 9, 2),
          paidFor: const [ExpenseShare(participantId: 'alex', shares: 1)],
          reimbursement: true),
      expense('r2', 2000, paidBy: 'cid', category: 1, date: DateTime(2026, 9, 3), reimbursement: true),
    ];

    test('from every figure', () {
      final a = analytics(expenses);
      expect([for (final e in a.expenses) e.id], ['e1']);
      expect(a.totalCents, 9000);
      expect(a.activeDayCount, 1);
      expect(a.burnRateCents, 9000);
      expect(a.dailySpending.single.totalCents, 9000);
      expect([for (final c in a.categoryTotals) (c.categoryId, c.totalCents)], [(9, 9000)]);
      expect(a.expensesInCategory(1), isEmpty);
      final bea = a.fairShares.firstWhere((p) => p.participantId == 'bea');
      expect(bea.paidCents, 0);
      expect(bea.paidCount, 0);
      expect(bea.consumedCents, 3000);
      final alex = a.fairShares.firstWhere((p) => p.participantId == 'alex');
      expect(alex.consumedCents, 3000);
    });

    test('a range with only reimbursements is empty', () {
      final a = analytics(expenses, range: StatsDateRange.custom(DateTime(2026, 9, 2), DateTime(2026, 9, 3)));
      expect(a.isEmpty, isTrue);
      expect(a.burnRateCents, 0);
    });
  });

  group('previous period', () {
    // today is 2026-09-20.
    test('today compares with yesterday, the last 7 days with the 7 before', () {
      expect(const StatsDateRange.today().previousBoundsOn(today),
          (first: DateTime(2026, 9, 19), last: DateTime(2026, 9, 19)));
      expect(const StatsDateRange.last7Days().previousBoundsOn(today),
          (first: DateTime(2026, 9, 7), last: DateTime(2026, 9, 13)));
    });

    test('a custom range compares with as many days just before it', () {
      final range = StatsDateRange.custom(DateTime(2026, 3, 1), DateTime(2026, 3, 10));
      expect(range.previousBoundsOn(today), (first: DateTime(2026, 2, 19), last: DateTime(2026, 2, 28)));
    });

    test('all time has nothing to compare with', () {
      final a = analytics([expense('e1', 100)]);
      expect(const StatsDateRange.allTime().previousBoundsOn(today), isNull);
      expect(a.previous, isNull);
      expect(a.comparable, isFalse);
      expect(a.totalChangeFraction, isNull);
    });

    final expenses = [
      expense('now1', 6000, category: 8, date: DateTime(2026, 9, 18)),
      expense('now2', 3000, category: 32, date: DateTime(2026, 9, 15)),
      expense('nowNew', 1000, category: 2, date: DateTime(2026, 9, 14)),
      expense('was1', 4000, category: 8, date: DateTime(2026, 9, 10)),
      expense('was2', 4000, category: 32, date: DateTime(2026, 9, 7)),
      expense('tooOld', 99999, category: 8, date: DateTime(2026, 9, 6)),
      expense('wasRefund', 500, category: 2, date: DateTime(2026, 9, 8), reimbursement: true),
    ];

    test('the total changes against the previous period', () {
      final a = analytics(expenses, range: const StatsDateRange.last7Days());
      expect(a.totalCents, 10000);
      expect(a.previous!.totalCents, 8000);
      expect(a.comparable, isTrue);
      expect(a.totalChangeFraction, closeTo(0.25, 1e-9));
    });

    test('each category changes against its own previous total', () {
      final a = analytics(expenses, range: const StatsDateRange.last7Days());
      final byId = {for (final c in a.categoryTotals) c.categoryId: c};
      expect(a.previousCategoryCents(8), 4000);
      expect(a.categoryChangeFraction(byId[8]!), closeTo(0.5, 1e-9));
      expect(a.categoryChangeFraction(byId[32]!), closeTo(-0.25, 1e-9));
      // New this period: no percentage describes it.
      expect(a.previousCategoryCents(2), 0);
      expect(a.categoryChangeFraction(byId[2]!), isNull);
    });

    test('a previous period with no spending is not comparable', () {
      final a = analytics([expense('e1', 500)], range: const StatsDateRange.today());
      expect(a.previous!.totalCents, 0);
      expect(a.comparable, isFalse);
      expect(a.totalChangeFraction, isNull);
      expect(a.previousCategoryCents(0), isNull);
    });
  });

  group('per person and by payer', () {
    test('per person divides the total among every participant, rounded', () {
      expect(analytics([expense('e1', 1000)]).perPersonCents, 333);
      expect(GroupAnalytics(participants: const [], expenses: [expense('e1', 1000)], today: today).perPersonCents, 0);
    });

    test('expensesPaidBy lists what one person paid in the range', () {
      final a = analytics([
        expense('e1', 100, paidBy: 'bea'),
        expense('e2', 100),
        expense('e3', 100, paidBy: 'bea', date: DateTime(2026, 1, 1)),
        expense('r1', 100, paidBy: 'bea', reimbursement: true),
      ], range: const StatsDateRange.last7Days());
      expect([for (final e in a.expensesPaidBy('bea')) e.id], ['e1']);
    });
  });
}
