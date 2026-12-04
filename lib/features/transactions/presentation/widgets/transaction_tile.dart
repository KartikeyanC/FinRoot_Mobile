import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/time/relative_time.dart';
import '../../../../core/widgets/date_time_field.dart';
import '../../../../design/design.dart';
import '../../../../domain/constants.dart';
import '../../../privacy/income_privacy.dart';
import '../../domain/transaction.dart';
import 'txn_words.dart';

/// One transaction row: category tile, title, muted meta line, amount and (when
/// not yet synced) a sync pill at the right. The Home feed, search and the
/// ledger all use it; it takes a plain [TransactionEntity] and owns no data
/// logic.
class TransactionTile extends StatelessWidget {
  const TransactionTile(
    this.txn, {
    super.key,
    this.onTap,
    this.showDay = true,
    this.card = false,
    this.selected = false,
  });

  final TransactionEntity txn;
  final VoidCallback? onTap;

  /// Show the day label in the subtitle. The ledger, which groups by day, turns
  /// this off.
  final bool showDay;

  /// Render as a standalone [ListRow] card (the ledger and tracker detail).
  /// Off for callers that already sit inside a card.
  final bool card;

  /// Highlights the row (tablet two-pane selection).
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final trailing = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (txn.type == TxnType.income)
          Consumer(
            builder: (context, ref, _) =>
                ref.watch(incomePrivacyProvider).masked
                ? Text(
                    kIncomeMask,
                    style: AppTypography.bodyStrong.copyWith(
                      color: context.finance.income,
                    ),
                  )
                : AmountText.money(txn.amount, type: txn.type),
          )
        else
          AmountText.money(txn.amount, type: txn.type),
        if (txn.isPending || txn.hasFailedSync) ...[
          const SizedBox(height: 4),
          TxnSyncPill(failed: txn.hasFailedSync),
        ] else if (txn.needsReview) ...[
          const SizedBox(height: 6),
          const TxnReviewDot(),
        ],
      ],
    );

    if (card) {
      final palette = context.palette;
      return MergeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: AppRadius.card,
            border: selected
                ? Border.all(color: palette.accent, width: 1.5)
                : null,
          ),
          child: ListRow(
            leading: TxnLeading(txn, size: 44),
            title: txn.title,
            subtitle: _subtitle(),
            trailing: trailing,
            onTap: onTap,
          ),
        ),
      );
    }

    final palette = context.palette;
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Row(
              children: [
                TxnLeading(txn),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        txn.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyStrong.copyWith(
                          color: palette.ink,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _subtitle(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label.copyWith(
                          color: palette.muted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _subtitle() {
    final parts = <String>[
      ...txnFacts(txn),
      if (showDay) RelativeTime.dayLabel(txn.occurredAt),
      DateTimeField.formatTime(txn.occurredAt).toLowerCase(),
    ];
    return parts.isEmpty ? txn.type.name : parts.join(' · ');
  }
}

/// The small dot on a row waiting in To review (imported, not checked yet).
class TxnReviewDot extends StatelessWidget {
  const TxnReviewDot({super.key});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'To review',
    child: Semantics(
      label: 'To review',
      child: Container(
        key: const Key('review-dot'),
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: context.palette.accent,
          shape: BoxShape.circle,
        ),
      ),
    ),
  );
}

/// "Pending" / "Not synced" — shown on a row whose change has not reached
/// the server yet.
class TxnSyncPill extends StatelessWidget {
  const TxnSyncPill({super.key, required this.failed});
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return StatusPill(
      failed ? 'Not synced' : 'Pending',
      icon: failed ? Icons.sync_problem_rounded : Icons.schedule_rounded,
      background: failed
          ? (dark ? AppColors.coralDark : AppColors.coralLight)
          : (dark ? AppColors.butterDark : AppColors.butterLight),
      foreground: failed
          ? (dark ? AppColors.coralFgDark : AppColors.coralFgLight)
          : (dark ? AppColors.butterFgDark : AppColors.butterFgLight),
    );
  }
}
