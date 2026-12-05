import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/cards/domain/card_cycle.dart';
import 'package:finroot_mobile/features/cards/domain/card_summary.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared cases: byte-identical with the web's
/// src/lib/cards/cardCycleVectors.json.
void main() {
  final json =
      jsonDecode(
            File('test/fixtures/card_cycle_vectors.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  List<Map<String, dynamic>> cases(String k) =>
      (json[k] as List).cast<Map<String, dynamic>>();
  Map<String, String> moves(Object? m) =>
      (m as Map).map((k, v) => MapEntry(k as String, v as String));

  group('shared card-cycle vectors', () {
    for (final c in cases('cycleOf')) {
      test('cycleOf: ${c['why']}', () {
        expect(cycleOf(c['day'] as String, c['statementDay'] as int), c['cycle'] as String);
      });
    }
    for (final c in cases('cycleRange')) {
      test('cycleRange ${c['cycle']} on the ${c['statementDay']}', () {
        final r = cycleRange(c['cycle'] as String, c['statementDay'] as int);
        expect((r.start, r.end), (c['start'], c['end']));
      });
    }
    for (final c in cases('dueDate')) {
      test('dueDate: ${c['why']}', () {
        expect(dueDateOf(c['cycle'] as String, c['statementDay'] as int, c['dueDay'] as int), c['due']);
      });
    }
    for (final c in cases('txnCycle')) {
      test('txnCycle: ${c['why']}', () {
        expect(
          txnCycle(c['id'] as String, c['day'] as String, c['statementDay'] as int, moves(c['moves'])),
          c['cycle'] as String,
        );
      });
    }
    for (final c in cases('withMove')) {
      test('withMove: ${c['why']}', () {
        expect(
          withMove(
            moves(c['moves']),
            c['id'] as String,
            c['day'] as String,
            c['statementDay'] as int,
            c['to'] as String?,
          ),
          moves(c['result']),
        );
      });
    }
    for (final c in cases('choices')) {
      test('choices for ${c['day']}', () {
        expect(cycleChoices(c['day'] as String, c['statementDay'] as int), c['cycles']);
      });
    }
    for (final c in cases('shift')) {
      test('shift ${c['cycle']} by ${c['by']}', () {
        expect(shiftCycle(c['cycle'] as String, c['by'] as int), c['cycle2']);
      });
    }
  });

  group('settings', () {
    test('card details keep only well-formed entries', () {
      expect(
        parseCardDetails({
          'a': {'limit': 50000, 'statementDay': 15},
          'b': {'limit': -1, 'statementDay': 40},
          'c': 'x',
        }),
        {'a': const CardDetails(limit: 50000, statementDay: 15)},
      );
    });
    test('clearing a card removes it', () {
      expect(
        withCardDetails({'a': const CardDetails(limit: 1)}, 'a', null),
        isEmpty,
      );
      expect(
        withCardDetails({}, 'a', const CardDetails(statementDay: 3)),
        {'a': const CardDetails(statementDay: 3)},
      );
    });
    test('whole limits are written as integers', () {
      expect(const CardDetails(limit: 50000).toJson(), {'limit': 50000});
      expect(const CardDetails(limit: 50000).toJson()['limit'], isA<int>());
    });
    test('due days and moves are read defensively', () {
      expect(parseCardDues({
        'a': {'day': 5, 'lead': '1d'},
        'b': {'day': 40},
        'c': {'day': 7, 'lead': 'x'},
      }), {'a': const CardDue(day: 5, lead: '1d'), 'c': const CardDue(day: 7)});
      expect(parseCycleMoves({'a': '2026-11', 'b': 'Nov'}), {'a': '2026-11'});
    });
    test('localDay reads the stored time in local time', () {
      final d = DateTime(2026, 11, 16, 1, 30);
      expect(localDay(d.toUtc()), '2026-11-16');
    });
  });

  group('cardSummary (same cases as the web)', () {
    TransactionEntity t(
      String id,
      TxnType type,
      int amount,
      String day, {
      String? account,
      String? to,
    }) => TransactionEntity(
      id: id,
      type: type,
      amount: Money(Decimal.fromInt(amount)),
      category: 'x',
      occurredAt: DateTime.parse('${day}T12:00:00'),
      accountId: account,
      transferToAccountId: to,
    );
    final txns = [
      t('1', TxnType.expense, 1000, '2026-11-10', account: 'c'),
      t('2', TxnType.expense, 2500, '2026-11-20', account: 'c'),
      t('3', TxnType.income, 500, '2026-11-25', account: 'c'),
      t('4', TxnType.transfer, 1000, '2026-11-28', account: 'bank', to: 'c'),
      t('5', TxnType.expense, 700, '2026-11-21', account: 'other'),
    ];
    final today = DateTime(2026, 12, 5);

    test('splits spending by cycle, refunds off, payments apart', () {
      final s = cardSummary(
        cardId: 'c',
        balance: -2000,
        details: const CardDetails(limit: 10000, statementDay: 15),
        dueDay: 5,
        txns: txns,
        moves: const {},
        today: today,
      );
      expect(s.cycle, '2026-12');
      expect((s.range!.start, s.range!.end), ('2026-11-16', '2026-12-15'));
      expect(s.spent, 2000);
      expect(s.lastSpent, 1000);
      expect(s.paid, 1000);
      expect(s.owed, 2000);
      expect(s.used, closeTo(0.2, 1e-9));
      expect(s.available, 8000);
      expect(s.dueDate, '2026-12-05');
      expect(s.dueIn, 0);
    });

    test('counts a moved spend in the cycle it was moved to', () {
      final s = cardSummary(
        cardId: 'c',
        balance: -2000,
        details: const CardDetails(statementDay: 15),
        dueDay: null,
        txns: txns,
        moves: const {'2': '2026-11'},
        today: today,
      );
      expect(s.spent, -500);
      expect(s.lastSpent, 3500);
      expect(s.limit, isNull);
      expect(s.dueDate, isNull);
    });

    test('moves on to the next bill once the last one is past', () {
      final s = cardSummary(
        cardId: 'c',
        balance: 0,
        details: const CardDetails(statementDay: 15),
        dueDay: 5,
        txns: txns,
        moves: const {},
        today: DateTime(2026, 12, 6),
      );
      expect(s.dueDate, '2027-01-05');
      expect(s.owed, 0);
    });

    test('without a statement day uses the due day alone', () {
      final s = cardSummary(
        cardId: 'c',
        balance: 300,
        details: null,
        dueDay: 20,
        txns: txns,
        moves: const {},
        today: today,
      );
      expect(s.cycle, isNull);
      expect(s.dueDate, '2026-12-20');
      expect(s.owed, 0);
    });
  });
}
