import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/data/local/app_database.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/sync/application/sync_engine.dart';
import 'package:finroot_mobile/features/transactions/application/transactions_providers.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:finroot_mobile/features/transactions/presentation/transaction_detail_sheet.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

TransactionEntity txn(LocalSyncStatus state) => TransactionEntity(
  id: 'tx1',
  type: TxnType.income,
  amount: Money(Decimal.parse('500.00')),
  category: 'Salary',
  occurredAt: DateTime.utc(2026, 11, 26, 10),
  syncState: state,
);

OutboxEntry refused(String reason) => OutboxEntry(
  id: 1,
  mutationId: 'm1',
  tenantId: 't1',
  entity: 'transaction',
  operation: OutboxOperation.createTransaction,
  entityLocalId: 'tx1',
  status: OutboxStatus.failed,
  attempts: 1,
  lastError: reason,
  createdAt: DateTime.utc(2026, 11, 26, 10),
);

Future<void> pumpDetail(
  WidgetTester tester,
  TransactionEntity t, {
  List<OutboxEntry> failed = const [],
  WorkspaceRole role = WorkspaceRole.owner,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        transactionByIdProvider('tx1').overrideWith((ref) => Stream.value(t)),
        currentRoleProvider.overrideWithValue(role),
        failedChangesProvider.overrideWithValue(AsyncValue.data(failed)),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: TransactionDetailView(id: 'tx1')),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a refused transaction says why and what to do', (tester) async {
    await pumpDetail(
      tester,
      txn(LocalSyncStatus.failed),
      failed: [refused('Its account was deleted. (23503)')],
    );
    final note = tester.widget<Text>(find.byKey(const Key('txn-sync-problem')));
    expect(
      note.data,
      "The server didn't accept this change: Its account was deleted. (23503)\n"
      'Edit it to fix the details and send it again, or delete it.',
    );
  });

  testWidgets('a viewer sees the reason without the edit advice', (
    tester,
  ) async {
    await pumpDetail(
      tester,
      txn(LocalSyncStatus.failed),
      failed: [refused('Its account was deleted. (23503)')],
      role: WorkspaceRole.viewer,
    );
    final note = tester.widget<Text>(find.byKey(const Key('txn-sync-problem')));
    expect(note.data, isNot(contains('Edit it')));
  });

  testWidgets('a synced transaction shows no problem', (tester) async {
    await pumpDetail(tester, txn(LocalSyncStatus.synced));
    expect(find.byKey(const Key('txn-sync-problem')), findsNothing);
  });
}
