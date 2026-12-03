import 'package:decimal/decimal.dart';

import '../../../core/money/money.dart';
import 'budget_buckets.dart';
import 'subcategory_buckets.dart';

/// A budget bucket for one period, straight from the M4 cache.
class BudgetEntity {
  const BudgetEntity({
    required this.id,
    required this.bucket,
    required this.allocated,
    required this.period,
    required this.periodStart,
  });

  final String id;
  final String bucket;
  final Money allocated;
  final String period; // weekly | monthly | yearly
  final DateTime periodStart;
}

/// One row of `budget_spend`: a budget's expense total in a single category,
/// or in one subcategory of it that has a jar of its own (`splitSubcategories`).
class BudgetSpendRow {
  const BudgetSpendRow({
    required this.budgetId,
    required this.category,
    required this.total,
    required this.count,
    this.sub,
  });

  final String budgetId;
  final String category;
  final String? sub;
  final Decimal total;
  final int count;

  factory BudgetSpendRow.fromJson(Map<String, dynamic> j) => BudgetSpendRow(
    budgetId: j['budget_id'] as String,
    category: (j['category'] as String?) ?? '',
    sub: j['sub'] as String?,
    total: Decimal.parse((j['total'] ?? 0).toString()),
    count: ((j['count'] as num?) ?? 0).toInt(),
  );
}

/// A budget with its derived spend folded on — ported from web
/// `foldBudgetSpend` (`src/hooks/useBudgetSpend.ts`). The category → bucket map
/// stays client-side (`budget_buckets.dart`); the server does the windowing and
/// summing, this decides which jar each category falls in.
class BudgetWithSpend {
  const BudgetWithSpend({
    required this.budget,
    required this.spent,
    required this.utilization,
    required this.remaining,
    this.setAside,
  });

  final BudgetEntity budget;
  final Money spent;
  final int utilization;
  final Money remaining;

  /// Whether this jar is money put away, given the workspace's own category
  /// choices. Null: by the defaults.
  final bool? setAside;

  bool get isOverBudget => remaining.amount < Decimal.zero;
  bool get isNonExpense => setAside ?? isNonExpenseBucket(budget.bucket);
}

List<BudgetWithSpend> foldBudgetSpend(
  List<BudgetEntity> budgets,
  List<BudgetSpendRow>? rows, [
  Map<String, String> choices = const {},
  SubcategoryBucketMap subChoices = const {},
]) {
  final byBudget = <String, List<BudgetSpendRow>>{};
  for (final r in rows ?? const <BudgetSpendRow>[]) {
    (byBudget[r.budgetId] ??= []).add(r);
  }

  return [
    for (final b in budgets)
      () {
        var spent = Decimal.zero;
        for (final r in byBudget[b.id] ?? const <BudgetSpendRow>[]) {
          if (bucketForSub(r.category, r.sub, choices, subChoices) ==
              b.bucket) {
            spent += r.total;
          }
        }
        final allocated = b.allocated.amount;
        return BudgetWithSpend(
          budget: b,
          spent: Money(spent),
          utilization: allocated > Decimal.zero
              ? (spent.toDouble() / allocated.toDouble() * 100).round()
              : 0,
          remaining: Money(allocated - spent),
          setAside: isNonExpenseBucket(b.bucket, choices, subChoices),
        );
      }(),
  ];
}
