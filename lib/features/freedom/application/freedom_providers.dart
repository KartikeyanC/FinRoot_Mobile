import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/currency.dart';
import '../../../core/providers/providers.dart';
import '../../accounts/application/accounts_providers.dart';
import '../../accounts/domain/account.dart';
import '../../debts/debts.dart';
import '../../income/domain/income_stream.dart';
import '../../income/income_data.dart';
import '../../investments/application/investments_providers.dart';
import '../../investments/domain/investment.dart';
import '../../net_worth/application/net_worth_providers.dart';
import '../../net_worth/domain/net_worth_synced.dart';
import '../../summary/application/summary_providers.dart';
import '../../summary/data/summary_gateway.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/freedom_plan_gateway.dart';
import '../domain/freedom.dart';

/// The household's choices, shared with the web.
final freedomPlanProvider = FutureProvider<FreedomPlan>((ref) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return FreedomPlan.defaults;
  return ref.watch(freedomPlanGatewayProvider).load(tenantId);
}, name: 'freedomPlan');

/// Average monthly spending over up to twelve full months, so yearly bills
/// count. Offline, or when that can't be read, it falls back to the six months
/// the rest of the app keeps; the screen says how many months it used.
final freedomSpendProvider = FutureProvider<SpendAverage>((ref) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return (monthly: 0.0, months: 0);
  // Refetched whenever the shared roll-up is (a new transaction, a sync).
  final shared = await ref.watch(workspaceSummaryProvider.future);
  var summary = shared;
  if (ref.watch(isOnlineProvider)) {
    try {
      summary = await ref
          .watch(summaryGatewayProvider)
          .fetch(tenantId, months: kFreedomHistoryMonths);
    } on Failure {
      summary = shared;
    }
  }
  return averageSpend([
    for (final m in summary.monthlySeries)
      (month: m.month, spent: m.expense.amount.toDouble()),
  ]);
}, name: 'freedomSpend');

/// Everything the Freedom screen shows. The arithmetic is in `freedom.dart`.
class FreedomView {
  const FreedomView({
    required this.plan,
    required this.average,
    required this.passive,
    required this.assets,
    required this.loans,
    required this.figures,
    required this.monthlyEmis,
    required this.loading,
    required this.failed,
  });

  final FreedomPlan plan;
  final SpendAverage average;

  /// Passive income a month, in rupees.
  final double passive;
  final FreedomAssets assets;
  final FreedomLoans loans;
  final FreedomFigures figures;

  /// EMIs of loans still being paid: only in the average if logged as expenses.
  final double monthlyEmis;
  final bool loading;

  /// Sources that could not be read: their money is missing from the figures.
  final List<String> failed;
}

final freedomViewProvider = Provider<FreedomView>((ref) {
  final plan = ref.watch(freedomPlanProvider);
  final spend = ref.watch(freedomSpendProvider);
  final accounts = ref.watch(workspaceAccountsProvider);
  final summary = ref.watch(workspaceSummaryProvider);
  final balances = ref.watch(accountBalancesProvider);
  final investments = ref.watch(investmentsProvider);
  final debts = ref.watch(debtsProvider);
  final manual = ref.watch(netWorthEntriesProvider);
  final income = ref.watch(incomeStreamsProvider);

  final p = plan.value ?? FreedomPlan.defaults;
  final average = spend.value ?? (monthly: 0.0, months: 0);
  final passive = IncomeSummary.of(income.value ?? const []).passive;
  final entries = manual.value ?? const [];
  final loansList = debts.value ?? const <Debt>[];
  double left(Debt d) => toInr(math.max(0.0, d.remaining), d.currency);

  final assets = freedomAssets(
    accounts: [
      for (final a in accounts.value ?? const <AccountEntity>[])
        (
          type: a.type,
          balance: (balances[a.id] ?? a.openingBalance)?.amount.toDouble() ?? 0,
        ),
    ],
    investments: [
      for (final r in investments.value ?? const <InvestmentRecord>[])
        (
          asset: r.asset,
          current: r.current.amount.toDouble(),
          currency: r.currency,
        ),
    ],
    // R6: an item owned in part counts at your share.
    manual: [
      for (final e in entries)
        if (e.isAsset) (group: e.group, amount: e.counted.amount.toDouble()),
    ],
  );
  final loans = freedomLoans([
    for (final e in entries)
      if (!e.isAsset) (group: e.group, amount: e.counted.amount.toDouble()),
    // R6: a loan left out of net worth is left out here too.
    for (final d in loansList)
      if (d.countInNetWorth)
        (group: debtLiabilityGroup(d.category, d.lender), amount: left(d)),
  ]);

  bool waiting(AsyncValue<Object?> v) => v.isLoading && !v.hasValue;
  bool broken(AsyncValue<Object?> v) => v.hasError && !v.hasValue;
  final sources = <String, List<AsyncValue<Object?>>>{
    'spending': [spend],
    'accounts': [accounts, summary],
    'investments': [investments],
    'loans': [debts],
    'net worth entries': [manual],
    'income': [income],
  };

  return FreedomView(
    plan: p,
    average: average,
    passive: passive,
    assets: assets,
    loans: loans,
    figures: FreedomFigures.of(
      plan: p,
      average: average,
      passive: passive,
      assets: assets,
      loans: loans,
    ),
    monthlyEmis: [
      for (final d in loansList)
        if (d.remaining > 0) toInr(d.monthly, d.currency),
    ].fold(0, (a, b) => a + b),
    loading:
        waiting(plan) || sources.values.any((vs) => vs.any(waiting)),
    failed: [
      for (final s in sources.entries)
        if (s.value.any(broken)) s.key,
      if (broken(plan)) 'saved plan',
    ],
  );
}, name: 'freedomView');
