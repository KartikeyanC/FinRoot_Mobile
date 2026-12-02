import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/accounts/domain/account.dart';
import 'package:finroot_mobile/features/debts/debts.dart';
import 'package:finroot_mobile/features/freedom/data/freedom_plan_gateway.dart';
import 'package:finroot_mobile/features/freedom/domain/freedom.dart';
import 'package:finroot_mobile/features/freedom/presentation/freedom_screen.dart';
import 'package:finroot_mobile/features/income/domain/income_stream.dart';
import 'package:finroot_mobile/features/income/income_data.dart';
import 'package:finroot_mobile/features/investments/application/investments_providers.dart';
import 'package:finroot_mobile/features/investments/domain/investment.dart';
import 'package:finroot_mobile/features/menus/application/menu_providers.dart';
import 'package:finroot_mobile/features/net_worth/application/net_worth_providers.dart';
import 'package:finroot_mobile/features/privacy/income_privacy.dart';
import 'package:finroot_mobile/features/privacy/investment_privacy.dart';
import 'package:finroot_mobile/features/summary/application/summary_providers.dart';
import 'package:finroot_mobile/features/summary/data/summary_gateway.dart';
import 'package:finroot_mobile/features/summary/domain/workspace_summary.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// `YYYY-MM`, [back] months before this one.
String _month(int back) {
  final now = DateTime.now();
  final d = DateTime(now.year, now.month - back);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

WorkspaceSummary _summary(List<(int, int)> spend) => WorkspaceSummary(
  accountDeltas: const [],
  monthIncome: Money.zero(),
  monthExpense: Money.zero(),
  transactionCount: 1,
  fetchedAt: DateTime.now(),
  monthlySeries: [
    for (final (back, amount) in spend)
      MonthPoint(
        month: _month(back),
        income: Money.zero(),
        expense: Money(Decimal.fromInt(amount)),
      ),
  ],
);

class _Summaries implements SummaryGateway {
  _Summaries(this.year);
  final WorkspaceSummary? year;
  int? asked;

  @override
  Future<WorkspaceSummary> fetch(String tenantId, {int months = 6}) async {
    asked = months;
    final y = year;
    if (y == null) throw const NetworkFailure();
    return y;
  }
}

class _Plans implements FreedomPlanGateway {
  _Plans(this.stored);
  FreedomPlan stored;
  final saves = <FreedomPlan>[];

  @override
  Future<FreedomPlan> load(String tenantId) async => stored;

  @override
  Future<void> save(String tenantId, String? userId, FreedomPlan value) async {
    saves.add(value);
    stored = value;
  }
}

const _full = [(3, 40000), (2, 50000), (1, 60000), (0, 5000)];

Widget _host({
  _Plans? plans,
  _Summaries? summaries,
  List<(int, int)> shared = const [(1, 60000)],
  WorkspaceRole role = WorkspaceRole.owner,
  MenuStatus menu = MenuStatus.available,
  List<Debt> debts = const [],
  bool investmentsFail = false,
}) => ProviderScope(
  retry: (_, _) => null,
  overrides: [
    currentTenantIdProvider.overrideWithValue('t1'),
    currentUserProvider.overrideWithValue(null),
    currentRoleProvider.overrideWithValue(role),
    isOnlineProvider.overrideWithValue(true),
    menuStatusProvider(FeatureMenu.netWorth).overrideWithValue(menu),
    freedomPlanGatewayProvider.overrideWithValue(
      plans ?? _Plans(FreedomPlan.defaults),
    ),
    summaryGatewayProvider.overrideWithValue(
      summaries ?? _Summaries(_summary(_full)),
    ),
    workspaceSummaryProvider.overrideWith((ref) async => _summary(shared)),
    workspaceAccountsProvider.overrideWith(
      (ref) => Stream.value([
        AccountEntity(
          id: 'a1',
          name: 'HDFC',
          type: 'bank',
          openingBalance: Money.parse('250000'),
        ),
      ]),
    ),
    investmentsProvider.overrideWith(
      (ref) async => investmentsFail
          ? throw const NetworkFailure()
          : const [
              InvestmentRecord(
                id: 'mf',
                asset: 'mutual_funds',
                currency: 'INR',
                fields: {
                  '_mobile': '1',
                  'invested': '700000',
                  'current': '750000',
                },
                derived: {},
              ),
            ],
    ),
    debtsProvider.overrideWith((ref) async => debts),
    netWorthEntriesProvider.overrideWith((ref) async => const []),
    incomeStreamsProvider.overrideWith(
      (ref) async => [
        IncomeStream.fromRow(const {
          'id': 'rent',
          'name': 'Rent',
          'type': 'passive',
          'amount': 19000,
          'currency': 'INR',
          'exchange_rate_to_inr': 1,
          'frequency': 'monthly',
          'is_visible': true,
          'display_order': 1,
        }),
      ],
    ),
  ],
  child: MaterialApp(theme: AppTheme.light, home: const FreedomScreen()),
);

Finder _in(String key, String text) => find.descendant(
  of: find.byKey(Key(key)),
  matching: find.textContaining(text),
);

Future<void> _open(WidgetTester tester, Widget host) async {
  tester.view.physicalSize = const Size(400, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(host);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('locked with the Net Worth menu', (tester) async {
    await _open(tester, _host(menu: MenuStatus.locked));
    expect(find.textContaining("isn't available"), findsOneWidget);
  });

  testWidgets('answers the four questions from a year of records', (
    tester,
  ) async {
    final summaries = _Summaries(_summary(_full));
    await _open(tester, _host(summaries: summaries));
    expect(summaries.asked, 13);
    expect(_in('freedom-number', '₹1,80,00,000'), findsOneWidget);
    expect(_in('freedom-number', '5% there, with ₹10,00,000'), findsOneWidget);
    expect(_in('freedom-number', 'last 3 full months'), findsOneWidget);
    expect(_in('freedom-passive', '38%'), findsOneWidget);
    expect(_in('freedom-emergency-card', '5 months'), findsOneWidget);
    expect(_in('freedom-emergency-card', '₹50,000 short'), findsOneWidget);
    expect(_in('freedom-runway', '20 months'), findsOneWidget);
    expect(find.textContaining('not financial advice'), findsOneWidget);
  });

  testWidgets('falls back to the shared months when the year is unreadable', (
    tester,
  ) async {
    await _open(tester, _host(summaries: _Summaries(null)));
    expect(_in('freedom-number', 'last 1 full month with'), findsOneWidget);
    expect(_in('freedom-number', 'short history'), findsOneWidget);
  });

  testWidgets('Hide income hides the passive share too', (tester) async {
    await _open(tester, _host());
    await tester.tap(find.byKey(const ValueKey('income-privacy')));
    await tester.pumpAndSettle();
    expect(_in('freedom-passive', kIncomeMask), findsOneWidget);
    expect(_in('freedom-passive', '38%'), findsNothing);
    expect(_in('freedom-passive', '19,000'), findsNothing);
  });

  testWidgets('asks for spending instead of ₹0, and saves what is typed', (
    tester,
  ) async {
    final plans = _Plans(FreedomPlan.defaults);
    await _open(
      tester,
      _host(
        plans: plans,
        summaries: _Summaries(_summary(const [(0, 3000)])),
      ),
    );
    expect(_in('freedom-emergency-card', '—'), findsOneWidget);
    await tester.tap(find.byKey(const Key('freedom-type-spend')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('freedom-spend')), 'abc');
    await tester.tap(find.text('Save plan'));
    await tester.pumpAndSettle();
    expect(find.text('Enter an amount in rupees'), findsOneWidget);
    expect(plans.saves, isEmpty);

    await tester.enterText(find.byKey(const Key('freedom-spend')), '50,000');
    await tester.tap(find.text('Save plan'));
    await tester.pumpAndSettle();
    expect(plans.saves, [const FreedomPlan(monthlySpend: 50000)]);
    // The screen re-reads the workspace setting.
    expect(_in('freedom-number', '₹1,80,00,000'), findsOneWidget);
  });

  testWidgets('warns that EMIs may be missing, and takes the loan off', (
    tester,
  ) async {
    await _open(
      tester,
      _host(
        debts: const [
          Debt(
            id: 'd1',
            lender: 'Bank',
            category: 'Car',
            currency: 'INR',
            total: 100000,
            monthly: 12000,
            duration: 9,
            installments: [],
          ),
        ],
      ),
    );
    expect(_in('freedom-number', 'EMIs of ₹12,000 a month'), findsOneWidget);
    expect(find.text('-₹1,00,000'), findsOneWidget);
  });

  testWidgets('says what it could not read', (tester) async {
    await _open(tester, _host(investmentsFail: true));
    expect(
      find.textContaining('Couldn’t read your investments'),
      findsOneWidget,
    );
  });

  testWidgets('a viewer reads the plan but cannot open it', (tester) async {
    await _open(tester, _host(role: WorkspaceRole.viewer));
    expect(find.textContaining('Only the workspace owner or an admin'), findsOneWidget);
    await tester.tap(find.byKey(const Key('freedom-plan-row')));
    await tester.pumpAndSettle();
    expect(find.text('Save plan'), findsNothing);
  });

  testWidgets('a viewer with no spending is not told to type it', (
    tester,
  ) async {
    await _open(
      tester,
      _host(
        role: WorkspaceRole.viewer,
        summaries: _Summaries(_summary(const [(0, 3000)])),
      ),
    );
    expect(find.byKey(const Key('freedom-type-spend')), findsNothing);
    expect(
      _in('freedom-number', 'ask the workspace owner or an admin'),
      findsOneWidget,
    );
  });

  testWidgets('the eye on Investments hides every amount here', (
    tester,
  ) async {
    await _open(tester, _host());
    expect(find.textContaining(RegExp(r'₹\d'), findRichText: true), findsWidgets);
    await ProviderScope.containerOf(tester.element(find.byType(FreedomScreen)))
        .read(investmentPrivacyProvider.notifier)
        .setAmountsHidden(true);
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'₹\s?-?\d'), findRichText: true), findsNothing);
    expect(find.textContaining('₹ ••••', findRichText: true), findsWidgets);
  });
}
