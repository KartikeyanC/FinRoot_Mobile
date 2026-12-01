import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/money/money_format.dart';
import '../../../../design/design.dart';
import '../../../../domain/constants.dart';
import '../../../budget/domain/budget_spend.dart';
import '../../../insights/domain/insight.dart';
import '../../../menus/application/menu_providers.dart';
import '../../../privacy/income_privacy.dart';
import '../../../recurring/domain/recurring_item.dart';
import '../../../summary/domain/workspace_summary.dart';
import '../../application/home_wealth.dart';
import '../../domain/home_charts.dart';
import '../../domain/home_layout.dart';
import '../../domain/wealth_figures.dart';
import 'home_budgets_card.dart';
import 'home_parts.dart';
import 'wealth_charts.dart';

/// One of the web dashboard's "Wealth" cards (`DashboardWealth.tsx`), rebuilt
/// for the phone in NineFlow's structure: the heads-up pill, the net-worth
/// headline card, a strip of the month's numbers, cash flow, financial health,
/// net spending, upcoming bills and investment performance. Home draws them in
/// the person's order ([HomeLayout]); the figures come from [homeWealthProvider].
///
/// Draws nothing for a block that is not a wealth card, or one with nothing to
/// show — check [wealthBlockShows] first so Home spaces only what it draws.
class WealthBlock extends ConsumerWidget {
  const WealthBlock(this.block, {super.key});

  final HomeBlock block;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(homeWealthProvider);
    bool can(FeatureMenu m) =>
        ref.watch(menuStatusProvider(m)) != MenuStatus.locked;

    switch (block) {
      case HomeBlock.nudge:
        return _Nudge(
          nextBill: w.nudgeBill(DateTime.now()),
          insight: w.topInsight,
        );
      case HomeBlock.netWorth:
        if (!can(FeatureMenu.netWorth)) {
          return const HomeSection(
            title: 'Net worth',
            child: HomeEmpty(
              icon: Icons.lock_outline_rounded,
              title: 'Not available',
              message: 'Net worth is not available on your plan.',
            ),
          );
        }
        return _NetWorthCard(
          netWorth: w.netWorth,
          assets: w.assets,
          liabilities: w.liabilities,
          savings: w.savings,
          maskSavings: ref.watch(incomePrivacyProvider).masked,
          hasActivity: w.hasActivity,
          hasAccounts: w.hasAccounts,
          canBudget: can(FeatureMenu.budget),
        );
      case HomeBlock.monthStats:
        return _MonthHero(w, canBudget: can(FeatureMenu.budget));
      case HomeBlock.cashFlow:
        return CashFlowMonthsCard(
          months: w.flowMonths,
          masked: ref.watch(incomePrivacyProvider).masked,
        );
      case HomeBlock.budgets:
        if (!can(FeatureMenu.budget)) return const SizedBox.shrink();
        return const HomeBudgetsCard();
      case HomeBlock.health:
        return _HealthPanel(w.health);
      case HomeBlock.spending:
        if (!can(FeatureMenu.expenses)) return const SizedBox.shrink();
        return _SpendingDonut(w.summary.categorySpend);
      case HomeBlock.bills:
        if (!can(FeatureMenu.reminders)) return const SizedBox.shrink();
        return _UpcomingBills(w.upcoming.take(4).toList());
      case HomeBlock.investments:
        if (!can(FeatureMenu.investments)) return const SizedBox.shrink();
        return InvestmentsByTypeCard(
          groups: w.investmentGroups,
          current: w.investedCurrent,
          invested: w.invested,
        );
      case HomeBlock.recent:
      case HomeBlock.trackers:
      case HomeBlock.insights:
        return const SizedBox.shrink();
    }
  }
}

/// Whether [WealthBlock] draws anything for [block] right now: false for the
/// phone-only blocks, for a card whose menu is locked on the plan (net worth
/// shows a "not available" card instead), and for an empty heads-up.
bool wealthBlockShows(WidgetRef ref, HomeBlock block) {
  bool can(FeatureMenu m) =>
      ref.watch(menuStatusProvider(m)) != MenuStatus.locked;
  return switch (block) {
    HomeBlock.nudge => () {
      final w = ref.watch(homeWealthProvider);
      return w.nudgeBill(DateTime.now()) != null || w.topInsight != null;
    }(),
    HomeBlock.netWorth ||
    HomeBlock.monthStats ||
    HomeBlock.cashFlow ||
    HomeBlock.health => true,
    HomeBlock.spending => can(FeatureMenu.expenses),
    HomeBlock.budgets =>
      can(FeatureMenu.budget) && ref.watch(homeBudgetsProvider).isNotEmpty,
    // An empty card is noise on Home: bills and investments show once there
    // is something in them (Customize home still lists both).
    HomeBlock.bills =>
      can(FeatureMenu.reminders) &&
          ref.watch(homeWealthProvider).upcoming.isNotEmpty,
    HomeBlock.investments =>
      can(FeatureMenu.investments) &&
          ref.watch(homeWealthProvider).investmentGroups.isNotEmpty,
    HomeBlock.recent || HomeBlock.trackers || HomeBlock.insights => false,
  };
}

// ─────────────────────────── month hero ───────────────────────────

/// FinRoot Soft's balance hero for the month: what was saved (income − spent)
/// as the screen's one big number, a verdict on the budgets beside its label,
/// and a pill of what went out and came in. Hiding income hides the saved
/// figure and its sign too, since both are worked out from income.
class _MonthHero extends ConsumerWidget {
  const _MonthHero(this.w, {required this.canBudget});

  final HomeWealth w;
  final bool canBudget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final masked = ref.watch(incomePrivacyProvider).masked;
    final today = DateTime.now();
    final month = DateFormat('MMMM').format(today);
    final saved = w.savings;

    final budgets = canBudget
        ? ref.watch(homeBudgetsProvider)
        : const <BudgetWithSpend>[];
    if (budgets.isNotEmpty) {
      // With budgets, the first number answers "how much can we still
      // spend?": what is left across them, per day for the rest of the month,
      // and a bar of how far through the budget and the month we are. It
      // never reveals income, so it shows even with income hidden.
      final a = monthAllowance(
        limit: budgets.fold<double>(
          0,
          (s, b) => s + b.budget.allocated.amount.toDouble(),
        ),
        spent: budgets.fold<double>(0, (s, b) => s + b.spent.amount.toDouble()),
        now: today,
      );
      final finance = context.finance;
      final (verdict, verdictColor) = switch (a.pace(today)) {
        BudgetPace.over => ('over budget', finance.expense),
        BudgetPace.fast => ('spending fast', finance.warning),
        BudgetPace.onTrack => ('on track', context.palette.accentText),
      };
      final days = a.daysLeft == 1 ? 'today' : 'for ${a.daysLeft} days';
      return BalanceHero(
        key: const Key('home-balance-hero'),
        label: a.over ? 'Over budget in $month' : 'Left to spend in $month',
        figure: MoneyFormat.money(a.left.abs()),
        negative: a.over ? true : null,
        verdict: verdict,
        verdictColor: verdictColor,
        caption: a.over
            ? 'Spent ${MoneyFormat.money(a.spent)} of '
                  '${MoneyFormat.money(a.limit)}'
            : 'About ${MoneyFormat.money(a.perDay.floorToDouble())} a day $days',
        footer: MonthPaceBar(
          key: const Key('home-month-pace'),
          spent: a.spentFraction,
          today: a.dayFraction,
          over: a.over,
          start: '${MoneyFormat.compact(a.spent)} of '
              '${MoneyFormat.compact(a.limit)} spent',
          end: 'Day ${a.day} of ${a.daysInMonth}',
        ),
        spent: MoneyFormat.money(w.expense),
        income: incomeText(ref, MoneyFormat.money(w.income)),
      );
    }

    // No budgets (or no Budget on the plan): what was saved this month.
    String? verdict;
    Color? verdictColor;

    return BalanceHero(
      key: const Key('home-balance-hero'),
      label: saved < 0 ? 'Overspent in $month' : 'Saved in $month',
      figure: incomeText(ref, MoneyFormat.money(saved.abs())),
      negative: masked ? null : saved < 0,
      verdict: verdict,
      verdictColor: verdictColor,
      spent: MoneyFormat.money(w.expense),
      income: incomeText(ref, MoneyFormat.money(w.income)),
    );
  }
}

TextStyle _num(BuildContext context, double size, {Color? color}) =>
    AppTypography.bodyStrong.copyWith(
      fontSize: size,
      height: 1.2,
      color: color ?? context.palette.ink,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

// ─────────────────────────── nudge banner ───────────────────────────

/// The single most useful nudge: a bill due within a week, else the top
/// insight. Not dismissible (the app has no dismiss state for either).
class _Nudge extends StatelessWidget {
  const _Nudge({required this.nextBill, required this.insight});

  /// The next bill, already known to be due within a week.
  final RecurringItem? nextBill;
  final Insight? insight;

  @override
  Widget build(BuildContext context) {
    final bill = nextBill;
    if (bill != null) {
      final days = bill.daysUntilDue(now: DateTime.now());
      final when = switch (days) {
        < 0 => '${-days}d overdue',
        0 => 'due today',
        1 => 'due tomorrow',
        _ => 'due in ${days}d',
      };
      return InfoPill(
        icon: Icons.event_rounded,
        text: '${bill.name} $when',
        detail: MoneyFormat.compact(
          bill.amount.amount.toDouble(),
          currency: bill.amount.currency,
        ),
        onTap: () => context.push('/recurring'),
      );
    }
    final i = insight;
    if (i != null) {
      final route = i.route;
      return InfoPill(
        icon: i.icon,
        text: i.title,
        onTap: route == null ? null : () => context.push(route),
      );
    }
    return const SizedBox.shrink();
  }
}

// ─────────────────────────── net worth headline ───────────────────────────

class _NetWorthCard extends StatelessWidget {
  const _NetWorthCard({
    required this.netWorth,
    required this.assets,
    required this.liabilities,
    required this.savings,
    this.maskSavings = false,
    required this.hasActivity,
    required this.hasAccounts,
    required this.canBudget,
  });

  final double netWorth;
  final double assets;
  final double liabilities;
  final double savings;

  /// Income is hidden: savings would give it away.
  final bool maskSavings;
  final bool hasActivity;
  final bool hasAccounts;
  final bool canBudget;

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    final palette = context.palette;

    final String status;
    final Color statusColor;
    if (!hasActivity) {
      status = 'Nothing recorded this month yet';
      statusColor = palette.muted;
    } else if (maskSavings) {
      status = 'This month: $kIncomeMask (income hidden)';
      statusColor = palette.muted;
    } else if (savings >= 0) {
      status = '${MoneyFormat.compact(savings)} saved this month';
      statusColor = finance.income;
    } else {
      status = '${MoneyFormat.compact(-savings)} overspent this month';
      statusColor = finance.expense;
    }

    // An action only when there is a real next step. "Add a transaction" used
    // to fill the gap; the + beside the dock already does that.
    VoidCallback? onAction;
    String? actionLabel;
    if (!hasAccounts) {
      actionLabel = 'Add your accounts';
      onAction = () => context.push('/accounts');
    } else if (hasActivity && savings < 0 && canBudget) {
      actionLabel = 'Review your budget';
      onAction = () => context.push('/budget');
    }

    return MetricCard(
      eyebrow: 'Net worth',
      figure: MoneyFormat.money(netWorth),
      status: status,
      statusColor: statusColor,
      onTap: () => context.push('/net-worth'),
      action: actionLabel == null
          ? null
          : PillButton(
              label: actionLabel,
              trailingArrow: true,
              onPressed: onAction,
            ),
      child: assets > 0 || liabilities > 0
          ? SegmentedBar([
              BarSegment(
                'Assets',
                assets,
                palette.accent,
                amountLabel: MoneyFormat.short(assets),
              ),
              BarSegment(
                'Liabilities',
                liabilities,
                finance.expense,
                amountLabel: MoneyFormat.short(liabilities),
              ),
            ])
          : null,
    );
  }
}

// ─────────────────────────── financial health ───────────────────────────

class _HealthPanel extends StatelessWidget {
  const _HealthPanel(this.health);
  final HealthScore health;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final finance = context.finance;
    final tone = health.score >= 75
        ? HomeTone.mint
        : health.score >= 50
        ? HomeTone.butter
        : HomeTone.coral;
    return HomeSection(
      title: 'Financial health',
      trailing: TonePill(health.verdict, tone),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 96,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: health.score / 100),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOut,
                    builder: (_, v, _) => CircularProgressIndicator(
                      value: v,
                      strokeWidth: 9,
                      strokeCap: StrokeCap.round,
                      backgroundColor: palette.line,
                      color: palette.accent,
                    ),
                  ),
                ),
                Text(
                  '${health.score}%',
                  style: AppTypography.display.copyWith(
                    fontSize: 22,
                    height: 1.2,
                    color: palette.ink,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final c in health.checks)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          c.ok
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          size: 16,
                          color: c.ok ? finance.income : palette.faint,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            c.label,
                            style: AppTypography.label.copyWith(
                              fontWeight: FontWeight.w500,
                              color: c.ok ? palette.ink : palette.muted,
                            ),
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
    );
  }
}

// ─────────────────────────── net spending donut ───────────────────────────

class _SpendingDonut extends StatefulWidget {
  const _SpendingDonut(this.data);
  final List<CategorySpendPoint> data;

  @override
  State<_SpendingDonut> createState() => _SpendingDonutState();
}

class _SpendingDonutState extends State<_SpendingDonut> {
  int? _active;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final deck = palette.isDark ? AppColors.chartDark : AppColors.chartLight;
    final total = widget.data.fold<double>(
      0,
      (s, d) => s + d.amount.amount.toDouble(),
    );
    final items = [
      for (var i = 0; i < widget.data.length; i++)
        (
          name: widget.data[i].category,
          value: widget.data[i].amount.amount.toDouble(),
          color: deck[i % deck.length],
          pct: total > 0
              ? (widget.data[i].amount.amount.toDouble() / total * 100).round()
              : 0,
        ),
    ];
    final sel = _active == null ? null : items[_active!];

    return HomeSection(
      title: 'Net spending',
      trailing: items.isEmpty
          ? null
          : TonePill(MoneyFormat.short(total), HomeTone.coral, dot: false),
      child: items.isEmpty
          ? const HomeEmpty(
              icon: Icons.pie_chart_outline_rounded,
              title: 'No spending yet',
              message: 'No expenses logged this month yet.',
            )
          : Row(
              children: [
                SizedBox.square(
                  dimension: 128,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(
                        size: const Size.square(128),
                        painter: _DonutPainter([
                          for (final it in items) (it.value, it.color),
                        ], active: _active),
                      ),
                      SizedBox(
                        width: 62,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: sel == null
                              ? [
                                  Text(
                                    'Spent',
                                    style: AppTypography.caption.copyWith(
                                      color: palette.muted,
                                    ),
                                  ),
                                  FittedBox(
                                    child: Text(
                                      MoneyFormat.compact(total),
                                      style: _num(context, 14),
                                    ),
                                  ),
                                ]
                              : [
                                  Text(
                                    sel.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.caption.copyWith(
                                      color: palette.muted,
                                    ),
                                  ),
                                  FittedBox(
                                    child: Text(
                                      MoneyFormat.compact(sel.value),
                                      style: _num(context, 14),
                                    ),
                                  ),
                                  Text(
                                    '${sel.pct}%',
                                    style: AppTypography.caption.copyWith(
                                      color: palette.accentText,
                                    ),
                                  ),
                                ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    children: [
                      for (var i = 0; i < math.min(5, items.length); i++)
                        InkWell(
                          borderRadius: AppRadius.chip,
                          onTap: () =>
                              setState(() => _active = _active == i ? null : i),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: AppRadius.chip,
                              color: _active == i ? palette.tint : null,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: items[i].color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    items[i].name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.label.copyWith(
                                      fontWeight: FontWeight.w500,
                                      color: _active == i
                                          ? palette.ink
                                          : palette.muted,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${items[i].pct}%',
                                  style: AppTypography.label.copyWith(
                                    color: palette.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.slices, {required this.active});
  final List<(double, Color)> slices;
  final int? active;

  @override
  void paint(Canvas canvas, Size size) {
    final total = slices.fold<double>(0, (s, x) => s + x.$1);
    if (total <= 0) return;
    final center = size.center(Offset.zero);
    const outer = 50.0 * 128 / 100;
    const inner = 34.0 * 128 / 100;
    const stroke = outer - inner;
    const pad = 3 * math.pi / 180; // web paddingAngle 3°
    var start = -math.pi / 2;
    for (var i = 0; i < slices.length; i++) {
      final sweep = slices[i].$1 / total * 2 * math.pi;
      final grow = active == i ? 4.0 : 0.0;
      final r = (outer + inner) / 2 + grow / 2;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke + grow
        ..color = slices[i].$2.withValues(
          alpha: active == null || active == i ? 1 : 0.5,
        );
      final s = slices.length > 1 ? math.max(0.0, sweep - pad) : sweep;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        start + pad / 2,
        s,
        false,
        paint,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.active != active || old.slices != slices;
}

// ─────────────────────────── upcoming bills ───────────────────────────

class _UpcomingBills extends StatelessWidget {
  const _UpcomingBills(this.items);
  final List<RecurringItem> items;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final now = DateTime.now();
    return HomeSection(
      title: 'Upcoming bills',
      trailing: HomeSeeAll(
        label: 'All bills',
        onPressed: () => context.push('/recurring'),
      ),
      child: items.isEmpty
          ? const HomeEmpty(
              icon: Icons.event_outlined,
              title: 'No upcoming bills',
              message: 'Add recurring expenses to track them.',
            )
          : Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                      child: HomeDivider(),
                    ),
                  Row(
                    children: [
                      const IconTile(icon: Icons.receipt_long_outlined),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              items[i].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyStrong.copyWith(
                                color: palette.ink,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              DateFormat('d MMM').format(items[i].nextDueDate),
                              style: AppTypography.label.copyWith(
                                color: items[i].daysUntilDue(now: now) <= 2
                                    ? context.finance.expense
                                    : palette.muted,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        '-${MoneyFormat.money(items[i].amount.amount.toDouble(), currency: items[i].amount.currency)}',
                        style: _num(
                          context,
                          15,
                          color: context.finance.expense,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}
