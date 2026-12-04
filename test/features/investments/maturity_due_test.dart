import 'package:finroot_mobile/features/investments/domain/investment.dart';
import 'package:finroot_mobile/features/investments/domain/maturity_due.dart';
import 'package:flutter_test/flutter_test.dart';

InvestmentRecord _r(
  String id,
  String asset,
  Map<String, dynamic> fields, {
  Map<String, dynamic> derived = const {},
}) => InvestmentRecord(
  id: id,
  asset: asset,
  currency: 'INR',
  fields: fields,
  derived: derived,
);

void main() {
  final today = DateTime(2026, 12, 4);

  group('maturity date', () {
    test('FD: start + tenure years, 5 when not given', () {
      expect(
        maturityDateOf(
          _r('1', 'fd', {'start_date': '2025-12-20', 'tenure': '1'}),
        ),
        DateTime(2026, 12, 20),
      );
      expect(
        maturityDateOf(_r('1', 'fd', {'start_date': '2021-12-10'})),
        DateTime(2026, 12, 10),
      );
      expect(
        maturityDateOf(
          _r('1', 'fd', {'start_date': '2026-01-31', 'tenure': 0.5}),
        ),
        DateTime(2026, 7, 31),
      );
    });

    test('RD: start + months, 12 when not given', () {
      expect(
        maturityDateOf(
          _r('1', 'rd', {'start_date': '2025-12-31', 'months': '2'}),
        ),
        DateTime(2026, 2, 28),
      );
      expect(
        maturityDateOf(_r('1', 'rd', {'start_date': '2025-01-01'})),
        DateTime(2026),
      );
      expect(
        maturityDateOf(
          _r('1', 'rd', {'start_date': '2025-01-01', 'months': '0'}),
        ),
        DateTime(2026),
      );
    });

    test('no start date, no maturity', () {
      expect(maturityDateOf(_r('1', 'fd', {'tenure': '1'})), isNull);
    });

    test('bond: its own maturity date', () {
      expect(
        maturityDateOf(_r('1', 'bonds', {'maturity_date': '2026-12-25'})),
        DateTime(2026, 12, 25),
      );
    });
  });

  test('maturityDue: today to today + 30, soonest first', () {
    final items = maturityDue([
      _r(
        'fd',
        'fd',
        {'start_date': '2025-12-20', 'tenure': '1', 'bank': 'HDFC Bank'},
        derived: {'maturity': 107000},
      ),
      _r('rd', 'rd', {
        'start_date': '2025-12-04',
        'months': '12',
        'name': 'Holiday RD',
        'current': '61000',
        '_mobile': '1',
      }),
      _r('later', 'fd', {'start_date': '2026-01-10', 'tenure': '1'}),
      _r('past', 'fd', {'start_date': '2025-12-03', 'tenure': '1'}),
      _r('bond', 'bonds', {
        'bond_name': 'NHAI 2026',
        'maturity_date': '2027-01-03',
      }),
      _r('stock', 'stocks', {'start_date': '2025-12-04'}),
    ], today);

    expect(items.map((i) => i.id), ['rd', 'fd', 'bond']);
    expect(items[0].title, 'Holiday RD RD matures');
    expect(items[0].daysUntil, 0);
    expect(items[0].amount, 61000);
    expect(items[1].title, 'HDFC Bank FD matures');
    expect(items[1].daysUntil, 16);
    expect(items[1].amount, 107000);
    expect(items[2].title, 'NHAI 2026 bond matures');
    expect(items[2].daysUntil, 30);
    expect(items.every((i) => i.kind == 'maturity'), isTrue);
  });

  test('notifications at 30 and 7 days before, and on the day', () {
    final plan = planMaturityNotifications([
      _r('fd', 'fd', {'start_date': '2026-01-20', 'tenure': '1'}),
    ], now: DateTime(2026, 12, 4, 10));
    expect(plan.map((n) => n.fireAt), [
      DateTime(2026, 12, 21, 9),
      DateTime(2027, 1, 13, 9),
      DateTime(2027, 1, 20, 9),
    ]);
    expect(plan.first.source, 'maturity:fd');
    // A slot already gone is not planned.
    final late = planMaturityNotifications([
      _r('fd', 'fd', {'start_date': '2026-01-08', 'tenure': '1'}),
    ], now: DateTime(2026, 12, 10, 10));
    expect(late.map((n) => n.fireAt), [
      DateTime(2027, 1, 1, 9),
      DateTime(2027, 1, 8, 9),
    ]);
  });
}
