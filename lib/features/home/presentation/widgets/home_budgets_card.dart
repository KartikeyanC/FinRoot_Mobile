import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/money/money_format.dart';
import '../../../../design/design.dart';
import '../../../budget/domain/budget_spend.dart';
import '../../domain/home_charts.dart';
import 'home_parts.dart';
import 'wealth_charts.dart' show homeBudgetsProvider;

/// How many budgets Home lists before "See all".
const kHomeBudgetRows = 4;

/// The budgets that need a look first: over budget (furthest over first), then
/// the most used. What Home lists, and in what order.
List<BudgetWithSpend> budgetsByUrgency(Iterable<BudgetWithSpend> list) {
  double used(BudgetWithSpend b) {
    final limit = b.budget.allocated.amount.toDouble();
    return limit <= 0 ? 0 : b.spent.amount.toDouble() / limit;
  }

  return [...list]..sort((a, b) {
    final byOver = (b.isOverBudget ? 1 : 0).compareTo(a.isOverBudget ? 1 : 0);
    return byOver != 0 ? byOver : used(b).compareTo(used(a));
  });
}

/// Home's budgets (FinRoot Soft): one row per budget with what is left in it,
/// or how far over it is, and a pace bar whose tick marks an even pace for
/// today. The ones that need a look come first; "See all" opens Budget. The
/// hero above already says how the month is going overall.
class HomeBudgetsCard extends ConsumerWidget {
  const HomeBudgetsCard({super.key, this.now});

  /// Today, for the tick; null is the clock.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(homeBudgetsProvider);
    if (list.isEmpty) return const SizedBox.shrink();
    final today = now ?? DateTime.now();
    final dayShare = monthAllowance(limit: 1, spent: 0, now: today).dayFraction;
    final rows = budgetsByUrgency(list).take(kHomeBudgetRows).toList();

    return HomeSection(
      key: const Key('home-budgets'),
      title: 'Budgets',
      trailing: HomeSeeAll(
        label: list.length > kHomeBudgetRows ? 'All ${list.length}' : 'See all',
        onPressed: () => context.push('/budget'),
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.md,
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.xs),
            _row(context, rows[i], dayShare),
          ],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, BudgetWithSpend b, double dayShare) {
    final limit = b.budget.allocated.amount.toDouble();
    final spent = b.spent.amount.toDouble();
    final over = spent > limit;
    return SoftBudgetRow(
      look: CategoryLook.of(b.budget.bucket),
      name: b.budget.bucket,
      limitText:
          '${MoneyFormat.money(spent)} of ${MoneyFormat.money(limit)} spent',
      leftText: over
          ? '${MoneyFormat.money(spent - limit)} over'
          : '${MoneyFormat.money(limit - spent)} left',
      over: over,
      spent: limit <= 0 ? 1 : (spent / limit).clamp(0.0, 1.0),
      today: dayShare,
      onTap: () => context.push('/budget'),
    );
  }
}
