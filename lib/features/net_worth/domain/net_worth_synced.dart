import 'dart:math' as math;

import '../../../core/money/money.dart';
import '../../accounts/domain/account.dart';
import '../../debts/debts.dart';
import '../../investments/domain/investment.dart';
import '../../investments/domain/stock_lots.dart';
import 'net_worth.dart';

/// Net worth rows that come from elsewhere in the app, read-only here — the
/// web Net Worth page builds the same ones (`src/pages/NetWorth.tsx`,
/// `src/lib/netWorthDebts.ts`), so both apps record the same daily snapshot:
///
///  * every account except credit cards, at its live balance;
///  * every investment, at its current value;
///  * every loan, at what is left to pay (total minus the EMIs marked paid),
///    unless it is left out of net worth (R6, `Debt.countInNetWorth`).
///
/// Zero amounts are left out. Each row keeps the id of what it came from
/// ([NetWorthEntry.sourceId]), so tapping it opens that account, holding or
/// loan.

/// Web `accountAssetGroup`.
String accountAssetGroup(String type) => switch (type) {
  'cash' || 'wallet' => 'liquid',
  'investment' => 'stocks',
  'bank' || 'debit' => 'bank',
  _ => 'other_asset',
};

/// Web `debtLiabilityGroup`: which liability group a loan shows under.
String debtLiabilityGroup(String category, String lender) {
  final s = '$category $lender'.toLowerCase();
  bool has(String p) => RegExp(p).hasMatch(s);
  if (has(r'\b(home|house|housing|mortgage)\b')) return 'home_loan';
  if (has(r'\b(car|vehicle|auto|bike|transport)\b')) return 'car_loan';
  if (has(r'\bcredit card\b')) return 'credit_card';
  return 'personal_loan';
}

List<NetWorthEntry> syncedNetWorth({
  required List<AccountEntity> accounts,
  required Map<String, Money> balances,
  required List<InvestmentRecord> investments,
  required List<Debt> debts,
}) => [
  for (final a in accounts)
    if (a.type != 'credit')
      if ((balances[a.id] ?? a.openingBalance ?? Money.zero()) case final m
          when !m.isZero)
        NetWorthEntry(
          id: 'synced:account:${a.id}',
          kind: 'asset',
          group: accountAssetGroup(a.type),
          name: a.name.trim().isEmpty ? 'Account' : a.name,
          amount: m,
          source: NetWorthSource.account,
          sourceId: a.id,
        ),
  for (final r in investments)
    if (r.current case final m when !m.isZero)
      NetWorthEntry(
        id: 'synced:investment:${r.id}',
        kind: 'asset',
        group: switch (r.asset) {
          'mutual_funds' => 'mutual_funds',
          'stocks' => 'stocks',
          _ => 'other_asset',
        },
        name: r.name,
        amount: m,
        source: NetWorthSource.investment,
        sourceId: r.id,
      ),
  for (final d in debts)
    if (d.countInNetWorth && d.remaining > 0)
      NetWorthEntry(
        id: 'synced:debt:${d.id}',
        kind: 'liability',
        group: debtLiabilityGroup(d.category, d.lender),
        name: d.lender.trim().isEmpty ? 'Loan' : d.lender,
        amount: Money.parse(
          ((d.remaining * 100).roundToDouble() / 100).toStringAsFixed(2),
          d.currency,
        ),
        source: NetWorthSource.debt,
        sourceId: d.id,
      ),
];

/// What is left to pay on the loans that count in net worth — web
/// `netWorthLoanTotal`. Every place that adds up net worth subtracts this, so
/// they all agree.
double netWorthLoanTotal(Iterable<Debt> debts) => debts.fold(
  0,
  (s, d) => d.countInNetWorth ? s + math.max(0, d.remaining) : s,
);

/// How many loans are left out of net worth.
int loansLeftOut(Iterable<Debt> debts) =>
    debts.where((d) => !d.countInNetWorth).length;

/// R6 (Fold parity #44): the Debts screen, scrolled to one loan.
String debtFocusRoute(String debtId) =>
    '/debts?debt=${Uri.encodeQueryComponent(debtId)}';

/// The holding a synced investment row opens: the stock group the record
/// sits in when it was bought more than once, else the record itself — as
/// the Investments list shows it. Null when it is not there any more.
PortfolioItem? holdingItemFor(List<InvestmentRecord> records, String recordId) {
  for (final item in groupPortfolio(records)) {
    final found = switch (item) {
      SingleHolding(:final record) => record.id == recordId,
      GroupedHolding(:final group) => group.lots.any(
        (l) => l.record.id == recordId,
      ),
    };
    if (found) return item;
  }
  return null;
}
