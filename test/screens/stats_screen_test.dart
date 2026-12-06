import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spliit2go/widgets/category_icon.dart';
import 'package:spliit2go/widgets/group_monogram.dart';
import 'package:spliit2go/widgets/grouped_section.dart';
import 'package:spliit2go/api/spliit_client.dart';
import 'package:spliit2go/db/app_database.dart';
import 'package:spliit2go/l10n/app_localizations.dart';
import 'package:spliit2go/main.dart' show spliit2goAppBuilder;
import 'package:spliit2go/models/category.dart';
import 'package:spliit2go/models/expense.dart';
import 'package:spliit2go/models/group.dart';
import 'package:spliit2go/screens/stats_expenses_screen.dart';
import 'package:spliit2go/screens/stats_screen.dart';
import 'package:spliit2go/services/group_analytics.dart';
import 'package:spliit2go/widgets/segmented_pill.dart';
import 'package:spliit2go/widgets/stats_charts.dart';
import 'package:spliit2go/sync/outbox.dart';
import 'package:spliit2go/widgets/money.dart';

// Flat testWidgets calls, not group() -- `group` is also the fixture
// constant name below (see activity_screen_test.dart for the same note).
void main() {
  const group = Group(
    id: 'g1',
    name: 'Banff Trip',
    currency: '\$',
    participants: [
      Participant(id: 'alex', name: 'Alex'),
      Participant(id: 'bea', name: 'Bea'),
    ],
  );

  Future<AppDatabase> dbWithExpenses() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.replaceServerExpenses('g1', [
      Expense(
        id: 'e1',
        groupId: 'g1',
        title: 'Groceries',
        amountCents: 9000,
        paidBy: 'alex',
        category: 9,
        paidFor: const [
          ExpenseShare(participantId: 'alex', shares: 1),
          ExpenseShare(participantId: 'bea', shares: 1),
        ],
        date: DateTime.utc(2026, 9, 1),
      ),
      Expense(
        id: 'e2',
        groupId: 'g1',
        title: 'Coffee',
        amountCents: 3000,
        paidBy: 'bea',
        category: 9,
        paidFor: const [
          ExpenseShare(participantId: 'alex', shares: 1),
          ExpenseShare(participantId: 'bea', shares: 1),
        ],
        date: DateTime.utc(2026, 9, 10),
      ),
      Expense(
        id: 'e3',
        groupId: 'g1',
        title: 'Museum tickets',
        amountCents: 5000,
        paidBy: 'bea',
        // A different category from e1/e2 -- otherwise, with only one
        // category in play, its total would coincidentally equal the
        // group total (17000 = $170.00), making that text finder
        // ambiguous below.
        category: 4,
        paidFor: const [
          ExpenseShare(participantId: 'alex', shares: 1),
          ExpenseShare(participantId: 'bea', shares: 1),
        ],
        date: DateTime.utc(2026, 9, 12),
      ),
    ]);
    return db;
  }

  testWidgets('shows the group total, participant, and category sections', (tester) async {
    // The Stats screen's ListView is taller than a default test
    // viewport once the group + participant + category sections
    // are all populated, so widgets past the fold wouldn't otherwise be
    // built -- size the viewport generously instead of scrolling.
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = await dbWithExpenses();
    addTearDown(db.close);
    final client = SpliitClient(
      baseUrl: 'https://example.test',
      httpClient: MockClient((req) async => http.Response(
            jsonEncode([
              {
                'result': {
                  'data': {
                    'json': {
                      'categories': [
                        {'id': 9, 'name': 'Groceries', 'grouping': 'Food and Drink'},
                      ],
                    },
                  },
                },
              },
            ]),
            200,
          )),
    );
    final outbox = Outbox(db, client, groupId: 'g1');

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: StatsScreen(client: client, db: db, outbox: outbox, group: group),
    ));
    await tester.pumpAndSettle();

    // #103: one "The group" figure replaces the old Summary and Totals
    // cards.
    expect(find.text('The group'), findsOneWidget);
    expect(find.text('Total group spending'), findsOneWidget);
    expect(find.text('\$170.00'), findsOneWidget); // group total
    expect(find.text('Settling up is not spending, so settlements are left out of every figure here.'), findsOneWidget);
    for (final gone in [
      'Summary',
      'Totals',
      'Average expense',
      'Largest expense',
      'Active span',
      'You paid',
      'Your share'
    ]) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    // Category name resolved via the live fetch.
    expect(find.text('Groceries'), findsWidgets);
    expect(find.text('Alex'), findsOneWidget);
    expect(find.text('Bea'), findsOneWidget);
    // #187: each a grouped section under its caption, the note under the
    // group's card.
    String? captionOf(String text) => tester
        .widget<GroupedSection>(find.ancestor(of: find.text(text), matching: find.byType(GroupedSection)))
        .caption;
    expect(captionOf('Total group spending'), 'The group');
    expect(captionOf('Alex'), 'By participant');
    // #306: a monogram before each person, the category's icon before
    // each category, as elsewhere.
    MonogramLabel labelOf(String text) =>
        tester.widget<MonogramLabel>(find.ancestor(of: find.text(text), matching: find.byType(MonogramLabel)));
    expect(labelOf('Alex').monogram, isA<Monogram>());
    expect(labelOf('Bea').monogram, isA<Monogram>());
    final groceries = find.ancestor(of: find.text('Groceries'), matching: find.byType(MonogramLabel));
    expect((tester.widget<MonogramLabel>(groceries.last).monogram as CategoryIconGlyph).category?.name, 'Groceries');
    // Range, The group, highlights (Groceries is 53% of spending), by category,
    // by participant. No "You" section because activeUserId is null.
    expect(find.byType(GroupedSection), findsNWidgets(5));
    expect(find.byType(Card), findsNothing);
    expect(tester.getTopLeft(find.textContaining('Settling up is not spending')).dy,
        greaterThan(tester.getBottomLeft(find.text('\$170.00')).dy));
    // Drift's watch() stream (issue #47) schedules an internal
    // debounce/reconnect Timer when a subscriber cancels, which
    // happens when this widget is disposed. flutter_test's automatic
    // end-of-test teardown doesn't give that Timer a chance to fire
    // before its "no pending timers" invariant check, so we force
    // disposal ourselves here and pump once more to drain it.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  // #132: offline, names used to be id-based ("Category 9").
  testWidgets('offline before the list was ever read, names come from Spliit\'s seeded list', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = await dbWithExpenses();
    addTearDown(db.close);
    final client = SpliitClient(
      baseUrl: 'https://example.test',
      httpClient: MockClient((req) async => throw http.ClientException('offline')),
    );
    final outbox = Outbox(db, client, groupId: 'g1');

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: StatsScreen(client: client, db: db, outbox: outbox, group: group),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Category 9'), findsNothing);
    // See the first test above for why. (issue #47)
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('a category missing from the server\'s list gets an id-based label', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = await dbWithExpenses();
    addTearDown(db.close);
    await db
        .replaceCategories('https://example.test', const [Category(id: 0, name: 'General', grouping: 'Uncategorized')]);
    final client = SpliitClient(
      baseUrl: 'https://example.test',
      httpClient: MockClient((req) async => throw http.ClientException('offline')),
    );
    final outbox = Outbox(db, client, groupId: 'g1');

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: StatsScreen(client: client, db: db, outbox: outbox, group: group),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Category 9'), findsOneWidget);
    // See the first test above for why. (issue #47)
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('shows an empty state with no expenses', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final client = SpliitClient(
      baseUrl: 'https://example.test',
      httpClient: MockClient((req) async => throw http.ClientException('offline')),
    );
    final outbox = Outbox(db, client, groupId: 'g1');

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: StatsScreen(client: client, db: db, outbox: outbox, group: group),
    ));
    await tester.pumpAndSettle();

    expect(find.text('No expenses yet.'), findsOneWidget);
    // See the first test above for why. (issue #47)
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  Future<void> pumpStats(WidgetTester tester, AppDatabase db,
      {Locale locale = const Locale('en'), TransitionBuilder? builder, String? activeUserId}) async {
    final client = SpliitClient(
      baseUrl: 'https://example.test',
      httpClient: MockClient((req) async => throw http.ClientException('offline')),
    );
    await tester.pumpWidget(MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: builder,
      home: StatsScreen(
        client: client,
        db: db,
        outbox: Outbox(db, client, groupId: 'g1'),
        group: group,
        activeUserId: activeUserId,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Expense expense(String id, int cents, {bool settlement = false}) => Expense(
        id: id,
        groupId: 'g1',
        title: 'Expense $id',
        amountCents: cents,
        paidBy: 'alex',
        paidFor: const [ExpenseShare(participantId: 'bea', shares: 1)],
        isSettlement: settlement,
        date: DateTime.utc(2026, 9, 1),
      );

  Finder headline(String amount) =>
      find.byWidgetPredicate((w) => w is Money && w.value == amount && w.size == MoneySize.hero);

  testWidgets('the group total leaves settlements out (#103)', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.replaceServerExpenses('g1', [expense('e1', 4000), expense('r1', 1500, settlement: true)]);
    await pumpStats(tester, db);

    expect(headline('\$40.00'), findsOneWidget);
    expect(find.text('\$55.00'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('a negative total reads as earnings, unsigned (#103)', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.replaceServerExpenses('g1', [expense('e1', 1000), expense('e2', -2500)]);
    await pumpStats(tester, db);

    expect(find.text('Total group earnings'), findsOneWidget);
    expect(find.text('Total group spending'), findsNothing);
    expect(headline('\$15.00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('only settlements: still the empty state', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.replaceServerExpenses('g1', [expense('r1', 1500, settlement: true)]);
    await pumpStats(tester, db);

    expect(find.text('No expenses yet.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  // The old Summary card overflowed on a phone (#103's first screenshot).
  for (final (label, locale) in [('English', const Locale('en')), ('French', const Locale('fr'))]) {
    testWidgets('$label at double text size on a narrow phone: the group section fits (#103)', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.replaceServerExpenses('g1', [expense('e1', 1307155)]);
      await pumpStats(tester, db, locale: locale, builder: spliit2goAppBuilder);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    });
  }

  // The analytics: a date range that drives every section, and a
  // category's drill-down.
  Expense dated(String id, int cents, DateTime date, {int category = 9}) => Expense(
        id: id,
        groupId: 'g1',
        title: 'Expense $id',
        amountCents: cents,
        paidBy: 'alex',
        category: category,
        paidFor: const [
          ExpenseShare(participantId: 'alex', shares: 1),
          ExpenseShare(participantId: 'bea', shares: 1),
        ],
        date: date,
      );

  Future<AppDatabase> rangedDb() async {
    final now = DateTime.now();
    final db = AppDatabase(NativeDatabase.memory());
    await db.replaceServerExpenses('g1', [
      dated('today', 4000, DateTime(now.year, now.month, now.day)),
      dated('old', 6000, DateTime(now.year, now.month, now.day - 30), category: 4),
      dated('oldGroceries', 1000, DateTime(now.year, now.month, now.day - 40)),
    ]);
    return db;
  }

  void tallView(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('the range pill drives every section', (tester) async {
    tallView(tester);
    final db = await rangedDb();
    addTearDown(db.close);
    await pumpStats(tester, db);

    expect(find.byType(SegmentedPill<StatsRangePreset>), findsOneWidget);
    for (final label in ['All time', 'Today', '7 days', 'Custom']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(headline('\$110.00'), findsOneWidget);
    expect(find.text('Per active day'), findsOneWidget);
    expect(find.text('Per person'), findsOneWidget);
    expect(find.text('Expenses'), findsOneWidget);
    expect(find.text('Highlights'), findsOneWidget);
    expect(find.text('Movies'), findsOneWidget);

    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    expect(headline('\$40.00'), findsOneWidget);
    // Movies was 30 days ago: out of the range, and out of the list.
    expect(find.text('Movies'), findsNothing);
    expect(find.text('Top category: Groceries'), findsNWidgets(2));

    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(headline('\$40.00'), findsOneWidget);

    await tester.tap(find.text('All time'));
    await tester.pumpAndSettle();
    expect(headline('\$110.00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('shows You section when activeUserId is set and compares against the previous period', (tester) async {
    tallView(tester);
    final now = DateTime.now();
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.replaceServerExpenses('g1', [
      // Current 7 days: $60 on Groceries, paid by Alex.
      dated('now1', 6000, DateTime(now.year, now.month, now.day)),
      // Previous 7 days (10 days ago): $40 on Groceries, paid by Bea.
      Expense(
        id: 'prev1',
        groupId: 'g1',
        title: 'Previous groceries',
        amountCents: 4000,
        paidBy: 'bea',
        category: 9,
        paidFor: const [
          ExpenseShare(participantId: 'alex', shares: 1),
          ExpenseShare(participantId: 'bea', shares: 1),
        ],
        date: DateTime(now.year, now.month, now.day - 10),
      ),
    ]);
    await pumpStats(tester, db, activeUserId: 'alex');

    expect(find.text('You'), findsOneWidget);
    expect(find.text('You paid'), findsOneWidget);
    expect(find.text('Your share'), findsOneWidget);

    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    // $60 vs $40 = +50% on the previous 7 days.
    expect(find.text('+50% vs the previous 7 days'), findsOneWidget);
    expect(find.text('100% · +50%'), findsOneWidget);
    expect(find.text("You've paid \$30.00 more than your share"), findsOneWidget);

    // Tapping the over-share highlight opens what Alex paid in this range.
    await tester.tap(find.text("You've paid \$30.00 more than your share"));
    await tester.pumpAndSettle();
    expect(find.byType(StatsExpensesScreen), findsOneWidget);
    expect(find.text('Paid by Alex'), findsOneWidget);
    expect(find.text('Expense now1'), findsOneWidget);
    expect(find.text('Previous groceries'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('tapping a participant row opens the expenses they paid in the range', (tester) async {
    tallView(tester);
    final db = await rangedDb();
    addTearDown(db.close);
    await pumpStats(tester, db);

    await tester.tap(find.text('Alex'));
    await tester.pumpAndSettle();
    expect(find.byType(StatsExpensesScreen), findsOneWidget);
    expect(find.text('Paid by Alex'), findsOneWidget);
    expect(find.text('Expense today'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('a range with no spending says so, and keeps the range control', (tester) async {
    tallView(tester);
    final now = DateTime.now();
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.replaceServerExpenses('g1', [dated('old', 6000, DateTime(now.year, now.month, now.day - 30))]);
    await pumpStats(tester, db);

    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.text('No spending in this range'), findsOneWidget);
    expect(find.text('No expenses yet.'), findsNothing);
    // Only the range card stays; all analytics sections are hidden.
    expect(find.byType(GroupedSection), findsOneWidget);
    expect(find.text('All time'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('Custom opens the date range picker', (tester) async {
    tallView(tester);
    final db = await rangedDb();
    addTearDown(db.close);
    await pumpStats(tester, db);

    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    expect(find.byType(DateRangePickerDialog), findsOneWidget);
    // Closing it without a range leaves the one there was.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(DateRangePickerDialog), findsNothing);
    expect(tester.widget<SegmentedPill<StatsRangePreset>>(find.byType(SegmentedPill<StatsRangePreset>)).selected,
        StatsRangePreset.allTime);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('a category row drills down to its expenses in the range', (tester) async {
    tallView(tester);
    final db = await rangedDb();
    addTearDown(db.close);
    await pumpStats(tester, db);

    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();

    expect(find.byType(StatsExpensesScreen), findsOneWidget);
    expect(find.text('Expense today'), findsOneWidget);
    // Groceries too, but before the range.
    expect(find.text('Expense oldGroceries'), findsNothing);
    expect(find.text('Expense old'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('All time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();
    expect(find.text('Expense today'), findsOneWidget);
    expect(find.text('Expense oldGroceries'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('a donut slice drills down too', (tester) async {
    tallView(tester);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    // One category, so the whole donut is its slice.
    await db.replaceServerExpenses('g1', [dated('e1', 4000, DateTime(2026, 9, 1), category: 4)]);
    await pumpStats(tester, db);

    final donut = find.byType(CategoryDonutChart);
    expect(donut, findsOneWidget);
    // On the ring, left of the hole.
    final box = tester.getRect(donut);
    await tester.tapAt(Offset(box.center.dx - box.height * 0.39, box.center.dy));
    await tester.pumpAndSettle();
    expect(find.byType(StatsExpensesScreen), findsOneWidget);
    expect(find.text('Expense e1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  for (final (label, locale) in [('English', const Locale('en')), ('French', const Locale('fr'))]) {
    testWidgets('$label at double text size with You, highlights, and participant rows: no overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 2400);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = await dbWithExpenses();
      addTearDown(db.close);
      await pumpStats(tester, db, locale: locale, builder: spliit2goAppBuilder, activeUserId: 'alex');

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    });
  }
}
