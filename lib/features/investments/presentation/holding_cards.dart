import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/design.dart';
import '../../privacy/investment_privacy.dart';
import '../application/investments_providers.dart';
import '../domain/holding_figures.dart';
import '../domain/holding_returns.dart';
import '../domain/investment.dart' show assetLabel;
import '../domain/stock_lots.dart';
import 'holding_row.dart';

/// Holdings as cards, two to a row (R6, Fold parity #41): the value now, the
/// gain, and the return — XIRR once a holding is a year old. Tap one for the
/// same sheet a list row opens. The list stays the default; the choice is
/// kept on this device (`holdings_view.dart`).
class HoldingCards extends ConsumerWidget {
  const HoldingCards({super.key, required this.items, required this.canWrite});

  final List<PortfolioItem> items;
  final bool canWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prices = ref.watch(holdingPricesProvider).value ?? const {};
    final asOf = todayInIndia();
    return LayoutBuilder(
      builder: (context, box) {
        const gap = AppSpacing.md;
        final width = (box.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final item in items)
              SizedBox(
                width: width,
                child: _HoldingCard(
                  item: item,
                  figures: figuresFor(item, prices),
                  ret: itemReturn(item, prices, asOf),
                  canWrite: canWrite,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _HoldingCard extends ConsumerWidget {
  const _HoldingCard({
    required this.item,
    required this.figures,
    required this.ret,
    required this.canWrite,
  });

  final PortfolioItem item;
  final HoldingFigures figures;
  final HoldingReturn? ret;
  final bool canWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final h = figures;
    final m = amountMask(ref);
    final tone = h.up ? context.finance.income : context.finance.expense;
    const tabular = [FontFeature.tabularFigures()];
    final f = ret?.figure;
    return Semantics(
      button: true,
      label: h.name,
      child: Material(
        color: palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              openHoldingDetails(context, ref, item, canWrite: canWrite),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  h.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyStrong.copyWith(color: palette.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  assetLabel(h.asset),
                  style: AppTypography.label.copyWith(
                    color: palette.muted,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  m(plainAmount(h.current, h.currency)),
                  style: AppTypography.title.copyWith(
                    color: palette.ink,
                    fontFeatures: tabular,
                  ),
                ),
                Text(
                  '${m(signedAmount(h.gain, h.currency))}  ${signedPct(h.returnPct)}',
                  style: AppTypography.label.copyWith(
                    color: tone,
                    fontWeight: FontWeight.w600,
                    fontFeatures: tabular,
                  ),
                ),
                if (f != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    xirrLine(ret) ?? 'Since first buy ${f.text}',
                    key: const Key('holding-card-return'),
                    style: AppTypography.label.copyWith(
                      color: palette.muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
