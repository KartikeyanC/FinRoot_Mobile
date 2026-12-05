import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/refunds/data/refunds_gateway.dart';
import 'package:finroot_mobile/features/refunds/domain/refunds.dart';
import 'package:finroot_mobile/features/refunds/presentation/refunds_screen.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'refund_fakes.dart';

RefundClaim _claim(
  String id,
  String expenseId,
  double expected, {
  String? person,
  String? group,
  String? closedAt,
}) => RefundClaim(
  id: id,
  expenseId: expenseId,
  expectedAmount: expected,
  person: person,
  groupName: group,
  createdAt: '2026-12-0${id.length}T10:00:00Z',
  closedAt: closedAt,
);

RefundTxn _tx(String id, String type, double amount, int day, String desc) =>
    RefundTxn(
      id: id,
      type: type,
      amount: amount,
      occurredAt: DateTime.utc(2026, 12, day, 6),
      description: desc,
    );

Widget _host(
  FakeRefundsGateway gateway, {
  WorkspaceRole role = WorkspaceRole.owner,
}) => ProviderScope(
  overrides: [
    currentTenantIdProvider.overrideWithValue('t1'),
    currentRoleProvider.overrideWithValue(role),
    isOnlineProvider.overrideWithValue(true),
    refundsGatewayProvider.overrideWithValue(gateway),
  ],
  child: MaterialApp(theme: AppTheme.light, home: const RefundsScreen()),
);

void main() {
  testWidgets('missing tables show the database-update message', (
    tester,
  ) async {
    await tester.pumpWidget(_host(FakeRefundsGateway(missing: true)));
    await tester.pumpAndSettle();
    expect(find.text("Refunds aren't switched on yet"), findsOneWidget);
    expect(
      find.textContaining('20261205140000_refund_center.sql'),
      findsOneWidget,
    );
  });

  testWidgets('no claims: says how to start', (tester) async {
    await tester.pumpWidget(_host(FakeRefundsGateway()));
    await tester.pumpAndSettle();
    expect(find.text('Nothing to get back yet'), findsOneWidget);
  });

  testWidgets('totals, groups, waiting and settled; match and mark done', (
    tester,
  ) async {
    final gateway = FakeRefundsGateway(
      claims: [
        _claim('c1', 'e1', 1500, person: 'Asha', group: 'Goa trip'),
        _claim('c22', 'e2', 400, group: 'Goa trip'),
      ],
      links: const [
        RefundLink(
          id: 'l1',
          claimId: 'c22',
          expenseId: 'e2',
          refundTxId: 'r0',
          amount: 400,
        ),
      ],
      rows: [
        _tx('e1', 'expense', 2000, 2, 'Dinner'),
        _tx('e2', 'expense', 400, 2, 'Cab'),
        _tx('r0', 'income', 400, 3, 'Ravi UPI'),
        _tx('r1', 'income', 1500, 4, 'UPI from Asha'),
      ],
    );
    await tester.pumpWidget(_host(gateway));
    await tester.pumpAndSettle();

    expect(find.text('Still to come'), findsOneWidget);
    expect(find.text('Goa trip'), findsOneWidget);
    expect(find.text('1 of 2 settled'), findsOneWidget);
    expect(find.text('Waiting (1)'), findsOneWidget);
    expect(find.text('Dinner'), findsOneWidget);
    expect(find.text('Cab'), findsNothing); // settled

    // Match: Asha's ₹1,500 is the likely one and is offered in full.
    await tester.tap(find.text('Match a payment'));
    await tester.pumpAndSettle();
    expect(find.text('LIKELY'), findsOneWidget);
    await tester.tap(find.text('UPI from Asha'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Match'));
    await tester.pumpAndSettle();
    expect(gateway.linked, [('c1', 'r1', 1500.0)]);

    // Let the "matched" snackbar go, then reach the card's last button.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Done, nothing more is coming'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done, nothing more is coming'));
    await tester.pumpAndSettle();
    expect(gateway.closed, {'c1': true});

    await tester.ensureVisible(find.text('Settled (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settled (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Cab'), findsOneWidget);
  });

  testWidgets('a viewer sees progress but no buttons', (tester) async {
    final gateway = FakeRefundsGateway(
      claims: [_claim('c1', 'e1', 1500)],
      rows: [_tx('e1', 'expense', 2000, 2, 'Dinner')],
    );
    await tester.pumpWidget(_host(gateway, role: WorkspaceRole.viewer));
    await tester.pumpAndSettle();
    expect(find.text('Dinner'), findsOneWidget);
    expect(find.text('Match a payment'), findsNothing);
    expect(find.text('Edit'), findsNothing);
  });
}
