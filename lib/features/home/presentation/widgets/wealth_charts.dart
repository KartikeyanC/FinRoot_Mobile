import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/money/money_format.dart';
import '../../../../design/design.dart';
import '../../../budget/application/budget_providers.dart';
import '../../../budget/data/custom_budgets.dart';
import '../../../budget/domain/budget_buckets.dart';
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
              icon: Icons.bar_chart_outlined,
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

/// Home's budgets card: a half gauge with an arc per budget inside the month's
/// total, then the budgets as rings in two groups. Money put aside
/// (Financial Freedom, Responsibility) is green; spending is the expense colour.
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
    final colors = _BudgetColors.of(context);
    final aside = [
      for (final b in list)
        if (isPutAsideBudget(b.budget.bucket)) b,
    ];
    final spending = [
      for (final b in list)
        if (!isPutAsideBudget(b.budget.bucket)) b,
    ];

    double limitOf(Iterable<BudgetWithSpend> l) =>
        l.fold(0, (s, b) => s + b.budget.allocated.amount.toDouble());
    double spentOf(Iterable<BudgetWithSpend> l) =>
        l.fold(0, (s, b) => s + b.spent.amount.toDouble());

    final limit = limitOf(list);
    final spent = spentOf(list);
    final asideDone = spentOf(aside);
    final spendLimit = limitOf(spending);
    final spendSpent = spentOf(spending);
    final days = daysLeftInMonth(today);
    // The headline pace is about spending only: putting money aside early is
    // never "spending fast".
    final pace = budgetPace(spent: spendSpent, limit: spendLimit, now: today);

    return HomeSection(
      title: 'Budgets · ${DateFormat('MMMM').format(today)}',
      onTap: () => context.push('/budget'),
      trailing: switch (pace) {
        BudgetPace.over => TonePill(
          '${MoneyFormat.money(spendSpent - spendLimit)} over',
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
          final width = math.min(c.maxWidth, 288.0);
          final cell = (c.maxWidth - AppSpacing.sm * 2) / 3;
          final arcs = [
            for (final b in [...aside, ...spending])
              (
                fraction: _fraction(b),
                color: isPutAsideBudget(b.budget.bucket)
                    ? colors.green
                    : colors.red,
                track: isPutAsideBudget(b.budget.bucket)
                    ? colors.greenTrack
                    : colors.redTrack,
              ),
          ];
          Widget group(
            String label,
            List<BudgetWithSpend> l,
            Color tone,
          ) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(
                  top: AppSpacing.md,
                  bottom: AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label.toUpperCase(),
                        style: AppTypography.caption.copyWith(
                          color: tone,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                    Text(
                      '${MoneyFormat.compact(spentOf(l))} / ${MoneyFormat.compact(limitOf(l))}',
                      style: AppTypography.caption.copyWith(
                        color: tone,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.md,
                children: [
                  for (final b in l)
                    SizedBox(
                      width: cell,
                      child: _BudgetRing(b, today: today, colors: colors),
                    ),
                ],
              ),
            ],
          );
          return Column(
            children: [
              Semantics(
                label:
                    'Put aside ${MoneyFormat.money(asideDone)}, spent ${MoneyFormat.money(spendSpent)}, ${MoneyFormat.money(spent)} of ${MoneyFormat.money(limit)} in all',
                excludeSemantics: true,
                child: SizedBox(
                  key: const Key('home-budget-gauge'),
                  width: width,
                  height: width / 2 + 10,
                  child: CustomPaint(
                    painter: _NestedArcsPainter(
                      green: limit > 0 ? asideDone / limit : 0,
                      red: limit > 0 ? spendSpent / limit : 0,
                      arcs: arcs,
                      colors: colors,
                    ),
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Text(
                        MoneyFormat.compact(spent),
                        style: AppTypography.title.copyWith(
                          fontSize: 26,
                          height: 1.15,
                          color: palette.ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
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
              if (aside.isNotEmpty) group('Put aside', aside, colors.green),
              if (spending.isNotEmpty) group('Spending', spending, colors.red),
            ],
          );
        },
      ),
    );
  }
}

double _fraction(BudgetWithSpend b) {
  final limit = b.budget.allocated.amount.toDouble();
  return limit > 0 ? b.spent.amount.toDouble() / limit : 0;
}

/// Green for money put aside, the expense colour for spending, and a dim
/// track of each.
class _BudgetColors {
  _BudgetColors.of(BuildContext context)
    : dark = context.palette.isDark,
      fast = ChartTones.of(context).fast,
      muted = context.palette.muted;

  final bool dark;
  final Color fast;
  final Color muted;

  Color get green => dark ? AppColors.mintFgDark : AppColors.mintFgLight;
  Color get red => dark ? AppColors.coralFgDark : AppColors.coralFgLight;
  Color get greenTrack => dark ? AppColors.mintDark : AppColors.mintLight;
  Color get redTrack => dark ? AppColors.coralDark : AppColors.coralLight;
  Color get pale => dark ? const Color(0xFF2E2D29) : const Color(0xFFEDE8DF);
}

/// The month's total as a thick half arc (put aside, then spent), with a thin
/// arc per budget nested inside it. Arcs that would crowd the amount in the
/// middle are left out; every budget still has its ring below.
class _NestedArcsPainter extends CustomPainter {
  _NestedArcsPainter({
    required this.green,
    required this.red,
    required this.arcs,
    required this.colors,
  });

  final double green;
  final double red;
  final List<({double fraction, Color color, Color track})> arcs;
  final _BudgetColors colors;

  static const _outer = 16.0;
  static const _inner = 7.0;
  static const _gap = 3.5;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.width / 2);
    final outerR = (size.width - _outer) / 2;
    Paint line(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..color = c;
    Rect at(double r) => Rect.fromCircle(center: center, radius: r);
    double clamp(double v) => v.isFinite ? v.clamp(0, 1).toDouble() : 0;

    final g = clamp(green);
    final r = clamp(math.min(red, 1 - g));
    canvas.drawArc(
      at(outerR),
      math.pi,
      math.pi,
      false,
      line(colors.pale, _outer),
    );
    // Red is drawn from the start and the green laid over it, so the two meet
    // without a gap and both keep a round outer end.
    if (g + r > 0) {
      canvas.drawArc(
        at(outerR),
        math.pi,
        math.pi * (g + r),
        false,
        line(r > 0 ? colors.red : colors.green, _outer),
      );
    }
    if (g > 0) {
      canvas.drawArc(
        at(outerR),
        math.pi,
        math.pi * g,
        false,
        line(colors.green, _outer),
      );
    }

    var radius = outerR - _outer / 2 - 6 - _inner / 2;
    final innermost = outerR * 0.46;
    for (final a in arcs) {
      if (radius < innermost) break;
      canvas.drawArc(
        at(radius),
        math.pi,
        math.pi,
        false,
        line(a.track, _inner),
      );
      final f = clamp(a.fraction);
      if (f > 0) {
        canvas.drawArc(
          at(radius),
          math.pi,
          math.pi * f,
          false,
          line(a.color, _inner),
        );
      }
      radius -= _inner + _gap;
    }
  }

  @override
  bool shouldRepaint(_NestedArcsPainter old) =>
      old.green != green ||
      old.red != red ||
      old.colors.dark != colors.dark ||
      old.arcs.length != arcs.length ||
      [
        for (var i = 0; i < arcs.length; i++)
          old.arcs[i].fraction != arcs[i].fraction ||
              old.arcs[i].color != arcs[i].color,
      ].any((changed) => changed);
}

class _BudgetRing extends ConsumerWidget {
  const _BudgetRing(this.b, {required this.today, required this.colors});

  final BudgetWithSpend b;
  final DateTime today;
  final _BudgetColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final limit = b.budget.allocated.amount.toDouble();
    final spent = b.spent.amount.toDouble();
    final pct = limit > 0 ? (spent / limit * 100).round() : 0;
    final aside = isPutAsideBudget(b.budget.bucket);

    // Money put aside is never "spending fast": it is done, or so much to go.
    final (String status, Color? statusColor) = aside
        ? (
            spent >= limit
                ? 'Done ✓'
                : '${MoneyFormat.compact(limit - spent)} to go',
            colors.green,
          )
        : switch (budgetPace(spent: spent, limit: limit, now: today)) {
            BudgetPace.over => (
              '${MoneyFormat.compact(spent - limit)} over',
              colors.red,
            ),
            _ when limit > 0 && spent >= limit => ('Used up', null),
            BudgetPace.fast => ('Going fast', colors.fast),
            BudgetPace.onTrack => (
              '${MoneyFormat.compact(limit - spent)} left',
              null,
            ),
          };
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
            color: aside ? colors.green : colors.red,
            track: aside ? colors.greenTrack : colors.redTrack,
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
