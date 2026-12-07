import 'package:finroot_mobile/core/device/device_prefs.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/investments/application/holdings_view.dart';
import 'package:finroot_mobile/features/investments/application/investments_providers.dart';
import 'package:finroot_mobile/features/investments/application/returns_providers.dart';
import 'package:finroot_mobile/features/investments/domain/holding_returns.dart';
import 'package:finroot_mobile/features/investments/domain/investment.dart';
import 'package:finroot_mobile/features/investments/domain/returns.dart';
import 'package:finroot_mobile/features/investments/domain/stock_lots.dart';
import 'package:finroot_mobile/features/investments/presentation/investments_screen.dart';
import 'package:finroot_mobile/features/menus/application/menu_providers.dart';
import 'package:finroot_mobile/features/price_alerts/application/price_alerts_providers.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// R6 on the phone: a holding's return since its first buy, the same money
/// in the Nifty 50, and holdings as cards.
void main() {
  final today = todayInIndia();
  // Bought two years ago for 1,00,000, worth 1,30,000 now: 14.02% a year.
  final fund = InvestmentRecord(
    id: 'f1',
    asset: 'mutual_funds',
    currency: 'INR',
    fields: {
      'scheme': 'Axis Bluechip',
      'invested': 100000,
      'buy_date': addDays(today, -730),
    },
    derived: const {'currentValue': 130000},
  );
  // No buy date: no return, and said so.
  const gold = InvestmentRecord(
    id: 'g1',
    asset: 'gold',
    currency: 'INR',
    fields: {'name': 'Gold coins'},
    derived: {'invested': 5000, 'currentValue': 6000},
  );
  // The index went from 100 to 120 over the same two years: 9.54% a year.
  final series = IndexSeries(
    start: addDays(today, -800),
    gaps: const [0, 800],
    closes: const [100, 120],
  );

  test(
    'a fund held two years has an XIRR; one without a buy date has none',
    () {
      final r = itemReturn(SingleHolding(fund), const {}, today)!;
      expect(r.figure!.kind, ReturnKind.xirr);
      expect(r.figure!.text, '+14.02% a year');
      expect(
        itemReturn(const SingleHolding(gold), const {}, today)!.figure,
        isNull,
      );
      final all = portfolioReturns(
        [r, itemReturn(const SingleHolding(gold), const {}, today)!],
        series,
        today,
      );
      expect(all.counted, 1);
      expect(all.total, 2);
      expect(all.comparison.index!.text, '+9.54% a year');
      expect(all.comparison.indexValue, 120000);
    },
  );

  test(
    'a SIP added by hand is spread over its months, and marked an estimate',
    () {
      final sip = InvestmentRecord(
        id: 's1',
        asset: 'mutual_funds',
        currency: 'INR',
        mfMode: 'SIP',
        fields: {
          'scheme': 'Parag Parikh',
          'invested': 60000,
          'buy_date': addDays(today, -400),
        },
        derived: const {'currentValue': 66000},
      );
      final r = itemReturn(SingleHolding(sip), const {}, today)!;
      expect(r.estimated, isTrue);
      expect(r.trades.length, greaterThan(12));
      expect(
        r.trades.fold<double>(0, (s, t) => s + t.amount),
        closeTo(60000, 0.001),
      );
    },
  );

  Future<SharedPreferences> pumpScreen(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          currentRoleProvider.overrideWithValue(WorkspaceRole.owner),
          menuStatusProvider(FeatureMenu.investments)
              .overrideWithValue(MenuStatus.available),
          investmentsProvider.overrideWith((ref) async => [fund, gold]),
          holdingPricesProvider.overrideWith(
            (ref) async => const <String, double>{},
          ),
          alertPricesProvider.overrideWith(
            (ref) async => const <String, double>{},
          ),
          priceAlertsProvider.overrideWith((ref) async => const []),
          nifty50SeriesProvider.overrideWith((ref) async => series),
          nifty50LiveProvider.overrideWith((ref) async => null),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const InvestmentsScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    return prefs;
  }

  testWidgets(
    'the list shows the XIRR, and the returns card compares with the Nifty 50',
    (tester) async {
      await pumpScreen(tester);
      expect(
        find.text('XIRR +14.02% a year', findRichText: true),
        findsOneWidget,
      );

      // The card sits after the holdings, at the foot of the list.
      await tester.scrollUntilVisible(
        find.byKey(const Key('returns-card')),
        300,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('returns-yours'))).data,
        '+14.02% a year',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('returns-index'))).data,
        '+9.54% a year',
      );
      expect(
        find.text('Ahead of the Nifty 50 by 4.48 points.'),
        findsOneWidget,
      );
      expect(
        find.text('1 of 2 holdings have buy dates; the rest are left out.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'holdings switch to cards, and the choice is kept on the device',
    (tester) async {
      final prefs = await pumpScreen(tester);
      await tester.tap(find.byKey(const Key('holdings-view')));
      await tester.pump();
      expect(find.byKey(const Key('holding-card-return')), findsOneWidget);
      expect(find.text('XIRR +14.02% a year'), findsOneWidget);
      expect(prefs.getString(kHoldingsViewKey), 'cards');

      await tester.tap(find.byKey(const Key('holdings-view')));
      await tester.pump();
      expect(find.byKey(const Key('holding-card-return')), findsNothing);
      expect(prefs.getString(kHoldingsViewKey), 'list');
    },
  );
}
