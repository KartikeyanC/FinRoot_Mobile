import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/home/domain/cash_flow.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared cases: byte-identical with the web's src/lib/cashFlowVectors.json.
void main() {
  final json =
      jsonDecode(File('test/fixtures/cash_flow_vectors.json').readAsStringSync())
          as Map<String, dynamic>;
  final today = json['today'] as String;
  final types = (json['accountTypes'] as Map).cast<String, String>();
  final txns = [
    for (final t in (json['txns'] as List).cast<Map<String, dynamic>>())
      (
        type: t['type'] as String,
        amount: (t['amount'] as num).toDouble(),
        day: t['day'] as String,
        category: t['category'] as String,
        accountId: t['account_id'] as String?,
        transferToAccountId: t['transfer_to_account_id'] as String?,
      ),
  ];

  group('shared cash-flow vectors', () {
    for (final c in (json['cases'] as List).cast<Map<String, dynamic>>()) {
      final view = CashFlowView.parse(c['view']);
      final r = c['result'] as Map<String, dynamic>;
      test('${view.period.id} over ${view.accounts.join(', ')}', () {
        final f = cashFlow(txns, types, view, today);
        expect(
          (f.from, f.to, f.moneyIn, f.moneyOut, f.invested, f.left),
          (
            r['from'],
            r['to'],
            (r['moneyIn'] as num).toDouble(),
            (r['moneyOut'] as num).toDouble(),
            (r['invested'] as num).toDouble(),
            (r['left'] as num).toDouble(),
          ),
        );
      });
    }
    for (final r in (json['ranges'] as List).cast<Map<String, dynamic>>()) {
      test('${r['period']} on ${r['today']}', () {
        final range = cashFlowRange(
          CashFlowPeriod.fromId(r['period'])!,
          r['today'] as String,
        );
        expect((range.from, range.to), (r['from'], r['to']));
      });
    }
  });

  // R5: the Refund Center's matches, netted before cashFlow() as
  // cashFlowTxnOf() does.
  final refundTxns = [
    for (final t in (json['refundTxns'] as List).cast<Map<String, dynamic>>())
      (
        type: t['type'] as String,
        amount: cashFlowNet(
          t['type'] as String,
          (t['amount'] as num).toDouble(),
          (t['refunded'] as num? ?? 0).toDouble(),
        ),
        day: t['day'] as String,
        category: t['category'] as String,
        accountId: t['account_id'] as String?,
        transferToAccountId: t['transfer_to_account_id'] as String?,
      ),
  ];
  group('refunds', () {
    for (final c in (json['refundCases'] as List)
        .cast<Map<String, dynamic>>()) {
      final view = CashFlowView.parse(c['view']);
      final r = c['result'] as Map<String, dynamic>;
      test('${view.period.id} over ${view.accounts.join(', ')}', () {
        final f = cashFlow(refundTxns, types, view, today);
        expect(
          (f.from, f.to, f.moneyIn, f.moneyOut, f.invested, f.left),
          (
            r['from'],
            r['to'],
            (r['moneyIn'] as num).toDouble(),
            (r['moneyOut'] as num).toDouble(),
            (r['invested'] as num).toDouble(),
            (r['left'] as num).toDouble(),
          ),
        );
      });
    }
    test('a transfer is never netted; nothing goes below zero', () {
      expect(cashFlowNet('transfer', 500, 200), 500);
      expect(cashFlowNet('expense', 100, 250), 0);
      expect(cashFlowNet('income', 0.3, 0.1), 0.2);
    });
  });

  test('a stored view falls back for anything unknown', () {
    expect(CashFlowView.parse(null).period, CashFlowPeriod.month);
    final v = CashFlowView.parse('{"period":"decade","accounts":["a",2]}');
    expect(v.period, CashFlowPeriod.month);
    expect(v.accounts, ['a']);
    final y = CashFlowView.parse(const CashFlowView(
      period: CashFlowPeriod.year,
      accounts: ['x'],
    ).encode());
    expect(y.period, CashFlowPeriod.year);
    expect(y.accounts, ['x']);
  });
}
