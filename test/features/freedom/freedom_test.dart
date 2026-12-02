import 'package:finroot_mobile/features/freedom/domain/freedom.dart';
import 'package:flutter_test/flutter_test.dart';

/// The same cases as the web's src/lib/freedom.test.ts — both apps must give
/// one household the same figures.
void main() {
  final assets = freedomAssets(
    accounts: [
      (type: 'bank', balance: 200000),
      (type: 'cash', balance: 10000),
      (type: 'credit', balance: -40000),
      (type: 'investment', balance: 50000),
    ],
    investments: [
      (asset: 'fd', current: 90000, currency: 'INR'),
      (asset: 'mutual_funds', current: 400000, currency: 'INR'),
      (asset: 'stocks', current: 1000, currency: 'USD'),
      (asset: 'pf', current: 300000, currency: 'INR'),
      (asset: 'real_estate', current: 5000000, currency: 'INR'),
    ],
    manual: [
      (group: 'bank', amount: 20000),
      (group: 'stocks', amount: 30000),
      (group: 'other_asset', amount: 100000),
    ],
  );
  final loans = freedomLoans([
    (group: 'home_loan', amount: 3000000),
    (group: 'car_loan', amount: 150000),
    (group: 'credit_card', amount: 10000),
  ]);
  FreedomFigures figures({
    FreedomPlan plan = FreedomPlan.defaults,
    SpendAverage average = (monthly: 50000, months: 6),
    FreedomLoans? owed,
  }) => FreedomFigures.of(
    plan: plan,
    average: average,
    passive: 19000,
    assets: assets,
    loans: owed ?? loans,
  );

  group('average spending', () {
    final now = DateTime(2026, 12, 2);

    test('leaves out the unfinished month and months with nothing recorded', () {
      expect(
        averageSpend([
          (month: '2026-08', spent: 40000),
          (month: '2026-09', spent: 0),
          (month: '2026-10', spent: 50000),
          (month: '2026-11', spent: 60000),
          (month: '2026-12', spent: 5000),
        ], now: now),
        (monthly: 50000.0, months: 3),
      );
    });

    test('knows nothing until one full month exists', () {
      expect(
        averageSpend([(month: '2026-12', spent: 12000)], now: now),
        (monthly: 0.0, months: 0),
      );
      expect(averageSpend([], now: now), (monthly: 0.0, months: 0));
    });
  });

  test('sorts money by how easily it can be used, home loans apart', () {
    expect(assets, {
      MoneyKind.cash: 230000.0,
      MoneyKind.deposits: 90000.0,
      MoneyKind.market: 50000.0 + 400000 + 83500 + 30000,
      MoneyKind.locked: 300000.0,
      MoneyKind.property: 5100000.0,
    });
    expect(loans, (home: 3000000.0, other: 160000.0));
  });

  test('works out the freedom number and what counts toward it', () {
    final f = figures();
    expect(f.target, 50000 * 12 * 30);
    expect(f.counted, 230000 + 90000 + 563500 + 300000 - 160000);
    expect(f.progress, closeTo(1023500 / 18000000, 1e-10));
    expect(f.gap, 18000000 - 1023500);
    expect(f.source, SpendSource.average);
  });

  test('counting property brings the home and its loan in together', () {
    final f = figures(plan: const FreedomPlan(countProperty: true));
    expect(f.counted, 1023500 + 5100000 - 3000000);
    expect(f.loansCounted, 3160000);
  });

  test('covers passive income, the emergency fund and the runway', () {
    final f = figures();
    expect(f.passiveCover, closeTo(0.38, 1e-10));
    expect(f.safe, 320000);
    expect(f.emergencyTarget, 300000);
    expect(f.emergencyGap, 0);
    expect(f.emergencyMonths, closeTo(6.4, 1e-10));
    expect(f.usable, 883500);
    expect(f.runwayMonths, closeTo(17.67, 1e-10));
  });

  test('typed spending wins over the average', () {
    final f = figures(plan: const FreedomPlan(monthlySpend: 80000));
    expect(f.monthly, 80000);
    expect(f.source, SpendSource.typed);
    expect(f.emergencyGap, 480000 - 320000);
  });

  test('says unknown, not zero, before spending is known', () {
    final f = figures(average: (monthly: 0, months: 0));
    expect(f.source, SpendSource.none);
    expect(f.passiveCover, isNull);
    expect(f.emergencyMonths, isNull);
    expect(f.runwayMonths, isNull);
    expect(f.progress, 0);
  });

  test('debts larger than assets show no progress, never a negative bar', () {
    final f = figures(owed: (home: 0, other: 9000000));
    expect(f.counted, lessThan(0));
    expect(f.progress, 0);
    expect(f.gap, greaterThan(f.target));
  });

  test('a stored plan falls back part by part when malformed', () {
    expect(FreedomPlan.fromJson(null), FreedomPlan.defaults);
    expect(
      FreedomPlan.fromJson({
        'multiple': 40,
        'emergency_months': '6',
        'monthly_spend': -5,
        'count_property': true,
      }),
      const FreedomPlan(multiple: 40, countProperty: true),
    );
    const plan = FreedomPlan(multiple: 33, monthlySpend: 72500.5);
    expect(FreedomPlan.fromJson(plan.toJson()), plan);
  });

  test('wording rounds down, so a figure never flatters', () {
    expect(formatMonths(4.29), '4.2 months');
    expect(formatMonths(1), '1 month');
    expect(formatMonths(0), '0 months');
    expect(formatMonths(23.99), '23.9 months');
    expect(formatMonths(42), '3.5 years');
    expect(formatShare(0.996), '99%');
    expect(formatShare(0.29), '29%');
    expect(formatShare(1.2), '120%');
  });
}
