import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/failure.dart';
import '../../../../design/design.dart';
import '../../../../domain/constants.dart';
import '../../../accounts/application/accounts_providers.dart';
import '../../../cards/application/card_settings.dart';
import '../../../cards/domain/card_cycle.dart';
import '../../domain/transaction.dart';

/// Bookmark / Bookmarked on a transaction's detail (R4, #23). Bookmarks are
/// the workspace's (`bookmarked_transactions`), shared with the website.
class TxnBookmarkButton extends ConsumerWidget {
  const TxnBookmarkButton({
    super.key,
    required this.txnId,
    required this.canWrite,
  });

  final String txnId;
  final bool canWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(bookmarkedIdsProvider).contains(txnId);
    final palette = context.palette;
    return Semantics(
      toggled: on,
      child: TextButton.icon(
        key: const ValueKey('txn-bookmark'),
        onPressed: canWrite
            ? () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  await ref.read(cardSettingsWriterProvider).setBookmarked([
                    txnId,
                  ], !on);
                } on Failure catch (f) {
                  messenger.showSnackBar(SnackBar(content: Text(f.message)));
                }
              }
            : null,
        style: TextButton.styleFrom(
          foregroundColor: on ? palette.accent : palette.muted,
        ),
        icon: Icon(
          on ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
          size: 20,
        ),
        label: Text(on ? 'Bookmarked' : 'Bookmark'),
      ),
    );
  }
}

/// "Counts in": which statement a spend on a credit card with a statement
/// day is counted in (R4, #25). Saved at once in `card_cycle_moves`; it
/// changes the card's cycle totals only.
class TxnCycleRow extends ConsumerWidget {
  const TxnCycleRow({super.key, required this.txn, required this.canWrite});

  final TransactionEntity txn;
  final bool canWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cardId = txn.accountId;
    if (txn.type == TxnType.transfer || cardId == null) {
      return const SizedBox.shrink();
    }
    final account = ref.watch(accountByIdProvider(cardId));
    final sday = ref.watch(cardDetailsProvider)[cardId]?.statementDay;
    if (account == null || account.type != 'credit' || sday == null) {
      return const SizedBox.shrink();
    }
    final palette = context.palette;
    final day = localDay(txn.occurredAt);
    final moves = ref.watch(cycleMovesProvider);
    final current = txnCycle(txn.id, day, sday, moves);
    final own = cycleOf(day, sday);
    final choices = cycleChoices(day, sday);
    if (!choices.contains(current)) choices.add(current);
    String label(String c) =>
        '${cycleName(c)} statement${c == own ? ' (by its date)' : ''}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 104,
                child: Text(
                  'Counts in',
                  style: AppTypography.body.copyWith(color: palette.muted),
                ),
              ),
              Expanded(
                child: canWrite
                    ? DropdownButton<String>(
                        key: const ValueKey('txn-counts-in'),
                        value: current,
                        isExpanded: true,
                        isDense: true,
                        underline: const SizedBox.shrink(),
                        items: [
                          for (final c in choices)
                            DropdownMenuItem(value: c, child: Text(label(c))),
                        ],
                        onChanged: (c) async {
                          if (c == null || c == current) return;
                          final messenger = ScaffoldMessenger.of(context);
                          try {
                            await ref
                                .read(cardSettingsWriterProvider)
                                .moveToCycle(txn.id, day, sday, c);
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Counted in the ${cycleName(c)} statement',
                                ),
                              ),
                            );
                          } on Failure catch (f) {
                            messenger.showSnackBar(
                              SnackBar(content: Text(f.message)),
                            );
                          }
                        },
                      )
                    : Text(
                        label(current),
                        style: AppTypography.bodyStrong.copyWith(
                          color: palette.ink,
                        ),
                      ),
              ),
            ],
          ),
          if (canWrite)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                'If your bank billed this in another cycle, pick it here. '
                "It changes the card's cycle totals only.",
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
            ),
        ],
      ),
    );
  }
}
