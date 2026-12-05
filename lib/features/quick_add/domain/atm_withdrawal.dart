/// ATM withdrawal: cash taken out of a bank account. It is saved as a
/// transfer from that account into the workspace's Cash account, so it is
/// never counted as spending: the cash is spent later, as expenses paid from
/// Cash. Must match the web's `src/lib/atmWithdrawal.ts`.
library;

import '../../accounts/domain/account.dart';

/// The note a new ATM withdrawal starts with.
const String kAtmNote = 'ATM withdrawal';

/// The name of the Cash account FinRoot adds when the workspace has none.
const String kCashAccountName = 'Cash';

/// Stands in the From / To pickers for "a Cash account, added on save", while
/// the workspace has none. Never stored: saving swaps in the new account's id.
const String kNewCashId = '__new_cash__';

/// The picker label for [kNewCashId].
const String kNewCashLabel = 'Cash · added when you save';

/// Accounts the cash goes into: every Cash-type account, in list order.
List<AccountEntity> cashAccountsOf(List<AccountEntity> accounts) => [
  for (final a in accounts)
    if (a.type == 'cash') a,
];

/// Whether the pickers should offer [kNewCashId]: there is no Cash account.
bool offersNewCash(List<AccountEntity> accounts) =>
    !accounts.any((a) => a.type == 'cash');

/// Accounts cash can come out of: bank accounts and debit cards first, then
/// the rest in list order. Never a Cash or Investment account.
List<AccountEntity> atmSourcesOf(List<AccountEntity> accounts) {
  bool first(AccountEntity a) => a.type == 'bank' || a.type == 'debit';
  return [
    for (final a in accounts)
      if (first(a)) a,
    for (final a in accounts)
      if (!first(a) && a.type != 'cash' && a.type != 'investment') a,
  ];
}

/// What the ATM form starts with: the only source account (none when there
/// is a choice to make), and the first Cash account, or [kNewCashId].
({String? fromId, String toId}) atmDefaults(List<AccountEntity> accounts) {
  final sources = atmSourcesOf(accounts);
  final cash = cashAccountsOf(accounts);
  return (
    fromId: sources.length == 1 ? sources.single.id : null,
    toId: cash.isEmpty ? kNewCashId : cash.first.id,
  );
}
