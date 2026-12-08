import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/providers.dart';
import '../../../design/design.dart';
import '../../../domain/constants.dart';
import '../../split/presentation/split_state_views.dart';
import '../../transactions/domain/transaction.dart';
import '../application/refunds_providers.dart';
import '../domain/refunds.dart';
import 'refund_match_sheet.dart';
import 'refund_sheets.dart';

/// The Refund Center on one transaction (web RefundMark/RefundBadge):
///   expense  "Will be paid back", or how much has come back so far.
///   income   what this money paid back, or "This paid back an expense".
/// Nothing until the refund tables answer (migration not applied, offline).
class TxnRefundCard extends ConsumerWidget {
  const TxnRefundCard({super.key, required this.txn, required this.canWrite});

  final TransactionEntity txn;
  final bool canWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (txn.type == TxnType.transfer) return const SizedBox.shrink();
    if (!ref.watch(refundsAvailableProvider)) return const SizedBox.shrink();
    final data = ref.watch(refundsProvider).value;
    if (data == null) return const SizedBox.shrink();
    final online = ref.watch(isOnlineProvider);
    final write = canWrite && online;
    final palette = context.palette;
    final t = refundTxnOf(txn);

    Widget card(List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
    Text caption(String s) =>
        Text(s, style: AppTypography.caption.copyWith(color: palette.muted));
    // A row the server hasn't got yet can't be linked to (foreign key).
    final waitForSync = txn.isPending || txn.hasFailedSync;
    const syncFirst = InlineNote(
      'Sync this transaction first, then match it.',
      icon: Icons.schedule_outlined,
    );

    if (txn.type == TxnType.expense) {
      final claim = ref.watch(refundClaimForExpenseProvider(txn.id));
      if (claim == null) {
        if (!write) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: AppSpacing.lg),
          child: waitForSync
              ? syncFirst
              : OutlinedButton.icon(
                  key: const Key('refund-claim'),
                  onPressed: () => showRefundClaimSheet(context, expense: t),
                  icon: const Icon(Icons.undo_rounded),
                  label: const Text('Will be paid back'),
                ),
        );
      }
      final p = claimProgress(claim, data.links);
      final counts = netAmount(t.amount, refundedByTxn(data.links)[txn.id]);
      return card([
        Row(
          children: [
            Icon(Icons.undo_rounded, size: 18, color: context.finance.income),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                p.settled ? 'Paid back' : 'Will be paid back',
                style: AppTypography.bodyStrong.copyWith(color: palette.ink),
              ),
            ),
            Text(
              '${refundMoney(p.received)} of ${refundMoney(p.expected)}',
              style: AppTypography.bodyStrong.copyWith(color: palette.ink),
            ),
          ],
        ),
        RefundProgressBar(received: p.received, expected: p.expected),
        const SizedBox(height: AppSpacing.sm),
        caption(
          [
            if (claim.person != null) 'From ${claim.person}',
            if (claim.groupName != null) claim.groupName!,
            'Counts as ${refundMoney(counts)} in spending',
          ].join(' · '),
        ),
        if (write) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              if (!p.settled)
                FilledButton.tonal(
                  style: refundCompactButton,
                  onPressed: () => showRefundMatchSheet(
                    context,
                    RefundMatchSide.claim(claim, t),
                  ),
                  child: const Text('Match a payment'),
                ),
              OutlinedButton(
                style: refundCompactButton,
                onPressed: () =>
                    showRefundClaimSheet(context, expense: t, claim: claim),
                child: const Text('Edit'),
              ),
            ],
          ),
        ],
      ]);
    }

    // Income: what it paid back.
    final linked = [
      for (final l in data.links)
        if (l.refundTxId == txn.id) l,
    ];
    final anyOpen = data.claims.any((c) => !c.isClosed);
    if (linked.isEmpty) {
      if (!write || !anyOpen) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.lg),
        child: waitForSync
            ? syncFirst
            : OutlinedButton.icon(
                key: const Key('refund-repayment'),
                onPressed: () => showRefundMatchSheet(
                  context,
                  RefundMatchSide.repayment(t),
                ),
                icon: const Icon(Icons.undo_rounded),
                label: const Text('This paid back an expense'),
              ),
      );
    }
    var given = 0;
    for (final l in linked) {
      given += (l.amount * 100).round();
    }
    final expenses = {for (final l in linked) l.expenseId}.length;
    return card([
      Row(
        children: [
          Icon(Icons.undo_rounded, size: 18, color: context.finance.income),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Paid back ${expenses == 1 ? 'an expense' : '$expenses expenses'}',
              style: AppTypography.bodyStrong.copyWith(color: palette.ink),
            ),
          ),
          Text(
            refundMoney(given / 100),
            style: AppTypography.bodyStrong.copyWith(color: palette.ink),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.xs),
      caption(
        'Counts as ${refundMoney(repaymentLeft(t, data.links))} in income.',
      ),
      if (write) ...[
        const SizedBox(height: AppSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            style: refundCompactButton,
            onPressed: () =>
                showRefundMatchSheet(context, RefundMatchSide.repayment(t)),
            child: const Text('Change'),
          ),
        ),
      ],
    ]);
  }
}
