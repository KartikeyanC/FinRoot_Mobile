import '../../../core/money/money.dart';
import '../../merchants/domain/merchant_engine.dart';
import '../../merchants/domain/phone_categories.dart';
import '../../payment_capture/domain/detected_payment.dart';
import '../../payment_capture/domain/dividend_sms.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../../quick_add/domain/quick_add_draft.dart';

/// The note a detected payment is saved with: who was paid (or the dividend
/// line) and its reference, so it is searchable and recognisable later.
String detectedNote(DetectedPayment p) => [
  if (p.dividend)
    dividendNote(
      company: p.counterparty,
      bank: p.bank,
      accountLast4: p.accountLast4,
    )
  else if (p.counterparty != null)
    p.headline,
  if (p.reference != null) 'Ref ${p.reference}',
].where((s) => s.isNotEmpty).join(' · ');

/// What a one-tap Confirm saves for a detected payment: the same fields
/// Quick Add would fill in from it, with the category the merchant engine
/// guesses from who was paid (Other when it has no guess).
class DetectedSave {
  const DetectedSave({
    required this.kind,
    required this.amount,
    required this.occurredAt,
    required this.category,
    required this.note,
    required this.guessed,
    this.paymentMode,
  });

  final QuickAddKind kind;
  final Money amount;
  final DateTime occurredAt;
  final String category;

  /// With a guessed subcategory in front (`Outside Food · Paid to Swiggy`).
  final String note;
  final String? paymentMode;

  /// The category came from the merchant engine (or is Dividend), not the
  /// Other fallback.
  final bool guessed;
}

DetectedSave detectedSaveFor(
  DetectedPayment p, {
  List<MerchantRule> rules = const [],
  List<HistoryTxn> history = const [],
  List<String> customCategories = const [],
  Map<String, List<String>> customSubs = const {},
}) {
  final kind = p.isPaid ? QuickAddKind.expense : QuickAddKind.income;
  final note = detectedNote(p);
  final base = DetectedSave(
    kind: kind,
    amount: p.amount,
    occurredAt: p.occurredAt,
    category: 'Other',
    note: note,
    guessed: false,
    paymentMode: p.paymentMode,
  );
  if (p.dividend) {
    return DetectedSave(
      kind: kind,
      amount: p.amount,
      occurredAt: p.occurredAt,
      category: 'Dividend',
      note: note,
      guessed: true,
      paymentMode: p.paymentMode,
    );
  }
  final who = p.counterparty;
  if (who == null || who.trim().isEmpty) return base;
  final s = suggest(
    description: who,
    type: kind.txnType,
    amount: p.amount.amount.toDouble(),
    date: isoDay(p.occurredAt),
    rules: rules,
    history: history,
  );
  if (s == null) return base;
  final choices = [
    ...kind.categories,
    if (kind == QuickAddKind.expense) ...customCategories,
  ];
  final category = phoneCategoryFor(kind.txnType, s.category, choices);
  final sub =
      kind == QuickAddKind.expense &&
          s.subcategory != null &&
          subOptionsFor(category, customSubs).contains(s.subcategory)
      ? s.subcategory
      : null;
  return DetectedSave(
    kind: kind,
    amount: p.amount,
    occurredAt: p.occurredAt,
    category: category,
    note: kind == QuickAddKind.expense ? composeDescription(sub, note) : note,
    guessed: true,
    paymentMode: p.paymentMode,
  );
}
