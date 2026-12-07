import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/accounts/domain/account.dart';
import 'package:finroot_mobile/features/debts/debts.dart';
import 'package:finroot_mobile/features/freedom/application/freedom_providers.dart';
import 'package:finroot_mobile/features/freedom/domain/freedom.dart';
import 'package:finroot_mobile/features/goals/application/goals_providers.dart';
import 'package:finroot_mobile/features/goals/domain/goal.dart';
import 'package:finroot_mobile/features/home/application/home_wealth.dart';
import 'package:finroot_mobile/features/income/domain/income_stream.dart';
import 'package:finroot_mobile/features/income/income_data.dart';
import 'package:finroot_mobile/features/insights/application/insights_providers.dart';
import 'package:finroot_mobile/features/insights/domain/insight.dart';
import 'package:finroot_mobile/features/investments/application/investments_providers.dart';
import 'package:finroot_mobile/features/investments/domain/investment.dart';
import 'package:finroot_mobile/features/net_worth/application/net_worth_providers.dart';
import 'package:finroot_mobile/features/net_worth/domain/net_worth.dart';
import 'package:finroot_mobile/features/recurring/application/recurring_providers.dart';
import 'package:finroot_mobile/features/recurring/domain/recurring_item.dart';
import 'package:finroot_mobile/features/summary/application/summary_providers.dart';
import 'package:finroot_mobile/features/summary/domain/workspace_summary.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// R6: the same net worth on every screen — an item owned in part counts at
// your share, and a loan left out of net worth is left out of Home and
// Freedom too (web useFreedom, netWorthLoanTotal).

Debt _loan(String id, {required bool counted, String category = 'Other'}) =>
    Debt.fromRow({
      'id': id,
      'lender': id,
      'category': category,
      'currency': 'INR',
      'total_amount': 300000,
      'monthly': 10000,
      'duration': 30,
      'count_in_net_worth': counted,
      'installments': const <Object>[],
    });

final _debts = [_loan('car', counted: true), _loan('dad', counted: false)];

final _entries = [
  NetWorthEntry(
    id: 'flat',
    kind: 'asset',
    group: 'other_asset',
    name: 'Flat',
    amount: Money.parse('8000000'),
    ownershipPct: Decimal.fromInt(50),
  ),
  NetWorthEntry(
    id: 'gold',
    kind: 'liability',
    group: 'other_liability',
    name: 'Gold loan',
    amount: Money.parse('200000'),
    ownershipPct: Decimal.fromInt(25),
  ),
];

ProviderContainer _container() {
  final c = ProviderContainer(
    overrides: [
      workspaceSummaryProvider.overrideWith(
        (ref) async => WorkspaceSummary.empty(),
      ),
      workspaceAccountsProvider.overrideWith(
        (ref) => Stream.value(const <AccountEntity>[]),
      ),
      accountBalancesProvider.overrideWithValue(const {}),
      totalBalanceProvider.overrideWithValue(Money.parse('100000')),
      portfolioSummaryProvider.overrideWithValue(
        PortfolioSummary(
          invested: Money.zero(),
          current: Money.zero(),
          byAsset: const [],
        ),
      ),
      investmentsProvider.overrideWith(
        (ref) async => const <InvestmentRecord>[],
      ),
      holdingPricesProvider.overrideWith((ref) async => const {}),
      debtsProvider.overrideWith((ref) async => _debts),
      netWorthEntriesProvider.overrideWith((ref) async => _entries),
      goalsProvider.overrideWith((ref) => Stream.value(const <GoalEntity>[])),
      recurringItemsProvider.overrideWith(
        (ref) async => const <RecurringItem>[],
      ),
      homeInsightsProvider.overrideWithValue(const <Insight>[]),
      freedomPlanProvider.overrideWith((ref) async => FreedomPlan.defaults),
      freedomSpendProvider.overrideWith(
        (ref) async => (monthly: 0.0, months: 0),
      ),
      incomeStreamsProvider.overrideWith((ref) async => const <IncomeStream>[]),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

Future<void> _settle(ProviderContainer c) async {
  // Listened to, so the streams they read are not paused while loading.
  c
    ..listen(homeWealthProvider, (_, _) {})
    ..listen(freedomViewProvider, (_, _) {})
    ..listen(netWorthTotalsProvider, (_, _) {});
  await c.read(debtsProvider.future);
  await c.read(workspaceAccountsProvider.future);
  await c.read(goalsProvider.future);
  await c.read(netWorthEntriesProvider.future);
  await c.read(investmentsProvider.future);
  await c.read(workspaceSummaryProvider.future);
  await c.read(freedomPlanProvider.future);
  await c.read(freedomSpendProvider.future);
  await c.read(incomeStreamsProvider.future);
}

void main() {
  test('Home leaves out a loan that is left out of net worth', () async {
    final c = _container();
    await _settle(c);
    // Only the car loan: 3,00,000 left.
    expect(c.read(homeWealthProvider).liabilities, 300000);
  });

  test('Freedom counts your share, and only the counted loans', () async {
    final c = _container();
    await _settle(c);
    final view = c.read(freedomViewProvider);
    // Half the flat: 40,00,000.
    expect(view.assets.values.fold<double>(0, (a, b) => a + b), 4000000);
    // A quarter of the gold loan (50,000) and the car loan (3,00,000).
    expect(view.loans.home, 0);
    expect(view.loans.other, 350000);
  });

  test('Net worth itself agrees', () async {
    final c = _container();
    await _settle(c);
    final totals = c.read(netWorthTotalsProvider);
    expect(totals.assets, Money.parse('4000000'));
    expect(totals.liabilities, Money.parse('350000'));
    expect(c.read(netWorthLoansLeftOutProvider), 1);
  });
}
