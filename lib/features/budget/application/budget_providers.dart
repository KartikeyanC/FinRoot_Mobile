import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../core/providers/providers.dart';
import '../../../data/local/kv_cache_store.dart';
import '../../../domain/constants.dart';
import '../../sync/application/sync_engine.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/budget_gateways.dart';
import '../data/budgets_repository.dart';
import '../data/category_buckets.dart';
import '../data/custom_budgets.dart';
import '../data/subcategory_buckets.dart';
import '../domain/budget_buckets.dart';
import '../domain/budget_spend.dart';
import '../domain/subcategory_buckets.dart';

/// The month the Budget screen is showing (UTC first-of-month). V1 is
/// month-only; a picker can widen this later.
final budgetPeriodProvider = Provider<DateTime>(
  (ref) => currentMonthStart(),
  name: 'budgetPeriod',
);

final budgetsForPeriodProvider = StreamProvider<List<BudgetEntity>>((ref) {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return Stream.value(const <BudgetEntity>[]);
  return ref
      .watch(budgetsRepositoryProvider)
      .watchForPeriod(tenantId, ref.watch(budgetPeriodProvider));
}, name: 'budgetsForPeriod');

const _kBudgetSpendKey = 'budget_spend';

/// [rows] with the subcategories that have their own jar taken out of their
/// category. Read right after [rows], so a new expense is in both or neither.
Future<List<BudgetSpendRow>> _withSubcategories(
  BudgetSpendGateway gateway,
  String tenantId,
  List<BudgetSpendRow> rows,
  List<BudgetEntity> budgets,
  SubcategoryBucketMap subChoices,
) async {
  final categories = {
    for (final r in rows)
      if (subChoices.containsKey(subGroupFor(r.category))) r.category,
  };
  if (categories.isEmpty || budgets.isEmpty) return rows;
  final windows = [
    for (final b in budgets) periodWindow(b.periodStart, b.period),
  ];
  final entries = await gateway.fetchEntries(
    tenantId,
    categories.toList(),
    windows.map((w) => w.start).reduce((a, b) => a.isBefore(b) ? a : b),
    windows.map((w) => w.end).reduce((a, b) => a.isAfter(b) ? a : b),
  );
  return splitSubcategories(rows, budgets, entries, subChoices);
}

final budgetSpendRowsProvider = FutureProvider<List<BudgetSpendRow>>((
  ref,
) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return const [];

  ref.watch(syncEngineProvider.select((s) => s.lastSyncedAt));
  final store = ref.watch(kvCacheStoreProvider);
  final gateway = ref.watch(budgetSpendGatewayProvider);
  final online = ref.watch(isOnlineProvider);
  final subChoices = await ref.watch(subcategoryBucketsProvider.future);
  // Only needed, and so only waited for, when a subcategory has its own jar.
  final budgets = subChoices.isEmpty
      ? const <BudgetEntity>[]
      : await ref.watch(budgetsForPeriodProvider.future);

  if (online) {
    try {
      final rows = await _withSubcategories(
        gateway,
        tenantId,
        await gateway.fetch(tenantId),
        budgets,
        subChoices,
      );
      await store.write(
        tenantId,
        _kBudgetSpendKey,
        jsonEncode([
          for (final r in rows)
            {
              'budget_id': r.budgetId,
              'category': r.category,
              'sub': ?r.sub,
              'total': r.total.toString(),
              'count': r.count,
            },
        ]),
      );
      return rows;
    } on Failure {
      // fall through to cache
    }
  }

  final cached = await store.read(tenantId, _kBudgetSpendKey);
  if (cached != null) {
    return [
      for (final r in jsonDecode(cached) as List<dynamic>)
        BudgetSpendRow.fromJson(Map<String, dynamic>.from(r as Map)),
    ];
  }
  return const [];
}, name: 'budgetSpendRows');

/// The current period's buckets, spend folded on. Buckets with no budget row
/// yet are synthesised so the seven jars and the workspace's own are always
/// visible.
final budgetsWithSpendProvider = Provider<AsyncValue<List<BudgetWithSpend>>>((
  ref,
) {
  final budgets = ref.watch(budgetsForPeriodProvider);
  final rows = ref.watch(budgetSpendRowsProvider).value;
  final choices = ref.watch(categoryBucketsProvider).value ?? const {};
  final subChoices = ref.watch(subcategoryBucketsProvider).value ?? const {};
  final customs = ref.watch(customBudgetsProvider);
  final period = ref.watch(budgetPeriodProvider);

  return budgets.whenData((list) {
    final byBucket = {for (final b in list) b.bucket: b};
    final full = [
      for (final bucket in [...kBudgetBuckets, ...customs])
        byBucket[bucket] ??
            BudgetEntity(
              id: 'unset:$bucket',
              bucket: bucket,
              allocated: Money.zero(),
              period: 'monthly',
              periodStart: period,
            ),
    ];
    return foldBudgetSpend(full, rows, choices, subChoices);
  });
}, name: 'budgetsWithSpend');
