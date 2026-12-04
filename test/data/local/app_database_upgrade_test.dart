import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finroot_mobile/data/local/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

/// The v1 → v2 upgrade (review_status for the R3 review inbox). The v1 file is
/// rebuilt from the v2 tables with the new column taken out, the way a phone
/// that installed 0.1.45 or earlier has it.
void main() {
  late List<String> v1Ddl;

  setUpAll(() async {
    final fresh = AppDatabase.forTesting();
    final rows = await fresh
        .customSelect(
          'SELECT sql FROM sqlite_master WHERE sql IS NOT NULL '
          "AND name NOT LIKE 'sqlite_%'",
        )
        .map((r) => r.read<String>('sql'))
        .get();
    await fresh.close();
    v1Ddl = [
      for (final sql in rows)
        sql.replaceAll(
          RegExp(r',\s*"review_status"[^,)]*(?:\([^)]*\))?[^,)]*'),
          '',
        ),
    ];
    expect(v1Ddl.join().contains('review_status'), isFalse);
  });

  test('v1 gains review_status, rows stay confirmed, cursors reset', () async {
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (raw) {
          for (final sql in v1Ddl) {
            raw.execute(sql);
          }
          raw.execute(
            'INSERT INTO local_transactions (id, tenant_id, type, amount, '
            'currency, category, occurred_at, sync_status, cached_at) VALUES '
            "('t1', 'ten', 'expense', '385.00', 'INR', 'Transport', "
            "'2026-12-03T10:00:00.000Z', 'synced', '2026-12-03T10:00:00.000Z')",
          );
          raw.execute(
            'INSERT INTO sync_states (key, entity, tenant_id, cursor) VALUES '
            "('transaction:ten', 'transaction', 'ten', '2026-12-03T10:00:00.000Z'), "
            "('account:ten', 'account', 'ten', '2026-12-03T10:00:00.000Z')",
          );
          raw.execute('PRAGMA user_version = 1');
        },
      ),
    );
    addTearDown(db.close);

    final row = await db.select(db.localTransactions).getSingle();
    expect(row.reviewStatus, 'confirmed');

    final cursors = {
      for (final s in await db.select(db.syncStates).get()) s.entity: s.cursor,
    };
    expect(cursors['transaction'], isNull);
    expect(cursors['account'], isNotNull);

    await (db.update(
      db.localTransactions,
    )..where((t) => t.id.equals('t1'))).write(
      const LocalTransactionsCompanion(reviewStatus: Value('pending')),
    );
    expect(
      (await db.select(db.localTransactions).getSingle()).reviewStatus,
      'pending',
    );
  });
}
