import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/platform/iphone.dart';
import '../../../design/design.dart';
import '../../../navigation/destinations.dart';
import '../../../navigation/quick_add_entry.dart';
import '../../accounts/application/accounts_providers.dart';
import '../../accounts/domain/account.dart';
import '../../accounts/presentation/account_details_screen.dart';
import '../../accounts/presentation/account_form_sheet.dart';
import '../../credit/presentation/credit_screen.dart';
import '../../debts/debts.dart';
import '../../quick_add/domain/quick_add_draft.dart';
import '../../quick_add/presentation/quick_add_sheet.dart';
import '../../transactions/application/transactions_providers.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../../upi_pay/application/upi_providers.dart';
import '../../upi_pay/data/upi_gateway.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/card_settings.dart';
import '../domain/card_bill.dart';
import '../domain/card_cycle.dart';
import '../domain/card_summary.dart';
import 'card_alerts_section.dart';

/// The cached transactions a card tile reads: the months around this cycle
/// and the last, with room for spends moved one cycle either way (#25).
final cardTransactionsProvider = StreamProvider<List<TransactionEntity>>((ref) {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return Stream.value(const <TransactionEntity>[]);
  final now = DateTime.now();
  return ref
      .watch(transactionsRepositoryProvider)
      .watchBetween(
        tenantId,
        from: DateTime(now.year, now.month - 3),
        toExclusive: DateTime(now.year, now.month + 2),
      );
}, name: 'cardTransactions');

/// More → Cards (R4, #32): every open credit card with what it spent this
/// cycle and last, what it owes against its limit, the statement date and
/// the next due date, its last bill, Pay by UPI and Record a payment. Then
/// the credit score (R10), the workspace's loans and EMIs, and the closed
/// cards, folded away. The web's twin is the Cards page. With card
/// alerts switched on (R5), also "Card alerts by email" and the statements
/// that arrived by mail.
class CardsScreen extends ConsumerWidget {
  const CardsScreen({super.key, this.now = DateTime.now});

  static const route = '/cards';

  /// "Today" for cycles and due dates; tests fix it.
  final DateTime Function() now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts =
        ref.watch(workspaceAccountsProvider).value ?? const <AccountEntity>[];
    final balances = ref.watch(accountBalancesProvider);
    final closed = ref.watch(closedAccountsProvider);
    final details = ref.watch(cardDetailsProvider);
    final dues = ref.watch(cardDuesProvider);
    final moves = ref.watch(cycleMovesProvider);
    final txns =
        ref.watch(cardTransactionsProvider).value ??
        const <TransactionEntity>[];
    final debts = [
      for (final d in ref.watch(debtsProvider).value ?? const <Debt>[])
        if (!d.isClosed) d,
    ];
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? false;
    final today = now();

    final cards = [
      for (final a in accounts)
        if (a.type == 'credit') a,
    ];
    final open = [
      for (final c in cards)
        if (!closed.containsKey(c.id)) c,
    ];
    final shut = [
      for (final c in cards)
        if (closed.containsKey(c.id)) c,
    ];
    double balanceOf(String id) => balances[id]?.amount.toDouble() ?? 0;
    final summaries = {
      for (final c in open)
        c.id: cardSummary(
          cardId: c.id,
          balance: balanceOf(c.id),
          details: details[c.id],
          dueDay: dues[c.id]?.day,
          txns: txns,
          moves: moves,
          today: today,
        ),
    };
    final owed = summaries.values.fold<double>(0, (s, c) => s + c.owed);

    return AppPage(
      title: 'Cards',
      subtitle: open.isEmpty
          ? 'Credit cards, loans and EMIs'
          : '${open.length} ${open.length == 1 ? 'card' : 'cards'} · '
                '${MoneyFormat.money(owed)} owed',
      body: ListView(
        padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: 96),
        children: [
          if (open.isEmpty)
            CardEmpty(
              icon: Icons.credit_card_outlined,
              title: 'No credit cards yet',
              message:
                  'Add a credit card account to see its spending this '
                  'cycle, its limit and when the bill is due.',
              actionLabel: canWrite ? 'Add a card' : null,
              onAction: canWrite
                  ? () => openAccountForm(context, type: 'credit')
                  : null,
            )
          else
            for (final c in open)
              _CardTile(
                card: c,
                summary: summaries[c.id]!,
                hasStatementDay: details[c.id]?.statementDay != null,
                canWrite: canWrite,
                thisYear: today.year,
              ),
          // R5: card alerts by email and the statements they bring. Both
          // render nothing while the feature is off.
          CardAlertsEntry(gapAbove: open.isEmpty),
          CardStatementsSection(thisYear: today.year),
          // R10: the credit score, above the loans, as Fold shows them.
          const SectionTitle('Credit score'),
          CreditScoreRow(onOpen: () => context.push(CreditScreen.route)),
          if (debts.isNotEmpty) ...[
            const SectionTitle('Loans and EMIs'),
            for (final d in debts) _DebtRow(debt: d, thisYear: today.year),
          ],
          if (shut.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            _ClosedCards(
              cards: shut,
              closed: closed,
              owedOf: (id) => balanceOf(id) < 0 ? -balanceOf(id) : 0,
            ),
          ],
        ],
      ),
    );
  }
}

class _CardTile extends ConsumerWidget {
  const _CardTile({
    required this.card,
    required this.summary,
    required this.hasStatementDay,
    required this.canWrite,
    required this.thisYear,
  });

  final AccountEntity card;
  final CardSummary summary;
  final bool hasStatementDay;
  final bool canWrite;
  final int thisYear;

  /// The card's spends in this cycle (or, with no statement day, all of
  /// them) on the ledger.
  void _openLedger(BuildContext context, WidgetRef ref) {
    final filter = ref.read(ledgerFilterProvider.notifier)
      ..clear()
      ..setAccount(card.id);
    if (hasStatementDay) filter.setCycle(LedgerCycle.thisCycle);
    context.go(AppDestination.transactions.path);
  }

  CardBill get _bill => cardBill(
    lastCycle: summary.lastCycle,
    lastSpent: summary.lastSpent,
    paid: summary.paid,
  );

  /// "HDFC Regalia bill · Nov 2026" (no month without a statement).
  String get _billNote {
    final cycle = summary.lastCycle;
    return cycle == null || _bill.status == 'none'
        ? '${card.name} bill'
        : '${card.name} bill · ${cycleName(cycle)}';
  }

  /// Record a payment: a transfer from a bank account into the card.
  void _recordPayment(BuildContext context, {double? amount, String? note}) {
    final a = amount ?? (summary.owed > 0 ? summary.owed : null);
    openQuickAdd(
      context,
      kind: QuickAddKind.transfer,
      prefill: QuickAddPrefill(
        toAccountId: card.id,
        amount: a != null ? Money.parse(a.toStringAsFixed(2)) : null,
        note: note,
        paymentMode: note != null ? 'UPI' : null,
      ),
    );
  }

  /// Pay by UPI (R10): the card's bill-pay UPI ID (asked for once and saved),
  /// the UPI app, then "Did the payment go through?" — Yes records it.
  Future<void> _payByUpi(BuildContext context, WidgetRef ref) async {
    var upiId = ref.read(cardBillPayProvider)[card.id];
    if (upiId == null) {
      upiId = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (_) => CardUpiSheet(cardName: card.name),
      );
      if (upiId == null || !context.mounted) return;
      try {
        await ref.read(cardSettingsWriterProvider).setCardUpi(card.id, upiId);
      } on Failure catch (f) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(f.message)));
        }
        // Still pay; it is asked again next time.
      }
    }
    if (!context.mounted) return;
    final amount = suggestedPayment(_bill, summary.owed);
    final note = _billNote;
    final link = upiPayLink(
      upiId: upiId,
      name: card.name,
      amount: amount,
      note: note,
    );
    final result = await ref.read(upiGatewayProvider).pay(Uri.parse(link));
    if (!context.mounted) return;
    if (result is NoUpiApp) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No UPI app on this phone can take the payment.'),
        ),
      );
      return;
    }
    final went = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Did the payment go through?'),
        content: Text(
          'If it did, record ${MoneyFormat.money(amount)} paid into '
          '${card.name} so the bill shows as paid.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          TextButton(
            key: const ValueKey('upi-paid-yes'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Yes, I've paid"),
          ),
        ],
      ),
    );
    if (went == true && context.mounted) {
      _recordPayment(context, amount: amount, note: note);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final finance = context.finance;
    final s = summary;
    final used = s.used;
    final over = s.available != null && s.available! < 0;
    final range = s.range;
    final dueIn = s.dueIn;
    final dueText = s.dueDate == null || dueIn == null
        ? null
        : switch (dueIn) {
            0 => 'Due today',
            1 => 'Due tomorrow',
            _ =>
              'Due ${shortDay(s.dueDate!, thisYear: thisYear)} · in $dueIn days',
          };
    final bill = _bill;
    // iPhone has no UPI hand-off that answers back (upi_gateway.dart).
    final upiFirst = !isIPhone && (bill.left > 0 || s.owed > 0);
    final facts = [
      if (range != null) 'Statement ${shortDay(range.end, thisYear: thisYear)}',
      ?dueText,
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        onTap: () => _openLedger(context, ref),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconTile(icon: Icons.credit_card_outlined),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        card.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyStrong.copyWith(
                          color: palette.ink,
                        ),
                      ),
                      Text(
                        'Owed ${MoneyFormat.money(s.owed)}',
                        style: AppTypography.body.copyWith(
                          color: s.owed > 0 ? finance.expense : palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (hasStatementDay)
              Row(
                children: [
                  Expanded(
                    child: _Figure(
                      label: 'This cycle',
                      value: MoneyFormat.money(s.spent),
                    ),
                  ),
                  Expanded(
                    child: _Figure(
                      label: 'Last cycle',
                      value: MoneyFormat.money(s.lastSpent),
                    ),
                  ),
                ],
              )
            else
              Text(
                'Add the statement day to see spending by cycle.',
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
            if (s.limit != null && used != null) ...[
              const SizedBox(height: AppSpacing.md),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: used.clamp(0, 1).toDouble(),
                  minHeight: 6,
                  color: over || used >= 0.9 ? finance.expense : palette.accent,
                  backgroundColor: palette.line,
                  semanticsLabel: 'Limit used',
                  semanticsValue: '${(used * 100).round()}%',
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                over
                    ? '${MoneyFormat.money(-s.available!)} over the '
                          '${MoneyFormat.money(s.limit!)} limit'
                    : '${MoneyFormat.money(s.available!)} available of '
                          '${MoneyFormat.money(s.limit!)}',
                style: AppTypography.caption.copyWith(
                  color: over ? finance.expense : palette.muted,
                ),
              ),
            ],
            if (bill.status != 'none') ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${cycleName(s.lastCycle!)} bill '
                '${MoneyFormat.money(bill.amount)} · '
                '${switch (bill.status) {
                  'paid' => 'paid',
                  'part' => '${MoneyFormat.money(bill.left)} left to pay',
                  _ => 'not paid yet',
                }}',
                key: ValueKey('card-bill-${card.id}'),
                style: AppTypography.caption.copyWith(
                  color: bill.status == 'paid' ? finance.success : palette.ink,
                ),
              ),
            ],
            if (facts.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                facts.join(' · '),
                style: AppTypography.caption.copyWith(
                  color: dueIn != null && dueIn <= 3 && s.owed > 0
                      ? finance.expense
                      : palette.muted,
                ),
              ),
            ],
            if (canWrite) ...[
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  if (upiFirst) ...[
                    Expanded(
                      child: FilledButton(
                        key: ValueKey('pay-upi-${card.id}'),
                        onPressed: () => _payByUpi(context, ref),
                        child: const Text('Pay by UPI'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: OutlinedButton(
                        key: ValueKey('pay-bill-${card.id}'),
                        onPressed: () => _recordPayment(context),
                        child: const Text('Record a payment'),
                      ),
                    ),
                  ] else
                    Expanded(
                      child: OutlinedButton(
                        key: ValueKey('pay-bill-${card.id}'),
                        onPressed: () => _recordPayment(context),
                        child: const Text('Record a payment'),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.caption.copyWith(color: palette.muted),
        ),
        Text(
          value,
          style: AppTypography.bodyStrong.copyWith(color: palette.ink),
        ),
      ],
    );
  }
}

class _DebtRow extends StatelessWidget {
  const _DebtRow({required this.debt, required this.thisYear});

  final Debt debt;
  final int thisYear;

  @override
  Widget build(BuildContext context) {
    final next = debt.nextDue?.dueDate;
    final parts = [
      '${MoneyFormat.money(debt.remaining, currency: debt.currency)} outstanding',
      if (debt.monthly > 0)
        'EMI ${MoneyFormat.money(debt.monthly, currency: debt.currency)}',
      if (next != null) 'next ${shortDay(localDay(next), thisYear: thisYear)}',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ListRow(
        onTap: () => context.push('/debts'),
        leading: const IconTile(icon: Icons.account_balance_outlined),
        title: debt.lender,
        subtitle: parts.join(' · '),
        chevron: true,
      ),
    );
  }
}

class _ClosedCards extends StatelessWidget {
  const _ClosedCards({
    required this.cards,
    required this.closed,
    required this.owedOf,
  });

  final List<AccountEntity> cards;
  final Map<String, String> closed;
  final double Function(String id) owedOf;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('closed-cards'),
          title: Text(
            'Closed cards (${cards.length})',
            style: AppTypography.bodyStrong.copyWith(color: palette.ink),
          ),
          children: [
            for (final c in cards)
              ListTile(
                title: Text(c.name),
                subtitle: Text(
                  [
                    'Closed on ${shortDay(closed[c.id]!, thisYear: 0)}',
                    if (owedOf(c.id) > 0)
                      'still owes ${MoneyFormat.money(owedOf(c.id))}',
                  ].join(' · '),
                ),
                onTap: () => openAccountDetails(context, c),
              ),
          ],
        ),
      ),
    );
  }
}

/// Asks once for the UPI ID a card's bank gives for paying its bill; pops it.
class CardUpiSheet extends StatefulWidget {
  const CardUpiSheet({super.key, required this.cardName});
  final String cardName;

  @override
  State<CardUpiSheet> createState() => _CardUpiSheetState();
}

class _CardUpiSheetState extends State<CardUpiSheet> {
  final _form = GlobalKey<FormState>();
  final _id = TextEditingController();

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  void _save() {
    if (_form.currentState?.validate() ?? false) {
      Navigator.of(context).pop(_id.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'UPI ID for ${widget.cardName}',
                style: AppTypography.title.copyWith(color: palette.ink),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                "Your card's bank gives a UPI ID for paying the bill. Look "
                "for it on the bank's app or website. It is saved for next "
                'time.',
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                key: const ValueKey('card-upi-id'),
                controller: _id,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'UPI ID',
                  hintText: 'name@bank',
                ),
                validator: (v) =>
                    isUpiId(v ?? '') ? null : 'A UPI ID looks like name@bank',
                onFieldSubmitted: (_) => _save(),
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                key: const ValueKey('card-upi-save'),
                onPressed: _save,
                child: const Text('Save and pay'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
