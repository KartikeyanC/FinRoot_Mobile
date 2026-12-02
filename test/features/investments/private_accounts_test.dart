import 'dart:async';

import 'package:finroot_mobile/core/device/device_prefs.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/app_lock/app_lock.dart';
import 'package:finroot_mobile/features/app_lock/app_lock_settings.dart';
import 'package:finroot_mobile/features/debts/debts.dart';
import 'package:finroot_mobile/features/investments/application/investments_providers.dart';
import 'package:finroot_mobile/features/investments/domain/holding_accounts.dart';
import 'package:finroot_mobile/features/investments/domain/investment.dart';
import 'package:finroot_mobile/features/investments/presentation/investments_screen.dart';
import 'package:finroot_mobile/features/menus/application/menu_providers.dart';
import 'package:finroot_mobile/features/net_worth/application/net_worth_providers.dart';
import 'package:finroot_mobile/features/net_worth/data/net_worth_gateway.dart';
import 'package:finroot_mobile/features/net_worth/domain/net_worth.dart';
import 'package:finroot_mobile/features/price_alerts/application/price_alerts_providers.dart';
import 'package:finroot_mobile/features/price_alerts/domain/price_alert.dart';
import 'package:finroot_mobile/features/privacy/income_privacy.dart'
    show UnlockResult;
import 'package:finroot_mobile/features/privacy/investment_privacy.dart';
import 'package:finroot_mobile/features/transactions/data/transactions_repository.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

InvestmentRecord _rec(
  String name,
  String? broker,
  int qty,
  int buy,
  int price, {
  String asset = 'stocks',
}) => InvestmentRecord(
  id: '$name-$broker',
  asset: asset,
  currency: 'INR',
  fields: {
    'name': name,
    if (asset == 'stocks') 'ticker': 'NSE:$name',
    'qty': '$qty',
    'buy': '$buy',
    'invested': '${qty * buy}',
    'current': '${qty * price}',
    '_mobile': '1',
  },
  derived: const {},
  broker: broker,
);

/// TATASTEEL in both accounts, ITC only in Zerodha, PFC only in Groww.
final _records = [
  _rec('TATASTEEL', 'Zerodha', 60, 100, 150), // 9,000
  _rec('TATASTEEL', 'Groww', 50, 100, 150), // 7,500
  _rec('ITC', 'Zerodha', 10, 100, 100), // 1,000
  _rec('PFC', 'Groww', 10, 200, 250), // 2,500
];

class _Phone implements DeviceLockAuthenticator {
  UnlockResult answer = UnlockResult.ok;
  int asked = 0;

  @override
  Future<UnlockResult> authenticate(String reason) async {
    asked++;
    return answer;
  }
}

class _NetWorth implements NetWorthGateway {
  final saved = <double>[];

  @override
  Future<void> recordSnapshot(
    String tenantId, {
    required double assets,
    required double liabilities,
  }) async => saved.add(assets);

  @override
  Future<List<NetWorthPoint>> history(String tenantId) async => [
    NetWorthPoint(
      capturedOn: DateTime(2026, 12),
      assets: Money.parse('20000'),
      liabilities: Money.parse('0'),
    ),
  ];

  @override
  Future<List<NetWorthEntry>> listEntries(String tenantId) async => const [];

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Ledger implements TransactionsRepository {
  _Ledger(this.txns);
  final List<TransactionEntity> txns;

  @override
  dynamic noSuchMethod(Invocation i) =>
      i.memberName == #watchLedger ? Stream.value(txns) : super.noSuchMethod(i);
}

TransactionEntity _dividend(String company, String amount) => TransactionEntity(
  id: company,
  type: TxnType.income,
  amount: Money.parse(amount),
  description: '$company dividend',
  category: 'Dividend',
  occurredAt: DateTime(2026, 11, 10),
);

PriceAlert _alert(String symbol) => PriceAlert(
  id: symbol,
  symbol: symbol,
  name: symbol,
  target: 100,
  direction: AlertDirection.above,
  createdAt: DateTime(2026, 11),
);

Future<(List<Override>, SharedPreferences, _Phone)> _setup({
  List<String> private = const ['Groww'],
  List<InvestmentRecord>? records,
  Future<List<InvestmentRecord>> Function()? load,
}) async {
  SharedPreferences.setMockInitialValues({
    if (private.isNotEmpty) 'finroot.invest.private.t': private,
  });
  final prefs = await SharedPreferences.getInstance();
  final phone = _Phone();
  return (
    <Override>[
      sharedPreferencesProvider.overrideWithValue(prefs),
      currentTenantIdProvider.overrideWithValue('t'),
      currentRoleProvider.overrideWithValue(WorkspaceRole.owner),
      menuStatusProvider(FeatureMenu.investments)
          .overrideWithValue(MenuStatus.available),
      allInvestmentsProvider.overrideWith(
        (ref) => load?.call() ?? Future.value(records ?? _records),
      ),
      holdingPricesProvider.overrideWith((ref) async => const {}),
      priceAlertsProvider.overrideWith(
        (ref) async => [
          _alert('ITC.NS'),
          _alert('PFC.NS'),
          _alert('TATASTEEL.NS'),
          _alert('WIPRO.NS'),
        ],
      ),
      alertPricesProvider.overrideWith((ref) async => const {}),
      deviceLockAuthenticatorProvider.overrideWithValue(phone),
      pinVaultProvider.overrideWithValue(MemoryPinVault()),
      pinIterationsProvider.overrideWithValue(10),
    ],
    prefs,
    phone,
  );
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  List<Override> overrides, {
  Widget? home,
}) async {
  // Wide: the test font is a square per letter.
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final c = ProviderContainer(
    overrides: [
      ...overrides,
      holdingDividendsProvider.overrideWith((ref) => Stream.value(const {})),
    ],
  );
  addTearDown(c.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.light,
        home: home ?? const InvestmentsScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return c;
}

Finder _groww() => find.textContaining('Groww', findRichText: true);
Text _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key)));

void main() {
  group('accounts', () {
    test('by name, the ones with no broker last as Other', () {
      expect(
        accountsIn([
          _rec('A', null, 1, 1, 1),
          _rec('B', 'Zerodha', 1, 1, 1),
          _rec('C', 'Groww', 1, 1, 1),
          _rec('D', kOtherAccount, 1, 1, 1),
        ]),
        ['Groww', 'Zerodha', kOtherAccount],
      );
      expect(accountLabel(kOtherAccount), 'Other');
    });

    test('shares are whole and add up to 100', () {
      expect(wholeShares([25571.80, 66893.06, 11000.55]), [25, 65, 10]);
      expect(wholeShares([1, 1, 1]).reduce((a, b) => a + b), 100);
      expect(wholeShares([0, 0]), [0, 0]);
      expect(wholeShares(const []), isEmpty);
    });
  });

  group('a locked private account', () {
    test(
      'is out of the holdings and the totals, and back once unlocked',
      () async {
        final (o, _, _) = await _setup();
        final c = ProviderContainer(overrides: o);
        addTearDown(c.dispose);
        final shown = await c.read(investmentsProvider.future);
        expect([for (final r in shown) r.broker], ['Zerodha', 'Zerodha']);
        expect(c.read(portfolioSummaryProvider).current, Money.parse('10000'));

        c.read(investmentPrivacyProvider.notifier).unlock();
        expect(c.read(investmentsProvider).value, hasLength(4));
        expect(c.read(portfolioSummaryProvider).current, Money.parse('20000'));
      },
    );

    test('stays out while the list refreshes, the moment it locks', () async {
      var gate = Completer<List<InvestmentRecord>>()..complete(_records);
      final (o, _, _) = await _setup(load: () => gate.future);
      final c = ProviderContainer(overrides: o);
      addTearDown(c.dispose);
      c.listen(investmentsProvider, (_, _) {});
      final privacy = c.read(investmentPrivacyProvider.notifier)..unlock();
      await c.read(investmentsProvider.future);
      expect(c.read(investmentsProvider).value, hasLength(4));

      gate = Completer(); // the refresh hangs
      c.invalidate(allInvestmentsProvider);
      privacy.lock();
      expect(c.read(investmentsProvider).value, hasLength(2));

      // The refresh arrives: the new list shows, still without Groww.
      gate.complete([..._records, _rec('WIPRO', 'Zerodha', 1, 1, 1)]);
      await pumpEventQueue();
      expect(c.read(investmentsProvider).value, hasLength(3));
    });

    testWidgets('locks again when FinRoot is left', (tester) async {
      final (o, _, _) = await _setup();
      final c = ProviderContainer(overrides: o);
      addTearDown(c.dispose);
      c.read(investmentPrivacyProvider.notifier).unlock();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(c.read(investmentPrivacyProvider).unlocked, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(c.read(investmentPrivacyProvider).unlocked, isFalse);
    });

    test(
      'takes its price alerts with it, not shared or unowned ones',
      () async {
        final (o, _, _) = await _setup();
        final c = ProviderContainer(overrides: o);
        addTearDown(c.dispose);
        List<String> symbols() => [
          for (final a in c.read(visiblePriceAlertsProvider).value ?? const [])
            (a as PriceAlert).symbol,
        ];
        await c.read(priceAlertsProvider.future);
        await c.read(investmentsProvider.future);
        expect(symbols(), ['ITC.NS', 'TATASTEEL.NS', 'WIPRO.NS']);
        c.read(investmentPrivacyProvider.notifier).unlock();
        expect(symbols(), hasLength(4));
      },
    );

    test('hides the dividends of a stock it also holds', () async {
      final (o, _, _) = await _setup();
      final c = ProviderContainer(
        overrides: [
          ...o,
          transactionsRepositoryProvider.overrideWithValue(
            _Ledger([
              _dividend('ITC', '50'),
              _dividend('TATASTEEL', '396'),
              _dividend('PFC', '40'),
            ]),
          ),
        ],
      );
      addTearDown(c.dispose);
      c.listen(holdingDividendsProvider, (_, _) {});
      await c.read(investmentsProvider.future);
      expect((await c.read(holdingDividendsProvider.future)).keys, ['ITC']);
      c.read(investmentPrivacyProvider.notifier).unlock();
      expect(
        (await c.read(holdingDividendsProvider.future)).keys,
        unorderedEquals(['ITC', 'TATASTEEL', 'PFC']),
      );
    });

    test(
      'still counts in the saved net worth, whose trend is hidden',
      () async {
        final (o, _, _) = await _setup();
        final gateway = _NetWorth();
        final c = ProviderContainer(
          overrides: [
            ...o,
            netWorthGatewayProvider.overrideWithValue(gateway),
            workspaceAccountsProvider.overrideWithValue(const AsyncData([])),
            accountBalancesProvider.overrideWithValue(const {}),
            debtsProvider.overrideWith((ref) async => const []),
          ],
        );
        addTearDown(c.dispose);
        c.listen(netWorthHistoryProvider, (_, _) {});
        expect(await c.read(netWorthHistoryProvider.future), isEmpty);
        expect(gateway.saved, [
          20000,
        ], reason: 'the private 10,000 is saved too');
        expect(c.read(netWorthTotalsProvider).assets, Money.parse('10000'));

        c.read(investmentPrivacyProvider.notifier).unlock();
        expect(await c.read(netWorthHistoryProvider.future), hasLength(1));
        expect(gateway.saved, [20000, 20000]);
      },
    );

    testWidgets('leaves no trace on the Investments screen', (tester) async {
      final (o, _, _) = await _setup();
      await _pump(tester, o);
      expect(_groww(), findsNothing);
      expect(find.text('PFC'), findsNothing);
      expect(find.text('Share by account'), findsNothing);
      expect(
        find.textContaining('Zerodha'),
        findsNothing,
        reason: 'one account',
      );
      expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
      expect(find.text('Holdings · 2'), findsOneWidget);
      expect(find.text('Price alerts · 3'), findsOneWidget);
      expect(find.textContaining('Qty. 60'), findsOneWidget);

      await tester.tap(find.text('TATASTEEL'));
      await tester.pumpAndSettle();
      expect(_groww(), findsNothing);
      expect(find.text('Held in'), findsNothing);
      expect(find.text('60'), findsOneWidget);
    });
  });

  group('the eye', () {
    testWidgets('a tap hides every amount, price and quantity', (tester) async {
      final (o, prefs, phone) = await _setup(private: const []);
      await _pump(tester, o);
      expect(find.textContaining('20,000'), findsWidgets);
      await tester.tap(find.byKey(const Key('investments-eye')));
      await tester.pump();
      expect(phone.asked, 0);
      expect(prefs.getBool('finroot.invest.hideAmounts'), isTrue);
      final digits = RegExp(r'\d[\d,]*\.\d\d(?!%)|₹\d|Qty\. \d');
      final leaks = [
        for (final t in tester.widgetList<RichText>(find.byType(RichText)))
          if (digits.hasMatch(
            t.text.toPlainText().replaceAll(RegExp(r'[+-]?\d+\.\d\d%'), ''),
          ))
            t.text.toPlainText(),
      ];
      expect(leaks, isEmpty);
      expect(_text(tester, 'summary-pnl').data, kAmountMask);
      expect(find.textContaining('%'), findsWidgets, reason: 'shares stay');

      await tester.tap(find.byKey(const Key('investments-eye')));
      await tester.pump();
      expect(find.textContaining('20,000'), findsWidgets);
    });

    testWidgets('a hold asks for proof, then opens the private accounts', (
      tester,
    ) async {
      final (o, prefs, phone) = await _setup();
      final c = await _pump(tester, o);
      phone.answer = UnlockResult.failed;
      await tester.longPress(find.byKey(const Key('investments-eye')));
      await tester.pumpAndSettle();
      expect(phone.asked, 1);
      expect(_groww(), findsNothing);
      expect(c.read(investmentPrivacyProvider).unlocked, isFalse);
      expect(c.read(amountsHiddenProvider), isFalse, reason: 'not also a tap');

      phone.answer = UnlockResult.ok;
      await tester.longPress(find.byKey(const Key('investments-eye')));
      await tester.pumpAndSettle();
      expect(find.text('Private accounts'), findsOneWidget);
      await tester.tap(find.byKey(const Key('private-Zerodha')));
      await tester.pumpAndSettle();
      expect(
        prefs.getStringList('finroot.invest.private.t'),
        unorderedEquals(['Groww', 'Zerodha']),
      );
      await tester.tap(find.byKey(const Key('private-Zerodha')));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Private accounts showing'), findsOneWidget);
      expect(_groww(), findsWidgets);

      await tester.tap(find.byKey(const Key('hide-private-now')));
      await tester.pump();
      expect(_groww(), findsNothing);
    });

    testWidgets('uses the FinRoot PIN when the app lock has one', (
      tester,
    ) async {
      final (o, _, phone) = await _setup();
      final c = await _pump(tester, o);
      await tester.runAsync(
        () => c.read(appLockProvider.notifier).setPin('2468'),
      );
      await tester.longPress(find.byKey(const Key('investments-eye')));
      await tester.pumpAndSettle();
      Future<void> type(String pin) async {
        for (final d in pin.split('')) {
          await tester.tap(find.byKey(ValueKey('pin-key-$d')));
          await tester.pump();
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 400)),
        );
        await tester.pumpAndSettle();
      }

      await type('1111');
      expect(find.textContaining('Wrong PIN'), findsOneWidget);
      expect(c.read(investmentPrivacyProvider).unlocked, isFalse);
      await type('2468');
      expect(find.text('Private accounts'), findsOneWidget);
      expect(phone.asked, 0);
    });
  });

  testWidgets('an open holding closes when private accounts lock', (
    tester,
  ) async {
    final (o, _, _) = await _setup();
    final c = await _pump(tester, o);
    c.read(investmentPrivacyProvider.notifier).unlock();
    await tester.pumpAndSettle();
    await tester.tap(find.text('PFC'));
    await tester.pumpAndSettle();
    expect(find.text('Held in'), findsOneWidget);
    c.read(investmentPrivacyProvider.notifier).lock();
    await tester.pumpAndSettle();
    expect(find.text('Held in'), findsNothing);
    expect(_groww(), findsNothing);
    expect(find.text('PFC'), findsNothing);
  });

  testWidgets('the share chart picks an account, and All accounts goes back', (
    tester,
  ) async {
    final (o, _, _) = await _setup(
      private: const [],
      records: [
        ..._records,
        _rec('Flexi Cap', 'Groww', 10, 100, 100, asset: 'mutual_funds'),
      ],
    );
    await _pump(tester, o);
    // Zerodha 10,000 of 21,000; Groww 11,000.
    expect(find.text('Share by account'), findsOneWidget);
    expect(find.text('48%'), findsOneWidget);
    expect(find.text('52%'), findsOneWidget);
    expect(find.text('Zerodha 60'), findsOneWidget);
    expect(find.text('Groww 50'), findsOneWidget);

    await tester.tap(find.byKey(const Key('share-Zerodha')));
    await tester.pump();
    expect(find.textContaining('Qty. 60'), findsOneWidget);
    expect(find.text('PFC'), findsNothing);
    expect(find.text('Zerodha 60'), findsNothing, reason: 'no tags in one');
    expect(find.text('10,000.00'), findsWidgets);

    // The tab stays, and says so when the account has none.
    await tester.tap(find.byKey(const Key('asset-tab-mutual_funds')));
    await tester.pumpAndSettle();
    expect(find.text('Nothing under Mutual Funds in Zerodha.'), findsOneWidget);
    expect(find.text('Mutual Funds by account'), findsOneWidget);

    await tester.tap(find.byKey(const Key('all-accounts')));
    await tester.pump();
    expect(find.text('Flexi Cap'), findsOneWidget);
  });

  testWidgets('changing the app lock asks for proof while one is private', (
    tester,
  ) async {
    final (o, _, phone) = await _setup();
    final c = await _pump(
      tester,
      o,
      home: const Scaffold(body: AppLockSettingsCard()),
    );
    phone.answer = UnlockResult.failed;
    await tester.tap(find.text('FinRoot PIN'));
    await tester.pumpAndSettle();
    expect(phone.asked, 1);
    expect(find.byType(PinSetupDialog), findsNothing);
    expect(c.read(appLockProvider).mode, AppLockMode.off);

    phone.answer = UnlockResult.ok;
    await tester.tap(find.text('FinRoot PIN'));
    await tester.pumpAndSettle();
    expect(find.byType(PinSetupDialog), findsOneWidget);
  });
}
