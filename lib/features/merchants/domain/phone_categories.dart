import '../../../domain/constants.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../../transactions/domain/transaction.dart';
import 'merchant_engine.dart';

/// The phone's expense categories are partly its own names ("Transport",
/// "Shopping") where the web and the merchant engine use group names
/// ("Travel & Transport", "Shopping & Personal"). Rules and seeds store group
/// names; these map between the two.

/// The stored (web) form of a category picked on the phone.
String storedCategoryFor(TxnType type, String phoneCategory) {
  if (type != TxnType.expense) return phoneCategory;
  return groupNameForCategory(phoneCategory) ?? phoneCategory;
}

/// The phone category to pick for a [stored] one: itself when the picker
/// offers it, else the first built-in phone category filed under that group
/// ("Travel & Transport" → "Transport"), else [stored] as it is (the picker
/// keeps an unknown pick as an extra choice).
String phoneCategoryFor(TxnType type, String stored, Iterable<String> choices) {
  final offered = choices.toSet();
  if (offered.contains(stored)) return stored;
  if (type == TxnType.expense) {
    for (final c in kExpenseCategories) {
      if (offered.contains(c) && groupNameForCategory(c) == stored) return c;
    }
    for (final c in kExpenseCategories) {
      if (groupNameForCategory(c) == stored) return c;
    }
  }
  return stored;
}

/// "Food & Dining › Outside Food", "Salary".
String categoryLabel(String category, String? sub) =>
    sub == null || sub.isEmpty ? category : '$category › $sub';

/// The note of [t] without the web's markers and without a leading built-in
/// subcategory (`Outside Food · Swiggy` → `Swiggy`), and that subcategory.
({String? sub, String text}) noteParts(
  TransactionEntity t, {
  Map<String, List<String>> customSubs = const {},
}) {
  final text = t.note.text;
  if (t.type != TxnType.expense) return (sub: null, text: text);
  final split = splitDescription(text, subOptionsFor(t.category, customSubs));
  return (sub: split.sub, text: split.note);
}

/// The past transactions the engine learns from, in its stored form.
List<HistoryTxn> historyFrom(
  Iterable<TransactionEntity> rows, {
  Map<String, List<String>> customSubs = const {},
}) => [
  for (final t in rows)
    if (t.type != TxnType.transfer)
      () {
        final parts = noteParts(t, customSubs: customSubs);
        return HistoryTxn(
          description: parts.text,
          type: t.type,
          amount: t.amount.amount.toDouble(),
          date: isoDay(t.occurredAt.toLocal()),
          category: storedCategoryFor(t.type, t.category),
          subcategory: parts.sub,
        );
      }(),
];

final _letter = RegExp(r'[A-Za-z0-9]');

/// The payee's first letter or digit for the row's round tile, or null when
/// the row has no note to take one from. As the web's `payeeLetter`, read
/// from the note without its markers.
String? payeeLetter(TransactionEntity t) {
  final text = t.note.text;
  if (text.isEmpty) return null;
  final payee = cleanPayee(text).payee;
  final m = _letter.firstMatch(payee);
  return m?.group(0)?.toUpperCase();
}

/// An expense counted in "Hidden charges": filed under Bank Charges, or its
/// note reads like a bank charge.
bool isBankCharge(TransactionEntity t) {
  if (t.type != TxnType.expense) return false;
  final parts = noteParts(t);
  if (parts.sub == kChargesSub) return true;
  return specialFor(parts.text, TxnType.expense) == SpecialKind.charges;
}
