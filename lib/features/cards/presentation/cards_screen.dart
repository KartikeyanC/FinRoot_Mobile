import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../../../navigation/destinations.dart';
import '../../../navigation/quick_add_entry.dart';
import '../../accounts/application/accounts_providers.dart';
import '../../accounts/domain/account.dart';
import '../../accounts/presentation/account_details_screen.dart';
import '../../accounts/presentation/account_form_sheet.dart';
import '../../debts/debts.dart';
import '../../quick_add/domain/quick_add_draft.dart';
import '../../quick_add/presentation/quick_add_sheet.dart';
import '../../transactions/application/transactions_providers.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/card_settings.dart';
import '../domain/card_cycle.dart';
import '../domain/card_summary.dart';
import 'card_alerts_section.dart';

/// The cached transactions a card tile reads: the months around this cycle
/// and the last, with room for spends moved one cycle either way (#25).
final cardTransactionsProvider = StreamProvider<List<TransactionEntity>>((
  ref,
) {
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
/// the next due date, and Pay bill. Then the workspace's loans and EMIs, and
/// the closed cards, folded away. The web's twin is the Cards page. With card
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
              icon: Icons.credit_card_rounded,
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

  void _payBill(BuildContext context) => openQuickAdd(
    context,
    kind: QuickAddKind.transfer,
    prefill: QuickAddPrefill(
      toAccountId: card.id,
      amount: summary.owed > 0
          ? Money.parse(summary.owed.toStringAsFixed(2))
          : null,
    ),
  );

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
                const IconTile(icon: Icons.credit_card_rounded),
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
                if (canWrite)
                  FilledButton.tonal(
                    key: ValueKey('pay-bill-${card.id}'),
                    // In a Row: the theme's buttons are full width.
                    style: const ButtonStyle(
                      minimumSize: WidgetStatePropertyAll(Size(0, 48)),
                    ),
                    onPressed: () => _payBill(context),
                    child: const Text('Pay bill'),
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
        Text(label, style: AppTypography.caption.copyWith(color: palette.muted)),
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
      if (next != null)
        'next ${shortDay(localDay(next), thisYear: thisYear)}',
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
