// R10 (0.1.53), Fold parity #38: a credit card's bill, and paying it by UPI.
// Pure. The web has the same rules (src/lib/cards/cardBill.ts) and both run
// the "bills" and "upi" cases of the shared credit vectors.
//
// The bill is the last statement's spending; payments into the card since that
// statement (CardSummary.paid) count against it. A payment made with "Pay by
// UPI" is recorded as a transfer into the card, so it lands in the same place
// and the bill shows as paid by itself: that is the link between the two.

import '../../documents/domain/doc_text.dart' show round2;

/// The workspace setting: card id → the UPI ID its bank gave for its bill.
const cardBillPaySettingKey = 'card_bill_pay';

/// "none", "due", "part" or "paid".
typedef BillStatus = String;

class CardBill {
  const CardBill({
    required this.amount,
    required this.paid,
    required this.left,
    required this.status,
  });

  /// The last statement's spending.
  final double amount;
  final double paid;

  /// What is still to pay on it.
  final double left;
  final BillStatus status;

  Map<String, Object?> toJson() => {
    'amount': amount,
    'paid': paid,
    'left': left,
    'status': status,
  };
}

double _atLeast0(double v) => v < 0 ? 0 : v;

/// The bill from a card's summary: [lastCycle] (null with no statement day),
/// [lastSpent] that cycle's spending and [paid] paid into the card since.
CardBill cardBill({
  required String? lastCycle,
  required double lastSpent,
  required double paid,
}) {
  final amount = lastCycle != null ? round2(_atLeast0(lastSpent)) : 0.0;
  final p = round2(_atLeast0(paid));
  final left = round2(_atLeast0(amount - p));
  final status = amount <= 0
      ? 'none'
      : left <= 0
      ? 'paid'
      : p > 0
      ? 'part'
      : 'due';
  return CardBill(amount: amount, paid: p, left: left, status: status);
}

/// What "Pay by UPI" offers first: the bill left, else everything owed.
double suggestedPayment(CardBill bill, double owed) =>
    bill.left > 0 ? bill.left : round2(_atLeast0(owed));

final _upiId = RegExp(
  r'^[a-z0-9][a-z0-9._-]{1,255}@[a-z][a-z0-9.-]{1,63}$',
  caseSensitive: false,
);

/// A UPI ID: name@handle.
bool isUpiId(String v) => _upiId.hasMatch(v.trim());

/// The upi://pay link any UPI app opens (NPCI's deep-link spec): payee, name,
/// amount with two decimals, INR, and a note. Values are URL-encoded.
String upiPayLink({
  required String upiId,
  required String name,
  required double amount,
  String? note,
}) {
  final n = note?.trim() ?? '';
  final q = [
    ('pa', upiId.trim()),
    ('pn', name.trim()),
    ('am', round2(amount).toStringAsFixed(2)),
    ('cu', 'INR'),
    if (n.isNotEmpty) ('tn', n.length > 80 ? n.substring(0, 80) : n),
  ];
  // "@" stays as it is: some UPI apps do not decode %40 in the payee.
  return 'upi://pay?${q.map((e) => '${e.$1}=${Uri.encodeComponent(e.$2).replaceAll('%40', '@')}').join('&')}';
}

/// Card id → the UPI ID its bank gave for paying the card's bill.
Map<String, String> parseCardBillPay(Object? raw) {
  final out = <String, String>{};
  if (raw is! Map) return out;
  for (final e in raw.entries) {
    final v = e.value;
    final upi = v is Map ? v['upiId'] : null;
    if (e.key is String && upi is String && isUpiId(upi)) {
      out[e.key as String] = upi.trim();
    }
  }
  return out;
}

/// [setting] with [id]'s UPI ID set, or removed when [upiId] is null or not
/// a UPI ID.
Map<String, String> withCardUpi(
  Map<String, String> setting,
  String id,
  String? upiId,
) {
  final next = {...setting};
  if (upiId != null && isUpiId(upiId)) {
    next[id] = upiId.trim();
  } else {
    next.remove(id);
  }
  return next;
}

/// The stored shape: `{id: {upiId}}`.
Map<String, Object> cardBillPayToJson(Map<String, String> setting) => {
  for (final e in setting.entries) e.key: {'upiId': e.value},
};
