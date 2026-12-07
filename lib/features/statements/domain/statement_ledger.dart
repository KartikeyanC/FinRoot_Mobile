// A statement for one account and period, from FinRoot's own records: the
// balance at the start, every payment in the period with the balance after it,
// and the balance at the end. Pure; the same money rules as
// account_balances.dart.
//
// The web app has the same code (src/lib/statements/statementLedger.ts); both
// run the shared vectors (test/fixtures/statement_vectors.json). Figures are
// doubles rounded to the paisa exactly as the web rounds them, so the two
// apps print the same statement.

import '../../accounts/domain/account_balances.dart' show extractAccountId;

/// One record as the statement needs it.
class LedgerTxn {
  const LedgerTxn({
    required this.id,
    required this.type,
    required this.amount,
    required this.occurredAt,
    this.description,
    this.accountId,
    this.transferToAccountId,
    this.category,
  });

  /// From a row shaped like the web's (snake_case keys).
  factory LedgerTxn.fromJson(Map<String, dynamic> json) => LedgerTxn(
    id: json['id'] as String,
    type: json['type'] as String,
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    occurredAt: json['occurred_at'] as String,
    description: json['description'] as String?,
    accountId: json['account_id'] as String?,
    transferToAccountId: json['transfer_to_account_id'] as String?,
    category: json['category'] as String?,
  );

  final String id;

  /// income | expense | transfer
  final String type;
  final double amount;

  /// yyyy-mm-dd or a full timestamp; only the day is used.
  final String occurredAt;
  final String? description;
  final String? accountId;
  final String? transferToAccountId;
  final String? category;
}

class StatementRow {
  const StatementRow({
    required this.date,
    required this.description,
    required this.category,
    required this.moneyIn,
    required this.moneyOut,
    required this.balance,
  });

  final String date;
  final String description;
  final String category;
  final double moneyIn;
  final double moneyOut;
  final double balance;

  StatementRow copyWith({String? description}) => StatementRow(
    date: date,
    description: description ?? this.description,
    category: category,
    moneyIn: moneyIn,
    moneyOut: moneyOut,
    balance: balance,
  );

  Map<String, Object?> toJson() => {
    'date': date,
    'description': description,
    'category': category,
    'moneyIn': moneyIn,
    'moneyOut': moneyOut,
    'balance': balance,
  };
}

class Statement {
  const Statement({
    required this.from,
    required this.to,
    required this.opening,
    required this.closing,
    required this.moneyIn,
    required this.moneyOut,
    required this.rows,
  });

  final String from;
  final String to;
  final double opening;
  final double closing;
  final double moneyIn;
  final double moneyOut;
  final List<StatementRow> rows;

  Statement copyWith({List<StatementRow>? rows}) => Statement(
    from: from,
    to: to,
    opening: opening,
    closing: closing,
    moneyIn: moneyIn,
    moneyOut: moneyOut,
    rows: rows ?? this.rows,
  );

  /// The same shape as the web's Statement.
  Map<String, Object?> toJson() => {
    'from': from,
    'to': to,
    'opening': opening,
    'closing': closing,
    'moneyIn': moneyIn,
    'moneyOut': moneyOut,
    'rows': [for (final r in rows) r.toJson()],
  };
}

/// JavaScript's `Math.round(n * 100) / 100` (halves up, towards +infinity).
double _r2(double n) {
  final x = n * 100;
  final f = x.floorToDouble();
  return (x - f >= 0.5 ? f + 1 : f) / 100;
}

/// Which account a record belongs to: the real column when it is set,
/// otherwise the legacy description prefix (as `accountOf` in
/// account_balances.dart, which works on a BalanceTxn).
String? _accountOf(LedgerTxn t) =>
    t.accountId ?? extractAccountId(t.description);

/// What a payment does to [accountId]: positive in, negative out, 0 when it isn't this account's.
double effectOn(String accountId, LedgerTxn t) {
  final amount = t.amount.isNaN ? 0.0 : t.amount.abs();
  if (t.type == 'transfer') {
    var e = 0.0;
    if (_accountOf(t) == accountId) e -= amount;
    if (t.transferToAccountId == accountId) e += amount;
    return e;
  }
  if (_accountOf(t) != accountId) return 0;
  if (t.type == 'expense') return -amount;
  if (t.type == 'income') return amount;
  return 0;
}

final _oldPrefix = RegExp(r'^\[[^\]|]+\|[^\]]+\]\s*');

/// The note without the old "[Mode|account]" prefix.
String _cleanDescription(LedgerTxn t) {
  final d = (t.description ?? '').replaceFirst(_oldPrefix, '').trim();
  if (d.isNotEmpty) return d;
  if (t.type == 'transfer') return 'Transfer';
  final c = t.category?.trim() ?? '';
  if (c.isNotEmpty) return c;
  return t.type == 'income' ? 'Money in' : 'Payment';
}

String _day(String occurredAt) =>
    occurredAt.length > 10 ? occurredAt.substring(0, 10) : occurredAt;

/// Builds the statement. [openingBalance] is the account's balance before its
/// first record. Payments on the same day keep the order given (oldest first
/// after sorting by day, then id, so both apps agree).
Statement buildStatement(
  String accountId,
  double openingBalance,
  List<LedgerTxn> txns,
  String from,
  String to,
) {
  final indexed = <(LedgerTxn, String, double, int)>[];
  for (var i = 0; i < txns.length; i++) {
    final t = txns[i];
    final day = _day(t.occurredAt);
    final e = effectOn(accountId, t);
    if (e != 0 && day.compareTo(to) <= 0) indexed.add((t, day, e, i));
  }
  indexed.sort((a, b) {
    final byDay = a.$2.compareTo(b.$2);
    if (byDay != 0) return byDay;
    final byId = a.$1.id.compareTo(b.$1.id);
    if (byId != 0) return byId;
    return a.$4 - b.$4; // JavaScript's sort is stable
  });

  var balance = openingBalance.isNaN ? 0.0 : openingBalance;
  for (final x in indexed) {
    if (x.$2.compareTo(from) < 0) balance += x.$3;
  }
  final opening = _r2(balance);

  var moneyIn = 0.0;
  var moneyOut = 0.0;
  final rows = <StatementRow>[];
  for (final (t, day, e, _) in indexed) {
    if (day.compareTo(from) < 0) continue;
    balance += e;
    if (e > 0) {
      moneyIn += e;
    } else {
      moneyOut -= e;
    }
    rows.add(
      StatementRow(
        date: day,
        description: _cleanDescription(t),
        category: t.type == 'transfer' ? 'Transfer' : (t.category ?? '').trim(),
        moneyIn: e > 0 ? _r2(e) : 0,
        moneyOut: e < 0 ? _r2(-e) : 0,
        balance: _r2(balance),
      ),
    );
  }
  return Statement(
    from: from,
    to: to,
    opening: opening,
    closing: _r2(balance),
    moneyIn: _r2(moneyIn),
    moneyOut: _r2(moneyOut),
    rows: rows,
  );
}
