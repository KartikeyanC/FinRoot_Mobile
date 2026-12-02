import '../../accounts/domain/account.dart';

/// How an expense was paid, as the floating Quick Log asks it: straight from
/// a bank account, by debit or credit card, from a wallet, or in cash. Picking one
/// narrows the workspace's accounts to the ones that fit.
enum PaidFrom {
  bank('Bank', 'Bank account', null),
  debit('Debit', 'Debit card', 'Card'),
  credit('Credit', 'Credit card', 'Card'),
  wallet('Wallet', 'Wallet', 'Wallet'),
  cash('Cash', 'Cash', 'Cash');

  const PaidFrom(this.short, this.label, this.paymentMode);

  /// Fits a fifth of the card, so all five are always on screen.
  final String short;
  final String label;

  /// What the save files under `payment_mode` (one of `kPaymentModes`, which
  /// has a single "Card"). Null for [bank]: a bank account may have paid by
  /// UPI, net banking or cheque, and the form does not ask which.
  final String? paymentMode;

  /// The accounts this way of paying can use, best match first. A debit card
  /// spends from a bank account, so those follow the debit cards. Types with
  /// no chip of their own (`investment`, `other`) sit under [bank], so
  /// every account can be reached.
  List<AccountEntity> accountsIn(List<AccountEntity> all) {
    List<AccountEntity> of(String type) => [
      for (final a in all)
        if (a.type == type) a,
    ];
    return switch (this) {
      PaidFrom.bank => [
        ...of('bank'),
        for (final a in all)
          if (!const {
            'bank',
            'debit',
            'credit',
            'wallet',
            'cash',
          }.contains(a.type))
            a,
      ],
      PaidFrom.debit => [...of('debit'), ...of('bank')],
      PaidFrom.credit => of('credit'),
      PaidFrom.wallet => of('wallet'),
      PaidFrom.cash => of('cash'),
    };
  }
}

/// The line that says, before Save, where the money will be recorded as coming
/// from. [account] is the picked account, if any.
String paidFromSummary(PaidFrom? how, AccountEntity? account) {
  if (how == null) return 'No account chosen';
  if (account == null) {
    return how == PaidFrom.bank
        ? 'No account chosen'
        : '${how.label} · no account';
  }
  return how == PaidFrom.bank || account.typeLabel == how.label
      ? 'From ${account.name}'
      : 'From ${account.name} · ${how.label}';
}
