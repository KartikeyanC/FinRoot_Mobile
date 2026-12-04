import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/budget/data/category_buckets.dart';
import 'package:finroot_mobile/features/budget/data/custom_budgets.dart';
import 'package:finroot_mobile/features/budget/data/subcategory_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/subcategory_buckets.dart';
import 'package:finroot_mobile/features/merchants/application/merchant_providers.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_categories.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_subcategories.dart';
import 'package:finroot_mobile/features/quick_add/domain/quick_add_draft.dart';
import 'package:finroot_mobile/features/quick_add/presentation/quick_add_sheet.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Buckets extends CategoryBuckets {
  _Buckets([this.initial = const {}]);
  final Map<String, String> initial;

  @override
  Future<Map<String, String>> build() async => initial;

  @override
  Future<void> setBucket(String category, String bucket) async =>
      state = AsyncData({...state.value!, category: bucket});
}

class _SubBuckets extends SubcategoryBuckets {
  @override
  Future<SubcategoryBucketMap> build() async => const {
    'Food & Dining': {'Outside Food': 'Play'},
  };

  @override
  Future<void> setBucket(String category, String sub, String? bucket) async =>
      state = AsyncData(
        withSubcategoryBucket(state.value!, subGroupFor(category), sub, bucket),
      );
}

class _Custom extends CustomExpenseCategories {
  @override
  Future<List<String>> build() async => const [];
}

class _CustomSubs extends CustomSubcategories {
  _CustomSubs([this.initial = const {}]);
  final Map<String, List<String>> initial;

  @override
  Future<Map<String, List<String>>> build() async => initial;

  @override
  Future<String> add(String group, String name) async {
    state = AsyncData({
      ...state.value!,
      group: [...?state.value![group], name],
    });
    return name;
  }
}

Future<void> _pump(
  WidgetTester tester, {
  QuickAddKind kind = QuickAddKind.expense,
  List<String> budgets = const [],
  Map<String, String> choices = const {},
  Map<String, List<String>> customSubs = const {},
  TransactionEntity? editing,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        merchantHistoryRowsProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
        currentRoleProvider.overrideWithValue(WorkspaceRole.owner),
        currentTenantIdProvider.overrideWithValue('t1'),
        workspaceAccountsProvider.overrideWith((ref) => Stream.value([])),
        customBudgetsProvider.overrideWithValue(budgets),
        categoryBucketsProvider.overrideWith(() => _Buckets(choices)),
        subcategoryBucketsProvider.overrideWith(_SubBuckets.new),
        customExpenseCategoriesProvider.overrideWith(_Custom.new),
        customSubcategoriesProvider.overrideWith(
          () => _CustomSubs(customSubs),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          // Already loaded when the sheet opens, as after the first time.
          body: Consumer(
            builder: (_, ref, _) =>
                ref.watch(customSubcategoriesProvider).hasValue
                ? QuickAddSheet(initialKind: kind, editing: editing)
                : const SizedBox(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.bySemanticsLabel(label).first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Needs shows only what counts in Needs', (tester) async {
    await _pump(tester);
    expect(find.text('Shopping'), findsOneWidget);
    // Nothing is in Agri, so it is not offered.
    expect(find.text('Agri'), findsNothing);

    await _tap(tester, 'Needs');
    expect(find.text('Shopping'), findsNothing);
    await _tap(tester, 'Food & Dining');
    expect(find.text('Snacks'), findsOneWidget);
    expect(find.text('Outside Food'), findsNothing);
    expect(find.text('Counts in Needs'), findsOneWidget);
  });

  testWidgets(
    'Wants offers a subcategory moved there, and says how it counts',
    (tester) async {
      await _pump(tester);
      await _tap(tester, 'Wants (Play)');
      expect(find.text('Rent'), findsNothing);
      await _tap(tester, 'Food & Dining');
      expect(find.text('Snacks'), findsNothing);
      expect(
        find.text(
          'Counts in Needs. Pick a subcategory to count it in Wants (Play).',
        ),
        findsOneWidget,
      );
      await _tap(tester, 'Outside Food');
      expect(find.text('Counts in Wants (Play)'), findsOneWidget);
    },
  );

  testWidgets('a subcategory added under Wants counts in Wants', (
    tester,
  ) async {
    await _pump(tester);
    await _tap(tester, 'Wants (Play)');
    await _tap(tester, 'Food & Dining');
    await _tap(tester, 'Add subcategory');
    await tester.enterText(find.byType(TextField).last, 'Bakery');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bakery'), findsOneWidget);
    expect(find.text('Counts in Wants (Play)'), findsOneWidget);
  });

  final snacks = TransactionEntity(
    id: 'e1',
    type: TxnType.expense,
    amount: Money.parse('250'),
    category: 'Food & Dining',
    description: 'Snacks · tea',
    occurredAt: DateTime(2026, 12, 2),
  );

  testWidgets('a new, empty budget is offered when editing an expense', (
    tester,
  ) async {
    await _pump(tester, budgets: ['Responsibility'], editing: snacks);
    await _tap(tester, 'Responsibility');
    expect(find.textContaining('Nothing counts in Responsibility yet'),
        findsOneWidget);
    // Nothing to narrow to, so every category can still be picked.
    expect(find.text('Shopping'), findsOneWidget);
    expect(find.text('Rent'), findsOneWidget);
  });

  testWidgets('what an edited expense counts in can be changed there', (
    tester,
  ) async {
    await _pump(tester, budgets: ['Responsibility'], editing: snacks);
    expect(find.text('Counts in Needs'), findsOneWidget);
    await tester.tap(find.byKey(const Key('entry-change-budget')));
    await tester.pumpAndSettle();
    expect(find.text('Snacks counts in'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pick-bucket-Responsibility')));
    await tester.pumpAndSettle();
    expect(find.text('Counts in Responsibility'), findsOneWidget);
  });

  testWidgets('without a subcategory, the whole category is changed', (
    tester,
  ) async {
    await _pump(tester, budgets: ['Responsibility']);
    await _tap(tester, 'Rent');
    await tester.tap(find.byKey(const Key('entry-change-budget')));
    await tester.pumpAndSettle();
    expect(find.text('Rent counts in'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pick-bucket-Responsibility')));
    await tester.pumpAndSettle();
    expect(find.text('Counts in Responsibility'), findsOneWidget);
  });

  testWidgets('a main category of the web moved to a budget is offered there', (
    tester,
  ) async {
    await _pump(
      tester,
      budgets: ['Responsibility'],
      choices: {'Debt & Shared Tabs': 'Responsibility'},
    );
    expect(find.text('Debt & Shared Tabs'), findsNothing);
    await _tap(tester, 'Responsibility');
    expect(find.text('Rent'), findsNothing);
    // By text: an only pill shares its semantics with the field around it.
    await tester.tap(find.text('Debt & Shared Tabs'));
    await tester.pumpAndSettle();
    expect(find.text('Family Support'), findsOneWidget);
    expect(find.text('Counts in Responsibility'), findsOneWidget);
  });

  testWidgets('editing knows your own subcategory when it was loaded before', (
    tester,
  ) async {
    await _pump(
      tester,
      customSubs: {
        'Food & Dining': ['Bakery'],
      },
      editing: TransactionEntity(
        id: 'e2',
        type: TxnType.expense,
        amount: Money.parse('60'),
        category: 'Food & Dining',
        description: 'Bakery · bread',
        occurredAt: DateTime(2026, 12, 2),
      ),
    );
    expect(find.text('Bakery · bread'), findsNothing);
    expect(find.widgetWithText(TextFormField, 'bread'), findsOneWidget);
  });

  testWidgets('income has no budget filter', (tester) async {
    await _pump(tester, kind: QuickAddKind.income);
    expect(find.byKey(const Key('entry-budget-filter')), findsNothing);
  });
}
