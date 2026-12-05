import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/data/local/sync_enums.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/refunds/data/refunds_gateway.dart';
import 'package:finroot_mobile/features/refunds/domain/refunds.dart';
import 'package:finroot_mobile/features/refunds/presentation/txn_refund_card.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'refund_fakes.dart';

TransactionEntity _txn(
  String id,
  TxnType type,
  String amount, {
  LocalSyncStatus state = LocalSyncStatus.synced,
}) => TransactionEntity(
  id: id,
  type: type,
  amount: Money(Decimal.parse(amount)),
  category: type == TxnType.income ? 'Other' : 'Food & Dining',
  occurredAt: DateTime.utc(2026, 12, 2, 10),
  description: type == TxnType.income ? 'UPI from Asha' : 'Dinner',
  syncState: state,
);

Future<void> _pump(
  WidgetTester tester,
  TransactionEntity t,
  FakeRefundsGateway gateway, {
  WorkspaceRole role = WorkspaceRole.owner,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentTenantIdProvider.overrideWithValue('t1'),
        currentRoleProvider.overrideWithValue(role),
        isOnlineProvider.overrideWithValue(true),
        refundsGatewayProvider.overrideWithValue(gateway),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ListView(
            children: [TxnRefundCard(txn: t, canWrite: true)],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

const _claim = RefundClaim(
  id: 'c1',
  expenseId: 'e1',
  expectedAmount: 1500,
  person: 'Asha',
  createdAt: '2026-12-02T10:00:00Z',
);
const _link = RefundLink(
  id: 'l1',
  claimId: 'c1',
  expenseId: 'e1',
  refundTxId: 'r1',
  amount: 500,
);

void main() {
  testWidgets('nothing before the migration', (tester) async {
    await _pump(
      tester,
      _txn('e1', TxnType.expense, '2000'),
      FakeRefundsGateway(missing: true),
    );
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.textContaining('paid back'), findsNothing);
  });

  testWidgets('an expense with no claim offers "Will be paid back"', (
    tester,
  ) async {
    await _pump(tester, _txn('e1', TxnType.expense, '2000'), FakeRefundsGateway());
    expect(find.byKey(const Key('refund-claim')), findsOneWidget);
  });

  testWidgets('an unsynced expense asks to sync first', (tester) async {
    await _pump(
      tester,
      _txn('e1', TxnType.expense, '2000', state: LocalSyncStatus.pendingCreate),
      FakeRefundsGateway(),
    );
    expect(find.byKey(const Key('refund-claim')), findsNothing);
    expect(find.textContaining('Sync this transaction first'), findsOneWidget);
  });

  testWidgets('a claimed expense shows progress and what spending counts', (
    tester,
  ) async {
    await _pump(
      tester,
      _txn('e1', TxnType.expense, '2000'),
      FakeRefundsGateway(claims: [_claim], links: [_link]),
    );
    expect(find.text('Will be paid back'), findsOneWidget);
    expect(find.text('₹500 of ₹1,500'), findsOneWidget);
    expect(find.textContaining('Counts as ₹1,500 in spending'), findsOneWidget);
    expect(find.text('Match a payment'), findsOneWidget);
  });

  testWidgets('a repayment shows what it paid back', (tester) async {
    await _pump(
      tester,
      _txn('r1', TxnType.income, '800'),
      FakeRefundsGateway(claims: [_claim], links: [_link]),
    );
    expect(find.text('Paid back an expense'), findsOneWidget);
    expect(find.textContaining('Counts as ₹300 in income'), findsOneWidget);
  });

  testWidgets('money in with open claims offers to match it', (tester) async {
    await _pump(
      tester,
      _txn('r2', TxnType.income, '800'),
      FakeRefundsGateway(claims: [_claim]),
    );
    expect(find.byKey(const Key('refund-repayment')), findsOneWidget);
  });
}
