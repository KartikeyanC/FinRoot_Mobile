import 'dart:math';

import '../../../domain/constants.dart';
import 'clean.dart';
import 'merchant_rule.dart';
import 'seed_merchants.dart';

export 'clean.dart';
export 'merchant_rule.dart';

/// The merchant engine (R2 of the Fold-parity plan, #13–#18). Pure: suggests
/// a category from the workspace's own rules, then the salary / interest /
/// bank-charge words, then about 350 built-in merchants, then salary by
/// history.
///
/// A faithful port of the web's `src/lib/merchant/merchant.ts`. Both apps run
/// the same `merchant_vectors.json` and read the same `seed_merchants.json`;
/// change all four together.

bool _has(String hay, String pattern) {
  final p = haystack(pattern);
  return p.isNotEmpty && ' $hay '.contains(' $p ');
}

final _interestRe = RegExp(
  r'\b(int\.?\s?pd|int\.?\s?paid|interest|int\.?\s?credit|int\.?\s?cr|sb\s?int)\b',
  caseSensitive: false,
);
final _salaryRe = RegExp(r'\b(salary|sal|payroll)\b', caseSensitive: false);
final _chargesRe = RegExp(
  r'\b(chrg|chrgs|charges?|sms\s?chg|sms\s?alert|amc|annual\s?fee|gst\s?on|min\.?\s?bal|non\s?maint|debit\s?card\s?fee|penalty|late\s?fee|fin\.?\s?chg|consolidated\s?chrg|service\s?chg)\b',
  caseSensitive: false,
);

/// Salary, interest or bank charges, by the words in [description].
SpecialKind? specialFor(String description, TxnType type) {
  if (type == TxnType.income && _interestRe.hasMatch(description)) {
    return SpecialKind.interest;
  }
  if (type == TxnType.income && _salaryRe.hasMatch(description)) {
    return SpecialKind.salary;
  }
  if (type == TxnType.expense && _chargesRe.hasMatch(description)) {
    return SpecialKind.charges;
  }
  return null;
}

Suggestion _specialSuggestion(String payee, SpecialKind s) => switch (s) {
  SpecialKind.interest => const Suggestion(
    payee: 'Interest',
    category: 'Interest',
    source: SuggestionSource.special,
    special: SpecialKind.interest,
  ),
  SpecialKind.salary => Suggestion(
    payee: payee,
    category: 'Salary',
    source: SuggestionSource.special,
    special: s,
  ),
  SpecialKind.charges => Suggestion(
    payee: payee,
    category: kChargesCategory,
    subcategory: kChargesSub,
    source: SuggestionSource.special,
    special: s,
  ),
};

/// A past transaction the engine learns from (the workspace's loaded rows).
class HistoryTxn {
  const HistoryTxn({
    required this.description,
    required this.type,
    required this.amount,
    required this.date,
    this.category,
    this.subcategory,
  });

  final String? description;
  final TxnType type;
  final double amount;

  /// "yyyy-mm-dd" or ISO.
  final String date;

  /// Stored form: an expense group name or an income category.
  final String? category;
  final String? subcategory;
}

/// "yyyy-mm-dd" for [d] (its own calendar date, as stored on the row).
String isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String _monthKey(String iso) => iso.length >= 7 ? iso.substring(0, 7) : iso;

String _prevMonth(String key, int back) {
  final parts = key.split('-');
  final y = int.tryParse(parts[0]) ?? 0;
  final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 1 : 1;
  final d = DateTime.utc(y, m - back);
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}';
}

/// An income from the same payee in each of the two months before, within 15%
/// of [amount].
bool looksLikeSalary(
  String payee,
  double amount,
  String date,
  List<HistoryTxn> history,
) {
  if (!(amount > 0) || payee.isEmpty) return false;
  final key = _monthKey(date);
  final want = payee.toLowerCase();
  return [1, 2].every((back) {
    final mk = _prevMonth(key, back);
    return history.any(
      (h) =>
          h.type == TxnType.income &&
          _monthKey(h.date) == mk &&
          (h.amount - amount).abs() <= amount * 0.15 &&
          cleanPayee(h.description ?? '').payee.toLowerCase() == want,
    );
  });
}

/// A category for a new transaction, or null. Order: the workspace's rules
/// (UPI ID, then exact payee, then the longest "contains" pattern), then
/// salary/interest/charges words, then the built-in merchants, then salary by
/// history. Never use it to overwrite a category the person chose.
///
/// [type] is [TxnType.expense] or [TxnType.income]; a transfer gets nothing.
Suggestion? suggest({
  required String description,
  required TxnType type,
  double? amount,
  String? date,
  String? vpa,
  List<MerchantRule> rules = const [],
  List<HistoryTxn> history = const [],
}) {
  if (type == TxnType.transfer) return null;
  final cleaned = cleanPayee(description);
  final payee = cleaned.payee;
  // As the web: an empty given UPI ID counts as none, without falling back.
  final given = (vpa ?? cleaned.vpa ?? '').toLowerCase();
  final theVpa = given.isEmpty ? null : given;
  final hay = haystack(description);
  final lowPayee = payee.toLowerCase();

  Suggestion fromRule(MerchantRule r) => Suggestion(
    payee: r.name ?? payee,
    category: r.category,
    subcategory: type == TxnType.expense ? r.subcategory : null,
    source: SuggestionSource.rule,
    ruleId: r.id,
  );

  final mine = [
    for (final r in rules)
      if (r.type == null || r.type == type) r,
  ];
  if (theVpa != null) {
    for (final r in mine) {
      if (r.kind == MerchantRuleKind.vpa && r.patterns.contains(theVpa)) {
        return fromRule(r);
      }
    }
  }
  for (final r in mine) {
    if (r.kind == MerchantRuleKind.payee && r.patterns.contains(lowPayee)) {
      return fromRule(r);
    }
  }
  {
    MerchantRule? best;
    var bestLen = 0;
    for (final r in mine) {
      if (r.kind != MerchantRuleKind.contains) continue;
      for (final p in r.patterns) {
        if (p.length > bestLen && _has(hay, p)) {
          best = r;
          bestLen = p.length;
        }
      }
    }
    if (best != null) return fromRule(best);
  }

  final sp = specialFor(description, type);
  if (sp != null) return _specialSuggestion(payee, sp);

  final seeds = [
    for (final m in kSeedMerchants)
      if (m.type == type) m,
  ];
  Suggestion fromSeed(SeedMerchant m) => Suggestion(
    payee: m.name,
    category: m.category,
    subcategory: m.subcategory,
    source: SuggestionSource.seed,
  );
  if (theVpa != null) {
    for (final m in seeds) {
      if (m.vpa.contains(theVpa)) return fromSeed(m);
    }
  }
  {
    SeedMerchant? best;
    var bestLen = 0;
    for (final m in seeds) {
      for (final p in m.match) {
        if (p.length > bestLen && _has(hay, p)) {
          best = m;
          bestLen = p.length;
        }
      }
    }
    if (best != null) return fromSeed(best);
  }

  if (type == TxnType.income &&
      amount != null &&
      amount != 0 &&
      date != null &&
      date.isNotEmpty &&
      looksLikeSalary(payee, amount, date, history)) {
    return _specialSuggestion(payee, SpecialKind.salary);
  }
  return null;
}

/* ------------------------------------------------------- top 3 (#17) */

typedef CategoryPick = ({String category, String? subcategory, int count});

/// The categories most used for [payee], most used first; ties go to the most
/// recent.
List<CategoryPick> topCategoriesFor(
  String payee,
  List<HistoryTxn> history, {
  int n = 3,
}) {
  final want = payee.trim().toLowerCase();
  if (want.isEmpty) return const [];
  final tally =
      <String, ({String category, String? sub, int count, String last})>{};
  for (final h in history) {
    final c = h.category;
    if (c == null || c.isEmpty) continue;
    if (cleanPayee(h.description ?? '').payee.toLowerCase() != want) continue;
    final key = '$c\u0000${h.subcategory ?? ''}';
    final t =
        tally[key] ?? (category: c, sub: h.subcategory, count: 0, last: '');
    tally[key] = (
      category: t.category,
      sub: t.sub,
      count: t.count + 1,
      last: h.date.compareTo(t.last) > 0 ? h.date : t.last,
    );
  }
  final entries = tally.values.toList();
  final order = {for (var i = 0; i < entries.length; i++) entries[i]: i};
  entries.sort((a, b) {
    final byCount = b.count - a.count;
    if (byCount != 0) return byCount;
    final byLast = b.last.compareTo(a.last);
    if (byLast != 0) return byLast;
    return order[a]! - order[b]!; // stable, like the web's sort
  });
  return [
    for (final t in entries.take(n))
      (category: t.category, subcategory: t.sub, count: t.count),
  ];
}

/* ------------------------------------------------------ learning (#13) */

/// Whether to ask "Always put X in Y?": the choice differs from what was
/// suggested.
bool shouldOfferRule(
  String payee,
  Suggestion? suggestion, {
  required String category,
  required String? subcategory,
}) {
  if (payee.trim().isEmpty) return false;
  if (suggestion == null) return true;
  return suggestion.category != category ||
      suggestion.subcategory != subcategory;
}

final _rand = Random.secure();

String _randomId() {
  String hex(int n) =>
      List.generate(n, (_) => _rand.nextInt(16).toRadixString(16)).join();
  return '${hex(8)}-${hex(4)}-4${hex(3)}-${(8 + _rand.nextInt(4)).toRadixString(16)}${hex(3)}-${hex(12)}';
}

/// The rules with one for this payee (or UPI ID) set to the chosen category.
List<MerchantRule> withLearnedRule(
  List<MerchantRule> rules, {
  required String payee,
  required TxnType type,
  required String category,
  required String? subcategory,
  String? vpa,
  DateTime? now,
  String Function()? newId,
}) {
  final useVpa = vpa != null && vpa.isNotEmpty;
  final kind = useVpa ? MerchantRuleKind.vpa : MerchantRuleKind.payee;
  final pattern = (useVpa ? vpa : payee).trim().toLowerCase();
  final updatedAt = (now ?? DateTime.now()).toUtc().toIso8601String();
  final sub = type == TxnType.expense ? subcategory : null;
  final i = rules.indexWhere(
    (r) =>
        r.kind == kind &&
        r.patterns.contains(pattern) &&
        (r.type == null || r.type == type),
  );
  final next = [...rules];
  if (i >= 0) {
    final old = rules[i];
    next
      ..removeAt(i)
      ..add(
        old.copyWith(
          category: category,
          subcategory: () => sub,
          name: () => old.name ?? payee,
          updatedAt: updatedAt,
        ),
      );
  } else {
    next.add(
      MerchantRule(
        id: (newId ?? _randomId)(),
        kind: kind,
        patterns: [pattern],
        name: payee,
        type: type,
        category: category,
        subcategory: sub,
        updatedAt: updatedAt,
      ),
    );
  }
  return trimRules(next);
}

/// At most [kMaxMerchantRules]: the oldest go first.
List<MerchantRule> trimRules(List<MerchantRule> rules) =>
    rules.length <= kMaxMerchantRules
    ? [...rules]
    : rules.sublist(rules.length - kMaxMerchantRules);

/// A new rule id (UUID v4 shape).
String newMerchantRuleId() => _randomId();

/* ------------------------------------------------ own transfers (#15) */

class TransferCandidate {
  const TransferCandidate({
    required this.id,
    required this.type,
    required this.amount,
    required this.accountId,
    required this.date,
    this.isTransfer = false,
  });

  final String id;
  final TxnType type;
  final double amount;
  final String? accountId;

  /// "yyyy-mm-dd" or ISO.
  final String date;
  final bool isTransfer;
}

typedef TransferPair = ({String outId, String inId, double amount});

double _dayNum(String iso) {
  final p = (iso.length >= 10 ? iso.substring(0, 10) : iso).split('-');
  int at(int i) => i < p.length ? int.tryParse(p[i]) ?? 0 : 0;
  return DateTime.utc(at(0), at(1), at(2)).millisecondsSinceEpoch /
      Duration.millisecondsPerDay;
}

/// An expense from one of the workspace's accounts and an income of the same
/// amount into another within three days: probably one move between the
/// person's own accounts. Each row is used once; closest dates pair first.
List<TransferPair> findOwnTransfers(
  List<TransferCandidate> txns, {
  Set<String> skip = const {},
}) {
  bool usable(TransferCandidate t) =>
      t.accountId != null &&
      t.accountId!.isNotEmpty &&
      !t.isTransfer &&
      !skip.contains(t.id);
  final outs = [
    for (final t in txns)
      if (t.type == TxnType.expense && usable(t)) t,
  ];
  final ins = [
    for (final t in txns)
      if (t.type == TxnType.income && usable(t)) t,
  ];
  final options =
      <({TransferCandidate o, TransferCandidate i, double gap, int at})>[];
  for (final o in outs) {
    for (final i in ins) {
      if (o.accountId == i.accountId) continue;
      if ((o.amount - i.amount).abs() > 0.005) continue;
      final gap = (_dayNum(o.date) - _dayNum(i.date)).abs();
      if (gap <= 3) options.add((o: o, i: i, gap: gap, at: options.length));
    }
  }
  options.sort((a, b) {
    final byGap = a.gap.compareTo(b.gap);
    if (byGap != 0) return byGap;
    final byDate = a.o.date.compareTo(b.o.date);
    if (byDate != 0) return byDate;
    final byId = a.o.id.compareTo(b.o.id);
    if (byId != 0) return byId;
    return a.at - b.at;
  });
  final used = <String>{};
  final pairs = <TransferPair>[];
  for (final x in options) {
    if (used.contains(x.o.id) || used.contains(x.i.id)) continue;
    used
      ..add(x.o.id)
      ..add(x.i.id);
    pairs.add((outId: x.o.id, inId: x.i.id, amount: x.o.amount));
  }
  return pairs;
}

/// The device-local key a dismissed pair is remembered under.
String transferPairKey(TransferPair p) => '${p.outId}|${p.inId}';

/* ------------------------------------------------------ imports (#11) */

/// Rows on or after [from] ("yyyy-mm-dd"); with no date, all of them.
({List<T> kept, int skipped}) importFrom<T>(
  List<T> rows,
  String? from,
  String Function(T row) dateOf,
) {
  if (from == null || from.isEmpty) return (kept: [...rows], skipped: 0);
  final kept = [
    for (final r in rows)
      if (_day(dateOf(r)).compareTo(from) >= 0) r,
  ];
  return (kept: kept, skipped: rows.length - kept.length);
}

String _day(String iso) => iso.length >= 10 ? iso.substring(0, 10) : iso;

/* ------------------------------------------------ rules screen (#15) */

/// Patterns as stored: lower-case, trimmed, no blanks or repeats (commas or
/// new lines separate them).
List<String> parsePatterns(String s) => {
  for (final p in s.split(RegExp(r'[,\n]')))
    if (p.trim().isNotEmpty) p.trim().toLowerCase(),
}.toList();
