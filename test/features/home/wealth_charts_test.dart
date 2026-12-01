import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/money/money_format.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/budget/domain/budget_spend.dart';
import 'package:finroot_mobile/features/home/domain/home_charts.dart';
import 'package:finroot_mobile/features/home/presentation/widgets/wealth_charts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

Widget _app(
  Widget child, {
  List<Override> overrides = const [],
  ThemeData? theme,
}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    theme: theme ?? AppTheme.light,
    home: Scaffold(
      body: SingleChildScrollView(
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    ),
  ),
);

BudgetWithSpend _jar(String bucket, double limit, double spent) =>
    BudgetWithSpend(
      budget: BudgetEntity(
        id: bucket,
        bucket: bucket,
        allocated: Money.parse(limit.toStringAsFixed(2)),
        period: 'monthly',
        periodStart: DateTime.utc(2026, 11),
      ),
      spent: Money.parse(spent.toStringAsFixed(2)),
      utilization: (spent / limit * 100).round(),
      remaining: Money.parse((limit - spent).toStringAsFixed(2)),
    );

void main() {
  final groups = groupInvestments([
    (asset: 'stocks', now: 9140.40, invested: 8200),
    (asset: 'mutual_funds', now: 5412.25, invested: 5000),
    (asset: 'fd', now: 3096.20, invested: 3000),
    (asset: 'gold', now: 1050, invested: 1210),
  ]);

  testWidgets('investments: biggest type selected; a row moves the bubble', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        InvestmentsByTypeCard(
          groups: groups,
          current: 18698.85,
          invested: 17410,
        ),
      ),
    );
    expect(find.text('▲ 7.4%'), findsOneWidget);
    expect(find.text('49% of total'), findsOneWidget);
    expect(find.text(MoneyFormat.money(9140.40)), findsWidgets);
    // Bar labels sit under the bars; full names are in the list.
    expect(find.text('Deposits & bonds'), findsOneWidget);

    await tester.tap(find.text('Gold'));
    await tester.pump();
    expect(find.text('6% of total'), findsOneWidget);
    expect(find.text('49% of total'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('investments: nothing held shows the empty state', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const InvestmentsByTypeCard(groups: [], current: 0, invested: 0)),
    );
    expect(find.text('No holdings yet'), findsOneWidget);
    expect(find.byKey(const Key('home-invest-chart')), findsNothing);
  });

  final months = lastMonths([
    (month: '2026-06', income: 42000, spent: 31250),
    (month: '2026-07', income: 42000, spent: 36900),
    (month: '2026-08', income: 45500, spent: 29800),
    (month: '2026-09', income: 42000, spent: 47350),
    (month: '2026-10', income: 42000, spent: 33120),
    (month: '2026-11', income: 42000, spent: 19090),
  ], DateTime(2026, 11, 26));

  testWidgets('cash flow: this month "so far", an overspent month in words', (
    tester,
  ) async {
    await tester.pumpWidget(_app(CashFlowMonthsCard(months: months)));
    expect(find.text('Cash flow · 6 months'), findsOneWidget);
    expect(find.text('23% saved'), findsOneWidget);
    expect(find.text('${MoneyFormat.money(19090)} spent'), findsOneWidget);
    expect(
      find.text('of ${MoneyFormat.money(42000)} · so far'),
      findsOneWidget,
    );

    // Tap September's column (4th of 6).
    final box = tester.getRect(find.byKey(const Key('home-flow-chart')));
    await tester.tapAt(Offset(box.left + box.width * 3.5 / 6, box.center.dy));
    await tester.pump();
    expect(find.text('${MoneyFormat.money(47350)} spent'), findsOneWidget);
    expect(find.text('${MoneyFormat.money(5350)} over income'), findsOneWidget);
  });

  testWidgets('cash flow: hidden income hides every income figure', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(CashFlowMonthsCard(months: months, masked: true)),
    );
    expect(find.text('23% saved'), findsNothing);
    expect(find.text('of ₹ •••• · so far'), findsOneWidget);
    expect(find.textContaining(MoneyFormat.money(57990)), findsNothing);
  });

  testWidgets('cash flow: no entries shows the empty state', (tester) async {
    await tester.pumpWidget(
      _app(
        CashFlowMonthsCard(months: lastMonths(const [], DateTime(2026, 11))),
      ),
    );
    expect(find.text('No cash flow yet'), findsOneWidget);
  });

  testWidgets('budgets: a bar per jar, biggest spend first, status in words', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        BudgetBarsCard(now: DateTime(2026, 11, 26)),
        theme: AppTheme.dark,
        overrides: [
          homeBudgetsProvider.overrideWithValue([
            _jar('Education', 3000, 1000),
            _jar('Needs', 7000, 6420),
            _jar('Play', 4000, 4650),
          ]),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Budgets · November'), findsOneWidget);
    expect(find.byKey(const Key('home-budget-bars')), findsOneWidget);
    // Each bar: its jar's emoji, the amount spent and the percent.
    expect(find.text(MoneyFormat.compact(6420)), findsOneWidget);
    expect(find.text('92%'), findsOneWidget); // Needs
    expect(find.text('116%'), findsOneWidget); // Play, over its limit
    expect(find.text('33%'), findsOneWidget); // Education
    expect(find.text(CategoryLook.of('Play').emoji), findsOneWidget);
    // Biggest spend first: Needs, then Play, then Education.
    final needs = tester.getTopLeft(find.text('92%')).dx;
    final play = tester.getTopLeft(find.text('116%')).dx;
    final education = tester.getTopLeft(find.text('33%')).dx;
    expect(needs, lessThan(play));
    expect(play, lessThan(education));
    // 12,070 of 14,000 by the 26th is on track as a whole.
    expect(find.text('✓ On track'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^Play: .*116 percent, over budget$')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('budgets: over in total says by how much', (tester) async {
    await tester.pumpWidget(
      _app(
        BudgetBarsCard(now: DateTime(2026, 11, 10)),
        overrides: [
          homeBudgetsProvider.overrideWithValue([
            _jar('Needs', 5000, 5400),
            _jar('Play', 2000, 1800),
          ]),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('${MoneyFormat.compact(200)} over'), findsOneWidget);
  });

  testWidgets('budgets: no jar with an amount draws nothing', (tester) async {
    await tester.pumpWidget(
      _app(
        const BudgetBarsCard(),
        overrides: [homeBudgetsProvider.overrideWithValue(const [])],
      ),
    );
    expect(find.textContaining('Budgets'), findsNothing);
  });
}
