import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../api/spliit_client.dart';
import '../db/app_database.dart';
import '../l10n/category_names.dart';
import '../l10n/context_l10n.dart';
import '../models/category.dart';
import '../models/expense.dart';
import '../models/group.dart';
import '../services/category_store.dart';
import '../services/group_analytics.dart';
import '../services/stats_calculator.dart';
import '../services/stats_insights.dart';
import '../sync/outbox.dart';
import '../theme.dart';
import '../utils/date_format.dart';
import '../utils/money.dart';
import '../widgets/app_menu.dart';
import '../widgets/bottom_inset.dart';
import '../widgets/category_icon.dart';
import '../widgets/empty_state.dart';
import '../widgets/group_monogram.dart';
import '../widgets/grouped_section.dart';
import '../widgets/label_and_value.dart';
import '../widgets/money.dart';
import '../widgets/participant_colors.dart';
import '../widgets/segmented_pill.dart';
import '../widgets/stats_charts.dart';
import '../widgets/text_scaled.dart';
import 'expense_details_sheet.dart';
import 'stats_expenses_screen.dart';

/// The web app's Stats tab and more (issue #27, split from #6 alongside
/// Activity -- see issue #26), computed entirely from a live
/// [AppDatabase.watchExpensesForGroup] stream (issue #47) the same way
/// Balances is. Works offline, reflects any pending unsynced expenses
/// immediately, and -- since it's a stream rather than a one-shot load --
/// picks up any later change (an expense added/edited/synced elsewhere)
/// without needing its own reload wiring.
///
/// A date range (all time, today, the last 7 days, or a custom range
/// from Material's date range picker) drives every section under it, and
/// each figure answers a question a group asks about its spending
/// (docs/decisions/stats-insights.md):
/// - "The group" (issue #103): the total, how it compares with the period
///   before, per active day, per person, and the days' spending as bars.
/// - Highlights: the few things worth bringing up -- who's carrying the
///   group, what changed, what dominates or stands out, what's unfiled
///   ([computeHighlights]) -- each opening the expenses behind it.
/// - You (with an active user): what you paid and your share of the
///   group's spending, and how far apart they are.
/// - By category: a donut and totals, each with its change on the period
///   before; a slice or row lists that category's expenses
///   ([StatsExpensesScreen]).
/// - By participant: paid, share, how far over or under it, and the
///   category most of each person's share went to.
///
/// Every figure comes from [GroupAnalytics], plain Dart with no widgets:
/// reimbursements left out, each share by its split mode. Not ported from
/// the web app: month-by-month trends and recurring-spending projections.
///
/// Category *names* are best-effort: a live fetch on open, the last list
/// read, or Spliit's seeded list offline (#132), falling back to
/// "Category <id>". The totals themselves never depend on that fetch
/// succeeding.
class StatsScreen extends StatefulWidget {
  final SpliitClient client;
  final AppDatabase db;
  final Outbox outbox;
  final Group group;

  /// See BalancesScreen's own doc comment on its identical field --
  /// same reasoning (issue #38): true embeds just the content, with no
  /// Scaffold/AppBar of its own, for use as one of GroupScreen's tab
  /// bodies.
  final bool embedded;

  /// Who "you" are, for the people's colors (#306).
  final String? activeUserId;

  const StatsScreen({
    super.key,
    required this.client,
    required this.db,
    required this.outbox,
    required this.group,
    this.embedded = false,
    this.activeUserId,
  });

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  late final Stream<List<ExpenseRow>> _expensesStream;
  Map<int, Category> _categoryNames = {for (final c in spliitSeedCategories) c.id: c};
  StreamSubscription<List<Category>>? _categoriesSub;

  /// Not kept past this screen: Stats opens on all time.
  StatsDateRange _range = const StatsDateRange.allTime();

  @override
  void initState() {
    super.initState();
    _expensesStream = widget.db.watchExpensesForGroup(widget.group.id);
    // Best-effort only -- see class doc comment. Never blocks the
    // totals, which don't need category names to be correct. Offline,
    // the names are the ones last read, or Spliit's seeded ones (#132).
    final categories = CategoryStore.of(widget.db);
    _categoriesSub = categories.watch(widget.client).listen((cats) {
      if (mounted) setState(() => _categoryNames = {for (final c in cats) c.id: c});
    });
    categories.refresh(widget.client);
  }

  @override
  void dispose() {
    _categoriesSub?.cancel();
    super.dispose();
  }

  // Delegates to the app-wide formatMoney helper (issue #50), in the
  // group's currency.
  String _money(int cents) =>
      formatMoney(cents, widget.group.currency, decimalDigits: widget.group.decimalDigits, locale: context.appLocale);

  // Translated at presentation time (issue #51); an id whose Category
  // hasn't been fetched falls back to the localized "General" (id 0) or
  // "Category {id}".
  String _categoryLabel(int categoryId) => localizedCategoryLabel(context, categoryId, _categoryNames[categoryId]);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ExpenseRow>>(
      stream: _expensesStream,
      builder: (context, snapshot) {
        final rows = snapshot.data;
        final Widget body;
        if (rows == null) {
          body = const Center(child: CircularProgressIndicator());
        } else {
          final expenses = rows.map(widget.db.rowToExpense).toList();
          // Settlements alone aren't spending: still the empty state, with
          // no range to pick from.
          if (expenses.every((e) => e.isSettlement)) {
            body = EmptyState(icon: LucideIcons.chartColumn, title: context.l10n.commonNoExpensesYet);
          } else {
            body = _body(
              context,
              GroupAnalytics(
                participants: widget.group.participants,
                expenses: expenses,
                range: _range,
                today: DateTime.now(),
              ),
            );
          }
        }
        if (widget.embedded) return body;
        return Scaffold(appBar: AppBar(title: Text(context.l10n.statsTitle)), body: AboveBottomBar(child: body));
      },
    );
  }

  Widget _body(BuildContext context, GroupAnalytics analytics) {
    return GroupedScrollClip(
      child: ListView(
        padding: withBottomInset(context, const EdgeInsets.only(top: 16)),
        children: [
          _rangeChips(context, analytics),
          if (analytics.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 32),
              child: EmptyState(
                icon: LucideIcons.calendarSearch,
                title: context.l10n.statsRangeEmptyTitle,
                description: context.l10n.statsRangeEmptyBody,
              ),
            )
          else ...[
            _groupSection(context, analytics),
            if (computeHighlights(analytics) case final highlights when highlights.isNotEmpty)
              _highlightsSection(context, analytics, highlights),
            if (_youSection(context, analytics) case final you?) you,
            _categorySection(context, analytics),
            _participantSection(context, analytics),
          ],
        ],
      ),
    );
  }

  // --- The date range ---

  /// The app's own segmented pill (split_card.dart / ui-theme.md), falling
  /// back to a [MenuRow] when a locale or large text makes a label wider
  /// than its segment. When a custom range is active, a second row under it
  /// shows the chosen dates and re-opens the picker on tap.
  Widget _rangeChips(BuildContext context, GroupAnalytics analytics) {
    final l10n = context.l10n;
    String labelOf(StatsRangePreset preset) => switch (preset) {
          StatsRangePreset.allTime => l10n.statsRangeAllTime,
          StatsRangePreset.today => l10n.statsRangeToday,
          StatsRangePreset.last7Days => l10n.statsRangeLast7Days,
          StatsRangePreset.custom => l10n.statsRangeCustom,
        };
    void choose(StatsRangePreset preset) {
      switch (preset) {
        case StatsRangePreset.allTime:
          if (_range != const StatsDateRange.allTime()) setState(() => _range = const StatsDateRange.allTime());
        case StatsRangePreset.today:
          if (_range != const StatsDateRange.today()) setState(() => _range = const StatsDateRange.today());
        case StatsRangePreset.last7Days:
          if (_range != const StatsDateRange.last7Days()) setState(() => _range = const StatsDateRange.last7Days());
        case StatsRangePreset.custom:
          _pickRange(analytics.today);
      }
    }

    final pill = SegmentedPill<StatsRangePreset>(
      segments: {for (final preset in StatsRangePreset.values) preset: labelOf(preset)},
      selected: _range.preset,
      tapPadding: const EdgeInsets.symmetric(vertical: 6),
      onChanged: choose,
    );
    const pillInset = EdgeInsets.symmetric(horizontal: 10);
    final customLabel = _customValueLabel(context, analytics.today);
    final muted = SpliitColors.of(context).secondaryContent;

    return GroupedSection(
      children: [
        LayoutBuilder(
          builder: (context, constraints) => pill.fits(context, constraints.maxWidth - pillInset.horizontal)
              ? Padding(padding: pillInset, child: pill)
              : MenuRow(
                  title: Text(l10n.statsRangeLabel),
                  value: Text(
                    _range.preset == StatsRangePreset.custom && customLabel != null
                        ? customLabel
                        : labelOf(_range.preset),
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: muted),
                  ),
                  items: [
                    for (final preset in StatsRangePreset.values)
                      AppMenuItem(
                        label: labelOf(preset),
                        checked: preset == _range.preset,
                        onSelected: () => choose(preset),
                      ),
                  ],
                ),
        ),
        if (customLabel != null)
          GroupedRow(
            title: MonogramLabel(
              monogram: _badge(context, LucideIcons.calendarSearch),
              name: Text(customLabel),
            ),
            onTap: () => _pickRange(analytics.today),
          ),
      ],
    );
  }

  /// A custom range's formatted bounds ("Dec 1 – Dec 5"), with the year only
  /// when it isn't this one; null when a preset is active.
  String? _customValueLabel(BuildContext context, DateTime today) {
    final start = _range.start, end = _range.end;
    if (_range.preset != StatsRangePreset.custom || start == null || end == null) return null;
    final locale = context.regionalDateLocale;
    final withYear = start.year != today.year || end.year != today.year;
    return context.l10n.statsRangeCustomValue(
      formatDate(start, locale: locale, withYear: withYear),
      formatDate(end, locale: locale, withYear: withYear),
    );
  }

  Future<void> _pickRange(DateTime today) async {
    final current = _range.boundsOn(today);
    final picked = await showDateRangePicker(
      context: context,
      // Far enough either way for any group's expenses, upcoming ones
      // included.
      firstDate: DateTime(today.year - 20),
      lastDate: DateTime(today.year + 5, 12, 31),
      currentDate: today,
      initialDateRange: _range.preset == StatsRangePreset.custom && current != null
          ? DateTimeRange(start: current.first, end: current.last)
          : null,
    );
    if (picked == null || !mounted) return;
    setState(() => _range = StatsDateRange.custom(picked.start, picked.end));
  }

  // --- The sections ---

  // One figure, like spliit-ios's StatsView "The group" section (issue
  // #103): the group's total, unsigned, under a label that says which way
  // it goes. Negative only if refunds outweigh spending, which spliit-ios
  // calls earnings. Under it, how that compares with the period before,
  // three figures that put it in proportion, and the days' spending.
  Widget _groupSection(BuildContext context, GroupAnalytics analytics) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final total = analytics.totalCents;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: SpliitColors.of(context).secondaryContent);
    final change = _totalChangeLabel(context, analytics);
    return GroupedSection(
      caption: l10n.statsSectionGroup,
      footer: l10n.statsGroupFooter,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(total < 0 ? l10n.statsGroupTotalEarnings : l10n.statsGroupTotalSpending, style: muted),
              const SizedBox(height: 4),
              Money(_money(total.abs()), size: MoneySize.hero),
              if (change != null) ...[
                const SizedBox(height: 2),
                Text(change,
                    style: theme.textTheme.bodySmall?.copyWith(color: SpliitColors.of(context).secondaryContent)),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 24,
                runSpacing: 12,
                children: [
                  _figure(context, l10n.statsPerActiveDay, Money(_money(analytics.burnRateCents))),
                  _figure(context, l10n.statsPerPerson, Money(_money(analytics.perPersonCents))),
                  _figure(
                    context,
                    l10n.statsExpenseCount,
                    Text(formatCount(analytics.expenses.length, locale: context.appLocale),
                        style: Money.styleOf(context)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DailySpendingChart(days: analytics.dailySpending, money: _money, height: 64),
            ],
          ),
        ),
      ],
    );
  }

  Widget _figure(BuildContext context, String label, Widget value) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: SpliitColors.of(context).secondaryContent)),
        value,
      ],
    );
  }

  /// "+32% vs the previous 7 days", or null with nothing to compare with
  /// or when the change rounds to 0%.
  String? _totalChangeLabel(BuildContext context, GroupAnalytics analytics) {
    final fraction = analytics.totalChangeFraction;
    final bounds = analytics.range.boundsOn(analytics.today);
    if (fraction == null || bounds == null) return null;
    final change = _change(context, fraction);
    if (change == null) return null;
    final days = daysBetween(bounds.first, bounds.last) + 1;
    return days == 1 ? context.l10n.statsComparedYesterday(change) : context.l10n.statsComparedPrevious(days, change);
  }

  String? _change(BuildContext context, double fraction) {
    if ((fraction * 100).round() == 0) return null;
    final percent = formatPercent(fraction.abs(), locale: context.appLocale);
    return fraction < 0 ? context.l10n.statsChangeDown(percent) : context.l10n.statsChangeUp(percent);
  }

  String _percent(double fraction) => formatPercent(fraction, locale: context.appLocale);

  // --- Highlights ---

  Widget _highlightsSection(BuildContext context, GroupAnalytics analytics, List<StatsHighlight> highlights) {
    return GroupedSection(
      caption: context.l10n.statsSectionHighlights,
      footer: context.l10n.statsHighlightsFooter,
      dividerIndent: 56,
      children: [for (final h in highlights) _highlightRow(context, analytics, h)],
    );
  }

  Widget _highlightRow(BuildContext context, GroupAnalytics analytics, StatsHighlight h) {
    final l10n = context.l10n;
    final (IconData icon, String text, VoidCallback onTap, bool opensScreen) = switch (h) {
      OverShareHighlight(:final participantId, :final cents) => (
          LucideIcons.handCoins,
          participantId == widget.activeUserId
              ? l10n.statsHighlightOverShareYou(_money(cents))
              : l10n.statsHighlightOverShare(_name(participantId), _money(cents)),
          () => _openExpenses(l10n.statsPaidByTitle(_name(participantId)), (a) => a.expensesPaidBy(participantId)),
          true,
        ),
      CategoryChangeHighlight(:final categoryId, :final deltaCents, :final fraction) => (
          deltaCents < 0 ? LucideIcons.trendingDown : LucideIcons.trendingUp,
          switch (fraction) {
            null => l10n.statsHighlightCategoryNew(_categoryLabel(categoryId), _money(deltaCents)),
            final double f when f < 0 =>
              l10n.statsHighlightCategoryDown(_categoryLabel(categoryId), _money(-deltaCents), _percent(-f)),
            final double f =>
              l10n.statsHighlightCategoryUp(_categoryLabel(categoryId), _money(deltaCents), _percent(f)),
          },
          () => _openCategory(categoryId),
          true,
        ),
      BigExpenseHighlight(:final expense, :final fraction) => (
          LucideIcons.receipt,
          l10n.statsHighlightBigExpense(expense.title, _percent(fraction)),
          () => _openExpense(expense),
          false,
        ),
      OutlierHighlight(:final expense, :final times) => (
          LucideIcons.triangleAlert,
          l10n.statsHighlightOutlier(
              expense.title, _money(expense.amountCents), times, _categoryLabel(expense.category)),
          () => _openExpense(expense),
          false,
        ),
      UncategorizedHighlight(:final cents, :final fraction) => (
          LucideIcons.tag,
          l10n.statsHighlightUncategorized(_money(cents), _percent(fraction)),
          () => _openCategory(generalCategoryId),
          true,
        ),
    };
    return GroupedRow(
      title: MonogramLabel(monogram: _badge(context, icon), name: Text(text)),
      navigates: opensScreen,
      onTap: onTap,
    );
  }

  /// A 24pt circular icon badge matching [Monogram] and [CategoryIconGlyph]'s
  /// size and first-line alignment (ui-theme.md, items 20–21), tinted in the
  /// app's soft accent like [EmptyState].
  Widget _badge(BuildContext context, IconData icon) {
    final size = context.textScaled(24);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: SpliitColors.of(context).brandAccentSoft, shape: BoxShape.circle),
        child: Icon(icon, size: size * 0.58, color: Theme.of(context).colorScheme.primary),
      ),
    );
  }

  String _name(String participantId) {
    for (final p in widget.group.participants) {
      if (p.id == participantId) return p.name;
    }
    return participantId;
  }

  // --- You ---

  // spliit-ios's "You" section (stats-screen.md left it for a follow-up):
  // what you paid and your share, each as a part of the group's, and how
  // far apart they are.
  Widget? _youSection(BuildContext context, GroupAnalytics analytics) {
    final you = analytics.fairShares.where((p) => p.participantId == widget.activeUserId).firstOrNull;
    if (you == null) return null;
    final l10n = context.l10n;
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: SpliitColors.of(context).secondaryContent);
    final total = analytics.totalCents;
    String ofGroup(int cents) => l10n.statsYouOfGroup(_percent(total > 0 ? cents / total : 0));
    final difference = you.differenceCents;
    final top = you.topCategoryId;
    return GroupedSection(
      caption: l10n.statsSectionYou,
      footer: l10n.statsYouAverage(_money(analytics.perPersonCents)),
      children: [
        GroupedRow(
          title: Text(l10n.statsYouPaid),
          value: Money(_money(you.paidCents)),
          subtitle: Text(ofGroup(you.paidCents), style: small),
        ),
        GroupedRow(
          title: Text(l10n.statsYouShare),
          value: Money(_money(you.consumedCents)),
          subtitle: Text(
            [ofGroup(you.consumedCents), if (top != null) l10n.statsTopCategory(_categoryLabel(top))].join('\n'),
            style: small,
          ),
        ),
        GroupedRow(
          title: Text(difference > 0
              ? l10n.statsYouOverShare
              : difference < 0
                  ? l10n.statsYouUnderShare
                  : l10n.statsYouEven),
          value: Money(_money(difference.abs()), sign: MoneySign.ofBalance(difference)),
        ),
      ],
    );
  }

  // --- By category ---

  Widget _categorySection(BuildContext context, GroupAnalytics analytics) {
    final categories = analytics.categoryTotals;
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Each slice in its category icon's color, by grouping (#205), so the
    // donut and the rows under it read as one. When two categories share a
    // grouping (e.g. Dining Out and Groceries), shift later slices in that
    // grouping slightly in lightness so adjacent slices stay distinct while
    // keeping the same hue family.
    final groupingSeen = <String, int>{};
    Color colorOf(int id) {
      final grouping = _categoryNames[id]?.grouping;
      if (grouping == null) return colors.outline;
      final base = monogramPalette[groupingColorIndex(grouping)];
      final rank = groupingSeen[grouping] ?? 0;
      groupingSeen[grouping] = rank + 1;
      if (rank == 0) return base;
      final hsl = HSLColor.fromColor(base);
      final delta = (dark ? -0.10 : 0.14) * ((rank % 3) == 1 ? 1 : -0.7);
      return hsl.withLightness((hsl.lightness + delta).clamp(0.25, 0.78)).toColor();
    }

    final slices = [
      for (final c in categories)
        if (c.totalCents > 0)
          DonutSlice(categoryId: c.categoryId, fraction: analytics.categoryFraction(c), color: colorOf(c.categoryId)),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      // Category names are short and known, so the amounts go under
      // only when a row's own name and amount don't fit, not by Paid
      // for's half-the-row rule, nor the longest name against the
      // largest amount (Kenneth, #306): one large total put them all
      // under. Still all or none. The row's chevron takes its share.
      final label = Theme.of(context).textTheme.bodyLarge;
      final room = constraints.maxWidth - 4 * GroupedSection.inset - context.textScaled(24) - 16 - 16 - 24 - 16;
      final under = categories.any((c) =>
          measuredTextWidth(context, _categoryLabel(c.categoryId), label) +
              measuredTextWidth(context, _money(c.totalCents), Money.styleOf(context)) >
          room);
      return GroupedSection(
        caption: context.l10n.statsSectionByCategory,
        footer: context.l10n.statsCategoryFooter,
        dividerIndent: 56,
        children: [
          if (slices.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: CategoryDonutChart(slices: slices, onTap: _openCategory),
            ),
          for (final c in categories) _categoryTile(context, analytics, c, under),
        ],
      );
    });
  }

  Widget _categoryTile(BuildContext context, GroupAnalytics analytics, CategorySpending c, bool under) {
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: SpliitColors.of(context).secondaryContent);
    final fraction = analytics.categoryFraction(c);
    final before = analytics.previousCategoryCents(c.categoryId);
    final changeFraction = analytics.categoryChangeFraction(c);
    final change = before == null
        ? null
        : changeFraction != null
            ? _change(context, changeFraction)
            : before == 0
                ? context.l10n.statsChangeNew
                : null;
    final details = [if (fraction > 0) _percent(fraction), if (change != null) change];
    return GroupedRow(
      // The expense rows' icon, at a monogram's size.
      title: MonogramLabel(
        monogram: CategoryIconGlyph(category: _categoryNames[c.categoryId], size: 24),
        name: Text(_categoryLabel(c.categoryId)),
      ),
      value: Money(_money(c.totalCents)),
      valueUnder: under,
      // Its part of the donut, and how it moved on the period before.
      subtitle: details.isEmpty
          ? null
          : Padding(
              padding: EdgeInsetsDirectional.only(start: context.textScaled(24) + 16),
              child: Text(details.join(' · '), style: small),
            ),
      navigates: true,
      onTap: () => _openCategory(c.categoryId),
    );
  }

  // --- By participant ---

  // A monogram before each name, as Paid for's (#306); every amount
  // under its name or none, as there. Under each name: what they paid
  // against their share (with a compact proportional bar and the net),
  // and the category most of it went to. Tapping opens what they paid.
  Widget _participantSection(BuildContext context, GroupAnalytics analytics) {
    final shares = analytics.fairShares;
    final maxCents = shares.fold<int>(0, (m, p) => math.max(m, math.max(p.paidCents, p.consumedCents)));
    return LayoutBuilder(builder: (context, constraints) {
      final colors = participantColors(widget.group.participants, widget.activeUserId);
      final under = _valuesGoUnder(context, constraints, [for (final p in shares) p.paidCents], hasChevron: true);
      return GroupedSection(
        caption: context.l10n.statsSectionByParticipant,
        dividerIndent: 56,
        children: [for (final p in shares) _participantTile(context, p, colors, maxCents, under)],
      );
    });
  }

  // Rows are a label and an amount that share a line when they fit and
  // stack when they don't, not ListTile.trailing: a trailing amount has
  // no width limit, and in French at large text it took the whole tile
  // (#103).
  bool _valuesGoUnder(BuildContext context, BoxConstraints constraints, List<int> cents, {bool hasChevron = false}) =>
      valuesGoUnder(
          row: constraints.maxWidth - 4 * GroupedSection.inset - (hasChevron ? 24 + 16 : 0),
          label: context.textScaled(24) + 16,
          widest: 16 +
              [for (final c in cents) measuredTextWidth(context, _money(c), Money.styleOf(context))]
                  .fold(0.0, math.max));

  Widget _participantTile(
      BuildContext context, ParticipantFairShare p, Map<String, Color> colors, int maxCents, bool under) {
    final theme = Theme.of(context);
    final money = SpliitColors.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: money.secondaryContent);
    final top = p.topCategoryId;
    final difference = p.differenceCents;
    final (net, netColor) = difference > 0
        ? (context.l10n.statsNetOver(_money(difference)), money.moneyPositive)
        : difference < 0
            ? (context.l10n.statsNetUnder(_money(-difference)), money.moneyNegative)
            : (context.l10n.statsNetEven, money.secondaryContent);
    return GroupedRow(
      title: MonogramLabel(
        monogram: Monogram(name: p.name, color: colors[p.participantId] ?? monogramPalette.first, radius: 12),
        name: Text(p.name),
      ),
      value: Money(_money(p.paidCents)),
      valueUnder: under,
      // Under the name, past the monogram.
      subtitle: Padding(
        padding: EdgeInsetsDirectional.only(start: context.textScaled(24) + 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _pair(
              Text(context.l10n.statsParticipantPaidCount(p.paidCount), style: small),
              Text(context.l10n.statsParticipantShare(_money(p.consumedCents)), style: small),
            ),
            if (maxCents > 0) ...[
              const SizedBox(height: 6),
              _fairShareBars(context, p.paidCents, p.consumedCents, maxCents),
              const SizedBox(height: 4),
            ],
            Text(net, style: small?.copyWith(color: netColor, fontWeight: FontWeight.w600)),
            if (top != null) Text(context.l10n.statsTopCategory(_categoryLabel(top)), style: small),
          ],
        ),
      ),
      navigates: true,
      onTap: () => _openExpenses(context.l10n.statsPaidByTitle(p.name), (a) => a.expensesPaidBy(p.participantId)),
    );
  }

  /// Two thin proportional bars: paid (top, accent) against share consumed
  /// (bottom, muted), scaled to the group's largest figure so every person's
  /// row reads on the same scale. Excluded from semantics because the exact
  /// numbers sit right above and below it.
  Widget _fairShareBars(BuildContext context, int paidCents, int consumedCents, int maxCents) {
    final scheme = Theme.of(context).colorScheme;
    final track = scheme.surfaceContainerHighest;
    Widget bar(int cents, Color color) {
      final fraction = (cents / maxCents).clamp(0.0, 1.0);
      return ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 4,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: track),
              FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: fraction,
                child: ColoredBox(color: color),
              ),
            ],
          ),
        ),
      );
    }

    return ExcludeSemantics(
      child: Column(
        children: [
          bar(paidCents, scheme.primary),
          const SizedBox(height: 3),
          bar(consumedCents, scheme.onSurfaceVariant.withValues(alpha: 0.45)),
        ],
      ),
    );
  }

  Widget _pair(Widget label, Widget amount) => Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        children: [label, amount],
      );

  // --- Opening the expenses behind a figure ---

  void _openCategory(int categoryId) =>
      _openExpenses(_categoryLabel(categoryId), (a) => a.expensesInCategory(categoryId));

  void _openExpenses(String title, List<Expense> Function(GroupAnalytics analytics) select) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => StatsExpensesScreen(
        client: widget.client,
        db: widget.db,
        outbox: widget.outbox,
        group: widget.group,
        title: title,
        select: select,
        range: _range,
        categories: _categoryNames,
        activeUserId: widget.activeUserId,
      ),
    ));
  }

  Future<void> _openExpense(Expense e) async {
    final changed = await showExpenseDetails(
      context,
      expenseId: e.id,
      group: widget.group,
      db: widget.db,
      client: widget.client,
      outbox: widget.outbox,
      categories: _categoryNames.values.toList(),
      activeUserId: widget.activeUserId,
    );
    if (changed) unawaited(widget.outbox.flush().then<void>((_) {}, onError: (Object _) {}));
  }
}
