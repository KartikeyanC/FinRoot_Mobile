import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/investments/application/investments_providers.dart';
import 'package:finroot_mobile/features/investments/domain/dividend_links.dart';
import 'package:finroot_mobile/features/investments/domain/investment.dart';
import 'package:finroot_mobile/features/investments/presentation/investments_screen.dart';
import 'package:finroot_mobile/features/menus/application/menu_providers.dart';
import 'package:finroot_mobile/features/price_alerts/application/price_alerts_providers.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

InvestmentRecord _rec(
  String name,
  String invested,
  String current, {
  String asset = 'stocks',
}) => InvestmentRecord(
  id: name,
  asset: asset,
  currency: 'INR',
  fields: {
    'name': name,
    'invested': invested,
    'current': current,
    '_mobile': '1',
  },
  derived: const {},
);

Widget _host({
  MenuStatus menu = MenuStatus.available,
  List<InvestmentRecord> records = const [],
  Map<String, DividendTotal> dividends = const {},
  WorkspaceRole role = WorkspaceRole.owner,
}) {
  return ProviderScope(
    overrides: [
      currentRoleProvider.overrideWithValue(role),
      menuStatusProvider(FeatureMenu.investments).overrideWithValue(menu),
      investmentsProvider.overrideWith((ref) async => records),
      holdingPricesProvider.overrideWith((ref) async => const {}),
      holdingDividendsProvider.overrideWith((ref) => Stream.value(dividends)),
      priceAlertsProvider.overrideWith((ref) async => const []),
      alertPricesProvider.overrideWith((ref) async => const {}),
    ],
    child: MaterialApp(theme: AppTheme.light, home: const InvestmentsScreen()),
  );
}

void main() {
  testWidgets('locked menu shows the paywall', (tester) async {
    await tester.pumpWidget(_host(menu: MenuStatus.locked));
    await tester.pump();
    expect(find.textContaining('isn\'t available'), findsOneWidget);
  });

  testWidgets('empty state offers to add', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('No holdings yet'), findsOneWidget);
  });

  testWidgets('lists holdings with a portfolio summary', (tester) async {
    await tester.pumpWidget(
      _host(
        records: [
          _rec('ITC', '10000', '13000'),
          _rec('Gold ETF', '20000', '19000'),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.text('ITC'), findsOneWidget);
    // The summary's, and one over each holding's first column.
    expect(find.text('Invested'), findsNWidgets(3));
    expect(find.text('Current'), findsOneWidget);
    expect(find.text('30,000.00'), findsOneWidget);
    expect(find.text('32,000.00'), findsOneWidget);
    // total gain 3000 - 1000 = +2000 on 30000 invested → +6.67%
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-pnl'))).data,
      '+2,000.00',
    );
    expect(find.text('+6.67%'), findsOneWidget);
    expect(find.text('Holdings · 2'), findsOneWidget);
  });

  testWidgets('a holding card reads qty/avg | %, name | profit, '
      'invested | total', (tester) async {
    await tester.pumpWidget(
      _host(
        records: [
          const InvestmentRecord(
            id: 'itc',
            asset: 'stocks',
            currency: 'INR',
            fields: {
              'name': 'ITC',
              'qty': '10',
              'buy': '200',
              'invested': '2000',
              'current': '2500',
              '_mobile': '1',
            },
            derived: {},
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.text('Qty. 10  •  Avg. 200.00'), findsOneWidget);
    // LTP top right, from the saved value (no live price here): 2,500 ÷ 10.
    expect(find.text('LTP 250.00', findRichText: true), findsOneWidget);
    // The return sits next to the profit.
    expect(find.byKey(const Key('holding-pct')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('holding-pct'))).data,
      '(+25.00%)',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('holding-gain'))).data,
      '+500.00',
    );
    // Invested | Dividend | Total: a column each, the label above the figure.
    Finder cell(String key, String text) =>
        find.descendant(of: find.byKey(Key(key)), matching: find.text(text));
    expect(cell('holding-invested', 'Invested'), findsOneWidget);
    expect(cell('holding-invested', '2,000.00'), findsOneWidget);
    expect(cell('holding-total', 'Total'), findsOneWidget);
    expect(cell('holding-total', '2,500.00'), findsOneWidget);
    // A share always has the Dividend column: "—" until one is linked.
    expect(cell('holding-div', 'Dividend'), findsOneWidget);
    expect(cell('holding-div', '—'), findsOneWidget);

    // Tapping the row opens its detail sheet with Edit and Delete.
    await tester.tap(find.text('ITC'));
    await tester.pumpAndSettle();
    expect(find.text('Edit holding'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(find.text('P&L'), findsWidgets);
  });

  testWidgets('a holding shows the dividends linked to it', (tester) async {
    await tester.pumpWidget(
      _host(
        records: [
          const InvestmentRecord(
            id: 'pfc',
            asset: 'stocks',
            currency: 'INR',
            fields: {
              'name': 'PFC',
              'ticker': 'NSE:PFC',
              'qty': '18',
              'buy': '85.61',
            },
            derived: {'total': 1540.95},
          ),
          const InvestmentRecord(
            id: 'tmb',
            asset: 'stocks',
            currency: 'INR',
            fields: {
              'name': 'TMB',
              'ticker': 'NSE:TMB',
              'qty': '24',
              'buy': '453.22',
            },
            derived: {'total': 10877.35},
          ),
        ],
        dividends: {
          'PFC': DividendTotal(
            total: 73.8,
            count: 1,
            last: DateTime(2026, 11, 30),
            entries: [
              (
                description: 'Power Finance Corporation · Tamilnad Mercantile Bank …6789',
                amount: 73.8,
                date: DateTime(2026, 11, 30),
                accountId: null,
              ),
            ],
          ),
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    // PFC's Dividend column shows what came in; TMB's says none yet.
    final divCells = find.byKey(const Key('holding-div'));
    expect(divCells, findsNWidgets(2));
    expect(
      find.descendant(of: divCells, matching: find.text('73.80')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: divCells, matching: find.text('—')),
      findsOneWidget,
    );
    expect(find.text('Qty. 24  •  Avg. 453.22'), findsOneWidget);

    // Tapping it opens the history, chart first: the total and yield on cost
    // (73.80 ÷ 1,540.95), a bar per dividend, then each payment with its rate
    // a share × the shares held, and the bank account it reached.
    await tester.tap(find.text('73.80'));
    await tester.pumpAndSettle();
    expect(find.text('PFC dividends'), findsOneWidget);
    expect(
      find.text(
        '₹73.80 from 1 dividend  •  yield on cost 4.79%',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('dividend-chart')), findsOneWidget);
    expect(find.text('30 Nov 2026'), findsOneWidget);
    expect(
      find.text('₹4.10 a share × 18 shares  •  Tamilnad Mercantile Bank …6789'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('dividend-add')), findsOneWidget);
  });

  testWidgets('eight-digit figures fit a 360dp phone in full', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        records: [
          const InvestmentRecord(
            id: 'ril',
            asset: 'stocks',
            currency: 'INR',
            fields: {
              'name': 'RELIANCE',
              'ticker': 'NSE:RELIANCE',
              'qty': '7000',
              'buy': '1420.35',
              'current': '10589600',
            },
            derived: {'total': 9942450},
          ),
        ],
        dividends: {
          'RELIANCE': DividendTotal(
            total: 38500,
            count: 1,
            last: DateTime(2026, 8, 21),
          ),
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    // No overflow, and every figure is there to the paisa.
    expect(tester.takeException(), isNull);
    Finder cell(String key, String text) =>
        find.descendant(of: find.byKey(Key(key)), matching: find.text(text));
    expect(cell('holding-invested', '99,42,450.00'), findsOneWidget);
    expect(cell('holding-div', '38,500.00'), findsOneWidget);
    expect(cell('holding-total', '1,05,89,600.00'), findsOneWidget);
  });

  testWidgets('a holding with no dividends offers to add one from its sheet', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        records: [
          const InvestmentRecord(
            id: 'tmb',
            asset: 'stocks',
            currency: 'INR',
            fields: {
              'name': 'TMB',
              'ticker': 'NSE:TMB',
              'qty': '24',
              'buy': '453.22',
            },
            derived: {'total': 10877.35},
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    // No dividend yet: the column says so (and opens the history too).
    expect(
      find.descendant(
        of: find.byKey(const Key('holding-div')),
        matching: find.text('—'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('TMB'));
    await tester.pumpAndSettle();
    expect(find.text('None linked yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('holding-dividends')));
    await tester.pumpAndSettle();
    expect(find.text('TMB dividends'), findsOneWidget);
    expect(find.byKey(const Key('dividend-add')), findsOneWidget);
  });

  testWidgets('price alerts are a tab of Investments', (tester) async {
    await tester.pumpWidget(_host(records: [_rec('ITC', '100', '120')]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.text('Holdings · 1'), findsOneWidget);
    await tester.tap(find.text('Price alerts'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('No price alerts yet'), findsOneWidget);
  });

  testWidgets('stocks and mutual funds are split by type', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        records: [
          _rec('ITC', '1000', '1200'),
          _rec('Parag Parikh Flexi Cap', '5000', '5500', asset: 'mutual_funds'),
          _rec('HDFC Bank', '2000', '1900'),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    // All: every row, under a header per type, stocks first.
    expect(find.byKey(const Key('asset-tab-all')), findsOneWidget);
    expect(find.text('Stocks  ·  2'), findsOneWidget);
    expect(find.text('Mutual Funds  ·  1'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('type-header-stocks'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const Key('type-header-mutual_funds'))).dy,
      ),
    );
    expect(find.text('8,000.00'), findsOneWidget); // invested, everything

    // Mutual Funds: only the fund, and the card totals only the fund.
    await tester.tap(find.byKey(const Key('asset-tab-mutual_funds')));
    await tester.pumpAndSettle();
    expect(find.text('Parag Parikh Flexi Cap'), findsOneWidget);
    expect(find.text('ITC'), findsNothing);
    expect(find.text('HDFC Bank'), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-pnl'))).data,
      '+500.00',
    );
    expect(find.byKey(const Key('type-header-stocks')), findsNothing);

    // Stocks: the two stocks.
    await tester.tap(find.byKey(const Key('asset-tab-stocks')));
    await tester.pumpAndSettle();
    expect(find.text('ITC'), findsOneWidget);
    expect(find.text('HDFC Bank'), findsOneWidget);
    expect(find.text('Parag Parikh Flexi Cap'), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('summary-pnl'))).data,
      '+100.00',
    );
  });

  testWidgets('swiping moves between the type tabs', (tester) async {
    await tester.pumpWidget(
      _host(
        records: [
          _rec('ITC', '1000', '1200'),
          _rec('Parag Parikh Flexi Cap', '5000', '5500', asset: 'mutual_funds'),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    // Right-to-left: All → Stocks.
    await tester.fling(find.text('ITC'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Parag Parikh Flexi Cap'), findsNothing);
    expect(find.text('ITC'), findsOneWidget);

    // Right-to-left again: Stocks → Mutual Funds.
    await tester.fling(find.text('ITC'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('ITC'), findsNothing);
    expect(find.text('Parag Parikh Flexi Cap'), findsOneWidget);

    // Left-to-right: back to Stocks.
    await tester.fling(
      find.text('Parag Parikh Flexi Cap'),
      const Offset(300, 0),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text('ITC'), findsOneWidget);
    expect(find.text('Parag Parikh Flexi Cap'), findsNothing);
  });

  testWidgets('one type only: no type tabs', (tester) async {
    await tester.pumpWidget(_host(records: [_rec('ITC', '100', '120')]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.byKey(const Key('asset-tab-all')), findsNothing);
  });

  testWidgets('Select starts ticking without the long-press; Select all ticks '
      'every holding shown', (tester) async {
    await tester.pumpWidget(
      _host(
        records: [
          _rec('ITC', '100', '120'),
          _rec('Gold ETF', '200', '190', asset: 'gold'),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    await tester.tap(find.byKey(const Key('select-holdings')));
    await tester.pump();
    expect(find.text('0 selected'), findsOneWidget);
    expect(find.byKey(const Key('select-holdings')), findsNothing);
    final delete = find.widgetWithText(FilledButton, 'Delete');
    expect(tester.widget<FilledButton>(delete).onPressed, isNull);

    await tester.tap(find.text('Select all'));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);
    expect(tester.widget<FilledButton>(delete).onPressed, isNotNull);

    await tester.tap(find.byTooltip('Stop selecting'));
    await tester.pump();
    expect(find.byKey(const Key('select-holdings')), findsOneWidget);
  });

  testWidgets('a viewer is not offered Select', (tester) async {
    await tester.pumpWidget(
      _host(records: [_rec('ITC', '100', '120')], role: WorkspaceRole.viewer),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.byKey(const Key('select-holdings')), findsNothing);
  });
}
