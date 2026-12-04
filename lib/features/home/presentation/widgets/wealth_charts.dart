import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/money/money_format.dart';
import '../../../../design/design.dart';
import '../../../budget/application/budget_providers.dart';
import '../../../budget/data/custom_budgets.dart';
import '../../../budget/domain/budget_spend.dart';
import '../../../privacy/income_privacy.dart';
import '../../domain/home_charts.dart';
import 'home_parts.dart';

/// Home's graph cards, design v2 (`design-system/FinRoot-Graphs.html`):
/// investments by type, cash flow by month and budgets. One colour, the
/// theme's; the selected bar glows with its value above it.

/// A money figure with its paise dimmed, at the cards' headline size.
class HeroMoney extends StatelessWidget {
  const HeroMoney(this.amount, {super.key, this.masked = false, this.suffix});

  final double amount;
  final bool masked;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final text = masked ? kIncomeMask : MoneyFormat.money(amount);
    final dot = text.lastIndexOf('.');
    final style = AppTypography.display.copyWith(
      color: palette.ink,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: dot < 0 ? text : text.substring(0, dot)),
            if (dot >= 0)
              TextSpan(
                text: text.substring(dot),
                style: TextStyle(color: palette.muted),
              ),
            if (suffix != null)
              TextSpan(
                text: '  $suffix',
                style: AppTypography.body.copyWith(color: palette.muted),
              ),
          ],
        ),
        style: style,
      ),
    );
  }
}

String _pct(double v) => '${v.abs().toStringAsFixed(1)}%';

// ─────────────────────────── investments by type ───────────────────────────

class InvestmentsByTypeCard extends StatefulWidget {
  const InvestmentsByTypeCard({
    super.key,
    required this.groups,
    required this.current,
    required this.invested,
    this.masked = false,
  });

  /// Investment amounts are hidden (the eye on Investments).
  final bool masked;
  final List<GroupValue> groups;
  final double current;
  final double invested;

  @override
  State<InvestmentsByTypeCard> createState() => _InvestmentsByTypeCardState();
}

class _InvestmentsByTypeCardState extends State<InvestmentsByTypeCard> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final groups = widget.groups;
    String money(double v) =>
        widget.masked ? kIncomeMask : MoneyFormat.money(v);
    final gain = widget.current - widget.invested;
    final up = gain >= 0;
    final sel = groups.isEmpty
        ? 0
        : (_picked ?? biggestGroup(groups)).clamp(0, groups.length - 1);
    final total = groups.fold<double>(0, (s, g) => s + g.now);
    String share(GroupValue g) =>
        total > 0 ? '${(g.now / total * 100).round()}% of total' : '';

    return HomeSection(
      title: 'Investments',
      onTap: () => context.push('/investments'),
      trailing: widget.invested > 0
          ? TonePill(
              '${up ? '▲' : '▼'} ${_pct(gain / widget.invested * 100)}',
              up ? HomeTone.mint : HomeTone.coral,
              dot: false,
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroMoney(widget.current, masked: widget.masked),
          if (groups.isEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            const HomeEmpty(
              icon: Icons.bar_chart_rounded,
              title: 'No holdings yet',
              message:
                  'Add holdings on the Investments page to see them by type.',
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.md),
            CapsuleColumns(
              key: const Key('home-invest-chart'),
              columns: [
                for (final g in groups)
                  CapsuleColumn(label: g.group.short, value: g.now),
              ],
              selected: sel,
              onSelect: (i) => setState(() => _picked = i),
              bubble: (i) => (money(groups[i].now), share(groups[i])),
              semanticsLabel:
                  'Investments by type: ${[for (final g in groups) '${g.group.label} ${money(g.now)}'].join(', ')}',
              height: 150,
              fraction: 0.62,
            ),
            const SizedBox(height: AppSpacing.sm),
            LayoutBuilder(
              builder: (context, c) {
                final w = (c.maxWidth - AppSpacing.xs) / 2;
                return Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: [
                    for (var i = 0; i < groups.length; i++)
                      SizedBox(
                        width: w,
                        child: _GroupRow(
                          groups[i],
                          selected: i == sel,
                          masked: widget.masked,
                          onTap: () => setState(() => _picked = i),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow(
    this.g, {
    required this.selected,
    required this.masked,
    required this.onTap,
  });

  final bool masked;
  final GroupValue g;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tones = ChartTones.of(context);
    final up = g.changePct >= 0;
    final change = (up ? HomeTone.mint : HomeTone.coral).of(context).$2;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: 6,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(top: 5, right: AppSpacing.xs),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? null : tones.pale,
                  gradient: selected
                      ? LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [tones.top, tones.bottom],
                        )
                      : null,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      g.group.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                        color: palette.muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: masked
                                ? kIncomeMask
                                : MoneyFormat.money(g.now),
                          ),
                          if (g.invested > 0)
                            TextSpan(
                              text: '  ${up ? '▲' : '▼'}${_pct(g.changePct)}',
                              style: AppTypography.micro.copyWith(
                                color: change,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(
                        color: palette.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────── cash flow by month ───────────────────────────

class CashFlowMonthsCard extends StatefulWidget {
  const CashFlowMonthsCard({
    super.key,
    required this.months,
    this.masked = false,
  });

  final List<FlowMonth> months;

  /// Income hidden: every income-derived figure becomes the mask.
  final bool masked;

  @override
  State<CashFlowMonthsCard> createState() => _CashFlowMonthsCardState();
}

class _CashFlowMonthsCardState extends State<CashFlowMonthsCard> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final months = widget.months;
    final masked = widget.masked;
    final income = months.fold<double>(0, (s, m) => s + m.income);
    final saved = months.fold<double>(0, (s, m) => s + m.saved);
    final empty = months.every((m) => m.income == 0 && m.spent == 0);
    final sel = (_picked ?? months.length - 1)
        .clamp(0, math.max(0, months.length - 1))
        .toInt();
    String money(double v) => MoneyFormat.money(v);

    return HomeSection(
      title: 'Cash flow · ${months.length} months',
      trailing: empty || masked || income <= 0
          ? null
          : TonePill(
              '${(saved / income * 100).round()}% saved',
              saved >= 0 ? HomeTone.mint : HomeTone.coral,
              dot: false,
            ),
      child: empty
          ? const HomeEmpty(
              icon: Icons.show_chart_rounded,
              title: 'No cash flow yet',
              message: 'Log income and expenses to see each month.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HeroMoney(
                  saved,
                  masked: masked,
                  suffix: saved >= 0 ? 'saved' : 'overspent',
                ),
                const SizedBox(height: AppSpacing.sm),
                const _FlowLegend(),
                const SizedBox(height: AppSpacing.xs),
                CapsuleColumns(
                  key: const Key('home-flow-chart'),
                  columns: [
                    for (final m in months)
                      CapsuleColumn(
                        label: m.label,
                        value: m.spent,
                        track: m.income,
                        faded: m.partial,
                      ),
                  ],
                  selected: sel,
                  onSelect: (i) => setState(() => _picked = i),
                  bubble: (i) {
                    final m = months[i];
                    final soFar = m.partial ? ' · so far' : '';
                    if (m.overspent && m.income > 0) {
                      return (
                        '${money(m.spent)} spent',
                        masked
                            ? 'More than income$soFar'
                            : '${money(m.spent - m.income)} over income$soFar',
                      );
                    }
                    return (
                      '${money(m.spent)} spent',
                      'of ${masked ? kIncomeMask : money(m.income)}$soFar',
                    );
                  },
                  semanticsLabel:
                      'Income and spending by month: ${[for (final m in months) '${m.label} income ${masked ? 'hidden' : money(m.income)}, spent ${money(m.spent)}'].join('; ')}',
                  fraction: 0.5,
                ),
              ],
            ),
    );
  }
}

class _FlowLegend extends StatelessWidget {
  const _FlowLegend();

  @override
  Widget build(BuildContext context) {
    final tones = ChartTones.of(context);
    Widget item(String label, Decoration d) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 14, decoration: d),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTypography.caption.copyWith(color: tones.palette.muted),
        ),
      ],
    );
    final pill = BorderRadius.circular(99);
    return ExcludeSemantics(
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.xxs,
        children: [
          item('Income', BoxDecoration(color: tones.pale, borderRadius: pill)),
          item(
            'Spent',
            BoxDecoration(
              borderRadius: pill,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [tones.top, tones.bottom],
              ),
            ),
          ),
          item(
            'Over income',
            BoxDecoration(color: tones.over, borderRadius: pill),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────── budgets ───────────────────────────

/// The jars spending feeds that have an amount set this month. Savings jars
/// are money put aside, so they have no spend to show.
final homeBudgetsProvider = Provider<List<BudgetWithSpend>>((ref) {
  final all = ref.watch(budgetsWithSpendProvider).value ?? const [];
  return [
    for (final b in all)
      if (!b.isNonExpense && b.budget.allocated.amount.toDouble() > 0) b,
  ];
}, name: 'homeBudgets');

class BudgetRingsCard extends ConsumerWidget {
  const BudgetRingsCard({super.key, this.now});

  /// Today, for the pace; null is the clock.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(homeBudgetsProvider);
    if (list.isEmpty) return const SizedBox.shrink();
    final today = now ?? DateTime.now();
    final palette = context.palette;
    final tones = ChartTones.of(context);
    final limit = list.fold<double>(
      0,
      (s, b) => s + b.budget.allocated.amount.toDouble(),
    );
    final spent = list.fold<double>(0, (s, b) => s + b.spent.amount.toDouble());
    final pace = budgetPace(spent: spent, limit: limit, now: today);
    final days = daysLeftInMonth(today);

    Color? colorOf(BudgetPace p) => switch (p) {
      BudgetPace.over => tones.over,
      BudgetPace.fast => tones.fast,
      BudgetPace.onTrack => null,
    };

    return HomeSection(
      title: 'Budgets · ${DateFormat('MMMM').format(today)}',
      onTap: () => context.push('/budget'),
      trailing: switch (pace) {
        BudgetPace.over => TonePill(
          '${MoneyFormat.money(spent - limit)} over',
          HomeTone.coral,
          dot: false,
        ),
        BudgetPace.fast => const TonePill(
          'Spending fast',
          HomeTone.butter,
          dot: false,
        ),
        BudgetPace.onTrack => const TonePill(
          '✓ On track',
          HomeTone.mint,
          dot: false,
        ),
      },
      child: LayoutBuilder(
        builder: (context, c) {
          final gauge = math.min(c.maxWidth, 232.0);
          final cell = (c.maxWidth - AppSpacing.sm * 2) / 3;
          return Column(
            children: [
              Semantics(
                label:
                    'Spent ${MoneyFormat.money(spent)} of ${MoneyFormat.money(limit)}',
                excludeSemantics: true,
                child: RingGauge(
                  key: const Key('home-budget-gauge'),
                  half: true,
                  size: gauge,
                  stroke: 16,
                  fraction: limit > 0 ? spent / limit : 0,
                  color: colorOf(pace),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          MoneyFormat.compact(spent),
                          style: AppTypography.title.copyWith(
                            fontSize: 26,
                            height: 1.15,
                            color: palette.ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                limit >= spent
                    ? 'of ${MoneyFormat.compact(limit)} · ${MoneyFormat.compact(limit - spent)} left for $days ${days == 1 ? 'day' : 'days'}'
                    : 'of ${MoneyFormat.compact(limit)}',
                textAlign: TextAlign.center,
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
              const SizedBox(height: AppSpacing.lg),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.md,
                children: [
                  for (final b in list)
                    SizedBox(
                      width: cell,
                      child: _BudgetRing(
                        b,
                        pace: budgetPace(
                          spent: b.spent.amount.toDouble(),
                          limit: b.budget.allocated.amount.toDouble(),
                          now: today,
                        ),
                        color: colorOf,
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BudgetRing extends ConsumerWidget {
  const _BudgetRing(this.b, {required this.pace, required this.color});

  final BudgetWithSpend b;
  final BudgetPace pace;
  final Color? Function(BudgetPace) color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final limit = b.budget.allocated.amount.toDouble();
    final spent = b.spent.amount.toDouble();
    final pct = limit > 0 ? (spent / limit * 100).round() : 0;
    final status = switch (pace) {
      BudgetPace.over => '${MoneyFormat.compact(spent - limit)} over',
      BudgetPace.fast => 'Spending fast',
      BudgetPace.onTrack => '${MoneyFormat.compact(limit - spent)} left',
    };
    final statusColor = color(pace);
    return Semantics(
      label:
          '${ref.bucketName(b.budget.bucket)}: ${MoneyFormat.compact(spent)} of ${MoneyFormat.compact(limit)}, $status',
      excludeSemantics: true,
      child: Column(
        children: [
          RingGauge(
            size: 64,
            stroke: 7,
            fraction: limit > 0 ? spent / limit : 0,
            color: statusColor,
            child: Center(
              child: Text(
                '$pct%',
                style: AppTypography.label.copyWith(
                  color: palette.ink,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            ref.bucketName(b.budget.bucket),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.label.copyWith(color: palette.ink),
          ),
          Text(
            status,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.caption.copyWith(
              color: statusColor ?? palette.muted,
              fontWeight: statusColor == null
                  ? FontWeight.w400
                  : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
