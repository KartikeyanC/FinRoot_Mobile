import 'package:finroot_mobile/features/home/domain/home_charts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('investments by type', () {
    test('bonds, FD, RD and PF share "Deposits & bonds"; order is fixed', () {
      final g = groupInvestments([
        (asset: 'gold', now: 1050, invested: 1210),
        (asset: 'fd', now: 2000, invested: 2000),
        (asset: 'stocks', now: 9140.40, invested: 8200),
        (asset: 'pf', now: 1096.20, invested: 1000),
        (asset: 'mutual_funds', now: 5412.25, invested: 5000),
        (asset: 'unknown', now: 99, invested: 99),
      ]);
      expect(
        [for (final x in g) x.group],
        [
          InvestmentGroup.stocks,
          InvestmentGroup.funds,
          InvestmentGroup.deposits,
          InvestmentGroup.gold,
        ],
      );
      expect(g[2].now, closeTo(3096.20, 0.001));
      expect(g[2].invested, 3000);
      expect(g[0].changePct, closeTo(11.469, 0.01));
      expect(g[3].changePct, closeTo(-13.22, 0.01));
      expect(biggestGroup(g), 0);
    });

    test('a type with nothing in it is left out', () {
      expect(
        groupInvestments([(asset: 'crypto', now: 0, invested: 0)]),
        isEmpty,
      );
    });

    test('nothing invested reads as no change, not a division by zero', () {
      const g = GroupValue(InvestmentGroup.gold, now: 500, invested: 0);
      expect(g.changePct, 0);
    });
  });

  group('cash flow by month', () {
    test('six months ending this one, missing months as zeros', () {
      final m = lastMonths([
        (month: '2026-09', income: 42000, spent: 47350),
        (month: '2026-11', income: 42000, spent: 19090),
        (month: '2025-01', income: 1, spent: 1),
      ], DateTime(2026, 11, 26));
      expect(
        [for (final x in m) x.label],
        ['Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov'],
      );
      expect(m[3].overspent, isTrue);
      expect(m[4].income, 0);
      expect(m.last.partial, isTrue);
      expect(m.where((x) => x.partial), hasLength(1));
      expect(m.last.saved, 22910);
    });

    test('crosses a year boundary', () {
      final m = lastMonths(const [], DateTime(2027, 2, 3), count: 4);
      expect(
        [for (final x in m) x.month],
        [
          DateTime(2026, 11),
          DateTime(2026, 12),
          DateTime(2027),
          DateTime(2027, 2),
        ],
      );
    });
  });

  group('budget pace', () {
    final day26 = DateTime(2026, 11, 26); // 26 of 30 days: pace 86.7%
    test('over the limit', () {
      expect(budgetPace(spent: 4650, limit: 4000, now: day26), BudgetPace.over);
    });
    test('ahead of an even pace is "fast"', () {
      expect(budgetPace(spent: 6420, limit: 7000, now: day26), BudgetPace.fast);
    });
    test('at or a little over the pace is on track', () {
      expect(
        budgetPace(spent: 5200, limit: 6000, now: day26),
        BudgetPace.onTrack,
      );
      expect(
        budgetPace(spent: 19090, limit: 21500, now: day26),
        BudgetPace.onTrack,
      );
    });
    test('no limit: anything spent is over', () {
      expect(budgetPace(spent: 1, limit: 0, now: day26), BudgetPace.over);
      expect(budgetPace(spent: 0, limit: 0, now: day26), BudgetPace.onTrack);
    });
    test('days left counts today', () {
      expect(daysLeftInMonth(day26), 5);
      expect(daysLeftInMonth(DateTime(2027, 2, 28)), 1);
    });
  });

  group('month allowance', () {
    test('what is left, spread over the days left counting today', () {
      final a = monthAllowance(
        limit: 40000,
        spent: 36800,
        now: DateTime(2026, 12),
      );
      expect(a.left, 3200);
      expect(a.over, isFalse);
      expect(a.daysLeft, 31);
      expect(a.perDay, closeTo(103.2, 0.1));
      expect(a.spentFraction, closeTo(0.92, 0.001));
      expect(a.dayFraction, closeTo(1 / 31, 0.0001));
      expect(a.pace(DateTime(2026, 12)), BudgetPace.fast);
    });

    test('the last day gets everything that is left', () {
      final a = monthAllowance(
        limit: 30000,
        spent: 27000,
        now: DateTime(2026, 2, 28),
      );
      expect(a.daysLeft, 1);
      expect(a.perDay, 3000);
      expect(a.dayFraction, 1);
    });

    test('overspent: left goes negative, nothing per day, bar full', () {
      final a = monthAllowance(
        limit: 20000,
        spent: 24600,
        now: DateTime(2026, 12, 10),
      );
      expect(a.left, -4600);
      expect(a.over, isTrue);
      expect(a.perDay, 0);
      expect(a.spentFraction, 1);
      expect(a.pace(DateTime(2026, 12, 10)), BudgetPace.over);
    });

    test('no limit: nothing spent is not over, anything spent is', () {
      expect(
        monthAllowance(limit: 0, spent: 0, now: DateTime(2026, 12, 5))
            .spentFraction,
        0,
      );
      expect(
        monthAllowance(limit: 0, spent: 10, now: DateTime(2026, 12, 5)).over,
        isTrue,
      );
    });
  });

  group('net worth by month', () {
    test('the last snapshot of each month, oldest first', () {
      final m = monthlyNetWorth([
        (on: DateTime(2026, 11, 2), value: -21000),
        (on: DateTime(2026, 10, 30), value: -27300),
        (on: DateTime(2026, 11, 26), value: -19265.15),
        (on: DateTime(2026, 10, 2), value: -30000),
      ]);
      expect(m, [
        (month: DateTime(2026, 10), value: -27300.0),
        (month: DateTime(2026, 11), value: -19265.15),
      ]);
    });

    test('ranges keep the latest months', () {
      final months = List.generate(14, (i) => i);
      expect(WorthRange.m3.take(months), [11, 12, 13]);
      expect(WorthRange.y1.take(months), hasLength(12));
      expect(WorthRange.all.take(months), hasLength(14));
      expect(WorthRange.m6.take([1, 2]), [1, 2]);
    });
  });
}
