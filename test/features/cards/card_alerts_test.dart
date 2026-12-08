import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/money/money_format.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/accounts/domain/account.dart';
import 'package:finroot_mobile/features/cards/application/card_alerts_providers.dart';
import 'package:finroot_mobile/features/cards/application/card_settings.dart';
import 'package:finroot_mobile/features/cards/data/card_alerts_gateway.dart';
import 'package:finroot_mobile/features/cards/domain/card_alerts.dart';
import 'package:finroot_mobile/features/cards/domain/card_cycle.dart';
import 'package:finroot_mobile/features/cards/presentation/card_alerts_sheet.dart';
import 'package:finroot_mobile/features/cards/presentation/cards_screen.dart';
import 'package:finroot_mobile/features/credit/application/credit_providers.dart';
import 'package:finroot_mobile/features/debts/debts.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'card_alerts_fakes.dart';

const _address = 'fr-0123456789abcdef01@in.example.app';

EmailRouteStatus _route({String? code, String? lastMailAt}) => EmailRouteStatus(
  routeId: 'r1',
  routeKey: 'fr-0123456789abcdef01',
  createdAt: '2026-12-05T10:00:00+00:00',
  forwardCode: code,
  lastMailAt: lastMailAt,
);

CardStatement _statement(
  String id,
  String issuer, {
  String? last4,
  required String due,
  required double total,
  double? minimum,
  required String receivedAt,
  bool seen = false,
}) => CardStatement(
  id: id,
  issuer: issuer,
  cardLast4: last4,
  dueDate: due,
  totalDue: total,
  minimumDue: minimum,
  receivedAt: receivedAt,
  seenAt: seen ? '2026-12-01T09:00:00+00:00' : null,
);

Widget _host(
  FakeCardAlertsGateway gateway, {
  WorkspaceRole role = WorkspaceRole.owner,
}) => ProviderScope(
  overrides: [
    currentTenantIdProvider.overrideWithValue('t1'),
    currentRoleProvider.overrideWithValue(role),
    cardAlertsGatewayProvider.overrideWithValue(gateway),
    // The Cards screen's own data, without the local database.
    workspaceAccountsProvider.overrideWithValue(
      const AsyncValue.data([
        AccountEntity(id: 'cc', name: 'HDFC Regalia', type: 'credit'),
      ]),
    ),
    accountBalancesProvider.overrideWithValue(<String, Money>{}),
    closedAccountsProvider.overrideWithValue(const <String, String>{}),
    cardDetailsProvider.overrideWithValue(const <String, CardDetails>{}),
    cardDuesProvider.overrideWithValue(const <String, CardDue>{}),
    cycleMovesProvider.overrideWithValue(const <String, String>{}),
    cardTransactionsProvider.overrideWith(
      (ref) => Stream.value(const <TransactionEntity>[]),
    ),
    debtsProvider.overrideWith((ref) async => const <Debt>[]),
    // R10: no credit report saved, no card UPI IDs.
    creditReportProvider.overrideWithValue(null),
    cardBillPayProvider.overrideWithValue(const <String, String>{}),
  ],
  child: MaterialApp(
    theme: AppTheme.light,
    home: CardsScreen(now: () => DateTime(2026, 12, 5, 12)),
  ),
);

/// Records what the Copy buttons put on the clipboard.
List<String> _mockClipboard(WidgetTester tester) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return copied;
}

Future<void> _tapVisible(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('hidden when the ping says the feature is off', (tester) async {
    final gateway = FakeCardAlertsGateway(
      domain: null,
      statements: [
        _statement(
          's1',
          'HDFC Bank',
          due: '2026-12-25',
          total: 100,
          receivedAt: '2026-12-04T10:00:00+00:00',
        ),
      ],
    );
    await tester.pumpWidget(_host(gateway));
    await tester.pumpAndSettle();
    expect(find.text('HDFC Regalia'), findsOneWidget);
    expect(find.text('Card alerts by email'), findsNothing);
    expect(find.text('Connect card alerts'), findsNothing);
    expect(find.text('Statements'), findsNothing);
    // Off means no reads at all.
    expect(gateway.routeReads, 0);
    expect(gateway.statementReads, 0);
  });

  testWidgets('hidden when the ping fails', (tester) async {
    final gateway = FakeCardAlertsGateway(pingThrows: true);
    await tester.pumpWidget(_host(gateway));
    await tester.pumpAndSettle();
    expect(find.text('Card alerts by email'), findsNothing);
    expect(find.text('Statements'), findsNothing);
    expect(gateway.routeReads, 0);
  });

  testWidgets('hidden before the migration is applied', (tester) async {
    final gateway = FakeCardAlertsGateway(missing: true);
    await tester.pumpWidget(_host(gateway));
    await tester.pumpAndSettle();
    expect(find.text('Card alerts by email'), findsNothing);
    expect(find.text('Statements'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('address: Get my forwarding address, then the Gmail steps', (
    tester,
  ) async {
    final copied = _mockClipboard(tester);
    final gateway = FakeCardAlertsGateway();
    await tester.pumpWidget(_host(gateway));
    await tester.pumpAndSettle();
    expect(find.text('Card alerts by email'), findsOneWidget);

    await _tapVisible(tester, find.text('Connect card alerts'));
    expect(find.byType(CardAlertsScreen), findsOneWidget);
    expect(find.textContaining('To review'), findsOneWidget);
    expect(find.text(_address), findsNothing);

    await _tapVisible(tester, find.text('Get my forwarding address'));
    expect(gateway.created, ['t1']);

    // Confirm: the address, the Gmail steps, and the wait for the code.
    expect(find.text(_address), findsOneWidget);
    expect(find.text('Go to Forwarding and POP/IMAP.'), findsOneWidget);
    expect(
      find.textContaining('Gmail emails a confirmation code'),
      findsOneWidget,
    );
    await _tapVisible(
      tester,
      find.descendant(
        of: find.byKey(const ValueKey('card-alerts-address')),
        matching: find.text('Copy'),
      ),
    );
    expect(copied, [_address]);
    expect(find.text('Address copied'), findsOneWidget);
  });

  testWidgets('confirm: reads the status every 10 s until the code comes', (
    tester,
  ) async {
    final gateway = FakeCardAlertsGateway(routes: [_route()]);
    await tester.pumpWidget(_host(gateway));
    await tester.pumpAndSettle();
    expect(
      find.text('Almost there · finish setting up in Gmail'),
      findsOneWidget,
    );
    await _tapVisible(tester, find.text('Card alerts by email'));
    expect(find.text('Go to Forwarding and POP/IMAP.'), findsOneWidget);
    final reads = gateway.routeReads;

    // Nothing new yet: one more read, same step.
    await tester.pump(kCardAlertsPollEvery);
    await tester.pumpAndSettle();
    expect(gateway.routeReads, reads + 1);
    expect(find.text('Go to Forwarding and POP/IMAP.'), findsOneWidget);

    // Gmail's code arrives: the next read shows it.
    gateway.routes = [_route(code: '734219865')];
    await tester.pump(kCardAlertsPollEvery);
    await tester.pumpAndSettle();
    expect(find.text('734219865'), findsOneWidget);
    expect(find.text('Go to Forwarding and POP/IMAP.'), findsNothing);
  });

  testWidgets('code: the code, issuer chips change the filter, copy it', (
    tester,
  ) async {
    final copied = _mockClipboard(tester);
    final gateway = FakeCardAlertsGateway(routes: [_route(code: '734219865')]);
    await tester.pumpWidget(_host(gateway));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('Card alerts by email'));

    expect(find.text('734219865'), findsOneWidget);
    expect(
      find.textContaining("Type it into Gmail's confirmation box"),
      findsOneWidget,
    );
    expect(find.text(gmailFilterQuery()), findsOneWidget);

    await _tapVisible(tester, find.widgetWithText(FilterChip, 'HDFC Bank'));
    expect(find.text('from:(hdfcbank.net OR hdfcbank.com)'), findsOneWidget);
    await _tapVisible(tester, find.widgetWithText(FilterChip, 'SBI Card'));
    expect(
      find.text('from:(hdfcbank.net OR hdfcbank.com OR sbicard.com)'),
      findsOneWidget,
    );
    expect(find.textContaining('your bank itself sent'), findsOneWidget);

    await _tapVisible(
      tester,
      find.descendant(
        of: find.byKey(const ValueKey('card-alerts-filter')),
        matching: find.text('Copy'),
      ),
    );
    expect(copied, ['from:(hdfcbank.net OR hdfcbank.com OR sbicard.com)']);
    await _tapVisible(
      tester,
      find.descendant(
        of: find.byKey(const ValueKey('card-alerts-code')),
        matching: find.text('Copy'),
      ),
    );
    expect(copied.last, '734219865');
  });

  testWidgets('working: last mail time; Stop asks first, then stops', (
    tester,
  ) async {
    final lastMail = DateTime.now()
        .subtract(const Duration(minutes: 5))
        .toUtc()
        .toIso8601String();
    final gateway = FakeCardAlertsGateway(
      routes: [_route(code: '734219865', lastMailAt: lastMail)],
    );
    await tester.pumpWidget(_host(gateway));
    await tester.pumpAndSettle();
    expect(find.text('Working · last mail 5m ago'), findsOneWidget);
    expect(find.text('Connect card alerts'), findsNothing);

    await _tapVisible(tester, find.text('Card alerts by email'));
    expect(find.text('Last mail 5m ago'), findsOneWidget);
    expect(find.text(_address), findsOneWidget);
    expect(find.text('Your Gmail filter'), findsOneWidget);

    // Cancel keeps it.
    await _tapVisible(tester, find.text('Stop forwarding to FinRoot'));
    expect(find.text('Stop card alerts?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(gateway.revoked, isEmpty);

    await _tapVisible(tester, find.text('Stop forwarding to FinRoot'));
    await tester.tap(find.text('Stop forwarding'));
    await tester.pumpAndSettle();
    expect(gateway.revoked, ['r1']);
    // Back to the start.
    expect(find.text('Get my forwarding address'), findsOneWidget);
  });

  testWidgets('statements: newest per card, New, and Mark all as seen', (
    tester,
  ) async {
    final gateway = FakeCardAlertsGateway(
      statements: [
        _statement(
          's1',
          'HDFC Bank',
          last4: '1234',
          due: '2026-11-25',
          total: 900,
          receivedAt: '2026-11-05T10:00:00+00:00',
          seen: true,
        ),
        _statement(
          's2',
          'HDFC Bank',
          last4: '1234',
          due: '2026-12-25',
          total: 23456.78,
          minimum: 1200,
          receivedAt: '2026-12-05T10:00:00+00:00',
        ),
        _statement(
          's3',
          'SBI Card',
          due: '2026-12-20',
          total: 5000,
          receivedAt: '2026-12-01T10:00:00+00:00',
          seen: true,
        ),
      ],
    );
    await tester.pumpWidget(_host(gateway));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Statements'));
    await tester.pumpAndSettle();
    expect(find.text('HDFC Bank ••1234'), findsOneWidget);
    expect(find.text('SBI Card'), findsOneWidget);
    expect(find.text(MoneyFormat.money(23456.78)), findsOneWidget);
    expect(find.text(MoneyFormat.money(900)), findsNothing); // the older one
    expect(
      find.text('Due 25 Dec · minimum ${MoneyFormat.money(1200)}'),
      findsOneWidget,
    );
    expect(find.text('Due 20 Dec'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    // Soonest due first: SBI (20 Dec) above HDFC (25 Dec).
    expect(
      tester.getTopLeft(find.text('SBI Card')).dy,
      lessThan(tester.getTopLeft(find.text('HDFC Bank ••1234')).dy),
    );

    await _tapVisible(tester, find.text('Mark all as seen'));
    expect(gateway.seen, [
      ['s2'],
    ]);
    expect(find.text('New'), findsNothing);
    expect(find.text('Mark all as seen'), findsNothing);
  });

  testWidgets('a viewer sees statements but no setup and no buttons', (
    tester,
  ) async {
    final gateway = FakeCardAlertsGateway(
      routes: [_route()],
      statements: [
        _statement(
          's1',
          'HDFC Bank',
          last4: '1234',
          due: '2026-12-25',
          total: 23456.78,
          receivedAt: '2026-12-05T10:00:00+00:00',
        ),
      ],
    );
    await tester.pumpWidget(_host(gateway, role: WorkspaceRole.viewer));
    await tester.pumpAndSettle();
    expect(find.text('Card alerts by email'), findsNothing);
    expect(find.text('Connect card alerts'), findsNothing);
    expect(gateway.routeReads, 0);
    await tester.ensureVisible(find.text('Statements'));
    await tester.pumpAndSettle();
    expect(find.text('HDFC Bank ••1234'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Mark all as seen'), findsNothing);
  });

  test('the controller refuses view-only roles', () async {
    final gateway = FakeCardAlertsGateway();
    final container = ProviderContainer(
      overrides: [
        currentTenantIdProvider.overrideWithValue('t1'),
        currentRoleProvider.overrideWithValue(WorkspaceRole.viewer),
        cardAlertsGatewayProvider.overrideWithValue(gateway),
      ],
    );
    addTearDown(container.dispose);
    final c = container.read(cardAlertsControllerProvider);
    await expectLater(c.connect(), throwsA(isA<PermissionFailure>()));
    await expectLater(c.markSeen(['s1']), throwsA(isA<PermissionFailure>()));
    await expectLater(c.stop(['r1']), throwsA(isA<PermissionFailure>()));
    expect(gateway.created, isEmpty);
    expect(gateway.seen, isEmpty);
    expect(gateway.revoked, isEmpty);
  });

  test('the domain is null whenever the ping fails', () async {
    final container = ProviderContainer(
      overrides: [
        cardAlertsGatewayProvider.overrideWithValue(
          FakeCardAlertsGateway(pingThrows: true),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(await container.read(cardAlertsDomainProvider.future), isNull);
  });
}
