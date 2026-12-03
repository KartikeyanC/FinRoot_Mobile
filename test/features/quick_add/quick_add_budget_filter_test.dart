import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/budget/data/category_buckets.dart';
import 'package:finroot_mobile/features/budget/data/subcategory_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/subcategory_buckets.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_categories.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_subcategories.dart';
import 'package:finroot_mobile/features/quick_add/domain/quick_add_draft.dart';
import 'package:finroot_mobile/features/quick_add/presentation/quick_add_sheet.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Buckets extends CategoryBuckets {
  @override
  Future<Map<String, String>> build() async => const {};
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
  @override
  Future<Map<String, List<String>>> build() async => const {};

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
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentRoleProvider.overrideWithValue(WorkspaceRole.owner),
        currentTenantIdProvider.overrideWithValue('t1'),
        workspaceAccountsProvider.overrideWith((ref) => Stream.value([])),
        categoryBucketsProvider.overrideWith(_Buckets.new),
        subcategoryBucketsProvider.overrideWith(_SubBuckets.new),
        customExpenseCategoriesProvider.overrideWith(_Custom.new),
        customSubcategoriesProvider.overrideWith(_CustomSubs.new),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: QuickAddSheet(initialKind: kind)),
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

  testWidgets('income has no budget filter', (tester) async {
    await _pump(tester, kind: QuickAddKind.income);
    expect(find.byKey(const Key('entry-budget-filter')), findsNothing);
  });
}
