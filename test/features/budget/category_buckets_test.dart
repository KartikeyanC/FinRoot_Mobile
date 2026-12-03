import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/budget/application/budget_providers.dart';
import 'package:finroot_mobile/features/budget/data/category_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/budget_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/budget_spend.dart';
import 'package:finroot_mobile/features/budget/presentation/budget_screen.dart';
import 'package:finroot_mobile/features/menus/application/menu_providers.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_categories.dart';
import 'package:finroot_mobile/features/quick_add/domain/expense_subcategories.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

BudgetEntity _budget(String bucket, String allocated) => BudgetEntity(
  id: bucket,
  bucket: bucket,
  allocated: Money.parse(allocated),
  period: 'monthly',
  periodStart: DateTime.utc(2026, 12),
);

BudgetSpendRow _row(String budgetId, String category, String total) =>
    BudgetSpendRow(
      budgetId: budgetId,
      category: category,
      total: Decimal.parse(total),
      count: 1,
    );

class _FakeBuckets extends CategoryBuckets {
  _FakeBuckets(this.initial, {this.fail = false});
  final Map<String, String> initial;
  final bool fail;

  @override
  Future<Map<String, String>> build() async => initial;

  @override
  Future<void> setBucket(String category, String bucket) async {
    if (fail) throw const ValidationFailure('Connect to the internet.');
    state = AsyncData(withCategoryBucket(state.value!, category, bucket));
  }
}

class _FakeCustom extends CustomExpenseCategories {
  @override
  Future<List<String>> build() async => ['Home people'];
}

final _rows = [
  for (final id in ['Needs', 'Giving']) ...[
    _row(id, 'Home people', '5000'),
    _row(id, 'Rent', '9000'),
  ],
];

Future<void> _pumpBudget(
  WidgetTester tester, {
  WorkspaceRole role = WorkspaceRole.owner,
  bool fail = false,
}) async {
  tester.view.physicalSize = const Size(800, 4200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentRoleProvider.overrideWithValue(role),
        menuStatusProvider(
          FeatureMenu.budget,
        ).overrideWithValue(MenuStatus.available),
        budgetsForPeriodProvider.overrideWith(
          (ref) => Stream.value([
            _budget('Needs', '20000'),
            _budget('Giving', '6000'),
          ]),
        ),
        budgetSpendRowsProvider.overrideWith((ref) async => _rows),
        categoryBucketsProvider.overrideWith(
          () => _FakeBuckets(const {}, fail: fail),
        ),
        customExpenseCategoriesProvider.overrideWith(_FakeCustom.new),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const BudgetScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // The same cases as the web's src/lib/categoryBuckets.test.ts.
  group("the web form's main categories", () {
    test('every one has a default jar, not the Needs fallback', () {
      expect([
        for (final g in kExpenseGroups)
          if (!kCategoryToBucket.containsKey(g.name)) g.name,
      ], isEmpty);
    });

    test('only the essentials count as Needs', () {
      expect(bucketForCategory('Housing & Utilities'), 'Needs');
      expect(bucketForCategory('Debt & Shared Tabs'), 'Needs');
      expect(bucketForCategory('Entertainment & Leisure'), 'Play');
      expect(bucketForCategory('Shopping & Personal'), 'Play');
      expect(bucketForCategory('Social & Celebrations'), 'Play');
      expect(bucketForCategory('Subscriptions & Memberships'), 'Play');
      expect(bucketForCategory('Education & Development'), 'Education');
    });
  });

  group("the workspace's own choices", () {
    test('win over the default and the fallback', () {
      const choices = {'Other': 'Play', 'Home people': 'Giving', 'Rent': 'Agri'};
      expect(bucketForCategory('Other', choices), 'Play');
      expect(bucketForCategory('Home people', choices), 'Giving');
      expect(bucketForCategory('Rent', choices), 'Agri');
      expect(bucketForCategory('Utilities', choices), 'Needs');
      expect(bucketForCategory('Unknown', choices), 'Needs');
    });

    test('drop anything that is not a real jar', () {
      expect(
        parseCategoryBuckets({'Other': 'Play', 'Pets': 'Wants', 'X': 3, ' ': 'Play'}),
        {'Other': 'Play'},
      );
      for (final bad in [null, 'x', 4, ['Play']]) {
        expect(parseCategoryBuckets(bad), isEmpty);
      }
    });

    test('keep only what differs from the default', () {
      final one = withCategoryBucket(const {}, 'Other', 'Play');
      expect(one, {'Other': 'Play'});
      expect(withCategoryBucket(one, 'Other', 'Needs'), isEmpty);
      expect(withCategoryBucket(one, 'Rent', 'Needs'), {'Other': 'Play'});
    });

    test('turn a set-aside jar into one that is spent from', () {
      const choices = {'Home people': 'Giving'};
      expect(isNonExpenseBucket('Giving'), isTrue);
      expect(isNonExpenseBucket('Giving', choices), isFalse);
      expect(isNonExpenseBucket('Agri', choices), isTrue);
      expect(categoriesForBucket('Giving', choices), ['Home people']);
      expect(kBudgetBuckets, contains(choices.values.single));
    });

    test('each rupee is counted in one jar only', () {
      final budgets = [_budget('Needs', '20000'), _budget('Giving', '6000')];
      final before = foldBudgetSpend(budgets, _rows);
      expect([for (final b in before) b.spent.amount.toDouble()], [14000, 0]);
      expect([for (final b in before) b.isNonExpense], [false, true]);

      final after = foldBudgetSpend(budgets, _rows, {'Home people': 'Giving'});
      expect([for (final b in after) b.spent.amount.toDouble()], [9000, 5000]);
      expect([for (final b in after) b.isNonExpense], [false, false]);
    });
  });

  testWidgets('moving a category on the Budget screen moves its spending', (
    tester,
  ) async {
    await _pumpBudget(tester);
    expect(find.text('Home people'), findsOneWidget); // listed under Needs
    expect(find.text('Money set aside — no tracked spend'), findsOneWidget);

    await tester.tap(find.byKey(const Key('category-buckets-row')));
    await tester.pumpAndSettle();
    final row = find.byKey(const Key('bucket-for-Home people'));
    await tester.tap(row); // listed under Needs, the jar the page opens on
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-bucket-Giving')));
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    await tester.ensureVisible(find.bySemanticsLabel('Giving'));
    await tester.tap(find.bySemanticsLabel('Giving'));
    await tester.pumpAndSettle();
    expect(row, findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Money set aside — no tracked spend'), findsNothing);
    expect(find.text('Home people'), findsOneWidget); // now under Giving
  });

  testWidgets('a jar says what it counts and links to the choices', (
    tester,
  ) async {
    await _pumpBudget(tester);
    await tester.tap(find.text('Needs'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Counts Rent, Utilities'), findsOneWidget);
    expect(
      find.textContaining('Other and your own categories count here too'),
      findsOneWidget,
    );
    await tester.tap(find.text('Choose what counts here'));
    await tester.pumpAndSettle();
    expect(find.text('What counts where'), findsOneWidget);
    expect(find.byKey(const Key('bucket-for-Other')), findsOneWidget);
  });

  testWidgets('a failed save says why and changes nothing', (tester) async {
    await _pumpBudget(tester, fail: true);
    await tester.tap(find.byKey(const Key('category-buckets-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bucket-for-Other')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-bucket-Play')));
    await tester.pumpAndSettle();
    expect(find.text('Connect to the internet.'), findsOneWidget);
  });

  testWidgets('a viewer sees the choices but cannot change them', (
    tester,
  ) async {
    await _pumpBudget(tester, role: WorkspaceRole.viewer);
    await tester.tap(find.byKey(const Key('category-buckets-row')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Only the owner or an admin'), findsOneWidget);
    await tester.tap(find.byKey(const Key('bucket-for-Other')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pick-bucket-Play')), findsNothing);
  });
}
