import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/budget/domain/budget_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/budget_spend.dart';
import 'package:finroot_mobile/features/budget/domain/needs_wants_guide.dart';
import 'package:finroot_mobile/features/budget/domain/subcategory_buckets.dart';
import 'package:finroot_mobile/features/quick_add/domain/expense_subcategories.dart';
import 'package:flutter_test/flutter_test.dart';

const _subChoices = {
  'Food & Dining': {'Outside Food': 'Play'},
  'Travel & Transport': {'Fuel': 'Needs', 'Hill Stations': 'Play'},
  'Farm': {'Seeds': 'Agri'},
};

void main() {
  // The same cases as the web's src/lib/subcategoryBuckets.test.ts.
  group("a subcategory's own jar", () {
    String at(String category, String? description) =>
        bucketForSub(category, leadingSub(description), const {}, _subChoices);

    test('wins over its category, and the rest follow the category', () {
      expect(at('Food & Dining', 'Outside Food · dinner'), 'Play');
      expect(at('Food & Dining', 'Outside Food'), 'Play');
      expect(at('Food & Dining', 'Snacks · tea'), 'Needs');
      expect(at('Food & Dining', null), 'Needs');
      expect(at('Farm', 'Seeds'), 'Agri');
      expect(at('Other', 'Outside Food'), 'Needs');
    });

    test("holds for the phone's short names of the same group", () {
      expect(subGroupFor('Travel'), 'Travel & Transport');
      expect(subGroupFor('Farm'), 'Farm');
      // Travel counts in Play, but its Fuel was put in Needs.
      expect(at('Travel', 'Fuel'), 'Needs');
      expect(at('Travel', 'Visa'), 'Play');
      expect(at('Transport', 'Hill Stations'), 'Play');
    });

    test('is read past the split and payment marks in a description', () {
      expect(leadingSub('[UPI|abc] Fuel · bunk'), 'Fuel');
      expect(leadingSub('[UPI] Fuel'), 'Fuel');
      expect(leadingSub('⟦SPLIT|owe|Ravi⟧ Fuel'), 'Fuel');
      expect(leadingSub('Fuel for the trip'), 'Fuel for the trip');
      expect(leadingSub(null), '');
    });

    test('drops anything that is not a real jar', () {
      expect(
        parseSubcategoryBuckets({
          'Food': {'A': 'Play', 'B': 'Wants', ' ': 'Play'},
          'X': 'Play',
          'Y': <String, String>{},
          ' ': {'A': 'Play'},
        }),
        {
          'Food': {'A': 'Play'},
        },
      );
      for (final bad in [null, 'x', 4, ['Play']]) {
        expect(parseSubcategoryBuckets(bad), isEmpty);
      }
    });

    test("can be set, kept even when it equals the category's, and forgotten", () {
      final one = withSubcategoryBucket(
        const {},
        'Food & Dining',
        'Snacks',
        'Needs',
      );
      expect(one, {
        'Food & Dining': {'Snacks': 'Needs'},
      });
      final two = withSubcategoryBucket(one, 'Food & Dining', 'Sweets', 'Play');
      expect(two, {
        'Food & Dining': {'Snacks': 'Needs', 'Sweets': 'Play'},
      });
      expect(withSubcategoryBucket(two, 'Food & Dining', 'Sweets', null), one);
      expect(
        withSubcategoryBucket(one, 'Food & Dining', 'Snacks', null),
        isEmpty,
      );
    });

    test('turns a set-aside jar into one that is spent from', () {
      expect(isNonExpenseBucket('Agri', const {}, _subChoices), isFalse);
      expect(isNonExpenseBucket('Giving', const {}, _subChoices), isTrue);
    });
  });

  group('budgets with a moved subcategory', () {
    BudgetEntity budget(String id, String bucket, int month) => BudgetEntity(
      id: id,
      bucket: bucket,
      allocated: Money.parse('1000'),
      period: 'monthly',
      periodStart: DateTime.utc(2026, month),
    );
    final budgets = [
      budget('n12', 'Needs', 12),
      budget('p12', 'Play', 12),
      budget('n11', 'Needs', 11),
      budget('p11', 'Play', 11),
    ];
    BudgetSpendRow row(String id, String total, int count) => BudgetSpendRow(
      budgetId: id,
      category: 'Food & Dining',
      total: Decimal.parse(total),
      count: count,
    );
    final rows = [
      row('n12', '900.3', 3),
      row('p12', '900.3', 3),
      row('n11', '50', 1),
      row('p11', '50', 1),
    ];
    SubSpendEntry entry(String description, String amount, String at) => (
      category: 'Food & Dining',
      description: description,
      amount: Decimal.parse(amount),
      occurredAt: DateTime.parse(at),
    );
    final entries = [
      entry('Outside Food · dinner', '300.1', '2026-12-02T10:00:00Z'),
      entry('Outside Food', '100.2', '2026-12-31T23:59:59Z'),
      entry('Room Cooking / Groceries', '500', '2026-12-03T10:00:00Z'),
      entry('Outside Food', '50', '2026-11-30T23:59:59Z'),
    ];
    List<String> spent(
      List<BudgetSpendRow> rows, [
      SubcategoryBucketMap subChoices = const {},
    ]) => [
      for (final b in foldBudgetSpend(budgets, rows, const {}, subChoices))
        b.spent.amount.toString(),
    ];

    test('counts each rupee once, in the month it was spent', () {
      final split = splitSubcategories(rows, budgets, entries, _subChoices);
      expect(spent(split, _subChoices), ['500', '400.3', '0', '50']);
      final outside = split.where(
        (r) => r.sub == 'Outside Food' && r.budgetId == 'p12',
      );
      expect(outside.single.count, 2);
    });

    test('changes nothing without a choice', () {
      final split = splitSubcategories(rows, budgets, entries, const {});
      expect(spent(split), ['900.3', '0', '50', '0']);
    });

    test("leaves another month's row whole", () {
      final split = splitSubcategories(
        rows,
        budgets.take(2),
        entries,
        _subChoices,
      );
      expect(split.where((r) => r.budgetId == 'n11').single.sub, isNull);
    });

    test('a cached row keeps its subcategory', () {
      final r = BudgetSpendRow.fromJson(const {
        'budget_id': 'b',
        'category': 'Food & Dining',
        'sub': 'Outside Food',
        'total': '5',
        'count': 1,
      });
      expect(r.sub, 'Outside Food');
    });
  });

  group('what is listed under each jar', () {
    final categories = [
      'Farm',
      ...kExpenseCategories,
      for (final g in kExpenseGroups)
        if (!kExpenseCategories.contains(g.name)) g.name,
    ];
    const store = {
      'Farm': ['Seeds'],
      'Transport': ['Parking'],
    };
    List<String> subsOf(String c) => subOptionsFor(c, store);
    List<BucketItem> inJar(String b) =>
        bucketContents(categories, subsOf, b, const {}, _subChoices);

    test('puts every category and subcategory in exactly one jar', () {
      final seen = [
        for (final b in kBudgetBuckets)
          for (final c in inJar(b)) ...[
            if (c.whole) c.name,
            for (final s in c.subs) '${c.name}|$s',
          ],
      ]..sort();
      final expected = [
        for (final c in categories) ...[
          c,
          for (final s in subsOf(c)) '$c|$s',
        ],
      ]..sort();
      expect(seen, expected);
    });

    test('shows a moved subcategory under its new jar, without its category', () {
      final food = inJar('Play').firstWhere((c) => c.name == 'Food & Dining');
      expect(food.whole, isFalse);
      expect(food.subs, ['Outside Food']);
      expect(food.of, 7);
      final needs = inJar('Needs').firstWhere((c) => c.name == 'Food & Dining');
      expect(needs.whole, isTrue);
      expect(needs.subs, isNot(contains('Outside Food')));
    });
  });

  group('the needs and wants reference', () {
    test('places every built-in subcategory exactly once, in its own group', () {
      final placed = [
        for (final groups in kNeedsWantsGuide.values)
          for (final g in groups.entries)
            for (final s in g.value) '${g.key}|$s',
      ]..sort();
      final builtIn = [
        for (final g in kExpenseGroups)
          for (final s in g.subs) '${g.name}|$s',
      ]..sort();
      expect(placed, builtIn);
      expect(kBudgetBuckets, containsAll(kNeedsWantsGuide.keys));
    });

    test('answers for one subcategory', () {
      expect(usualBucket('Food & Dining', 'Room Cooking / Groceries'), 'Needs');
      expect(usualBucket('Food & Dining', 'Outside Food'), 'Play');
      expect(usualBucket('Farm', 'Seeds'), isNull);
    });
  });
}
