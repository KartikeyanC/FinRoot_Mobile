import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../../accounts/application/accounts_providers.dart';
import '../../quick_add/application/quick_add_controller.dart';
import '../../quick_add/domain/quick_add_draft.dart';
import '../../transactions/domain/transaction.dart';
import '../../transactions/presentation/transaction_detail_sheet.dart';
import '../../transactions/presentation/widgets/transaction_tile.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/merchant_providers.dart';

/// What the Transactions ledger shows above its rows (R2): the offer to turn
/// probable moves between your own accounts into transfers (#15), and this
/// year's hidden bank charges (#16). Each shows only when there is something.
class LedgerMerchantCards extends ConsumerWidget {
  const LedgerMerchantCards({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(ownTransferOffersProvider);
    final charges = ref.watch(hiddenChargesProvider).value;
    final hasCharges = charges != null && charges.count > 0;
    if (offers.isEmpty && !hasCharges) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (offers.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: InfoPill(
                key: const Key('own-transfers-banner'),
                icon: Icons.swap_horiz_rounded,
                text: offers.length == 1
                    ? '1 payment looks like a move between your own accounts'
                    : '${offers.length} payments look like moves between '
                          'your own accounts',
                detail: 'Review',
                onTap: () => showOwnTransfersSheet(context),
              ),
            ),
          if (hasCharges)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: InfoPill(
                key: const Key('hidden-charges-row'),
                icon: Icons.receipt_long_outlined,
                text:
                    'Hidden charges this year: '
                    '${MoneyFormat.money(charges.total)} in ${charges.count} '
                    '${charges.count == 1 ? 'charge' : 'charges'}',
                detail: 'View',
                onTap: () => showHiddenChargesSheet(context),
              ),
            ),
        ],
      ),
    );
  }
}

/// The probable own-account moves, each with "Make it a transfer" and "Not a
/// transfer".
Future<void> showOwnTransfersSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _OwnTransfersSheet(),
    );

class _OwnTransfersSheet extends ConsumerStatefulWidget {
  const _OwnTransfersSheet();

  @override
  ConsumerState<_OwnTransfersSheet> createState() => _OwnTransfersSheetState();
}

class _OwnTransfersSheetState extends ConsumerState<_OwnTransfersSheet> {
  final _busy = <String>{};

  Future<void> _makeTransfer(OwnTransferOffer o) async {
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(quickAddControllerProvider);
    setState(() => _busy.add(o.out.id));
    try {
      // The app's own transfer shape: the expense row becomes the transfer
      // (from its account to the income's), and the income row goes.
      await controller.submit(
        kind: QuickAddKind.transfer,
        amount: o.out.amount,
        occurredAt: o.out.occurredAt,
        note: o.out.note.text,
        fromAccountId: o.out.accountId,
        toAccountId: o.into.accountId,
        editingId: o.out.id,
      );
      await controller.deleteTransaction(o.into.id);
      messenger.showSnackBar(
        const SnackBar(content: Text('Made it a transfer')),
      );
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.message)));
    } finally {
      if (mounted) setState(() => _busy.remove(o.out.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final offers = ref.watch(ownTransferOffersProvider);
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? true;
    final palette = context.palette;
    final day = DateFormat('d MMM');
    String account(String? id) =>
        (id == null ? null : ref.watch(accountByIdProvider(id))?.name) ??
        'Account';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xs,
        AppSpacing.xl,
        AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Moves between your accounts?',
            style: AppTypography.title.copyWith(color: palette.ink),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Money left one of your accounts and the same amount arrived in '
            'another within three days. A transfer is left out of your '
            'spending and income.',
            style: AppTypography.label.copyWith(color: palette.muted),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (offers.isEmpty)
            Text(
              'Nothing left to review.',
              style: AppTypography.body.copyWith(color: palette.muted),
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final o in offers)
                  Padding(
                    key: ValueKey('own-transfer-${o.out.id}'),
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '${MoneyFormat.money(o.out.amount.amount.toDouble())}'
                            ' · ${account(o.out.accountId)} → '
                            '${account(o.into.accountId)}',
                            style: AppTypography.bodyStrong.copyWith(
                              color: palette.ink,
                            ),
                          ),
                          Text(
                            'Out ${day.format(o.out.occurredAt.toLocal())}'
                            '${o.out.note.text.isEmpty ? '' : ' (${o.out.note.text})'}'
                            ' · in ${day.format(o.into.occurredAt.toLocal())}'
                            '${o.into.note.text.isEmpty ? '' : ' (${o.into.note.text})'}',
                            style: AppTypography.label.copyWith(
                              color: palette.muted,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.sm,
                            children: [
                              if (canWrite)
                                FilledButton(
                                  key: ValueKey('make-transfer-${o.out.id}'),
                                  onPressed: _busy.contains(o.out.id)
                                      ? null
                                      : () => _makeTransfer(o),
                                  child: const Text('Make it a transfer'),
                                ),
                              OutlinedButton(
                                key: ValueKey('not-transfer-${o.out.id}'),
                                onPressed: () => ref
                                    .read(notTransfersProvider.notifier)
                                    .dismiss(o.pair),
                                child: const Text('Not a transfer'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// This year's bank charges, newest first.
Future<void> showHiddenChargesSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _HiddenChargesSheet(),
    );

class _HiddenChargesSheet extends ConsumerWidget {
  const _HiddenChargesSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final charges = ref.watch(hiddenChargesProvider).value;
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xs,
        AppSpacing.xl,
        AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Hidden charges this year',
            style: AppTypography.title.copyWith(color: palette.ink),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            charges == null || charges.count == 0
                ? 'No bank charges this year.'
                : '${MoneyFormat.money(charges.total)} in ${charges.count} '
                      '${charges.count == 1 ? 'charge' : 'charges'}: SMS '
                      'alerts, card fees, minimum-balance and late fees, '
                      'filed under Bank Charges or worded like one.',
            style: AppTypography.label.copyWith(color: palette.muted),
          ),
          const SizedBox(height: AppSpacing.md),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final t in charges?.rows ?? const <TransactionEntity>[])
                  TransactionTile(
                    t,
                    onTap: () => openTransactionDetail(context, t.id),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
