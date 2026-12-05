import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/refunds/domain/refunds.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared Refund Center cases: byte-identical with the web's
/// src/lib/refundVectors.json.
void main() {
  final json =
      jsonDecode(File('test/fixtures/refund_vectors.json').readAsStringSync())
          as Map<String, dynamic>;
  List<Map<String, dynamic>> list(String k) =>
      (json[k] as List).cast<Map<String, dynamic>>();

  final txns = [
    for (final t in list('transactions'))
      RefundTxn(
        id: t['id'] as String,
        type: t['type'] as String,
        amount: (t['amount'] as num).toDouble(),
        occurredAt: DateTime.parse(t['occurred_at'] as String),
        description: t['description'] as String?,
      ),
  ];
  final claims = [for (final c in list('claims')) RefundClaim.fromRow(c)];
  final links = [for (final l in list('links')) RefundLink.fromRow(l)];
  RefundTxn tx(String id) => txns.firstWhere((t) => t.id == id);
  RefundClaim claim(String id) => claims.firstWhere((c) => c.id == id);
  final expenses = {
    for (final t in txns)
      if (t.type == 'expense') t.id: t,
  };
  final incomes = [for (final t in txns) if (t.type == 'income') t];
  double d(Object? n) => (n as num).toDouble();

  group('refund_vectors.json (shared with the web)', () {
    for (final v in list('claimProgress')) {
      test('claimProgress ${v['claim']}: ${v['why']}', () {
        final p = claimProgress(claim(v['claim'] as String), links);
        expect(
          (p.expected, p.received, p.pending, p.surplus, p.settled),
          (
            d(v['expected']),
            d(v['received']),
            d(v['pending']),
            d(v['surplus']),
            v['settled'],
          ),
        );
      });
    }
    for (final v in list('netAmount')) {
      test('netAmount ${v['tx']}: ${v['why']}', () {
        final id = v['tx'] as String;
        expect(netAmount(tx(id).amount, refundedByTxn(links)[id]), d(v['net']));
      });
    }
    for (final v in list('repaymentLeft')) {
      test('repaymentLeft ${v['tx']}', () {
        expect(repaymentLeft(tx(v['tx'] as String), links), d(v['left']));
      });
    }
    for (final v in list('expenseRoom')) {
      test('expenseRoom ${v['tx']}', () {
        expect(expenseRoom(tx(v['tx'] as String), links), d(v['room']));
      });
    }
    for (final v in list('defaultLinkAmount')) {
      test('defaultLinkAmount ${v['claim']} <- ${v['repayment']}: ${v['why']}',
          () {
        final c = claim(v['claim'] as String);
        expect(
          defaultLinkAmount(c, tx(c.expenseId), tx(v['repayment'] as String), links),
          d(v['amount']),
        );
      });
    }
    test('groupSummaries', () {
      final got = [
        for (final g in groupSummaries(claims, links))
          {
            'name': g.name,
            'claims': g.claims,
            'settled': g.settled,
            'expected': g.expected,
            'received': g.received,
            'pending': g.pending,
            'surplus': g.surplus,
          },
      ];
      final want = [
        for (final g in list('groupSummaries'))
          {
            'name': g['name'],
            'claims': g['claims'],
            'settled': g['settled'],
            'expected': d(g['expected']),
            'received': d(g['received']),
            'pending': d(g['pending']),
            'surplus': d(g['surplus']),
          },
      ];
      expect(got, want);
    });
    test('pendingTotal', () {
      final p = pendingTotal(claims, links);
      final want = json['pendingTotal'] as Map<String, dynamic>;
      expect((p.amount, p.count), (d(want['amount']), want['count']));
    });
    for (final v in list('suggestRepayments')) {
      test('suggestRepayments ${v['claim']}: ${v['why']}', () {
        final c = claim(v['claim'] as String);
        expect(
          [for (final r in suggestRepayments(c, tx(c.expenseId), incomes, links)) r.id],
          (v['ids'] as List).cast<String>(),
        );
      });
    }
    for (final v in list('suggestClaims')) {
      test('suggestClaims ${v['repayment']}: ${v['why']}', () {
        expect(
          [
            for (final c in suggestClaims(
              tx(v['repayment'] as String),
              claims,
              expenses,
              links,
            ))
              c.id,
          ],
          (v['ids'] as List).cast<String>(),
        );
      });
    }
    test('groupNames', () {
      expect(groupNames(claims), (json['groupNames'] as List).cast<String>());
    });
  });

  group('refund helpers', () {
    test('netAmount never goes below zero and ignores a sign', () {
      expect(netAmount(100, 250), 0);
      expect(netAmount(-100, 40), 60);
      expect(netAmount(99.99, null), 99.99);
    });
    test('knows the migration is missing', () {
      expect(
        isRefundsMissing(
          code: 'PGRST205',
          message: "Could not find the table 'public.refund_claims'",
        ),
        isTrue,
      );
      expect(
        isRefundsMissing(code: '42501', message: 'permission denied'),
        isFalse,
      );
    });
    test("turns the server's refusals into plain words", () {
      expect(
        refundErrorMessage('more than this repayment has left (10 of 300)'),
        contains('payment has left'),
      );
      expect(
        refundErrorMessage('expected amount is more than the expense'),
        contains("can't expect back"),
      );
      expect(refundErrorMessage('something else'), isNull);
    });
  });
}
