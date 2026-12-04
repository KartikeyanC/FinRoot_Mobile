import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/features/payment_capture/domain/detected_payment.dart';
import 'package:finroot_mobile/features/quick_add/domain/quick_add_draft.dart';
import 'package:finroot_mobile/features/review/domain/detected_save.dart';
import 'package:flutter_test/flutter_test.dart';

DetectedPayment _payment({
  String? who,
  PaymentDirection direction = PaymentDirection.paid,
  String? reference,
  bool dividend = false,
}) => DetectedPayment(
  noticeIds: const ['n1'],
  amount: Money.parse('385'),
  direction: direction,
  occurredAt: DateTime(2026, 12, 3, 10),
  sources: const ['Google Pay'],
  counterparty: who,
  reference: reference,
  paymentMode: 'UPI',
  dividend: dividend,
);

void main() {
  test('a known shop gets its category, and the note keeps the payee', () {
    final s = detectedSaveFor(_payment(who: 'Uber', reference: '412345'));
    expect(s.kind, QuickAddKind.expense);
    expect(s.guessed, isTrue);
    expect(s.category, isNot('Other'));
    expect(s.note, contains('Paid to Uber'));
    expect(s.note, contains('Ref 412345'));
    expect(s.paymentMode, 'UPI');
    expect(s.amount, Money.parse('385'));
  });

  test('an unknown payee falls back to Other, unguessed', () {
    final s = detectedSaveFor(_payment(who: 'Ravi Kumar'));
    expect(s.category, 'Other');
    expect(s.guessed, isFalse);
    expect(s.note, 'Paid to Ravi Kumar');
  });

  test('no payee at all is Other', () {
    final s = detectedSaveFor(_payment());
    expect(s.category, 'Other');
    expect(s.note, '');
  });

  test('money received is income', () {
    final s = detectedSaveFor(
      _payment(who: 'Ravi', direction: PaymentDirection.received),
    );
    expect(s.kind, QuickAddKind.income);
  });

  test('a dividend is saved as Dividend', () {
    final s = detectedSaveFor(
      _payment(
        who: 'Infosys',
        direction: PaymentDirection.received,
        dividend: true,
      ),
    );
    expect(s.category, 'Dividend');
    expect(s.guessed, isTrue);
    expect(s.kind, QuickAddKind.income);
  });

  test('detectedNote matches what Quick Add is filled with', () {
    expect(
      detectedNote(_payment(who: 'Swiggy', reference: '9')),
      'Paid to Swiggy · Ref 9',
    );
  });
}
