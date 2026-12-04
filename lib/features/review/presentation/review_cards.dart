import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/time/relative_time.dart';
import '../../../design/design.dart';
import '../../../domain/constants.dart';
import '../../merchants/domain/clean.dart';
import '../../payment_capture/domain/detected_payment.dart';
import '../../transactions/domain/transaction.dart';
import '../../transactions/presentation/widgets/txn_words.dart';

/// "Uber", "Paid to Ravi": the payee as a person reads it, else the category.
String reviewTitle(TransactionEntity t) {
  final payee = cleanPayee(t.note.text).payee;
  return payee.isNotEmpty ? payee : t.title;
}

/// "Looks like a duplicate of ₹385 Uber on 3 Dec — keep both?"
String duplicateLine(TransactionEntity of) =>
    'Looks like a duplicate of ${of.amount.format()} ${reviewTitle(of)} on '
    '${DateFormat('d MMM').format(of.occurredAt.toLocal())} — keep both?';

/// One row waiting in To review. Swipe right to confirm, left to delete.
class PendingRowCard extends StatelessWidget {
  const PendingRowCard({
    super.key,
    required this.txn,
    required this.canWrite,
    this.duplicateOf,
    this.onConfirm,
    this.onEdit,
    this.onDelete,
  });

  final TransactionEntity txn;
  final bool canWrite;
  final TransactionEntity? duplicateOf;
  final VoidCallback? onConfirm;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final muted = t.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final when = DateFormat('d MMM yyyy').format(txn.occurredAt.toLocal());

    final card = AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TxnLeading(txn),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      reviewTitle(txn),
                      style: AppTypography.bodyStrong.copyWith(
                        color: context.palette.ink,
                        fontSize: 15,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text('${txn.category} · $when', style: muted),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AmountText.money(txn.amount, type: txn.type),
            ],
          ),
          if (duplicateOf case final d?) ...[
            const SizedBox(height: AppSpacing.md),
            _Notice(text: duplicateLine(d)),
          ],
          if (canWrite) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                IconButton(
                  key: Key('review-delete-${txn.id}'),
                  tooltip: duplicateOf != null ? 'Delete this one' : 'Delete',
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: OutlinedButton(
                    key: Key('review-edit-${txn.id}'),
                    onPressed: onEdit,
                    child: const Text('Edit'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: FilledButton(
                    key: Key('review-confirm-${txn.id}'),
                    onPressed: onConfirm,
                    child: Text(duplicateOf != null ? 'Keep both' : 'Confirm'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
    if (!canWrite) return card;
    return _Swipe(
      id: 'row-${txn.id}',
      rightLabel: 'Confirm',
      leftLabel: 'Delete',
      onRight: onConfirm,
      onLeft: onDelete,
      child: card,
    );
  }
}

/// A payment noticed on this phone, not saved yet. Swipe right to confirm
/// it as it is, left to ignore it.
class DetectedReviewCard extends StatelessWidget {
  const DetectedReviewCard({
    super.key,
    required this.payment,
    required this.canWrite,
    required this.alreadyRecorded,
    this.onConfirm,
    this.onChange,
    this.onIgnore,
  });

  final DetectedPayment payment;
  final bool canWrite;
  final bool alreadyRecorded;
  final VoidCallback? onConfirm;
  final VoidCallback? onChange;
  final VoidCallback? onIgnore;

  @override
  Widget build(BuildContext context) {
    final p = payment;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final type = p.isPaid ? TxnType.expense : TxnType.income;
    final muted = t.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final when =
        '${RelativeTime.dayLabel(p.occurredAt)}, '
        '${DateFormat.jm().format(p.occurredAt)}';

    final card = AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TxnLeading(
                TransactionEntity(
                  id: p.id,
                  type: type,
                  amount: p.amount,
                  category: '',
                  occurredAt: p.occurredAt,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.headline,
                      style: AppTypography.bodyStrong.copyWith(
                        color: context.palette.ink,
                        fontSize: 15,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text('${p.sources.join(' + ')} · $when', style: muted),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AmountText.money(p.amount, type: type),
            ],
          ),
          if (alreadyRecorded) ...[
            const SizedBox(height: AppSpacing.md),
            _Notice(
              text:
                  'Looks already added — a ${type.name} of the same amount '
                  'is in your ledger around this time.',
            ),
          ],
          if (canWrite) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: Key('detected-ignore-${p.id}'),
                    onPressed: onIgnore,
                    child: const Text('Ignore'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: OutlinedButton(
                    key: Key('detected-change-${p.id}'),
                    onPressed: onChange,
                    child: const Text('Change'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: FilledButton(
                    key: Key('detected-confirm-${p.id}'),
                    onPressed: onConfirm,
                    child: const Text('Confirm'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
    if (!canWrite) return card;
    return _Swipe(
      id: 'detected-${p.id}',
      rightLabel: 'Confirm',
      leftLabel: 'Ignore',
      onRight: onConfirm,
      onLeft: onIgnore,
      child: card,
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: AppRadius.field,
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 16, color: scheme.onTertiaryContainer),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: AppTypography.label.copyWith(
                color: scheme.onTertiaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Swipe right for the main action, left for the other one. The card does
/// not leave by itself: the list drops it once the action has happened, so
/// a failed Confirm leaves it where it was.
class _Swipe extends StatelessWidget {
  const _Swipe({
    required this.id,
    required this.rightLabel,
    required this.leftLabel,
    required this.child,
    this.onRight,
    this.onLeft,
  });

  final String id;
  final String rightLabel;
  final String leftLabel;
  final VoidCallback? onRight;
  final VoidCallback? onLeft;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget bg(String label, IconData icon, Color color, Alignment align) =>
        Container(
          alignment: align,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          decoration: BoxDecoration(color: color, borderRadius: AppRadius.card),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: scheme.onPrimary),
              const SizedBox(width: AppSpacing.sm),
              Text(label, style: TextStyle(color: scheme.onPrimary)),
            ],
          ),
        );
    return Dismissible(
      key: ValueKey(id),
      background: bg(
        rightLabel,
        Icons.check_rounded,
        scheme.primary,
        Alignment.centerLeft,
      ),
      secondaryBackground: bg(
        leftLabel,
        Icons.close_rounded,
        scheme.error,
        Alignment.centerRight,
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          onRight?.call();
        } else {
          onLeft?.call();
        }
        return false;
      },
      child: child,
    );
  }
}
