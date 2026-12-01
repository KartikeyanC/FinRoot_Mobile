import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/money/money_format.dart';
import '../../../../design/design.dart';
import '../../../budget/application/budget_providers.dart';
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
  });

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
          HeroMoney(widget.current),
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
              bubble: (i) =>
                  (MoneyFormat.money(groups[i].now), share(groups[i])),
              semanticsLabel:
                  'Investments by type: ${[for (final g in groups) '${g.group.label} ${MoneyFormat.money(g.now)}'].join(', ')}',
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
  const _GroupRow(this.g, {required this.selected, required this.onTap});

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
                          TextSpan(text: MoneyFormat.money(g.now)),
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

/// FinRoot Soft's budget bars for Home: one tall pastel bar per jar with an
/// amount set this month, on one scale, each with its emoji, amount and
/// percent and a dashed outline at its limit. The header carries the month and
/// how the whole budget is going; tapping goes to Budget.
class BudgetBarsCard extends ConsumerWidget {
  const BudgetBarsCard({super.key, this.now});

  /// Today, for the pace; null is the clock.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(homeBudgetsProvider);
    if (list.isEmpty) return const SizedBox.shrink();
    final today = now ?? DateTime.now();
    final palette = context.palette;
    final limit = list.fold<double>(
      0,
      (s, b) => s + b.budget.allocated.amount.toDouble(),
    );
    final spent = list.fold<double>(0, (s, b) => s + b.spent.amount.toDouble());
    final pace = budgetPace(spent: spent, limit: limit, now: today);
    final bars = [
      for (final b in list)
        BudgetBar(
          label: b.budget.bucket,
          look: CategoryLook.of(b.budget.bucket),
          spent: b.spent.amount.toDouble(),
          limit: b.budget.allocated.amount.toDouble(),
          spentText: MoneyFormat.compact(b.spent.amount.toDouble()),
          limitText: MoneyFormat.compact(b.budget.allocated.amount.toDouble()),
        ),
    ]..sort((a, b) => b.spent.compareTo(a.spent));

    final month = DateFormat('MMMM').format(today);
    final paceWords = switch (pace) {
      BudgetPace.over => '${MoneyFormat.compact(spent - limit)} over',
      BudgetPace.fast => 'spending fast',
      BudgetPace.onTrack => 'on track',
    };
    // Labels the node around the card (Home's long-press), as the hero does.
    return Semantics(
      label: 'Budgets for $month: $paceWords',
      child: Column(
      key: const Key('home-budget-bars'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => context.push('/budget'),
          borderRadius: AppRadius.chip,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Budgets · $month',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.section.copyWith(color: palette.ink),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                switch (pace) {
                  BudgetPace.over => TonePill(
                    '${MoneyFormat.compact(spent - limit)} over',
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
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        BudgetBars(bars: bars, onTap: (_) => context.push('/budget')),
      ],
      ),
    );
  }
}

