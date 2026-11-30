import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:finroot_mobile/data/local/app_database.dart';
import 'package:finroot_mobile/features/sync/application/mutation_enqueuer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late MutationEnqueuer enqueuer;

  setUp(() {
    db = AppDatabase.forTesting();
    enqueuer = MutationEnqueuer(db);
  });
  tearDown(() => db.close());

  test(
    'create writes a pending cache row and a matching outbox entry',
    () async {
      final draft = TransactionDraft(
        type: 'expense',
        amount: '18600.00',
        currency: 'INR',
        category: 'Labour',
        occurredAt: DateTime.utc(2026, 9, 8, 10, 30),
        trackerId: 'trk-home',
      );

      final id = await enqueuer.create('t1', 'u1', draft);

      final row = await (db.select(
        db.localTransactions,
      )..where((t) => t.id.equals(id))).getSingle();
      expect(row.syncStatus, LocalSyncStatus.pendingCreate);
      expect(row.amount, Decimal.parse('18600.00'));
      expect(row.trackerId, 'trk-home');
      expect(row.pendingMutationId, isNotNull);

      final entry = await db.syncOutboxDao.byMutationId(row.pendingMutationId!);
      expect(entry!.operation, OutboxOperation.createTransaction);
      expect(entry.entityLocalId, id);
      final payload = jsonDecode(entry.payload!) as Map<String, dynamic>;
      expect(payload['amount'], '18600.00');
      expect(payload['tracker_id'], 'trk-home');
      expect(payload['occurred_at'], startsWith('2026-09-08T10:30'));
    },
  );

  test('update flips status to pendingUpdate and queues an update', () async {
    final id = await enqueuer.create(
      't1',
      'u1',
      TransactionDraft(
        type: 'expense',
        amount: '10.00',
        currency: 'INR',
        category: 'Other',
        occurredAt: DateTime.utc(2026, 9, 8),
      ),
    );
    await db.syncOutboxDao.requeueFailed(); // no-op, just exercising the db

    await enqueuer.update(
      't1',
      id,
      TransactionDraft(
        type: 'expense',
        amount: '12.00',
        currency: 'INR',
        category: 'Food & Dining',
        occurredAt: DateTime.utc(2026, 9, 8),
      ),
    );

    final row = await (db.select(
      db.localTransactions,
    )..where((t) => t.id.equals(id))).getSingle();
    expect(row.syncStatus, LocalSyncStatus.pendingUpdate);
    expect(row.category, 'Food & Dining');
    expect(row.amount, Decimal.parse('12.00'));

    final entries = await db.syncOutboxDao.pendingBatch();
    expect(entries.map((e) => e.operation), [
      OutboxOperation.createTransaction,
      OutboxOperation.updateTransaction,
    ]);
  });

  test(
    'delete flips status to pendingDelete and queues a payload-less delete',
    () async {
      final id = await enqueuer.create(
        't1',
        'u1',
        TransactionDraft(
          type: 'expense',
          amount: '10.00',
          currency: 'INR',
          category: 'Other',
          occurredAt: DateTime.utc(2026, 9, 8),
        ),
      );

      await enqueuer.delete('t1', id);

      final row = await (db.select(
        db.localTransactions,
      )..where((t) => t.id.equals(id))).getSingle();
      expect(row.syncStatus, LocalSyncStatus.pendingDelete);

      final del = (await db.syncOutboxDao.pendingBatch()).firstWhere(
        (e) => e.operation == OutboxOperation.deleteTransaction,
      );
      expect(del.entityLocalId, id);
      expect(del.payload, isNull);
    },
  );

  group('a change the server refused', () {
    TransactionDraft draft({String amount = '10.00', String? accountId}) =>
        TransactionDraft(
          type: 'expense',
          amount: amount,
          currency: 'INR',
          category: 'Other',
          occurredAt: DateTime.utc(2026, 9, 8),
          accountId: accountId,
        );

    Future<void> refuse(String mutationId) async {
      final e = await db.syncOutboxDao.byMutationId(mutationId);
      await db.syncOutboxDao.markFailed(e!.id, 'Its account was deleted.');
      await (db.update(
        db.localTransactions,
      )..where((t) => t.id.equals(e.entityLocalId))).write(
        const LocalTransactionsCompanion(
          syncStatus: Value(LocalSyncStatus.failed),
        ),
      );
    }

    Future<LocalTransactionRow?> rowOf(String id) => (db.select(
      db.localTransactions,
    )..where((t) => t.id.equals(id))).getSingleOrNull();

    Future<List<OutboxEntry>> allEntries() => db.select(db.syncOutbox).get();

    test(
      'editing a refused create sends the fixed row as a new create',
      () async {
        final id = await enqueuer.create('t1', 'u1', draft(accountId: 'gone'));
        await refuse((await rowOf(id))!.pendingMutationId!);

        await enqueuer.update(
          't1',
          id,
          draft(amount: '12.00', accountId: 'a2'),
        );

        final entries = await allEntries();
        expect(entries, hasLength(1));
        expect(entries.single.operation, OutboxOperation.createTransaction);
        expect(entries.single.status, OutboxStatus.pending);
        final payload = jsonDecode(entries.single.payload!) as Map;
        expect(payload['account_id'], 'a2');
        expect(payload['amount'], '12.00');

        final row = (await rowOf(id))!;
        expect(row.syncStatus, LocalSyncStatus.pendingCreate);
        expect(row.pendingMutationId, entries.single.mutationId);
      },
    );

    test('deleting a refused create removes it from the phone only', () async {
      final id = await enqueuer.create('t1', 'u1', draft());
      await refuse((await rowOf(id))!.pendingMutationId!);

      await enqueuer.delete('t1', id);

      expect(await rowOf(id), isNull);
      expect(await allEntries(), isEmpty);
    });

    test('a new edit replaces a refused update', () async {
      final id = await enqueuer.create('t1', 'u1', draft());
      // The create reached the server.
      await db.syncOutboxDao.markSynced(
        (await db.syncOutboxDao.byMutationId(
          (await rowOf(id))!.pendingMutationId!,
        ))!.id,
      );
      await enqueuer.update('t1', id, draft(accountId: 'gone'));
      await refuse((await rowOf(id))!.pendingMutationId!);

      await enqueuer.update('t1', id, draft(accountId: 'a2'));

      final entries = await allEntries();
      expect(entries, hasLength(1));
      expect(entries.single.operation, OutboxOperation.updateTransaction);
      expect(entries.single.status, OutboxStatus.pending);
      expect((await rowOf(id))!.syncStatus, LocalSyncStatus.pendingUpdate);
    });

    test(
      'deleting after a refused update still deletes on the server',
      () async {
        final id = await enqueuer.create('t1', 'u1', draft());
        await db.syncOutboxDao.markSynced(
          (await db.syncOutboxDao.byMutationId(
            (await rowOf(id))!.pendingMutationId!,
          ))!.id,
        );
        await enqueuer.update('t1', id, draft(accountId: 'gone'));
        await refuse((await rowOf(id))!.pendingMutationId!);

        await enqueuer.delete('t1', id);

        final entries = await allEntries();
        expect(entries.map((e) => e.operation), [
          OutboxOperation.deleteTransaction,
        ]);
        expect((await rowOf(id))!.syncStatus, LocalSyncStatus.pendingDelete);
      },
    );
  });
}
