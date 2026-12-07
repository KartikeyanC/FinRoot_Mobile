import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/accounts/domain/account.dart';
import 'package:finroot_mobile/features/menus/application/menu_providers.dart';
import 'package:finroot_mobile/features/net_worth/application/net_worth_providers.dart';
import 'package:finroot_mobile/features/net_worth/data/net_worth_gateway.dart';
import 'package:finroot_mobile/features/net_worth/data/net_worth_values_gateway.dart';
import 'package:finroot_mobile/features/net_worth/domain/net_worth.dart';
import 'package:finroot_mobile/features/net_worth/domain/net_worth_shares.dart';
import 'package:finroot_mobile/features/net_worth/presentation/net_worth_screen.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

// R6 on the Net worth screen: an item owned in part (#42), its value over
// time (#42), loans left out (#43), and every row opening its item (#44).

class _Values implements NetWorthValuesGateway {
  _Values({this.rows = const [], this.missing = false});
  final List<EntryValue> rows;
  final bool missing;
  final calls = <String>[];

  @override
  Future<List<EntryValue>> list(String t, String entryId) async {
    if (missing) throw const NetWorthValuesMissing();
    return rows;
  }

  @override
  Future<void> add(
    String t,
    String entryId, {
    required Money value,
    required DateTime asOf,
  }) async => calls.add('add:$entryId:${value.amount}:${isoDate(asOf)}');

  @override
  Future<void> remove(String t, String id) async => calls.add('remove:$id');
}

class _Entries implements NetWorthGateway {
  NetWorthSaved result = NetWorthSaved.saved;
  final updates = <String>[];

  @override
  Future<NetWorthSaved> updateEntry(
    String t,
    String id,
    NetWorthDraft d,
  ) async {
    updates.add('$id:${d.amount.amount}:${d.share}');
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

final _flat = NetWorthEntry(
  id: 'flat',
  kind: 'asset',
  group: 'other_asset',
  name: 'Flat in Pune',
  amount: Money.parse('8000000'),
  ownershipPct: Decimal.fromInt(50),
);

Widget _host({
  WorkspaceRole role = WorkspaceRole.owner,
  List<NetWorthEntry> entries = const [],
  List<NetWorthEntry> synced = const [],
  int leftOut = 0,
  _Values? values,
  _Entries? gateway,
}) {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const NetWorthScreen()),
      GoRoute(
        path: '/debts',
        builder: (_, s) =>
            Scaffold(body: Text('debts:${s.uri.queryParameters['debt']}')),
      ),
      GoRoute(
        path: '/accounts',
        builder: (_, _) => const Scaffold(body: Text('accounts list')),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      currentTenantIdProvider.overrideWithValue('t1'),
      currentRoleProvider.overrideWithValue(role),
      isOnlineProvider.overrideWithValue(true),
      menuStatusProvider(FeatureMenu.netWorth)
          .overrideWithValue(MenuStatus.available),
      netWorthEntriesProvider.overrideWith((ref) async => entries),
      netWorthSyncedProvider.overrideWithValue(synced),
      netWorthHistoryProvider.overrideWith((ref) async => const []),
      netWorthLoansLeftOutProvider.overrideWithValue(leftOut),
      netWorthValuesGatewayProvider.overrideWithValue(values ?? _Values()),
      netWorthGatewayProvider.overrideWithValue(gateway ?? _Entries()),
      workspaceAccountsProvider.overrideWith(
        (ref) => Stream.value(const <AccountEntity>[]),
      ),
    ],
    child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  );
}

Future<void> _pump(WidgetTester tester, Widget host) async {
  tester.view.physicalSize = const Size(430, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(host);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an item owned in part shows your share and counts it', (
    tester,
  ) async {
    await _pump(tester, _host(entries: [_flat]));
    expect(find.text('50% of ₹80,00,000'), findsOneWidget);
    // Net worth is half the flat: ₹40.00L.
    expect(find.textContaining('40.00L'), findsWidgets);
    expect(find.textContaining('80.00L'), findsNothing);
  });

  testWidgets('loans left out are named under liabilities, and open Debts', (
    tester,
  ) async {
    await _pump(tester, _host(entries: [_flat], leftOut: 2));
    expect(find.text('2 loans left out of net worth'), findsOneWidget);
    await tester.tap(find.byKey(const Key('nw-loans-left-out')));
    await tester.pumpAndSettle();
    expect(find.text('debts:null'), findsOneWidget);
  });

  testWidgets('one left out reads in the singular', (tester) async {
    await _pump(tester, _host(entries: [_flat], leftOut: 1));
    expect(find.text('1 loan left out of net worth'), findsOneWidget);
  });

  testWidgets('a loan row opens Debts at that loan', (tester) async {
    await _pump(
      tester,
      _host(
        synced: [
          NetWorthEntry(
            id: 'synced:debt:d7',
            kind: 'liability',
            group: 'car_loan',
            name: 'Maruti car loan',
            amount: Money.parse('200000'),
            source: NetWorthSource.debt,
            sourceId: 'd7',
          ),
        ],
      ),
    );
    await tester.tap(find.text('Maruti car loan'));
    await tester.pumpAndSettle();
    expect(find.text('debts:d7'), findsOneWidget);
  });

  testWidgets('an account that is gone opens the Accounts list', (
    tester,
  ) async {
    await _pump(
      tester,
      _host(
        synced: [
          NetWorthEntry(
            id: 'synced:account:a9',
            kind: 'asset',
            group: 'bank',
            name: 'Old savings',
            amount: Money.parse('5000'),
            source: NetWorthSource.account,
            sourceId: 'a9',
          ),
        ],
      ),
    );
    await tester.tap(find.text('Old savings'));
    await tester.pumpAndSettle();
    expect(find.text('accounts list'), findsOneWidget);
  });

  testWidgets('a viewer sees the item and its history, read-only', (
    tester,
  ) async {
    final values = _Values(
      rows: [
        EntryValue(
          id: 'v2',
          value: Money.parse('8000000'),
          asOf: DateTime(2026, 12, 7),
        ),
        EntryValue(
          id: 'v1',
          value: Money.parse('6200000'),
          asOf: DateTime(2024, 3, 31),
        ),
      ],
    );
    await _pump(
      tester,
      _host(role: WorkspaceRole.viewer, entries: [_flat], values: values),
    );
    await tester.tap(find.text('Flat in Pune'));
    await tester.pumpAndSettle();

    expect(find.text('Value over time'), findsOneWidget);
    expect(find.text('Your share'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('7 Dec 2026'), findsOneWidget);
    expect(find.text('31 Mar 2024'), findsOneWidget);
    expect(find.text('+₹18,00,000'), findsOneWidget);
    expect(find.text('Add a past value'), findsNothing);
    expect(find.byTooltip('Remove the value on 31 Mar 2024'), findsNothing);
    expect(find.text('Save changes'), findsNothing);
  });

  testWidgets('an older database: the history says it comes with the update', (
    tester,
  ) async {
    await _pump(
      tester,
      _host(entries: [_flat], values: _Values(missing: true)),
    );
    await tester.tap(find.text('Flat in Pune'));
    await tester.pumpAndSettle();
    expect(find.text(kValuesNeedUpdate), findsOneWidget);
    expect(find.text('Value over time'), findsNothing);
    expect(find.text('Add a past value'), findsNothing);
  });

  testWidgets('edit: your share, its check, and a past value', (tester) async {
    final values = _Values(
      rows: [
        EntryValue(
          id: 'v1',
          value: Money.parse('6200000'),
          asOf: DateTime(2024, 3, 31),
        ),
      ],
    );
    final gateway = _Entries()..result = NetWorthSaved.savedAtFullShare;
    await _pump(
      tester,
      _host(entries: [_flat], values: values, gateway: gateway),
    );
    await tester.tap(find.text('Flat in Pune'));
    await tester.pumpAndSettle();

    expect(find.text('Your share (%)'), findsOneWidget);
    expect(
      find.text('Net worth counts ₹40,00,000, your 50% of ₹80,00,000.'),
      findsOneWidget,
    );

    // A past value needs a date first.
    await tester.tap(find.byKey(const Key('nw-value-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('nw-value-amount')), '7000000');
    await tester.tap(find.byKey(const Key('nw-value-save')));
    await tester.pumpAndSettle();
    expect(find.text('Pick a date up to today'), findsOneWidget);
    expect(values.calls, isEmpty);

    await tester.tap(find.byKey(const Key('nw-value-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nw-value-save')));
    await tester.pumpAndSettle();
    expect(values.calls, [
      'add:flat:7000000:${isoDate(indiaToday(DateTime.now()))}',
    ]);

    await tester.tap(find.byTooltip('Remove the value on 31 Mar 2024'));
    await tester.pumpAndSettle();
    expect(values.calls.last, 'remove:v1');

    // More than the whole item is refused.
    await tester.enterText(find.byKey(const Key('nw-share')), '150');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text("Your share can't be more than 100%"), findsOneWidget);
    expect(gateway.updates, isEmpty);

    // Saved on a database without the column: said plainly.
    await tester.enterText(find.byKey(const Key('nw-share')), '50');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(gateway.updates, ['flat:8000000:50']);
    expect(find.text(kShareNeedsUpdate), findsOneWidget);
  });
}
