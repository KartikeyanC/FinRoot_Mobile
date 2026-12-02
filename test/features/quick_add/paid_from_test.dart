import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/accounts/domain/account.dart';
import 'package:finroot_mobile/features/accounts/domain/account_draft.dart';
import 'package:finroot_mobile/features/quick_add/domain/paid_from.dart';
import 'package:flutter_test/flutter_test.dart';

AccountEntity _a(String type, [String? name]) =>
    AccountEntity(id: 'id-${name ?? type}', name: name ?? type, type: type);

void main() {
  final all = [for (final t in kAccountTypes) _a(t)];
  List<String> types(PaidFrom how) => [
    for (final a in how.accountsIn(all)) a.type,
  ];

  test('each way of paying offers the accounts that fit it', () {
    expect(types(PaidFrom.bank), ['bank', 'investment', 'other']);
    expect(types(PaidFrom.debit), ['debit', 'bank']);
    expect(types(PaidFrom.credit), ['credit']);
    expect(types(PaidFrom.wallet), ['wallet']);
    expect(types(PaidFrom.cash), ['cash']);
  });

  test('every account can be reached, whatever its type', () {
    final reachable = {
      for (final how in PaidFrom.values)
        for (final a in how.accountsIn([...all, _a('crypto')])) a.id,
    };
    expect(reachable, {for (final a in all) a.id, 'id-crypto'});
  });

  test('payment modes are ones the web knows', () {
    for (final how in PaidFrom.values) {
      if (how.paymentMode != null) {
        expect(kPaymentModes, contains(how.paymentMode));
      }
    }
    expect(PaidFrom.bank.paymentMode, isNull);
  });

  test('the summary names the account and how it was paid', () {
    final iob = _a('bank', 'IOB');
    expect(paidFromSummary(null, null), 'No account chosen');
    expect(paidFromSummary(PaidFrom.bank, null), 'No account chosen');
    expect(paidFromSummary(PaidFrom.bank, iob), 'From IOB');
    expect(paidFromSummary(PaidFrom.debit, iob), 'From IOB · Debit card');
    expect(paidFromSummary(PaidFrom.cash, null), 'Cash · no account');
    expect(
      paidFromSummary(PaidFrom.credit, _a('credit', 'Amazon Pay ICICI')),
      'From Amazon Pay ICICI',
      reason: 'a credit card account already says how it was paid',
    );
  });
}
