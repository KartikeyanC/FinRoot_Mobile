import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../../privacy/investment_privacy.dart';
import '../application/investments_providers.dart';
import '../application/returns_providers.dart';
import '../domain/holding_returns.dart';
import '../domain/returns.dart';
import '../domain/stock_lots.dart';

/// Returns on the holdings shown (R6, Fold parity #39–#41): your XIRR beside
/// the same money in the Nifty 50 on the same days, the best and worst
/// holdings, and twelve months of buys and sells. Follows the type tab, so
/// "Mutual Funds" shows the funds' return. Renders nothing when no holding
/// has a buy date.
class ReturnsCard extends ConsumerWidget {
  const ReturnsCard({super.key, required this.items});

  final List<PortfolioItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prices = ref.watch(holdingPricesProvider).value ?? const {};
    final series = ref.watch(nifty50SeriesProvider).value;
    final live = ref.watch(nifty50LiveProvider).value;
    final asOf = todayInIndia();
    final holdings = [for (final i in items) ?itemReturn(i, prices, asOf)];
    final all = portfolioReturns(holdings, series, asOf, live: live);
    final yours = all.comparison.yours;
    if (yours == null) return const SizedBox.shrink();

    final palette = context.palette;
    final m = amountMask(ref);
    final index = all.comparison.index;
    final label = AppTypography.label.copyWith(color: palette.muted);
    const tabular = [FontFeature.tabularFigures()];
    Color tone(double pct) =>
        pct >= 0 ? context.finance.income : context.finance.expense;

    Widget figure(String name, ReturnFigure? f, Key key) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: label),
        const SizedBox(height: 4),
        Text(
          f?.text ?? '—',
          key: key,
          style: AppTypography.title.copyWith(
            color: f == null ? palette.muted : tone(f.pct),
            fontFeatures: tabular,
          ),
        ),
      ],
    );

    final ranked = [
      for (final h in holdings)
        if (h.figure != null) Ranked(h.name, h.figure!),
    ];
    final picks = ranked.length >= 2 ? bestAndWorst(ranked) : null;

    String? versus;
    if (index != null && index.kind == yours.kind) {
      final gap = yours.pct - index.pct;
      versus = gap.abs() < 0.005
          ? 'Level with the Nifty 50.'
          : '${gap > 0 ? 'Ahead of' : 'Behind'} the Nifty 50 by '
                '${gap.abs().toStringAsFixed(2)} points.';
    }

    return AppCard(
      key: const Key('returns-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Returns',
            style: AppTypography.bodyStrong.copyWith(color: palette.ink),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: figure(
                  yours.kind == ReturnKind.xirr ? 'Your XIRR' : 'Your return',
                  yours,
                  const Key('returns-yours'),
                ),
              ),
              Expanded(
                child: figure(
                  'Nifty 50, same days',
                  index,
                  const Key('returns-index'),
                ),
              ),
            ],
          ),
          if (versus != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              versus,
              style: AppTypography.body.copyWith(color: palette.ink),
            ),
          ],
          if (all.comparison.indexValue != null)
            Text(
              'The same money in the Nifty 50 would be worth '
              '${m(MoneyFormat.compact(all.comparison.indexValue!))} '
              '(yours: ${m(MoneyFormat.compact(all.current))}).',
              style: label,
            ),
          if (all.counted < all.total)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                '${all.counted} of ${all.total} holdings have buy dates; '
                'the rest are left out.',
                style: label,
              ),
            ),
          if (all.anyEstimated)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                'SIPs added by hand are estimated as one equal instalment a month.',
                style: label,
              ),
            ),
          if (picks != null) ...[
            Divider(height: AppSpacing.xl, color: palette.line),
            _Ranks(title: 'Best', items: picks.best, tone: tone),
            if (picks.worst.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              _Ranks(title: 'Worst', items: picks.worst, tone: tone),
            ],
          ],
          if (all.monthly.any((f) => f.bought > 0 || f.sold > 0)) ...[
            Divider(height: AppSpacing.xl, color: palette.line),
            Text('Bought and sold, last 12 months', style: label),
            const SizedBox(height: AppSpacing.sm),
            _MonthBars(months: all.monthly),
          ],
        ],
      ),
    );
  }
}

class _Ranks extends StatelessWidget {
  const _Ranks({required this.title, required this.items, required this.tone});
  final String title;
  final List<Ranked> items;
  final Color Function(double) tone;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: AppTypography.label.copyWith(
            color: palette.muted,
            fontWeight: FontWeight.w600,
          ),
        ),
        for (final r in items)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    r.id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body.copyWith(color: palette.ink),
                  ),
                ),
                Text(
                  r.figure.text,
                  style: AppTypography.body.copyWith(
                    color: tone(r.figure.pct),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Twelve pairs of bars: bought (up, accent) and sold (red), one month each.
class _MonthBars extends StatelessWidget {
  const _MonthBars({required this.months});
  final List<MonthFlow> months;

  static const _names = [
    'J',
    'F',
    'M',
    'A',
    'M',
    'J',
    'J',
    'A',
    'S',
    'O',
    'N',
    'D',
  ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final top = months.fold<double>(
      0,
      (s, f) => math.max(s, math.max(f.bought, f.sold)),
    );
    const height = 64.0;
    double h(double v) =>
        top <= 0 || v <= 0 ? 0 : math.max(2, v / top * height);
    return Semantics(
      label: 'Bought and sold each month',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final f in months)
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: height,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _bar(h(f.bought), palette.accent),
                        const SizedBox(width: 2),
                        _bar(h(f.sold), context.finance.expense),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _names[int.parse(f.month.substring(5)) - 1],
                    style: AppTypography.label.copyWith(
                      color: palette.muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _bar(double h, Color c) => Container(
    width: 6,
    height: h,
    decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
  );
}
