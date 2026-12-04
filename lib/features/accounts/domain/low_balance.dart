/// "Warn me below": a per-account amount under which the account counts as
/// low. Stored for the whole workspace in `tenant_settings` under
/// [lowBalanceAlertsSettingKey] as `{accountId: rupees}` (R1 spec §2), the
/// same row the web reads and writes. No key for an account = no alert.
const lowBalanceAlertsSettingKey = 'low_balance_alerts';

/// The stored JSON as `{accountId: threshold}`. Anything that is not a
/// positive finite number is dropped.
Map<String, double> parseLowBalanceAlerts(Object? raw) {
  if (raw is! Map) return const {};
  final out = <String, double>{};
  raw.forEach((key, value) {
    final n = value is num
        ? value.toDouble()
        : double.tryParse(value?.toString() ?? '');
    if (key is String && n != null && n.isFinite && n > 0) out[key] = n;
  });
  return out;
}

/// [alerts] with [accountId] set to [threshold]; null, 0 or less removes it.
Map<String, double> withLowBalanceAlert(
  Map<String, double> alerts,
  String accountId,
  double? threshold,
) {
  final next = {...alerts};
  if (threshold == null || !threshold.isFinite || threshold <= 0) {
    next.remove(accountId);
  } else {
    next[accountId] = threshold;
  }
  return next;
}

/// One account as the check needs it. [balance] is in rupees.
typedef LowBalanceAccount = ({String id, String name, double balance});

/// An account under its threshold.
typedef LowBalance = ({
  String id,
  String name,
  double balance,
  double threshold,
});

/// The accounts whose balance is below the amount set for them.
List<LowBalance> lowBalanceAccounts(
  List<LowBalanceAccount> accounts,
  Map<String, double> alerts,
) => [
  for (final a in accounts)
    if (alerts[a.id] case final t? when a.balance < t)
      (id: a.id, name: a.name, balance: a.balance, threshold: t),
];

/// Which low accounts to notify about now, and the set of alerted ids to
/// remember: notify once per crossing. An id stays remembered while its
/// account is still low, and is forgotten once it is back at or above its
/// threshold (or no longer has one), so the next drop alerts again.
({List<LowBalance> notify, Set<String> remember}) lowBalanceCrossings(
  List<LowBalance> low,
  Set<String> alreadyAlerted,
) {
  final lowIds = {for (final l in low) l.id};
  return (
    notify: [
      for (final l in low)
        if (!alreadyAlerted.contains(l.id)) l,
    ],
    remember: lowIds,
  );
}
