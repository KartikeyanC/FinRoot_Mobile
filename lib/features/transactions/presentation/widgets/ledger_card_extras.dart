import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/failure.dart';
import '../../../../design/design.dart';
import '../../../../domain/constants.dart';
import '../../../accounts/application/accounts_providers.dart';
import '../../../cards/application/card_settings.dart';
import '../../../cards/domain/card_cycle.dart';
import '../../../categories/data/category_settings.dart';
import '../../../categories/domain/category_lists.dart';
import '../../../quick_add/data/custom_categories.dart';
import '../../application/bulk_category.dart';
import '../../application/transactions_providers.dart';
import '../../domain/transaction.dart';

/// The R4 pieces of the ledger (Fold-parity plan, 0.1.47): a credit card's
/// cycle choice, and Category / Bookmark for the ticked rows.

/// This cycle / Last cycle / Any time, under the account banner while the
/// ledger shows one credit card that has a statement day (#33).
class LedgerCardCycleChoice extends ConsumerWidget {
  const LedgerCardCycleChoice({super.key, required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountByIdProvider(accountId));
    final sday = ref.watch(cardDetailsProvider)[accountId]?.statementDay;
    if (account == null || account.type != 'credit' || sday == null) {
      return const SizedBox.shrink();
    }
    final pick = ref.watch(ledgerFilterProvider.select((f) => f.cycle));
    final card = ref.watch(ledgerCardCycleProvider);
    final palette = context.palette;
    final range = card == null
        ? null
        : cycleRange(card.cycle, card.statementDay);
    final year = DateTime.now().year;
    final choice = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FilterPills<LedgerCycle?>(
          options: const [
            FilterPill<LedgerCycle?>(LedgerCycle.thisCycle, 'This cycle'),
            FilterPill<LedgerCycle?>(LedgerCycle.lastCycle, 'Last cycle'),
            FilterPill<LedgerCycle?>(null, 'Any time'),
          ],
          selected: pick,
          onSelected: ref.read(ledgerFilterProvider.notifier).setCycle,
        ),
        if (card != null && range != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${shortDay(range.start, thisYear: year)} – '
            '${shortDay(range.end, thisYear: year)} · '
            '${cycleName(card.cycle)} statement',
            key: const ValueKey('ledger-cycle-dates'),
            style: AppTypography.caption.copyWith(color: palette.muted),
          ),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.screenGutter,
        bottom: AppSpacing.md,
      ),
      child: choice,
    );
  }
}

/// Category and Bookmark for every ticked row (#26), under the selection bar.
class LedgerBulkActions extends ConsumerWidget {
  const LedgerBulkActions({
    super.key,
    required this.selection,
    required this.txns,
  });

  final BulkSelection selection;

  /// The rows on screen, to find the ticked ones.
  final List<TransactionEntity> txns;

  List<TransactionEntity> get _ticked => [
    for (final t in txns)
      if (selection.contains(t.id)) t,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final marked = ref.watch(bookmarkedIdsProvider);
    final ids = selection.ids;
    final allMarked = ids.isNotEmpty && ids.every(marked.contains);
    final none = ids.isEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('ledger-bulk-category'),
              onPressed: none ? null : () => _recategorize(context, ref),
              icon: const Icon(Icons.sell_outlined, size: 18),
              label: const Text('Category'),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('ledger-bulk-bookmark'),
              onPressed: none
                  ? null
                  : () => _bookmark(context, ref, ids, !allMarked),
              icon: Icon(
                allMarked
                    ? Icons.bookmark_remove_outlined
                    : Icons.bookmark_add_outlined,
                size: 18,
              ),
              label: Text(allMarked ? 'Remove bookmarks' : 'Bookmark'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _bookmark(
    BuildContext context,
    WidgetRef ref,
    Set<String> ids,
    bool on,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(cardSettingsWriterProvider).setBookmarked(ids, on);
      messenger.showSnackBar(
        SnackBar(
          content: Text(on ? '${ids.length} bookmarked' : 'Bookmarks removed'),
        ),
      );
      selection.clear();
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.message)));
    }
  }

  Future<void> _recategorize(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ticked = _ticked;
    final kinds = {for (final t in ticked) t.type};
    if (kinds.length != 1 || kinds.first == TxnType.transfer) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Pick only expenses, or only income, to change their category '
            'together.',
          ),
        ),
      );
      return;
    }
    final kind = kinds.first;
    final expense = kind == TxnType.expense;
    final options = visibleCategories(
      {
        ...(expense ? kExpenseCategories : kIncomeCategories),
        ...(expense
            ? ref.read(customExpenseCategoriesProvider).value ?? const []
            : ref.read(customIncomeCategoriesProvider)),
      },
      ref.read(
        hiddenCategoriesProvider(
          expense ? CategoryKind.expense : CategoryKind.income,
        ),
      ),
    );
    final category = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => _CategorySheet(
        title: 'Move ${ticked.length} to',
        options: options,
      ),
    );
    if (category == null) return;
    final editor = ref.read(bulkCategoryEditorProvider);
    var done = 0;
    String? problem;
    for (final t in ticked) {
      try {
        await editor.recategorize(t, category);
        done++;
      } on Failure catch (f) {
        problem ??= f.message;
      }
    }
    if (done > 0) editor.syncSoon();
    final noun = expense
        ? (done == 1 ? 'expense' : 'expenses')
        : (done == 1 ? 'income entry' : 'income entries');
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          problem == null
              ? '$done $noun moved to $category'
              : 'Moved $done of ${ticked.length}. $problem',
        ),
      ),
    );
    if (problem == null) selection.clear();
  }
}

class _CategorySheet extends StatelessWidget {
  const _CategorySheet({required this.title, required this.options});

  final String title;
  final List<String> options;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                AppSpacing.sm,
                AppSpacing.xl,
                AppSpacing.sm,
              ),
              child: Text(title, style: AppTypography.title),
            ),
            for (final c in options)
              ListTile(
                title: Text(c),
                onTap: () => Navigator.pop(context, c),
              ),
          ],
        ),
      ),
    );
  }
}
