import 'dart:math' as math;

/// Refund Center (R5, 0.1.48; Fold-parity #49, #50): money that comes back to
/// you for an expense.
///
///   claim  "Will be paid back": an expense, how much you expect back, from
///          whom, and optionally a refund group ("Goa trip").
///   link   one repayment (an income row) matched to a claim, for an amount.
///
/// Spending counts an expense minus what came back for it, and income counts a
/// repayment minus the part matched to expenses — the same rule the server
/// applies in dashboard_summary/budget_spend (migration
/// 20261205140000_refund_center.sql). Savings never change when you link.
///
/// Pure. The web's twin is `src/lib/refunds.ts`; both run
/// `refund_vectors.json`, byte-identical in the two apps.

class RefundClaim {
  const RefundClaim({
    required this.id,
    required this.expenseId,
    required this.expectedAmount,
    this.person,
    this.groupName,
    this.note,
    required this.createdAt,
    this.closedAt,
  });

  final String id;
  final String expenseId;
  final double expectedAmount;
  final String? person;
  final String? groupName;
  final String? note;

  /// ISO time, as the server sends it (sorted as text, like the web).
  final String createdAt;
  final String? closedAt;

  bool get isClosed => closedAt != null;

  factory RefundClaim.fromRow(Map<String, dynamic> r) => RefundClaim(
    id: r['id'] as String,
    expenseId: r['expense_id'] as String,
    expectedAmount: (r['expected_amount'] as num? ?? double.tryParse('${r['expected_amount']}') ?? 0)
        .toDouble(),
    person: r['person'] as String?,
    groupName: r['group_name'] as String?,
    note: r['note'] as String?,
    createdAt: (r['created_at'] as String?) ?? '',
    closedAt: r['closed_at'] as String?,
  );
}

class RefundLink {
  const RefundLink({
    required this.id,
    required this.claimId,
    required this.expenseId,
    required this.refundTxId,
    required this.amount,
  });

  final String id;
  final String claimId;
  final String expenseId;
  final String refundTxId;
  final double amount;

  factory RefundLink.fromRow(Map<String, dynamic> r) => RefundLink(
    id: r['id'] as String,
    claimId: r['claim_id'] as String,
    expenseId: r['expense_id'] as String,
    refundTxId: r['refund_tx_id'] as String,
    amount: (r['amount'] as num? ?? double.tryParse('${r['amount']}') ?? 0)
        .toDouble(),
  );
}

/// The few transaction fields this file reads.
class RefundTxn {
  const RefundTxn({
    required this.id,
    required this.type,
    required this.amount,
    required this.occurredAt,
    this.description,
    this.category,
  });

  final String id;

  /// 'income' or 'expense' (the wire names).
  final String type;
  final double amount;
  final DateTime occurredAt;
  final String? description;

  /// For labels only.
  final String? category;
}

class ClaimProgress {
  const ClaimProgress({
    required this.expected,
    required this.received,
    required this.pending,
    required this.surplus,
    required this.settled,
  });

  final double expected;
  final double received;

  /// Still to come: expected − received, never below 0.
  final double pending;

  /// Came back beyond what was expected (still within the expense).
  final double surplus;

  /// Everything expected came back, or it was closed by hand.
  final bool settled;
}

class RefundGroupSummary {
  const RefundGroupSummary({
    required this.name,
    required this.claims,
    required this.settled,
    required this.expected,
    required this.received,
    required this.pending,
    required this.surplus,
  });

  final String name;
  final int claims;
  final int settled;
  final double expected;
  final double received;
  final double pending;
  final double surplus;
}

/// Repayments are looked for up to this many days after the expense.
const suggestWindowDays = 60;

int _paise(num n) => n.isFinite ? (n * 100).round() : 0;
double _rupees(int p) => p / 100;
const _dayMs = 86400000;

ClaimProgress claimProgress(RefundClaim claim, List<RefundLink> links) {
  final expected = _paise(claim.expectedAmount);
  var received = 0;
  for (final l in links) {
    if (l.claimId == claim.id) received += _paise(l.amount);
  }
  return ClaimProgress(
    expected: _rupees(expected),
    received: _rupees(received),
    pending: _rupees(math.max(0, expected - received)),
    surplus: _rupees(math.max(0, received - expected)),
    settled: received >= expected || claim.isClosed,
  );
}

/// Transaction id → the amount linked to it, from either side: an expense's
/// repayments, or the part of a repayment given to expenses.
Map<String, double> refundedByTxn(List<RefundLink> links) {
  final m = <String, int>{};
  for (final l in links) {
    final a = _paise(l.amount);
    m[l.expenseId] = (m[l.expenseId] ?? 0) + a;
    m[l.refundTxId] = (m[l.refundTxId] ?? 0) + a;
  }
  return {for (final e in m.entries) e.key: _rupees(e.value)};
}

/// What a row counts as in spending or income: its amount less what was
/// linked, never below 0.
double netAmount(double amount, double? refunded) {
  final a = _paise(amount.abs());
  return _rupees(a - math.min(a, _paise(refunded ?? 0)));
}

/// How much a repayment still has to give.
double repaymentLeft(RefundTxn repayment, List<RefundLink> links) {
  var used = 0;
  for (final l in links) {
    if (l.refundTxId == repayment.id) used += _paise(l.amount);
  }
  return _rupees(math.max(0, _paise(repayment.amount) - used));
}

/// How much more can come back against an expense before it reaches the
/// expense's amount.
double expenseRoom(RefundTxn expense, List<RefundLink> links) {
  var back = 0;
  for (final l in links) {
    if (l.expenseId == expense.id) back += _paise(l.amount);
  }
  return _rupees(math.max(0, _paise(expense.amount) - back));
}

/// The amount to offer when matching [repayment] to [claim]: what is still
/// expected (or, when nothing is, what the expense has room for), capped by
/// what the repayment has left and by the expense's room. 0 = can't link.
double defaultLinkAmount(
  RefundClaim claim,
  RefundTxn expense,
  RefundTxn repayment,
  List<RefundLink> links,
) {
  final cap = math.min(
    _paise(repaymentLeft(repayment, links)),
    _paise(expenseRoom(expense, links)),
  );
  if (cap <= 0) return 0;
  final pending = _paise(claimProgress(claim, links).pending);
  return _rupees(pending > 0 ? math.min(pending, cap) : cap);
}

/// Totals per refund group, by name; claims with no group are left out.
/// Sorted by most still to come.
List<RefundGroupSummary> groupSummaries(
  List<RefundClaim> claims,
  List<RefundLink> links,
) {
  final groups = <String, List<int>>{}; // claims, settled, e, r, p, s
  for (final c in claims) {
    final name = c.groupName?.trim() ?? '';
    if (name.isEmpty) continue;
    final p = claimProgress(c, links);
    final g = groups.putIfAbsent(name, () => [0, 0, 0, 0, 0, 0]);
    g[0] += 1;
    if (p.settled) g[1] += 1;
    g[2] += _paise(p.expected);
    g[3] += _paise(p.received);
    // A claim closed by hand has nothing left to come.
    if (!c.isClosed) g[4] += _paise(p.pending);
    g[5] += _paise(p.surplus);
  }
  final out = [
    for (final e in groups.entries)
      RefundGroupSummary(
        name: e.key,
        claims: e.value[0],
        settled: e.value[1],
        expected: _rupees(e.value[2]),
        received: _rupees(e.value[3]),
        pending: _rupees(e.value[4]),
        surplus: _rupees(e.value[5]),
      ),
  ];
  out.sort((a, b) {
    final byPending = b.pending.compareTo(a.pending);
    return byPending != 0 ? byPending : a.name.compareTo(b.name);
  });
  return out;
}

/// Open claims' total still to come, and how many.
({double amount, int count}) pendingTotal(
  List<RefundClaim> claims,
  List<RefundLink> links,
) {
  var p = 0;
  var count = 0;
  for (final c in claims) {
    if (c.isClosed) continue;
    final pr = claimProgress(c, links);
    if (pr.settled) continue;
    p += _paise(pr.pending);
    count += 1;
  }
  return (amount: _rupees(p), count: count);
}

List<String> _words(String? s) => (s ?? '')
    .toLowerCase()
    .split(RegExp('[^a-z0-9]+'))
    .where((w) => w.length >= 3)
    .toList();

/// Score how likely [repayment] pays back [claim]'s [expense]. Higher is
/// likelier; null = not a candidate (outside the window, or nothing left).
double? _score(
  RefundClaim claim,
  RefundTxn expense,
  RefundTxn repayment,
  List<RefundLink> links,
) {
  if (repayment.type != 'income' || expense.type != 'expense') return null;
  if (links.any((l) => l.claimId == claim.id && l.refundTxId == repayment.id)) {
    return null;
  }
  final days =
      (repayment.occurredAt.millisecondsSinceEpoch -
          expense.occurredAt.millisecondsSinceEpoch) /
      _dayMs;
  // A friend can pay you the same day, a little before the bill is entered.
  if (!(days >= -1 && days <= suggestWindowDays)) return null;
  if (defaultLinkAmount(claim, expense, repayment, links) <= 0) return null;

  var s = 0.0;
  final person = _words(claim.person);
  final text = _words(repayment.description).toSet();
  if (person.isNotEmpty && person.any(text.contains)) s += 4;
  final pending = _paise(claimProgress(claim, links).pending);
  final amt = _paise(repayment.amount);
  if (pending > 0) {
    if (amt == pending) {
      s += 3;
    } else if ((amt - pending).abs() <= pending * 0.1) {
      s += 2;
    } else if (amt < pending) {
      s += 1;
    }
  }
  // Sooner is likelier: up to 1 point, fading over the window.
  s += math.max(0, 1 - math.max(0, days) / suggestWindowDays);
  return s;
}

/// Repayments that could pay back [claim], likeliest first.
List<RefundTxn> suggestRepayments(
  RefundClaim claim,
  RefundTxn expense,
  List<RefundTxn> incomes,
  List<RefundLink> links, {
  int limit = 8,
}) {
  final scored = <(RefundTxn, double)>[];
  for (final r in incomes) {
    final s = _score(claim, expense, r, links);
    if (s != null) scored.add((r, s));
  }
  scored.sort((a, b) {
    final byScore = b.$2.compareTo(a.$2);
    if (byScore != 0) return byScore;
    final byDate = a.$1.occurredAt.compareTo(b.$1.occurredAt);
    return byDate != 0 ? byDate : a.$1.id.compareTo(b.$1.id);
  });
  return [for (final x in scored.take(limit)) x.$1];
}

/// Open claims [repayment] could pay back, likeliest first.
List<RefundClaim> suggestClaims(
  RefundTxn repayment,
  List<RefundClaim> claims,
  Map<String, RefundTxn> expenses,
  List<RefundLink> links, {
  int limit = 8,
}) {
  final scored = <(RefundClaim, double)>[];
  for (final c in claims) {
    if (c.isClosed) continue;
    final e = expenses[c.expenseId];
    final s = e == null ? null : _score(c, e, repayment, links);
    if (s != null) scored.add((c, s));
  }
  scored.sort((a, b) {
    final byScore = b.$2.compareTo(a.$2);
    if (byScore != 0) return byScore;
    final byMade = a.$1.createdAt.compareTo(b.$1.createdAt);
    return byMade != 0 ? byMade : a.$1.id.compareTo(b.$1.id);
  });
  return [for (final x in scored.take(limit)) x.$1];
}

/// Distinct group names in use, most recent first.
List<String> groupNames(List<RefundClaim> claims) {
  final sorted = [...claims]
    ..sort((a, b) {
      final byMade = b.createdAt.compareTo(a.createdAt);
      return byMade != 0 ? byMade : a.id.compareTo(b.id);
    });
  final seen = <String>[];
  for (final c in sorted) {
    final n = c.groupName?.trim() ?? '';
    if (n.isEmpty) continue;
    if (!seen.any((s) => s.toLowerCase() == n.toLowerCase())) seen.add(n);
  }
  return seen;
}

// --------------------------------------------------- migration not applied

const kRefundsMissingMessage =
    'Ask the workspace owner to run the database update '
    '(migration 20261205140000_refund_center.sql).';

/// `refund_claims` / `refund_links` don't exist yet: the migration has not
/// been applied.
bool isRefundsMissing({String? code, String? message}) {
  if (code == '42P01' || code == 'PGRST205') return true;
  final msg = message ?? '';
  return RegExp('refund_(claims|links)', caseSensitive: false).hasMatch(msg) &&
      RegExp(
        'does not exist|schema cache|could not find',
        caseSensitive: false,
      ).hasMatch(msg);
}

/// The server's own words for a refused link, made readable.
String? refundErrorMessage(String? message) {
  final msg = message ?? '';
  bool has(String p) => RegExp(p, caseSensitive: false).hasMatch(msg);
  if (has('more than this repayment has left')) {
    return "That's more than this payment has left to give.";
  }
  if (has('expected amount is more than the expense')) {
    return "You can't expect back more than you spent.";
  }
  if (has('more than the expense')) {
    return 'That would bring back more than the expense itself.';
  }
  if (has('only an expense can be paid back')) {
    return 'Only an expense can be paid back.';
  }
  if (has('refund_links_pair_key|duplicate key')) {
    return 'This payment is already matched to that expense.';
  }
  return null;
}
