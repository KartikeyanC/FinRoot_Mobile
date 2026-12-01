import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/data/local/sync_enums.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/debts/debts.dart';
import 'package:finroot_mobile/features/goals/application/goals_providers.dart';
import 'package:finroot_mobile/features/home/application/home_providers.dart';
import 'package:finroot_mobile/features/home/presentation/home_screen.dart';
import 'package:finroot_mobile/features/home/presentation/widgets/wealth_charts.dart';
import 'package:finroot_mobile/features/investments/application/investments_providers.dart';
import 'package:finroot_mobile/features/menus/application/menu_providers.dart';
import 'package:finroot_mobile/features/profile/profile_providers.dart';
import 'package:finroot_mobile/features/recurring/application/recurring_providers.dart';
import 'package:finroot_mobile/features/recurring/domain/recurring_item.dart';
import 'package:finroot_mobile/features/summary/application/summary_providers.dart';
import 'package:finroot_mobile/features/summary/domain/workspace_summary.dart';
import 'package:finroot_mobile/features/sync/application/sync_status.dart';
import 'package:finroot_mobile/features/trackers/application/trackers_providers.dart';
import 'package:finroot_mobile/features/trackers/domain/tracker.dart';
import 'package:finroot_mobile/features/trackers/domain/tracker_spend.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

TransactionEntity _txn({
  required String id,
  TxnType type = TxnType.expense,
  String amount = '250.00',
  String category = 'Food & Dining',
  String? description,
  LocalSyncStatus sync = LocalSyncStatus.synced,
}) {
  return TransactionEntity(
    id: id,
    type: type,
    amount: Money(Decimal.parse(amount)),
    category: category,
    occurredAt: DateTime.now().subtract(const Duration(hours: 3)),
    description: description,
    syncState: sync,
  );
}

Widget _host({
  List<TransactionEntity> recent = const [],
  int count = 0,
  List<TrackerEntity> trackers = const [],
  MenuStatus trackerMenu = MenuStatus.available,
  WorkspaceSummary? summary,
}) {
  return ProviderScope(
    overrides: [
      workspaceSummaryProvider.overrideWithValue(
        AsyncValue.data(summary ?? WorkspaceSummary.empty()),
      ),
      debtsProvider.overrideWith((ref) async => const <Debt>[]),
      investmentsProvider.overrideWith((ref) async => const []),
      homeBudgetsProvider.overrideWithValue(const []),
      goalsProvider.overrideWith((ref) => Stream.value(const [])),
      recurringItemsProvider.overrideWith(
        (ref) async => const <RecurringItem>[],
      ),
      currentUserProvider.overrideWithValue(null),
      profileProvider.overrideWith(
        (ref) async => const Profile(id: 'u1', displayName: 'Priya Kumar'),
      ),
      currentMembershipProvider.overrideWithValue(
        const Membership(
          tenantId: 't1',
          name: 'Kumar Household',
          tenantStatus: 'active',
          role: WorkspaceRole.owner,
        ),
      ),
      syncStatusProvider.overrideWithValue(SyncStatusView.empty),
      recentTransactionsProvider.overrideWith((ref) => Stream.value(recent)),
      recentActivityCountProvider.overrideWith((ref) => Stream.value(count)),
      trackersWithSpendProvider.overrideWithValue(
        AsyncValue.data(foldTrackerSpend(trackers, null)),
      ),
      menuStatusProvider(FeatureMenu.trackers).overrideWithValue(trackerMenu),
    ],
    child: MaterialApp(theme: AppTheme.light, home: const HomeScreen()),
  );
}

void main() {
  // The web-style dashboard is tall; give the test a long phone so the
  // sections below it are built too.
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(1080, 12000);
    view.devicePixelRatio = 2.625;
  });
  tearDown(
    () => TestWidgetsFlutterBinding.instance.platformDispatcher.views.first
        .reset(),
  );

  testWidgets('greets by first name, like the web dashboard', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pump();

    // Redesign: the name is the heading; the greeting and date sit above it,
    // and the workspace is the avatar (its name in the label and tooltip).
    expect(find.text('Priya'), findsOneWidget);
    expect(find.textContaining('Good '), findsOneWidget);
    expect(find.byTooltip('Kumar Household'), findsOneWidget);
    // The shell's + owns adding; Home has no floating Add of its own.
    expect(find.text('Add'), findsNothing);
  });

  testWidgets('the web dashboard cards are all there, in order', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        summary: WorkspaceSummary(
          accountDeltas: const [],
          monthIncome: Money.parse('100000'),
          monthExpense: Money.parse('60000'),
          transactionCount: 9,
          fetchedAt: DateTime(2026, 10, 29),
          monthlySeries: [
            MonthPoint(
              month: '2026-09',
              income: Money.parse('80000'),
              expense: Money.parse('50000'),
            ),
            MonthPoint(
              month: '2026-10',
              income: Money.parse('100000'),
              expense: Money.parse('60000'),
            ),
          ],
          categorySpend: [
            CategorySpendPoint(
              category: 'Rent',
              amount: Money.parse('40000'),
              count: 1,
            ),
            CategorySpendPoint(
              category: 'Food & Dining',
              amount: Money.parse('20000'),
              count: 6,
            ),
          ],
          categoryIncome: [
            CategorySpendPoint(
              category: 'Salary',
              amount: Money.parse('100000'),
              count: 1,
            ),
          ],
        ),
      ),
    );
    await tester.pump();

    for (final t in [
      'NET WORTH',
      'Financial health',
      'Cash flow · 6 months',
      'Net spending',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(
      tester.getTopLeft(find.text('NET WORTH')).dy,
      lessThan(tester.getTopLeft(find.text('Cash flow · 6 months')).dy),
    );
    // Cash flow by month: 180k in, 110k out over the six months is 39% saved.
    expect(find.text('39% saved'), findsOneWidget);
    expect(find.byKey(const Key('home-flow-chart')), findsOneWidget);
    // Salary is income: it is not in the spending donut.
    expect(find.text('Salary'), findsNothing);
    expect(
      find.text('67%'),
      findsOneWidget,
      reason: 'Rent is 40k of 60k spent',
    );
    // The balance hero leads: 100k in, 60k out is 40k saved this month.
    final hero = find.byKey(const Key('home-balance-hero'));
    expect(hero, findsOneWidget);
    expect(
      find.descendant(of: hero, matching: find.textContaining('Saved in')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: hero, matching: find.textContaining('40,000')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(hero).dy,
      lessThan(tester.getTopLeft(find.text('NET WORTH')).dy),
    );
  });

  testWidgets('empty recent activity shows a useful prompt, no "See all"', (
    tester,
  ) async {
    await tester.pumpWidget(_host());
    await tester.pump();

    expect(find.text('Nothing recorded yet'), findsOneWidget);
    expect(find.text('See all'), findsNothing);
  });

  testWidgets('recent transactions render with a See all link', (tester) async {
    await tester.pumpWidget(
      _host(
        recent: [
          _txn(id: 'a', description: 'Groceries'),
          _txn(id: 'b', type: TxnType.income, category: 'Salary'),
        ],
        count: 2,
      ),
    );
    await tester.pump();

    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Salary'), findsOneWidget);
    expect(find.text('See all'), findsOneWidget);
  });

  testWidgets('a pending transaction is marked on its row', (tester) async {
    await tester.pumpWidget(
      _host(
        recent: [_txn(id: 'a', sync: LocalSyncStatus.pendingCreate)],
        count: 1,
      ),
    );
    await tester.pump();

    expect(find.text('Pending'), findsOneWidget);
  });

  testWidgets('trackers section is hidden when there are none', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.text('Trackers'), findsNothing);
  });

  testWidgets('trackers section shows active trackers', (tester) async {
    await tester.pumpWidget(
      _host(
        trackers: [
          TrackerEntity(
            id: 'trk',
            name: 'Home Build',
            type: 'Home Construction',
            startDate: DateTime.utc(2026, 3, 2),
            budget: Money(Decimal.parse('500000.00')),
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.text('Trackers'), findsOneWidget);
    expect(find.text('T-Home Build'), findsOneWidget);
  });

  testWidgets('trackers section stays hidden when the menu is locked', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        trackers: [
          TrackerEntity(
            id: 'trk',
            name: 'Home Build',
            type: 'Home Construction',
            startDate: DateTime.utc(2026, 3, 2),
          ),
        ],
        trackerMenu: MenuStatus.locked,
      ),
    );
    await tester.pump();

    expect(find.text('Trackers'), findsNothing);
  });
}
