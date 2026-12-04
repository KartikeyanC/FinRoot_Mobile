import 'package:finroot_mobile/features/home/domain/free_to_spend.dart';
import 'package:flutter_test/flutter_test.dart';

FreeAccount _a(
  String id,
  String type,
  double balance, {
  bool archived = false,
}) => (id: id, type: type, balance: balance, archived: archived);

FreeDue _d(double amount, DateTime date, {bool paid = false}) =>
    (amount: amount, date: date, paid: paid);

void main() {
  final today = DateTime(2026, 12, 4);

  test('cash minus card dues minus bills due by month end', () {
    final f = freeToSpend(
      accounts: [
        _a('sb', 'bank', 50000),
        _a('cash', 'cash', 2000),
        _a('cc', 'credit', -8000),
        _a('cc2', 'credit', 1500), // a card in credit owes nothing
      ],
      dues: [
        _d(1200, DateTime(2026, 12, 10)),
        _d(800, DateTime(2026, 11, 28)), // overdue counts
        _d(5000, DateTime(2026, 12, 31)), // the last day counts
        _d(999, DateTime(2027, 1, 2)), // next month does not
        _d(700, DateTime(2026, 12, 12), paid: true), // paid does not
      ],
      today: today,
    )!;
    expect(f.cash, 52000);
    expect(f.cardDues, 8000);
    expect(f.bills, 7000);
    expect(f.billCount, 3);
    expect(f.free, 37000);
    expect(f.monthEnd, DateTime(2026, 12, 31));
  });

  test('archived accounts still count', () {
    final f = freeToSpend(
      accounts: [
        _a('sb', 'bank', 100, archived: true),
        _a('cc', 'credit', -40, archived: true),
      ],
      dues: const [],
      today: today,
    )!;
    expect(f.cash, 100);
    expect(f.cardDues, 40);
    expect(f.free, 60);
  });

  test('may go negative', () {
    final f = freeToSpend(
      accounts: [_a('sb', 'bank', 1000), _a('cc', 'credit', -3000)],
      dues: const [],
      today: today,
    )!;
    expect(f.free, -2000);
  });

  test('null when no account holds money', () {
    expect(
      freeToSpend(accounts: const [], dues: const [], today: today),
      isNull,
    );
    expect(
      freeToSpend(
        accounts: [_a('cc', 'credit', -100)],
        dues: const [],
        today: today,
      ),
      isNull,
    );
  });

  test('zero or broken amounts are not bills', () {
    final f = freeToSpend(
      accounts: [_a('sb', 'bank', 100)],
      dues: [_d(0, today), _d(double.nan, today), _d(-5, today)],
      today: today,
    )!;
    expect(f.bills, 0);
    expect(f.billCount, 0);
  });

  test('month end in February and December', () {
    final feb = freeToSpend(
      accounts: [_a('sb', 'bank', 1)],
      dues: const [],
      today: DateTime(2028, 2, 10),
    )!;
    expect(feb.monthEnd, DateTime(2028, 2, 29));
  });

  group('caption', () {
    FreeToSpend f({
      double cash = 52000,
      double cardDues = 0,
      double bills = 0,
      int count = 0,
    }) => FreeToSpend(
      cash: cash,
      cardDues: cardDues,
      bills: bills,
      billCount: count,
      free: cash - cardDues - bills,
      monthEnd: DateTime(2026, 12, 31),
    );

    test('every part', () {
      expect(
        freeToSpendCaption(f(cardDues: 8000, bills: 7000, count: 3)),
        '₹52,000 in accounts − ₹8,000 card dues − ₹7,000 in 3 bills before '
        '31 Dec',
      );
    });

    test('a zero part is left out', () {
      expect(
        freeToSpendCaption(f(bills: 1200, count: 1)),
        '₹52,000 in accounts − ₹1,200 in 1 bill before 31 Dec',
      );
      expect(
        freeToSpendCaption(f(cardDues: 500)),
        '₹52,000 in accounts − ₹500 card dues',
      );
    });

    test('nothing due', () {
      expect(freeToSpendCaption(f()), 'Nothing due before 31 Dec');
    });
  });
}
