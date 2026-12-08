import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/accounts/domain/account.dart';
import 'package:finroot_mobile/features/budget/data/category_buckets.dart';
import 'package:finroot_mobile/features/budget/data/subcategory_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/budget_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/subcategory_buckets.dart';
import 'package:finroot_mobile/features/categories/data/category_settings.dart';
import 'package:finroot_mobile/features/quick_add/application/quick_add_controller.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_categories.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_subcategories.dart';
import 'package:finroot_mobile/features/quick_add/domain/quick_add_draft.dart';
import 'package:finroot_mobile/features/quick_add/presentation/floating_quick_add_screen.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeQuickAdd extends QuickAddController {
  _FakeQuickAdd(super.ref, {this.fail});
  final Failure? fail;
  final calls = <({
    QuickAddKind kind,
    Money amount,
    String? category,
    String? note,
    String? paymentMode,
    String? accountId,
  })>[];

  @override
  Future<String> submit({
    required QuickAddKind kind,
    required Money amount,
    required DateTime occurredAt,
    String? category,
    String? note,
    String? paymentMode,
    String? accountId,
    String? fromAccountId,
    String? toAccountId,
    String? editingId,
  }) async {
    if (fail != null) throw fail!;
    calls.add((
      kind: kind,
      amount: amount,
      category: category,
      note: note,
      paymentMode: paymentMode,
      accountId: accountId,
    ));
    return 'txn-1';
  }
}

/// Custom categories without Supabase: [add] keeps them in memory.
class _FakeCustom extends CustomExpenseCategories {
  _FakeCustom(this.initial);
  final List<String> initial;

  @override
  Future<List<String>> build() async => initial;

  @override
  Future<String> add(String name) async {
    final problem = customCategoryProblem(name, state.value ?? const []);
    if (problem != null) throw ValidationFailure(problem);
    state = AsyncData([...?state.value, name.trim()]);
    return name.trim();
  }
}

/// Where categories count, without Supabase.
class _FakeBuckets extends CategoryBuckets {
  @override
  Future<Map<String, String>> build() async => const {};

  @override
  Future<void> setBucket(String category, String bucket) async {
    state = AsyncData(withCategoryBucket(state.value ?? const {}, category, bucket));
  }
}

/// Outside Food is moved to Wants; the rest of Food & Dining is in Needs.
class _FakeSubBuckets extends SubcategoryBuckets {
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

/// Custom subcategories without Supabase.
class _FakeSubs extends CustomSubcategories {
  @override
  Future<Map<String, List<String>>> build() async => const {};

  @override
  Future<String> add(String group, String name) async {
    final current = state.value ?? const <String, List<String>>{};
    state = AsyncData({
      ...current,
      group: [...?current[group], name.trim()],
    });
    return name.trim();
  }
}

const _banks = [
  AccountEntity(id: 'iob', name: 'IOB', type: 'bank'),
  AccountEntity(id: 'sbi', name: 'SBI', type: 'bank'),
];

Future<({_FakeQuickAdd quickAdd, List<int> closed, List<String> events})> _pump(
  WidgetTester tester, {
  Failure? fail,
  List<String> custom = const [],
  List<AccountEntity> accounts = _banks,
  WorkspaceRole role = WorkspaceRole.owner,
  Map<String, Object> settings = const {},
}) async {
  late _FakeQuickAdd fake;
  final closed = <int>[];
  final events = <String>[];
  // A typical phone (1080×2340), so the whole card is on screen.
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        quickAddControllerProvider.overrideWith((ref) => fake = _FakeQuickAdd(ref, fail: fail)),
        customExpenseCategoriesProvider.overrideWith(() => _FakeCustom(custom)),
        customSubcategoriesProvider.overrideWith(_FakeSubs.new),
        categoryBucketsProvider.overrideWith(_FakeBuckets.new),
        subcategoryBucketsProvider.overrideWith(_FakeSubBuckets.new),
        categorySettingProvider.overrideWith((ref, key) async => settings[key]),
        currentRoleProvider.overrideWithValue(role),
        workspaceAccountsProvider.overrideWithValue(AsyncData(accounts)),
        quickLogAfterSaveProvider.overrideWithValue(() async => events.add('pushed')),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: FloatingQuickAddScreen(close: () {
          closed.add(1);
          events.add('closed');
        }),
      ),
    ),
  );
  await tester.pump();
  // Touch the provider so `fake` exists even before the first save.
  final container = ProviderScope.containerOf(tester.element(find.byType(FloatingQuickAddScreen)));
  container.read(quickAddControllerProvider);
  return (quickAdd: fake, closed: closed, events: events);
}

/// Types [digits] on the card's numpad.
Future<void> _type(WidgetTester tester, String digits) async {
  for (final k in digits.split('')) {
    await tester.tap(find.widgetWithText(TextButton, k));
  }
  await tester.pump();
}

/// Scrolls the subcategory row until [label] is on screen (it builds lazily).
Future<void> _showChip(WidgetTester tester, Finder chip) async {
  await tester.scrollUntilVisible(
    chip,
    120,
    scrollable: find.descendant(
      of: find.byKey(const Key('quick-log-subs')),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.pumpAndSettle();
}

/// Swipes the row [finder] sits in until it is on screen, then taps it.
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pump();
}

Finder _account(String name) => find.descendant(
  of: find.byKey(const Key('quick-log-accounts')),
  matching: find.text(name),
);

Finder _way(String label) => find.descendant(
  of: find.byKey(const Key('quick-log-paid-from')),
  matching: find.text(label),
);

void main() {
  test('amounts are checked before anything is saved', () {
    expect(amountProblem(''), isNotNull);
    expect(amountProblem('0'), isNotNull);
    expect(amountProblem('abc'), isNotNull);
    expect(amountProblem('249.50'), isNull);
  });

  test('the numpad keeps a well-formed amount', () {
    String typed(List<String> keys) => keys.fold('', pressKey);
    expect(typed(['2', '4', '9', '.', '5', '0']), '249.50');
    expect(typed(['.', '5']), '0.5');
    expect(typed(['1', '.', '2', '3', '4']), '1.23', reason: 'two decimals at most');
    expect(typed(['1', '.', '.', '2']), '1.2', reason: 'one decimal point');
    expect(typed(['0', '0', '7']), '7', reason: 'no leading zeros');
    expect(typed(List.filled(12, '9')), '999999999', reason: 'nine whole digits');
    expect(typed(['4', '2', backspaceKey]), '4');
    expect(typed([backspaceKey]), '');
    expect(amountPreview(''), '₹ 0.00');
    expect(amountPreview('249.5'), '₹ 249.5');
  });

  test('the six quick categories save as FinRoot categories', () {
    expect(quickCategories.map((c) => c.label), [
      'Food', 'Travel', 'Grocery', 'Shopping', 'Bills', 'Entertainment',
    ]);
    expect(quickCategories.map((c) => c.category), [
      'Food & Dining', 'Travel', 'Food & Dining', 'Shopping', 'Utilities', 'Entertainment',
    ]);
    expect(quickCategories[2].note, 'Groceries');
  });

  testWidgets('no text field, so the system keyboard never opens', (tester) async {
    await _pump(tester);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('₹ 0.00'), findsOneWidget);
    for (final c in quickCategories) {
      expect(find.text(c.label), findsOneWidget);
    }
    expect(find.text('New'), findsOneWidget, reason: 'the add-category tile');
  });

  testWidgets('numpad + pill + Save adds the expense and closes', (tester) async {
    final h = await _pump(tester);
    await _type(tester, '249.50');
    expect(find.text('₹ 249.50'), findsOneWidget);

    await _tap(tester, find.text('Bills'));
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();

    expect(h.quickAdd.calls.single.kind, QuickAddKind.expense);
    expect(h.quickAdd.calls.single.amount.toStorageString(), '249.50');
    expect(h.quickAdd.calls.single.category, 'Utilities');
    expect(h.closed, [1], reason: 'the window closes once it is saved');
    expect(h.events, ['pushed', 'closed'], reason: 'the push finishes before the window closes');
  });

  testWidgets('Grocery saves under Food & Dining with a note', (tester) async {
    final h = await _pump(tester);
    await _type(tester, '600');
    await _tap(tester, find.text('Grocery'));
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(h.quickAdd.calls.single.category, 'Food & Dining');
    expect(h.quickAdd.calls.single.note, 'Groceries');
  });

  testWidgets('a picked subcategory saves as "Sub · note"', (tester) async {
    final h = await _pump(tester);
    expect(find.text('Subcategory · optional'), findsNothing, reason: 'nothing until a pill is picked');
    await _type(tester, '600');
    await _tap(tester, find.text('Grocery'));
    await _showChip(tester, find.text('Snacks'));
    await tester.tap(find.text('Snacks'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(h.quickAdd.calls.single.category, 'Food & Dining');
    expect(h.quickAdd.calls.single.note, 'Snacks · Groceries');
  });

  testWidgets('the summary says where the save will go before Save is tapped', (tester) async {
    await _pump(tester);
    expect(find.text('No category · saves as Other'), findsOneWidget);
    await _tap(tester, find.text('Grocery'));
    await _showChip(tester, find.text('Snacks'));
    await tester.tap(find.text('Snacks'));
    await tester.pump();
    expect(find.text('Grocery › Snacks'), findsOneWidget);
    await _type(tester, '45');
    expect(find.text('Save ₹ 45'), findsOneWidget, reason: 'the button names the amount');
  });

  testWidgets('New under a category adds a subcategory and picks it', (tester) async {
    final h = await _pump(tester);
    await _tap(tester, find.text('Food'));
    await _showChip(tester, find.widgetWithText(ActionChip, 'New'));
    await tester.tap(find.widgetWithText(ActionChip, 'New'));
    await tester.pumpAndSettle();
    expect(find.text('New subcategory in Food & Dining'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Tea');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.text('Food › Tea'), findsOneWidget);
    await _type(tester, '20');
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(h.quickAdd.calls.single.category, 'Food & Dining');
    expect(h.quickAdd.calls.single.note, 'Tea');
  });

  testWidgets('no pill picked saves as Other', (tester) async {
    final h = await _pump(tester);
    await _type(tester, '80');
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(h.quickAdd.calls.single.category, 'Other');
    expect(h.quickAdd.calls.single.note, isNull);
  });

  test('custom categories read and extend the web tenant_settings shape', () {
    expect(parseCustomExpense(null), isEmpty);
    expect(parseCustomExpense({'expense': ['Petrol', ' ', 3]}), ['Petrol']);
    final next = withCustomExpense({
      'income': {'active': ['Tips'], 'passive': <String>[]},
      'expense': ['Petrol'],
    }, 'Pets');
    expect(next['expense'], ['Petrol', 'Pets']);
    expect((next['income'] as Map)['active'], ['Tips'], reason: 'income lists are kept');
    expect(withCustomExpense(null, 'Pets')['expense'], ['Pets']);
    expect(customCategoryProblem(' ', const []), isNotNull);
    expect(customCategoryProblem('shopping', const []), isNotNull, reason: 'built-in');
    expect(customCategoryProblem('petrol', const ['Petrol']), isNotNull, reason: 'custom');
    expect(customCategoryProblem('Gifts', const ['Petrol']), isNull);
  });

  testWidgets('a workspace category saves under its own name', (tester) async {
    final h = await _pump(tester, custom: ['Petrol']);
    await _type(tester, '500');
    await _tap(tester, find.text('Petrol'));
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(h.quickAdd.calls.single.category, 'Petrol');
    expect(h.quickAdd.calls.single.note, isNull);
  });

  testWidgets('Add category names one, picks it and saves with it', (tester) async {
    final h = await _pump(tester);
    await _tap(tester, find.text('New'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Shopping');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pump();
    expect(find.text('"Shopping" is already a category.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Pets');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.text('Pets'), findsWidgets);

    await _type(tester, '350');
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(h.quickAdd.calls.single.category, 'Pets');
  });

  testWidgets('a new category is saved with the jar picked for it', (tester) async {
    await _pump(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FloatingQuickAddScreen)),
    );
    await _tap(tester, find.text('New'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Home people');
    await tester.ensureVisible(find.byKey(const Key('new-category-bucket-Giving')));
    await tester.tap(find.byKey(const Key('new-category-bucket-Giving')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.text('Home people'), findsWidgets);
    expect(container.read(categoryBucketsProvider).value, {'Home people': 'Giving'});
  });

  testWidgets('a viewer is not offered the jar for a new category', (tester) async {
    await _pump(tester, role: WorkspaceRole.viewer);
    await _tap(tester, find.text('New'));
    await tester.pumpAndSettle();
    expect(find.text('New category'), findsOneWidget);
    expect(find.text('Counts in'), findsNothing);
  });

  testWidgets('categories and subcategories hidden in Settings are left out', (tester) async {
    await _pump(
      tester,
      custom: ['Petrol', 'Pets'],
      settings: {
        hiddenCategoriesKey: {
          'income': <String>[],
          'expense': ['Entertainment', 'Pets'],
        },
        hiddenSubcategoriesKey: {
          'Food & Dining': ['Snacks'],
        },
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('Petrol'), findsOneWidget);
    expect(find.text('Pets'), findsNothing);
    expect(find.text('Entertainment'), findsNothing);
    await _tap(tester, find.text('Food'));
    await tester.pumpAndSettle();
    expect(find.text('Outside Food'), findsOneWidget);
    expect(find.text('Snacks'), findsNothing);
  });

  group('the budget filter', () {
    Future<void> show(WidgetTester tester, String budget) async {
      await tester.tap(find.byKey(const Key('quick-log-budget')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, budget));
      await tester.pumpAndSettle();
    }

    testWidgets('Needs and Wants narrow both rows; All brings them back', (tester) async {
      await _pump(tester, custom: ['Pets']);
      await tester.pumpAndSettle();
      await show(tester, 'Needs');
      expect(find.text('Bills'), findsOneWidget);
      expect(find.text('Pets'), findsOneWidget);
      expect(find.text('Shopping'), findsNothing);
      await _tap(tester, find.text('Food'));
      await tester.pumpAndSettle();
      expect(find.text('Room Cooking / Groceries'), findsOneWidget);
      expect(find.text('Outside Food'), findsNothing);
      expect(find.text('Food · Needs'), findsOneWidget);

      await show(tester, 'Wants (Play)');
      expect(find.text('Shopping'), findsOneWidget);
      expect(find.text('Bills'), findsNothing);
      expect(find.text('Room Cooking / Groceries'), findsNothing);
      // Food is listed for Outside Food only, so on its own it says Needs.
      expect(find.text('Food · Needs'), findsOneWidget);
      await _tap(tester, find.text('Outside Food'));
      await tester.pumpAndSettle();
      expect(find.text('Food › Outside Food · Wants (Play)'), findsOneWidget);

      await show(tester, 'All budgets');
      expect(find.text('Bills'), findsOneWidget);
      expect(find.text('Food › Outside Food'), findsOneWidget);
    });

    testWidgets('what is added under Wants counts in Wants', (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      await show(tester, 'Wants (Play)');
      await _tap(tester, find.text('Food'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add a subcategory to Food'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Bakery');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(find.text('Food › Bakery · Wants (Play)'), findsOneWidget);

      await tester.ensureVisible(find.text('New').first);
      await tester.tap(find.text('New').first);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const Key('new-category-bucket-Play')))
            .selected,
        isTrue,
      );
    });

    testWidgets('a new budget is offered while empty, with every category', (tester) async {
      await _pump(tester, settings: {
        'custom_budgets': ['Responsibility'],
      });
      await tester.pumpAndSettle();
      await show(tester, 'Responsibility');
      expect(find.text('Bills'), findsOneWidget);
      expect(find.text('Shopping'), findsOneWidget);
      await _tap(tester, find.text('Food'));
      await tester.pumpAndSettle();
      expect(find.text('Food · Needs'), findsOneWidget);
    });

    testWidgets('a budget with nothing in the row is not offered', (tester) async {
      await _pump(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-log-budget')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(PopupMenuItem<String>, 'Needs'), findsOneWidget);
      expect(find.widgetWithText(PopupMenuItem<String>, 'Agri'), findsNothing);
    });
  });

  testWidgets('the categories are one row that swipes sideways', (tester) async {
    await _pump(tester, custom: ['Petrol', 'Pets']);
    final row = find.byKey(const Key('quick-log-categories'));
    expect(tester.widget<SingleChildScrollView>(row).scrollDirection, Axis.horizontal);
    final y = tester.getCenter(find.text('Food')).dy;
    for (final label in ['Travel', 'Bills', 'Petrol', 'Pets']) {
      expect(tester.getCenter(find.text(label)).dy, closeTo(y, 2), reason: '$label shares the row');
    }
    final before = tester.getCenter(find.text('Food')).dx;
    await tester.drag(row, const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Food')).dx, lessThan(before - 100));
  });

  testWidgets('the account picked is said, and saved with the expense', (tester) async {
    final h = await _pump(tester);
    expect(find.text('No account chosen'), findsOneWidget);
    expect(find.byKey(const Key('quick-log-accounts')), findsNothing);

    await _tap(tester, _way('Bank'));
    expect(_account('IOB'), findsOneWidget);
    await _tap(tester, _account('SBI'));
    expect(find.text('From SBI'), findsOneWidget);

    await _type(tester, '60');
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(h.quickAdd.calls.single.accountId, 'sbi');
    expect(h.quickAdd.calls.single.paymentMode, isNull);
  });

  testWidgets('a debit card draws on the bank account, saved as Card', (tester) async {
    final h = await _pump(tester);
    await _tap(tester, _way('Bank'));
    await _tap(tester, _account('IOB'));
    await _tap(tester, _way('Debit'));
    expect(find.text('From IOB · Debit card'), findsOneWidget, reason: 'the account stays picked');
    await _type(tester, '95');
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(h.quickAdd.calls.single.accountId, 'iob');
    expect(h.quickAdd.calls.single.paymentMode, 'Card');
  });

  testWidgets('an only wallet picks itself, and drops when the way changes', (tester) async {
    await _pump(
      tester,
      accounts: [
        ..._banks,
        const AccountEntity(id: 'paytm', name: 'Paytm', type: 'wallet'),
      ],
    );
    await _tap(tester, _way('Wallet'));
    expect(find.text('From Paytm'), findsOneWidget);
    await _tap(tester, _way('Bank'));
    expect(find.text('No account chosen'), findsOneWidget, reason: 'Paytm is not a bank account');
  });

  testWidgets('all five ways of paying are on screen at once', (tester) async {
    await _pump(tester);
    for (final label in ['Bank', 'Debit', 'Credit', 'Wallet', 'Cash']) {
      expect(_way(label).hitTestable(), findsOneWidget, reason: label);
    }
  });

  testWidgets('with everything picked, Save still shows on a 360×804 phone', (tester) async {
    await _pump(tester);
    tester.view.physicalSize = const Size(360, 804);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 36, bottom: 16);
    await tester.pumpAndSettle();
    // The widest label the budget menu can show, too.
    await tester.tap(find.byKey(const Key('quick-log-budget')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Wants (Play)'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Food'));
    await _tap(tester, _way('Debit'));
    await _tap(tester, _account('SBI'));
    await tester.pumpAndSettle();
    final card = tester.state<ScrollableState>(
      find
          .ancestor(
            of: find.byKey(const Key('quick-log-save')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(card.position.maxScrollExtent, 0, reason: 'nothing is below the fold');
  });

  testWidgets('cash works with no cash account, and says so', (tester) async {
    final h = await _pump(tester);
    await _tap(tester, _way('Cash'));
    expect(find.text('No cash account yet. Saves as paid by cash.'), findsOneWidget);
    expect(find.text('Cash · no account'), findsOneWidget);
    await _type(tester, '20');
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(h.quickAdd.calls.single.paymentMode, 'Cash');
    expect(h.quickAdd.calls.single.accountId, isNull);
  });

  testWidgets('tapping the picked way again clears it and its account', (tester) async {
    final h = await _pump(tester);
    await _tap(tester, _way('Bank'));
    await _tap(tester, _account('IOB'));
    await _tap(tester, _way('Bank'));
    expect(find.text('No account chosen'), findsOneWidget);
    await _type(tester, '20');
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(h.quickAdd.calls.single.accountId, isNull);
    expect(h.quickAdd.calls.single.paymentMode, isNull);
  });

  testWidgets('long-press backspace clears the amount', (tester) async {
    await _pump(tester);
    await _type(tester, '123');
    await tester.longPress(find.byIcon(Icons.backspace_outlined));
    await tester.pump();
    expect(find.text('₹ 0.00'), findsOneWidget);
  });

  testWidgets('no amount: says so and stays open', (tester) async {
    final h = await _pump(tester);
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(find.text('Enter the amount you paid.'), findsOneWidget);
    expect(h.quickAdd.calls, isEmpty);
    expect(h.closed, isEmpty);
  });

  testWidgets('a failed save shows why and keeps the window open', (tester) async {
    final h = await _pump(
      tester,
      fail: const PermissionFailure(message: 'Only owners and admins can add.'),
    );
    await _type(tester, '100');
    await tester.tap(find.byKey(const Key('quick-log-save')));
    await tester.pump();
    expect(find.text('Only owners and admins can add.'), findsOneWidget);
    expect(h.closed, isEmpty);
  });

  testWidgets('tapping outside the card cancels', (tester) async {
    final h = await _pump(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    expect(h.closed, [1]);
  });
}
