import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/budget/application/budget_providers.dart';
import 'package:finroot_mobile/features/budget/data/category_buckets.dart';
import 'package:finroot_mobile/features/budget/data/subcategory_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/budget_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/subcategory_buckets.dart';
import 'package:finroot_mobile/features/budget/presentation/needs_wants_screen.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_categories.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_subcategories.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Buckets extends CategoryBuckets {
  @override
  Future<Map<String, String>> build() async => const {};

  @override
  Future<void> setBucket(String category, String bucket) async =>
      state = AsyncData(withCategoryBucket(state.value!, category, bucket));
}

class _SubBuckets extends SubcategoryBuckets {
  _SubBuckets(this.initial, {this.fail = false});
  final SubcategoryBucketMap initial;
  final bool fail;

  @override
  Future<SubcategoryBucketMap> build() async => initial;

  @override
  Future<void> setBucket(String category, String sub, String? bucket) async {
    if (fail) throw const ValidationFailure('Connect to the internet.');
    state = AsyncData(
      withSubcategoryBucket(state.value!, subGroupFor(category), sub, bucket),
    );
  }
}

class _Custom extends CustomExpenseCategories {
  @override
  Future<List<String>> build() async => ['Pets'];
}

class _CustomSubs extends CustomSubcategories {
  @override
  Future<Map<String, List<String>>> build() async => {
    'Pets': ['Vet'],
  };
}

Future<void> _pump(
  WidgetTester tester, {
  SubcategoryBucketMap subs = const {},
  WorkspaceRole role = WorkspaceRole.owner,
  bool fail = false,
}) async {
  tester.view.physicalSize = const Size(800, 7000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentRoleProvider.overrideWithValue(role),
        budgetSpendRowsProvider.overrideWith((ref) async => const []),
        categoryBucketsProvider.overrideWith(_Buckets.new),
        subcategoryBucketsProvider.overrideWith(
          () => _SubBuckets(subs, fail: fail),
        ),
        customExpenseCategoriesProvider.overrideWith(_Custom.new),
        customSubcategoriesProvider.overrideWith(_CustomSubs.new),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const NeedsWantsScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _row(String category, [String? text]) {
  final row = find.byKey(Key('bucket-for-$category'));
  return text == null
      ? row
      : find.descendant(of: row, matching: find.text(text));
}

Future<void> _show(WidgetTester tester, String jar) async {
  await tester.ensureVisible(find.bySemanticsLabel(jar));
  await tester.tap(find.bySemanticsLabel(jar));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('each jar lists its categories, and the subcategories moved '
      'there', (tester) async {
    await _pump(
      tester,
      subs: const {
        'Food & Dining': {'Outside Food': 'Play'},
      },
    );
    expect(_row('Food & Dining', '6 of 7 subcategories'), findsOneWidget);
    expect(_row('Pets', 'Its 1 subcategory too'), findsOneWidget);
    expect(_row('Shopping'), findsNothing);

    await _show(tester, 'Wants (Play)');
    expect(_row('Food & Dining', 'Outside Food'), findsOneWidget);
    expect(_row('Food & Dining', 'Only 1 of 7 subcategories'), findsOneWidget);
    expect(_row('Shopping', 'All 7 subcategories'), findsOneWidget);

    await _show(tester, 'Agri');
    expect(find.text('Nothing counts in Agri yet.'), findsOneWidget);
  });

  testWidgets('adding one subcategory takes it out of the other jar', (
    tester,
  ) async {
    await _pump(tester);
    await _show(tester, 'Wants (Play)');
    await tester.tap(find.text('Add to Wants (Play)'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('add-to-bucket-search')),
      'outside',
    );
    await tester.pumpAndSettle();
    expect(find.text('All of Food & Dining'), findsNothing);
    expect(
      find.textContaining('Usually here', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('add-sub-Outside Food')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('add-sub-Outside Food')), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_row('Food & Dining', 'Outside Food'), findsOneWidget);
    expect(_row('Food & Dining', 'Only 1 of 7 subcategories'), findsOneWidget);
    await _show(tester, 'Needs');
    expect(_row('Food & Dining', '6 of 7 subcategories'), findsOneWidget);
  });

  testWidgets('a whole category can be added, its moved subcategories stay', (
    tester,
  ) async {
    await _pump(
      tester,
      subs: const {
        'Shopping & Personal': {'Gadgets': 'Agri'},
      },
    );
    await tester.tap(find.text('Add to Needs'));
    await tester.pumpAndSettle();
    expect(find.text('All of Entertainment'), findsOneWidget);
    await tester.tap(find.text('Rest of Shopping'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_row('Shopping', '6 of 7 subcategories'), findsOneWidget);
  });

  testWidgets('a subcategory can follow its category again', (tester) async {
    await _pump(
      tester,
      subs: const {
        'Food & Dining': {'Outside Food': 'Play'},
      },
    );
    await tester.tap(_row('Food & Dining'));
    await tester.pumpAndSettle();
    final sub = find.byKey(const Key('sub-bucket-Outside Food'));
    expect(
      find.descendant(of: sub, matching: find.text('Counts in Wants (Play)')),
      findsOneWidget,
    );
    await tester.tap(sub);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Same as Food & Dining (Needs)'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: sub, matching: find.text('Same as Food & Dining')),
      findsOneWidget,
    );
  });

  testWidgets('a failed save says why', (tester) async {
    await _pump(tester, fail: true);
    await tester.tap(find.text('Add to Needs'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-sub-Gadgets')));
    await tester.pumpAndSettle();
    expect(find.text('Connect to the internet.'), findsOneWidget);
    expect(find.byKey(const Key('add-sub-Gadgets')), findsOneWidget);
  });

  testWidgets('a viewer can read every jar and the guide, not change them', (
    tester,
  ) async {
    await _pump(tester, role: WorkspaceRole.viewer);
    expect(find.text('Add to Needs'), findsNothing);
    await tester.tap(_row('Food & Dining'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sub-bucket-Outside Food')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pick-bucket-Play')), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('needs-wants-guide')));
    await tester.pumpAndSettle();
    expect(find.text('Need or want?'), findsOneWidget);
    expect(
      find.text('Room Cooking / Groceries, Nuts & Dry Fruits'),
      findsOneWidget,
    );
  });

  testWidgets('the pages meet the accessibility guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    Future<void> check() async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    }

    await _pump(
      tester,
      subs: const {
        'Food & Dining': {'Outside Food': 'Play'},
      },
    );
    await check();
    await tester.tap(_row('Food & Dining'));
    await tester.pumpAndSettle();
    await check();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to Needs'));
    await tester.pumpAndSettle();
    await check();
    handle.dispose();
  });
}
