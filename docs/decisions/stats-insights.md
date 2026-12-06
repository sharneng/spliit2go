# spliit2go: Stats insights, date range, and drill-downs

**Status: proposed** on `feat/stats-analytics`.

The first release's Stats tab ([stats-screen.md](stats-screen.md)) kept the screen intentionally small: an all-time group total, spending by participant, and spending by category. Adding more standalone charts made the screen longer without answering the questions people actually bring up when discussing a group's expenses ("Who has been fronting everything?", "Why did this week jump?", "Which expense blew up the total?", "What's uncategorized?").

## Decisions

1. **One date range drives every section.** All time, Today, 7 days, and Custom (Material's date range picker) use the app's own `SegmentedPill` inside a `GroupedSection` card, automatically falling back to `MenuRow` when a locale or large text scale doesn't fit (matching `SplitCard` and `ui-theme.md`). Reimbursements (`Expense.isSettlement`) are excluded from every figure, matching `stats_calculator.dart` and `spliit-web`.
2. **Compact "The group" card instead of a separate burn-rate section.** Under the hero total sits the change against the immediately preceding period of equal length (hidden for All time, when the previous period had no spending, or when the rounded change is 0%), three small figures (`Per active day`, `Per person`, `Expenses`), and a compact daily spending bar strip (`fl_chart`). Days with no spending do not dilute the per-active-day average, while the bar strip renders every day in the range so quiet days are visible.
3. **Ranked plain-language Highlights, each tappable.** `computeHighlights` (`lib/services/stats_insights.dart`) runs fixed, unit-tested rules over `GroupAnalytics` and surfaces at most four notable findings in priority order:
   - Who has paid furthest beyond their share (`>= 10%` of spending) → opens what they paid in the range.
   - Biggest category movement vs the previous period (`>= 10%` of the larger period and `>= 20%` relative, or a newly active category) → opens that category's expenses.
   - Single expense dominating the range (`>= 25%` of spending, with at least 3 expenses) → opens its details sheet.
   - Statistical outlier (`>= 3x` its category's historical median across at least 4 other expenses, excluding the dominating expense so the same expense isn't repeated) → opens its details sheet.
   - Uncategorized spend under General (`>= 5%` of spending) → opens General's expenses so they can be recategorized.
   When a range is quiet and no rule fires, the Highlights section is omitted.
4. **"You" section when an active user is set.** Restores `spliit-ios`'s `You` section (deferred in [stats-screen.md](stats-screen.md)): what you paid and your share as percentages of the group, your top category, whether you are over/under/even with your share, and the per-person average in the footer. Hidden when no active user is picked, preserving the existing behavior.
5. **Category donut colors match the category icons.** Slices take each category's grouping color (`groupingColorIndex`), with a slight lightness shift when multiple categories in the same grouping appear so adjacent slices remain distinct while matching their row icons. Each category row shows its percentage and previous-period delta (or `New`), and tapping a slice or row opens `StatsExpensesScreen` filtered to that category and range.
6. **Fair-share comparison folded into "By participant".** Instead of adding another full chart section, each participant row pairs paid count and consumed share (via `expenseShareCents`, never summing raw share weights) with two thin proportional bars (paid vs consumed, scaled to the group's max), their net over/under share, and their top consumed category. Tapping a participant opens what they paid in the range.

## Calculations

All analytics live in pure Dart (`lib/services/group_analytics.dart` and `lib/services/stats_insights.dart`) with no widget dependencies and an injected `today` clock, backed by unit tests in `test/services/group_analytics_test.dart` and `test/services/stats_insights_test.dart`.
