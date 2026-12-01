import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../design/design.dart';
import '../../../navigation/quick_add_entry.dart';
import '../../quick_add/domain/quick_add_draft.dart';
import '../../quick_add/presentation/quick_add_sheet.dart';
import '../domain/dividend_links.dart';
import '../domain/holding_figures.dart';

final _date = DateFormat('d MMM yyyy');

/// A holding's dividends: what came in, per share and as a yield on what was
/// paid, then each payment and where it went. The bank's dividend SMS fills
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
    builder: (_) => DividendHistorySheet(
      figures: figures,
      dividends: dividends,
      canWrite: canWrite,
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

class DividendHistorySheet extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final h = figures;
    final d = dividends;
    final palette = context.palette;
    final income = context.finance.income;
    final total = d?.total ?? 0;
    final muted = AppTypography.label.copyWith(color: palette.muted);
    const tabular = [FontFeature.tabularFigures()];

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
            const SizedBox(height: AppSpacing.lg),
            AppCard(
              child: Row(
                children: [
                  _Figure(
                    label: 'Received',
                    value: plainAmount(total, 'INR'),
                    color: income,
                  ),
                  _Figure(
                    label: 'Per share',
                    value: h.qty > 0 && total > 0
                        ? plainAmount(total / h.qty, 'INR')
                        : '—',
                  ),
                  _Figure(
                    label: 'Yield on cost',
                    value: h.invested > 0 && total > 0
                        ? '${(total / h.invested * 100).toStringAsFixed(2)}%'
                        : '—',
                    end: true,
                  ),
                ],
              ),
            ),
            const SectionTitle('Payments'),
            if (d == null || d.entries.isEmpty)
              Text(
                'None linked yet. A dividend shows here once its bank SMS '
                'is imported or shared to FinRoot.',
                style: muted,
              )
            else
              AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm,
                ),
                child: Column(
                  children: [
                    for (final e in d.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.sm,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 96,
                              child: Text(_date.format(e.date), style: muted),
                            ),
                            Expanded(
                              child: Text(
                                dividendDetail(e.description),
                                style: AppTypography.body.copyWith(
                                  color: palette.ink,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Text(
                              plainAmount(e.amount, 'INR'),
                              style: AppTypography.bodyStrong.copyWith(
                                color: income,
                                fontFeatures: tabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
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

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.value,
    this.color,
    this.end = false,
  });

  final String label;
  final String value;
  final Color? color;
  final bool end;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Expanded(
      child: Column(
        crossAxisAlignment: end
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTypography.label.copyWith(color: palette.muted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppTypography.bodyStrong.copyWith(
              color: color ?? palette.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
