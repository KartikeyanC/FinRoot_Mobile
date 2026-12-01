import 'package:flutter/material.dart';

import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../domain/holdings_import.dart';

/// How each header the importer understood was read, for the preview:
/// "Instrument → symbol · Qty. → quantity · Avg. cost → buy price".
String columnsReadText(List<(String, HoldingColumn)> columns) =>
    [for (final (header, meaning) in columns) '$header → ${_meaning[meaning]}']
        .join(' · ');

const _meaning = {
  HoldingColumn.symbol: 'symbol',
  HoldingColumn.name: 'name',
  HoldingColumn.isin: 'ISIN',
  HoldingColumn.exchange: 'exchange',
  HoldingColumn.date: 'buy date',
  HoldingColumn.action: 'buy / sell',
  HoldingColumn.kind: 'stock or fund',
  HoldingColumn.quantity: 'quantity',
  HoldingColumn.price: 'buy price',
  HoldingColumn.ltp: 'price now',
  HoldingColumn.invested: 'invested',
  HoldingColumn.value: 'value now',
};

String _qty(double v) =>
    v == v.truncateToDouble() ? v.toInt().toString() : v.toStringAsFixed(3);

/// One holding in the import preview: tick to keep, name and ticker, how
/// many at what average, what was invested and what it is worth.
class HoldingPreviewRow extends StatelessWidget {
  const HoldingPreviewRow({
    super.key,
    required this.holding,
    required this.on,
    required this.onToggle,
  });
  final ImportedHolding holding;
  final bool on;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final finance = context.finance;
    final h = holding;
    final gain = h.current - h.invested;
    final what = h.isFund ? 'Mutual fund' : (h.ticker ?? 'Stock');
    return Opacity(
      opacity: on ? 1 : 0.45,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              Checkbox(value: on, onChanged: (_) => onToggle()),
              IconTile(
                icon: h.isFund ? Icons.pie_chart_outline : Icons.show_chart,
                size: 36,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      h.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$what · ${_qty(h.qty)} × '
                      '${MoneyFormat.money(h.avg)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.label.copyWith(color: palette.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    MoneyFormat.money(h.current),
                    style: AppTypography.bodyStrong.copyWith(
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${gain < 0 ? '-' : '+'}${MoneyFormat.money(gain.abs())}',
                    style: AppTypography.label.copyWith(
                      color: gain < 0 ? finance.expense : finance.income,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Which broker the holdings are filed under (the web's list).
Future<String?> pickHoldingsBroker(BuildContext context, String current) =>
    showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final b in kHoldingBrokers)
              ListTile(
                title: Text(b),
                trailing: b == current ? const Icon(Icons.check_rounded) : null,
                onTap: () => Navigator.of(c).pop(b),
              ),
          ],
        ),
      ),
    );
