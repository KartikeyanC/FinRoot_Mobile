import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/database_providers.dart';
import '../../../domain/constants.dart';
import '../domain/transaction.dart';

/// Reads transactions out of the local cache (M4). A cache, not a source of
/// truth — these are offline / instant reads; the server stays authoritative
/// and the sync engine (M5) keeps the cache fresh. No aggregation happens here
/// (ADR-0006): callers get rows, never totals.
///
/// M6 needs the recent feed and a recent-activity count. M8 extends this with
/// the full ledger, grouping, search and filters.
class TransactionsRepository {
  TransactionsRepository(this._db);

  final AppDatabase _db;

  /// The most recent transactions for [tenantId], newest first. Rows deleted
  /// offline and not yet confirmed (`pendingDelete`) are excluded — they are
  /// kept in the cache only so a failed delete can retry.
  Stream<List<TransactionEntity>> watchRecent(
    String tenantId, {
    int limit = 6,
  }) {
    final query = _db.select(_db.localTransactions)
      ..where(
        (t) =>
            t.tenantId.equals(tenantId) &
            t.syncStatus.equalsValue(LocalSyncStatus.pendingDelete).not(),
      )
      ..orderBy([
        (t) => OrderingTerm.desc(t.occurredAt),
        (t) => OrderingTerm.desc(t.cachedAt),
      ])
      ..limit(limit);
    return query.watch().map(
      (rows) => rows.map(_toEntity).toList(growable: false),
    );
  }

  /// Rows waiting in To review (`review_status = 'pending'`), newest first.
  /// Pending deletes are left out.
  Stream<List<TransactionEntity>> watchNeedsReview(String tenantId) {
    final query = _db.select(_db.localTransactions)
      ..where(
        (t) =>
            t.tenantId.equals(tenantId) &
            t.reviewStatus.equals('pending') &
            t.syncStatus.equalsValue(LocalSyncStatus.pendingDelete).not(),
      )
      ..orderBy([
        (t) => OrderingTerm.desc(t.occurredAt),
        (t) => OrderingTerm.desc(t.cachedAt),
      ]);
    return query.watch().map(
      (rows) => rows.map(_toEntity).toList(growable: false),
    );
  }

  /// Marks [ids] confirmed in the cache, once the server has them confirmed.
  Future<void> markConfirmed(Iterable<String> ids) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    await (_db.update(
      _db.localTransactions,
    )..where((t) => t.id.isIn(list))).write(
      const LocalTransactionsCompanion(reviewStatus: Value('confirmed')),
    );
  }

  /// Every cached [type] row for [tenantId] on or after [since], live and
  /// uncapped — the home-screen widget's "this month" needs all of them, which
  /// the ledger's 300-row page can't promise. Pending deletes are left out.
  Stream<List<TransactionEntity>> watchSince(
    String tenantId,
    DateTime since, {
    required TxnType type,
  }) {
    final query = _db.select(_db.localTransactions)
      ..where(
        (t) =>
            t.tenantId.equals(tenantId) &
            t.type.equals(type.wire) &
            t.occurredAt.isBiggerOrEqualValue(since) &
            t.syncStatus.equalsValue(LocalSyncStatus.pendingDelete).not(),
      );
    return query.watch().map(
      (rows) => rows.map(_toEntity).toList(growable: false),
    );
  }

  /// Ids deleted on this phone whose delete hasn't reached the server yet —
  /// an export read from the server must leave them out.
  Future<Set<String>> pendingDeleteIds(String tenantId) async {
    final rows = await (_db.select(_db.localTransactions)
          ..where(
            (t) =>
                t.tenantId.equals(tenantId) &
                t.syncStatus.equalsValue(LocalSyncStatus.pendingDelete),
          ))
        .get();
    return {for (final r in rows) r.id};
  }

  /// One transaction by id, live. Null once it is gone (a confirmed delete).
  Stream<TransactionEntity?> watchById(String id) {
    final query = _db.select(_db.localTransactions)
      ..where((t) => t.id.equals(id))
      ..limit(1);
    return query.watch().map(
      (rows) => rows.isEmpty ? null : _toEntity(rows.first),
    );
  }

  /// The ledger (M8): all cached transactions for [tenantId], newest first,
  /// optionally narrowed by [type], a text [search] over note + category, and
  /// an [accountId] (either side of a transfer), an `occurred_at` window
  /// `[from, toExclusive)`, a set of [categories] (any of them) and a set of
  /// [ids] (the bookmarked rows). Capped at
  /// [limit] — the cache itself is bounded to ~180 days (M5 `DeltaPuller`).
  Stream<List<TransactionEntity>> watchLedger(
    String tenantId, {
    TxnType? type,
    String? search,
    String? accountId,
    String? trackerId,
    DateTime? from,
    DateTime? toExclusive,
    Iterable<String>? categories,
    Iterable<String>? ids,
    int limit = 300,
  }) {
    // Only these rows (the bookmarked ones, R4): none asked, none shown.
    if (ids != null && ids.isEmpty) {
      return Stream.value(const <TransactionEntity>[]);
    }
    final q = search?.trim().toLowerCase();
    final query = _db.select(_db.localTransactions)
      ..where((t) {
        var cond =
            t.tenantId.equals(tenantId) &
            t.syncStatus.equalsValue(LocalSyncStatus.pendingDelete).not();
        if (type != null) {
          cond = cond & t.type.equals(type.wire);
        }
        if (accountId != null) {
          cond = cond &
              (t.accountId.equals(accountId) |
                  t.transferToAccountId.equals(accountId));
        }
        if (trackerId != null) {
          cond = cond & t.trackerId.equals(trackerId);
        }
        if (from != null) {
          cond = cond & t.occurredAt.isBiggerOrEqualValue(from);
        }
        if (toExclusive != null) {
          cond = cond & t.occurredAt.isSmallerThanValue(toExclusive);
        }
        if (categories != null && categories.isNotEmpty) {
          cond = cond & t.category.isIn(categories);
        }
        if (ids != null) {
          cond = cond & t.id.isIn(ids);
        }
        if (q != null && q.isNotEmpty) {
          final like = '%$q%';
          cond = cond &
              (t.description.lower().like(like) |
                  t.category.lower().like(like));
        }
        return cond;
      })
      ..orderBy([
        (t) => OrderingTerm.desc(t.occurredAt),
        (t) => OrderingTerm.desc(t.cachedAt),
      ])
      ..limit(limit);
    return query.watch().map(
      (rows) => rows.map(_toEntity).toList(growable: false),
    );
  }

  /// The distinct categories the cache holds for [tenantId], A–Z — the
  /// ledger's category filter offers these. Pending deletes are left out.
  Stream<List<String>> watchCategories(String tenantId) {
    final category = _db.localTransactions.category;
    final query = _db.selectOnly(_db.localTransactions, distinct: true)
      ..addColumns([category])
      ..where(
        _db.localTransactions.tenantId.equals(tenantId) &
            _db.localTransactions.syncStatus
                .equalsValue(LocalSyncStatus.pendingDelete)
                .not(),
      )
      ..orderBy([OrderingTerm.asc(category)]);
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          if (r.read(category) case final c? when c.trim().isNotEmpty) c,
      ],
    );
  }

  /// Every cached transaction in `[from, toExclusive)`, oldest first — the
  /// Calendar's month.
  Stream<List<TransactionEntity>> watchBetween(
    String tenantId, {
    required DateTime from,
    required DateTime toExclusive,
  }) {
    final query = _db.select(_db.localTransactions)
      ..where(
        (t) =>
            t.tenantId.equals(tenantId) &
            t.syncStatus.equalsValue(LocalSyncStatus.pendingDelete).not() &
            t.occurredAt.isBiggerOrEqualValue(from) &
            t.occurredAt.isSmallerThanValue(toExclusive),
      )
      ..orderBy([(t) => OrderingTerm.asc(t.occurredAt)]);
    return query.watch().map(
      (rows) => rows.map(_toEntity).toList(growable: false),
    );
  }

  /// Untagged expenses / income in a date window — the pool the "assign older
  /// transactions to a tracker" flow offers (M9). Transfers are excluded (a
  /// transfer is not project spend). `[from, toExclusive)`.
  Stream<List<TransactionEntity>> watchUntaggedInWindow(
    String tenantId, {
    required DateTime from,
    DateTime? toExclusive,
    int limit = 200,
  }) {
    final query = _db.select(_db.localTransactions)
      ..where((t) {
        var cond =
            t.tenantId.equals(tenantId) &
            t.trackerId.isNull() &
            t.type.equals(TxnType.transfer.wire).not() &
            t.syncStatus.equalsValue(LocalSyncStatus.pendingDelete).not() &
            t.occurredAt.isBiggerOrEqualValue(from);
        if (toExclusive != null) {
          cond = cond & t.occurredAt.isSmallerThanValue(toExclusive);
        }
        return cond;
      })
      ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)])
      ..limit(limit);
    return query.watch().map(
      (rows) => rows.map(_toEntity).toList(growable: false),
    );
  }

  /// Optimistically set / clear `tracker_id` on cache rows after an online
  /// assign. No balance moves — this writes one label column.
  Future<void> setTrackerIdLocally(List<String> ids, String? trackerId) {
    if (ids.isEmpty) return Future.value();
    return (_db.update(_db.localTransactions)
          ..where((t) => t.id.isIn(ids)))
        .write(LocalTransactionsCompanion(trackerId: Value(trackerId)));
  }

  /// How many transactions the cache holds for [tenantId] with an `occurred_at`
  /// on or after [since]. A count of records — not a sum of money. The cache's
  /// 180-day transaction window (M5 `DeltaPuller`) covers any month-to-date or
  /// last-30-days range.
  Stream<int> watchCountSince(String tenantId, DateTime since) {
    final count = _db.localTransactions.id.count();
    final query = _db.selectOnly(_db.localTransactions)
      ..addColumns([count])
      ..where(
        _db.localTransactions.tenantId.equals(tenantId) &
            _db.localTransactions.syncStatus
                .equalsValue(LocalSyncStatus.pendingDelete)
                .not() &
            _db.localTransactions.occurredAt.isBiggerOrEqualValue(since),
      );
    return query.map((row) => row.read(count) ?? 0).watchSingle();
  }

  TransactionEntity _toEntity(LocalTransactionRow r) {
    return TransactionEntity(
      id: r.id,
      type: TxnType.fromWire(r.type),
      amount: Money(r.amount, r.currency),
      category: r.category,
      occurredAt: r.occurredAt,
      description: r.description,
      trackerId: r.trackerId,
      accountId: r.accountId,
      transferToAccountId: r.transferToAccountId,
      paymentMode: r.paymentMode,
      syncState: r.syncStatus,
      needsReview: r.reviewStatus == 'pending',
    );
  }
}

final transactionsRepositoryProvider = Provider<TransactionsRepository>(
  (ref) => TransactionsRepository(ref.watch(appDatabaseProvider)),
  name: 'transactionsRepository',
);
