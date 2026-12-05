/// Accounts marked closed (R4 of the Fold-parity plan, #34): the card was
/// cancelled or the bank account shut. Workspace setting [closedAccountsSettingKey],
/// account id → the day it closed, `yyyy-mm-dd` (no migration). The web
/// reads and writes the same key (`src/lib/accountClosed.ts`).
///
/// Closing is not archiving, and not deleting:
///  - A closed account leaves every picker for NEW entries and leaves the
///    Cards screen's open cards.
///  - Its history stays, and its balance still counts in totals: money does
///    not vanish because a card was cancelled. Closing an account that still
///    holds or owes money warns first.
///  - Reopening removes the entry.
library;

const closedAccountsSettingKey = 'closed_accounts';

final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

Map<String, String> parseClosedAccounts(Object? raw) {
  final out = <String, String>{};
  if (raw is! Map) return out;
  raw.forEach((id, v) {
    if (id is String && v is String && _day.hasMatch(v)) out[id] = v;
  });
  return out;
}

/// The setting with [id] closed on [day], or reopened when [day] is null.
Map<String, String> withClosed(
  Map<String, String> closed,
  String id,
  String? day,
) {
  final next = {...closed};
  if (day != null && _day.hasMatch(day)) {
    next[id] = day;
  } else {
    next.remove(id);
  }
  return next;
}

/// What closing an account with [balance] left in it would leave behind, or
/// null when it is empty. Cards owe when below zero.
String? closingWarning(String type, double balance) {
  final b = balance.isFinite ? (balance * 100).round() / 100 : 0.0;
  if (b == 0) return null;
  if (type == 'credit' && b < 0) {
    return 'This card still owes money. Pay it off first, or the amount keeps counting in your totals.';
  }
  return 'This account still holds money. Move it out first, or the balance keeps counting in your totals.';
}

/// The accounts a picker for a NEW entry offers: the open ones, plus those in
/// [keep] (the accounts already chosen on the entry being edited).
List<T> openForPicking<T>(
  List<T> accounts,
  String Function(T) idOf,
  Map<String, String> closed, {
  Iterable<String?> keep = const [],
}) {
  if (closed.isEmpty) return accounts;
  final kept = keep.toSet();
  return [
    for (final a in accounts)
      if (!closed.containsKey(idOf(a)) || kept.contains(idOf(a))) a,
  ];
}
