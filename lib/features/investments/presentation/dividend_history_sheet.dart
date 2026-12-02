import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../design/design.dart';
import '../../../navigation/quick_add_entry.dart';
import '../../accounts/application/accounts_providers.dart';
import '../../accounts/domain/account.dart';
import '../../privacy/investment_privacy.dart';
import '../../quick_add/domain/quick_add_draft.dart';
import '../../quick_add/presentation/quick_add_sheet.dart';
import '../domain/dividend_links.dart';
import '../domain/holding_figures.dart';

final _date = DateFormat('d MMM yyyy');
final _month = DateFormat("MMM ''yy");

/// How many dividends the chart shows: the latest, oldest on the left.
const _chartBars = 8;

/// A holding's dividends, chart first: what came in and the yield on what was
/// paid, a bar per dividend to show whether it is paying more or less, then
/// each payment — its date and amount, the rate a share × the shares held
/// that day, and the bank account it reached. The bank's dividend SMS fills
/// it on its own (`dividend_links.dart`); Add dividend is for one it missed
/// (an old dividend, no SMS). Add closes this sheet and opens Quick Add as a
/// Dividend whose note names the holding, so the new one links straight back
/// and is counted once, as income.
Future<void> showDividendHistory(
  BuildContext context, {
  required HoldingFigures figures,
  required DividendTotal? dividends,
  required bool canWrite,
}) async {
  final add = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => ClosesWhenPrivateLocks(
      child: DividendHistorySheet(
        figures: figures,
        dividends: dividends,
        canWrite: canWrite,
      ),
    ),
  );
  if (add == true && context.mounted) {
    await openQuickAdd(
      context,
      kind: QuickAddKind.income,
      prefill: QuickAddPrefill(
        category: 'Dividend',
        note: '${figures.name} dividend',
      ),
    );
  }
}

class DividendHistorySheet extends ConsumerWidget {
  const DividendHistorySheet({
    super.key,
    required this.figures,
    required this.dividends,
    required this.canWrite,
  });

  final HoldingFigures figures;
  final DividendTotal? dividends;
  final bool canWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = figures;
    final d = dividends;
    final palette = context.palette;
    final m = amountMask(ref);
    final income = context.finance.income;
    final total = d?.total ?? 0;
    final count = d?.count ?? 0;
    final muted = AppTypography.label.copyWith(color: palette.muted);
    final accounts = <String, String>{
      for (final a
          in ref.watch(workspaceAccountsProvider).value ??
              const <AccountEntity>[])
        a.id: a.name,
    };
    // Each purchase and the day it says it was bought, for the shares held
    // on each payment date.
    final purchases = [
      for (final l in h.lots)
        (qty: l.qty, bought: statedPurchaseDate(l.record)),
    ];
    final yieldPct = h.invested > 0 && total > 0
        ? '${(total / h.invested * 100).toStringAsFixed(2)}%'
        : null;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          0,
          AppSpacing.screenGutter,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${h.name} dividends',
              style: AppTypography.title.copyWith(color: palette.ink),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text.rich(
              key: const Key('dividend-summary'),
              TextSpan(
                children: [
                  TextSpan(
                    text: '₹${m(plainAmount(total, 'INR'))}',
                    style: AppTypography.bodyStrong.copyWith(color: income),
                  ),
                  TextSpan(
                    text:
                        ' from $count dividend${count == 1 ? '' : 's'}'
                        '${yieldPct == null ? '' : '  •  yield on cost $yieldPct'}',
                    style: muted,
                  ),
                ],
              ),
            ),
            if (d == null || d.entries.isEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              Text(
                'None linked yet. A dividend shows here once its bank SMS '
                'is imported or shared to FinRoot.',
                style: muted,
              ),
            ] else ...[
              const SizedBox(height: AppSpacing.lg),
              _DividendChart(entries: d.entries, mask: m),
              const SectionTitle('Payments'),
              AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.xs,
                ),
                child: Column(
                  children: [
                    for (final (i, e) in d.entries.indexed)
                      _PaymentRow(
                        entry: e,
                        shares: () {
                          final held = sharesHeldOn(e.date, purchases);
                          return held > 0 ? held : h.qty;
                        }(),
                        account:
                            dividendBank(e.description) ??
                            accounts[e.accountId],
                        divider: i > 0,
                        mask: m,
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Text(
              'This phone keeps about the last 180 days; the web lists '
              'every dividend.',
              style: muted,
            ),
            if (canWrite) ...[
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton.icon(
                key: const Key('dividend-add'),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add dividend'),
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A bar per dividend — the latest [_chartBars], oldest on the left — its
/// amount above and its month below, so a rising or falling payout shows at
/// a glance.
class _DividendChart extends StatelessWidget {
  const _DividendChart({required this.entries, required this.mask});

  final String Function(String) mask;
  final List<DividendTxn> entries;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final income = context.finance.income;
    final shown = entries.take(_chartBars).toList().reversed.toList();
    final top = shown.map((e) => e.amount).fold<double>(0, math.max);
    final small = AppTypography.label.copyWith(
      fontSize: 11,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    const barSpace = 96.0;

    return Semantics(
      label:
          'Dividends over time: '
          '${shown.map((e) => '${_month.format(e.date)} ${mask(plainAmount(e.amount, 'INR'))}').join(', ')}',
      excludeSemantics: true,
      child: Column(
        key: const Key('dividend-chart'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: barSpace + 18,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final e in shown)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              mask(plainAmount(e.amount, 'INR')),
                              style: small.copyWith(color: income),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Container(
                            height: top > 0
                                ? math.max(4, e.amount / top * barSpace)
                                : 4,
                            decoration: BoxDecoration(
                              color: income.withValues(alpha: 0.25),
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(4),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: palette.line),
          const SizedBox(height: 4),
          Row(
            children: [
              for (final e in shown)
                Expanded(
                  child: Text(
                    _month.format(e.date),
                    textAlign: TextAlign.center,
                    style: small.copyWith(color: palette.muted),
                  ),
                ),
            ],
          ),
          if (entries.length > _chartBars) ...[
            const SizedBox(height: 4),
            Text(
              'The latest $_chartBars of ${entries.length}',
              style: small.copyWith(color: palette.muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// One payment: date | amount, then "₹4.10 a share × 18 shares" and the bank
/// account it reached.
class _PaymentRow extends StatelessWidget {
  const _PaymentRow({
    required this.entry,
    required this.shares,
    required this.account,
    required this.divider,
    required this.mask,
  });

  final String Function(String) mask;
  final DividendTxn entry;
  final double shares;
  final String? account;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final e = entry;
    final perShare = shares > 0 ? e.amount / shares : null;
    final detail = [
      if (perShare != null)
        '₹${mask(plainAmount(perShare, 'INR'))} a share × '
            '${mask(qtyLabel(shares))} '
            'share${shares == 1 ? '' : 's'}',
      ?account,
    ].join('  •  ');

    return Container(
      decoration: divider
          ? BoxDecoration(
              border: Border(top: BorderSide(color: palette.line)),
            )
          : null,
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _date.format(e.date),
                    style: AppTypography.bodyStrong.copyWith(
                      color: palette.ink,
                    ),
                  ),
                ),
                Text(
                  mask(plainAmount(e.amount, 'INR')),
                  style: AppTypography.bodyStrong.copyWith(
                    color: context.finance.income,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                detail,
                style: AppTypography.label.copyWith(color: palette.muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
