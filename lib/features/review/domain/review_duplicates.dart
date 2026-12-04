import '../../merchants/domain/clean.dart';
import '../../merchants/domain/merchant_engine.dart' show isoDay;
import '../../transactions/domain/transaction.dart';

/// The soft duplicate check of the review inbox (R3, #24). The same rule as
/// the web's `src/lib/review/review.ts`; both read the shared test cases in
/// `review_duplicate_vectors.json` / `reviewDuplicateVectors.json`.
///
/// Two rows look like duplicates when they are different rows of the same
/// type, the same amount to the paisa, on the same calendar day, on the same
/// account when both have one, and their payees are similar.
class DupRow {
  const DupRow({
    required this.id,
    required this.type,
    required this.amount,
    required this.day,
    this.account,
    this.description,
  });

  factory DupRow.of(TransactionEntity t) => DupRow(
    id: t.id,
    type: t.type.wire,
    amount: t.amount.amount.toDouble(),
    day: isoDay(t.occurredAt.toLocal()),
    account: t.accountId,
    description: t.description,
  );

  final String id;
  final String type;
  final double amount;

  /// `yyyy-mm-dd`, local calendar day.
  final String day;
  final String? account;
  final String? description;
}

final _word = RegExp(r'[a-z0-9]+');

/// Words of 3 or more letters in the cleaned payee, lowercased.
Set<String> _payeeWords(String payee) => {
  for (final m in _word.allMatches(payee.toLowerCase()))
    if (m.group(0)!.length >= 3) m.group(0)!,
};

bool _payeesSimilar(String? a, String? b) {
  final ca = cleanPayee(a);
  final cb = cleanPayee(b);
  if (ca.vpa != null && ca.vpa == cb.vpa) return true;
  final wa = _payeeWords(ca.payee);
  final wb = _payeeWords(cb.payee);
  if (wa.isEmpty || wb.isEmpty) return true;
  return wa.any(wb.contains);
}

int _paise(double v) => (v * 100).round();

bool looksLikeDuplicate(DupRow a, DupRow b) {
  if (a.id == b.id) return false;
  if (a.type != b.type) return false;
  if (_paise(a.amount) != _paise(b.amount)) return false;
  if (a.day != b.day) return false;
  if (a.account != null && b.account != null && a.account != b.account) {
    return false;
  }
  return _payeesSimilar(a.description, b.description);
}

/// The row in [ledger] that [pending] most likely repeats: a confirmed row
/// first, then the one nearest in time. Null when nothing matches.
TransactionEntity? findDuplicate(
  TransactionEntity pending,
  Iterable<TransactionEntity> ledger,
) {
  final me = DupRow.of(pending);
  TransactionEntity? best;
  for (final t in ledger) {
    if (!looksLikeDuplicate(me, DupRow.of(t))) continue;
    if (best == null || _better(t, best, pending)) best = t;
  }
  return best;
}

bool _better(TransactionEntity t, TransactionEntity best, TransactionEntity p) {
  if (t.needsReview != best.needsReview) return !t.needsReview;
  final dt = t.occurredAt.difference(p.occurredAt).abs();
  final db = best.occurredAt.difference(p.occurredAt).abs();
  return dt < db;
}
