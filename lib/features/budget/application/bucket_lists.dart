import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/constants.dart';
import '../../quick_add/data/custom_categories.dart';
import '../../quick_add/data/custom_subcategories.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../data/category_buckets.dart';
import 'budget_providers.dart';

/// Every expense category there is to sort into a jar, in the sections the
/// pages show, with the subcategories each one lists.
typedef BucketLists = ({
  List<({String title, List<String> names})> sections,
  Map<String, List<String>> subs,
});

/// [BucketLists] for the workspace. The web's main categories come last: the
/// phone files under its own shorter names, and a subcategory they share is
/// listed under those.
final bucketListsProvider = Provider<BucketLists>((ref) {
  final choices = ref.watch(categoryBucketsProvider).value ?? const {};
  final custom =
      ref.watch(customExpenseCategoriesProvider).value ?? const <String>[];
  final rows = ref.watch(budgetSpendRowsProvider).value ?? const [];
  final store =
      ref.watch(customSubcategoriesProvider).value ??
      const <String, List<String>>{};

  final web = [
    for (final g in kExpenseGroups)
      if (!kExpenseCategories.contains(g.name)) g.name,
  ];
  final builtIn = {...kExpenseCategories, ...web};
  // Their own, plus any other name already in the ledger.
  final yours = [
    for (final c in {
      ...custom,
      ...choices.keys,
      for (final r in rows) r.category,
    })
      if (c.isNotEmpty && !builtIn.contains(c)) c,
  ];
  final phoneGroups = {
    for (final c in kExpenseCategories) groupNameForCategory(c),
  };
  return (
    sections: [
      if (yours.isNotEmpty) (title: 'Your categories', names: yours),
      (title: 'Categories', names: kExpenseCategories),
      (title: 'Used on the website', names: web),
    ],
    subs: {
      for (final c in [...yours, ...kExpenseCategories, ...web])
        c: web.contains(c) && phoneGroups.contains(c)
            ? const []
            : subOptionsFor(c, store),
    },
  );
}, name: 'bucketLists');
