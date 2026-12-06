import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../api/spliit_client.dart';
import '../db/app_database.dart';
import '../l10n/context_l10n.dart';
import '../models/category.dart';
import '../models/expense.dart';
import '../models/group.dart';
import '../services/group_analytics.dart';
import '../sync/outbox.dart';
import '../widgets/bottom_inset.dart';
import '../widgets/empty_state.dart';
import '../widgets/expense_list.dart';
import 'expense_details_sheet.dart';

/// The expenses behind one Stats figure, in the tab's date range: a
/// category (the donut, a category row, a category highlight) or what one
/// person paid (an over-their-share highlight). [select] picks them out of
/// the range's [GroupAnalytics], so reimbursements are left out as from
/// the figure that was tapped.
///
/// Live, like Stats itself: it watches the group's cached expenses, so an
/// expense edited or deleted from its details here leaves or changes in
/// the list straight away, and works offline.
class StatsExpensesScreen extends StatefulWidget {
  const StatsExpensesScreen({
    super.key,
    required this.client,
    required this.db,
    required this.outbox,
    required this.group,
    required this.title,
    required this.select,
    required this.range,
    this.categories = const {},
    this.activeUserId,
  });

  final SpliitClient client;
  final AppDatabase db;
  final Outbox outbox;
  final Group group;
  final String title;

  /// Which of the range's expenses to list, worked out again on every
  /// change to the cache.
  final List<Expense> Function(GroupAnalytics analytics) select;
  final StatsDateRange range;

  /// The categories Stats knows, by id, for names and icons.
  final Map<int, Category> categories;
  final String? activeUserId;

  @override
  State<StatsExpensesScreen> createState() => _StatsExpensesScreenState();
}

class _StatsExpensesScreenState extends State<StatsExpensesScreen> {
  late final Stream<List<ExpenseRow>> _expensesStream = widget.db.watchExpensesForGroup(widget.group.id);

  Category _categoryFor(int id) => widget.categories[id] ?? Category(id: id, name: 'Category $id', grouping: 'Other');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: AboveBottomBar(
        child: StreamBuilder<List<ExpenseRow>>(
          stream: _expensesStream,
          builder: (context, snapshot) {
            final rows = snapshot.data;
            if (rows == null) return const Center(child: CircularProgressIndicator());
            final expenses = widget.select(GroupAnalytics(
              participants: widget.group.participants,
              expenses: rows.map(widget.db.rowToExpense).toList(),
              range: widget.range,
              today: DateTime.now(),
            ));
            if (expenses.isEmpty) {
              return EmptyState(icon: LucideIcons.chartPie, title: context.l10n.statsExpensesEmpty);
            }
            return ExpenseDateList(
              expenses: expenses,
              currency: widget.group.currency,
              decimalDigits: widget.group.decimalDigits,
              categoryFor: _categoryFor,
              participants: widget.group.participants,
              activeUserId: widget.activeUserId,
              onTap: _openExpenseDetails,
            );
          },
        ),
      ),
    );
  }

  // Something changed there (an edit saved, a failed expense requeued):
  // send what's pending, as the group screen does. The list itself
  // follows the cache on its own.
  Future<void> _openExpenseDetails(Expense e) async {
    final changed = await showExpenseDetails(
      context,
      expenseId: e.id,
      group: widget.group,
      db: widget.db,
      client: widget.client,
      outbox: widget.outbox,
      categories: widget.categories.values.toList(),
      activeUserId: widget.activeUserId,
    );
    if (changed) unawaited(widget.outbox.flush().then<void>((_) {}, onError: (Object _) {}));
  }
}
