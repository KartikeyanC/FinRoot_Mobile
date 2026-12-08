import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/cards/domain/card_bill.dart';
import 'package:finroot_mobile/features/credit/domain/credit_loans.dart';
import 'package:finroot_mobile/features/credit/domain/credit_report.dart';
import 'package:finroot_mobile/features/credit/domain/credit_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared credit vectors. test/fixtures/credit_vectors.json is
/// byte-identical to the web's src/lib/credit/creditVectors.json; this mirrors
/// creditVectors.test.ts.
void main() {
  final v = jsonDecode(
    File('test/fixtures/credit_vectors.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  List<Map<String, dynamic>> cases(String k) =>
      (v[k] as List).cast<Map<String, dynamic>>();
  CreditAccount account(Object? j) =>
      CreditAccount.fromJson(Map<String, dynamic>.from(j! as Map));

  test('the web and phone copies are the same file', () {
    final web = File('../_extracted/src/lib/credit/creditVectors.json');
    if (!web.existsSync()) return; // a checkout without the web app beside it
    expect(
      File('test/fixtures/credit_vectors.json').readAsBytesSync(),
      web.readAsBytesSync(),
    );
  });

  group('shared credit vectors', () {
    for (final c in cases('reports')) {
      test('report: ${c['name']}', () {
        final got = readCreditReport((c['lines'] as List).cast<String>());
        expect(_json(got.toJson()), _json(c['expect']));
      });
    }
    for (final c in cases('loans')) {
      test('loan: ${c['name']}', () {
        final got = loanPlan(
          account(c['account']),
          c['today'] as String,
          (c['emi'] as num?)?.toDouble(),
        );
        expect(_json(got?.toJson()), _json(c['expect']));
      });
    }
    for (final c in cases('tracked')) {
      test('tracked: ${c['name']}', () {
        final debts = [
          for (final d in (c['debts'] as List).cast<Map<String, dynamic>>())
            (lender: d['lender'] as String, notes: d['notes'] as String?),
        ];
        expect(alreadyTracked(account(c['account']), debts), c['expect']);
      });
    }
    for (final c in cases('bills')) {
      test('bill: ${c['name']}', () {
        final s = c['summary'] as Map<String, dynamic>;
        final got = cardBill(
          lastCycle: s['lastCycle'] as String?,
          lastSpent: (s['lastSpent'] as num).toDouble(),
          paid: (s['paid'] as num).toDouble(),
        );
        expect(_json(got.toJson()), _json(c['expect']));
      });
    }
    for (final c in cases('upi')) {
      test('upi: ${c['name']}', () {
        final i = c['input'] as Map<String, dynamic>;
        expect(
          upiPayLink(
            upiId: i['upiId'] as String,
            name: i['name'] as String,
            amount: (i['amount'] as num).toDouble(),
            note: i['note'] as String?,
          ),
          c['expect'],
        );
      });
    }
    for (final c in cases('upiIds')) {
      test('upi id: ${c['value']}', () {
        expect(isUpiId(c['value'] as String), c['expect']);
      });
    }
  });

  group('credit report extras', () {
    test('says when a read is worth showing', () {
      final first = cases('reports').first['expect'] as Map<String, dynamic>;
      expect(creditReadUseful(CreditReportRead.fromJson(first)), isTrue);
      expect(
        creditReadUseful(readCreditReport(['Grocery bill', 'Total 1,234.00'])),
        isFalse,
      );
    });

    test('bands scores', () {
      expect([780, 720, 660, 600].map((s) => scoreBand(s).key), [
        'excellent',
        'good',
        'fair',
        'poor',
      ]);
    });

    test('totals open accounts', () {
      final first = cases('reports').first['expect'] as Map<String, dynamic>;
      final t = reportTotals(CreditReportRead.fromJson(first).accounts);
      expect(_json(t.toJson()), {
        'openAccounts': 2.0,
        'closedAccounts': 1.0,
        'loanBalance': 1840500.0,
        'overdue': 0.0,
        'cardUse': 38250 / 200000,
      });
    });

    test('suggests the bill left, else what is owed', () {
      expect(
        suggestedPayment(
          cardBill(lastCycle: '2026-11', lastSpent: 900, paid: 100),
          2000,
        ),
        800,
      );
      expect(
        suggestedPayment(
          cardBill(lastCycle: '2026-11', lastSpent: 900, paid: 900),
          2000,
        ),
        2000,
      );
    });

    test('keeps only valid card UPI IDs', () {
      expect(
        parseCardBillPay({
          'a': {'upiId': 'xy@hdfc'},
          'b': {'upiId': 'bad'},
          'c': 3,
        }),
        {'a': 'xy@hdfc'},
      );
      expect(withCardUpi({'a': 'xy@hdfc'}, 'a', null), isEmpty);
      expect(withCardUpi({}, 'b', '  yz@icici '), {'b': 'yz@icici'});
      expect(cardBillPayToJson({'b': 'yz@icici'}), {
        'b': {'upiId': 'yz@icici'},
      });
    });
  });

  group('shared credit store vectors', () {
    for (final c in cases('store')) {
      test('store: ${c['name']}', () {
        final next = withReport(
          parseCreditReport(c['prev']),
          CreditReportRead.fromJson(c['read'] as Map<String, dynamic>),
          c['source'] as String,
          c['now'] as String,
        );
        expect(_json(next.toJson()), _json(c['expect']));
        expect(_json(scoreChange(next)), _json(c['change']));
      });
    }
    for (final c in cases('storeParse')) {
      test('parse: ${c['name']}', () {
        expect(
          _json(parseCreditReport(c['raw'])?.toJson()),
          _json(c['expect']),
        );
      });
    }
  });
}

/// JSON with every number as a double, so 24500 and 24500.0 compare equal.
Object? _json(Object? x) => switch (x) {
  final num n => n.toDouble(),
  final Map<dynamic, dynamic> m => {
    for (final e in m.entries) e.key: _json(e.value),
  },
  final List<dynamic> l => [for (final e in l) _json(e)],
  _ => x,
};
