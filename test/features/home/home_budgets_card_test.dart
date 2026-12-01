import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/money/money_format.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/budget/domain/budget_spend.dart';
import 'package:finroot_mobile/features/home/presentation/widgets/home_budgets_card.dart';
import 'package:finroot_mobile/features/home/presentation/widgets/wealth_charts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

BudgetWithSpend _jar(String bucket, double limit, double spent) =>
    BudgetWithSpend(
      budget: BudgetEntity(
        id: bucket,
        bucket: bucket,
        allocated: Money.parse(limit.toStringAsFixed(2)),
        period: 'monthly',
        periodStart: DateTime.utc(2026, 12),
      ),
      spent: Money.parse(spent.toStringAsFixed(2)),
      utilization: (spent / limit * 100).round(),
      remaining: Money.parse((limit - spent).toStringAsFixed(2)),
    );

Widget _app(List<BudgetWithSpend> jars, {ThemeData? theme}) => ProviderScope(
  overrides: [homeBudgetsProvider.overrideWithValue(jars)],
  child: MaterialApp(
    theme: theme ?? AppTheme.light,
    home: Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: HomeBudgetsCard(now: DateTime(2026, 12, 10)),
        ),
      ),
    ),
  ),
);

void main() {
  test('urgency: over budget first (furthest over first), then most used', () {
    final order = budgetsByUrgency([
      _jar('Education', 3000, 1000), // 33%
      _jar('Play', 4000, 4650), // over by 16%
      _jar('Needs', 7000, 6420), // 92%
      _jar('Giving', 2000, 2600), // over by 30%
    ]).map((b) => b.budget.bucket);
    expect(order, ['Giving', 'Play', 'Needs', 'Education']);
  });

  testWidgets('each row says what is left, or how far over, in words', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app([_jar('Needs', 7000, 6420), _jar('Play', 4000, 4650)]),
    );
    await tester.pumpAndSettle();

    expect(find.text('Budgets'), findsOneWidget);
    expect(find.text('${MoneyFormat.money(580)} left'), findsOneWidget);
    expect(find.text('${MoneyFormat.money(650)} over'), findsOneWidget);
    expect(
      find.text(
        '${MoneyFormat.money(4650)} of ${MoneyFormat.money(4000)} spent',
      ),
      findsOneWidget,
    );
    // Over first.
    expect(
      tester.getTopLeft(find.text('Play')).dy,
      lessThan(tester.getTopLeft(find.text('Needs')).dy),
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^Play: .* over\. Spent ')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('more than four budgets: the four that need a look, and All N', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app([
        _jar('Needs', 7000, 1000),
        _jar('Play', 4000, 3900),
        _jar('Education', 3000, 2900),
        _jar('Giving', 2000, 2600),
        _jar('Agri', 5000, 4800),
        _jar('Shopping', 3000, 100),
      ], theme: AppTheme.dark),
    );
    await tester.pumpAndSettle();

    expect(find.text('All 6'), findsOneWidget);
    expect(find.byType(SoftBudgetRow), findsNWidgets(kHomeBudgetRows));
    // The two least used are left for Budget.
    expect(find.text('Needs'), findsNothing);
    expect(find.text('Shopping'), findsNothing);
  });

  testWidgets('no budgets draws nothing', (tester) async {
    await tester.pumpWidget(_app(const []));
    expect(find.text('Budgets'), findsNothing);
  });
}
