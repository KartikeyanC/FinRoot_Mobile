import 'package:decimal/decimal.dart';

import '../../../domain/constants.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../../transactions/domain/transaction.dart';
import 'budget_buckets.dart';
import 'budget_names.dart';
import 'budget_spend.dart';

/// Subcategories that count in a jar of their own choosing, ported from the
/// web's `src/lib/subcategoryBuckets.ts` (keep the two in step).
///
/// A subcategory follows its category (`budget_buckets.dart`) until the
/// workspace gives it its own jar: Food & Dining in Needs, its Outside Food in
/// Play. Stored as `{group: {sub: bucket}}`, under the same group names as
/// `custom_subcategories`.
typedef SubcategoryBucketMap = Map<String, Map<String, String>>;

/// The group a category's subcategories are filed under (web
/// `groupForCategory`). A custom category is its own group.
String subGroupFor(String category) =>
    groupNameForCategory(category) ?? category;

/// The stored setting as it is (see [storedCategoryBuckets]).
SubcategoryBucketMap storedSubcategoryBuckets(Object? value) =>
    _readSubs(value, storedCategoryBuckets);

/// Reads the stored setting defensively: anything that is not a real jar, built
/// in or one of [customs], is dropped (web `normalizeSubcategoryBuckets`).
SubcategoryBucketMap parseSubcategoryBuckets(
  Object? value, [
  List<String> customs = const [],
]) => _readSubs(value, (v) => parseCategoryBuckets(v, customs));

SubcategoryBucketMap _readSubs(
  Object? value,
  Map<String, String> Function(Object? subs) read,
) {
  if (value is! Map) return const {};
  final out = <String, Map<String, String>>{};
  for (final e in value.entries) {
    if (e.key is! String || (e.key as String).trim().isEmpty) continue;
    final subs = read(e.value);
    if (subs.isNotEmpty) out[e.key as String] = subs;
  }
  return out;
}

/// [choices] with [sub] counted in [bucket], or following its category again
/// when null (web `withSubcategoryBucket`).
SubcategoryBucketMap withSubcategoryBucket(
  SubcategoryBucketMap choices,
  String group,
  String sub,
  String? bucket,
) {
  final subs = {...?choices[group]}..remove(sub);
  if (bucket != null) subs[sub] = bucket;
  return {
    for (final e in choices.entries)
      if (e.key != group) e.key: e.value,
    if (subs.isNotEmpty) group: subs,
  };
}

/// The jar a subcategory counts in under [category]: its own, else the
/// category's.
String bucketForSub(
  String category,
  String? sub, [
  Map<String, String> choices = const {},
  SubcategoryBucketMap subChoices = const {},
]) =>
    (sub == null ? null : subChoices[subGroupFor(category)]?[sub]) ??
    bucketForCategory(category, choices);

/// What a stored description has where a subcategory goes: `Sub · note` or
/// `Sub`. It may only be the person's own words; the caller knows which names
/// are real (web `leadingSub`).
String leadingSub(String? description) {
  // `[UPI] ` is an old payment mark; `[Name|id]` is already off the note.
  final text = TxnNote.parse(description).text
      .replaceFirst(RegExp(r'^\[[^\]|]+\] '), '')
      .trim();
  final i = text.indexOf(' · ');
  return i > -1 ? text.substring(0, i) : text;
}

/// One expense in a category that has a subcategory with a jar of its own.
typedef SubSpendEntry = ({
  String category,
  String? description,
  Decimal amount,
  DateTime occurredAt,
});

/// `budget_spend` groups by category only. This takes the [entries] whose
/// subcategory has its own jar out of their category's row and gives them a row
/// of their own, so the fold can put each where it belongs. Rows of a budget
/// not in [budgets] (another month's) stay whole.
List<BudgetSpendRow> splitSubcategories(
  List<BudgetSpendRow> rows,
  Iterable<BudgetEntity> budgets,
  Iterable<SubSpendEntry> entries,
  SubcategoryBucketMap subChoices,
) {
  final byId = {for (final b in budgets) b.id: b};
  return [
    for (final r in rows)
      ...switch ((byId[r.budgetId], subChoices[subGroupFor(r.category)])) {
        (final BudgetEntity b, final Map<String, String> own) => () {
          final w = periodWindow(b.periodStart, b.period);
          final subs = <String, ({Decimal total, int count})>{};
          for (final e in entries) {
            if (e.category != r.category) continue;
            final at = e.occurredAt.toUtc();
            if (at.isBefore(w.start) || !at.isBefore(w.end)) continue;
            final sub = leadingSub(e.description);
            if (!own.containsKey(sub)) continue;
            final s = subs[sub];
            subs[sub] = (
              total: (s?.total ?? Decimal.zero) + e.amount,
              count: (s?.count ?? 0) + 1,
            );
          }
          return [
            BudgetSpendRow(
              budgetId: r.budgetId,
              category: r.category,
              total: subs.values.fold(r.total, (t, s) => t - s.total),
              count: subs.values.fold(r.count, (c, s) => c - s.count),
            ),
            for (final s in subs.entries)
              BudgetSpendRow(
                budgetId: r.budgetId,
                category: r.category,
                sub: s.key,
                total: s.value.total,
                count: s.value.count,
              ),
          ];
        }(),
        _ => [r],
      },
  ];
}

/// The name people see for a jar (web `bucketLabel`). `Play` is the stored
/// name of Wants; [names] are the workspace's names for the built-in budgets
/// (budget_names.dart).
String bucketLabel(String bucket, [Map<String, String> names = const {}]) =>
    budgetLabel(bucket, names);

/// Needs, then Wants, then the rest, then the workspace's own: the order people
/// sort their spending in.
List<String> bucketsNeedsFirst([List<String> customs = const []]) => [
  'Needs',
  'Play',
  for (final b in [...kBudgetBuckets, ...customs])
    if (b != 'Needs' && b != 'Play') b,
];

/// The web's main categories the workspace placed in [bucket] that the phone's
/// own list, [visible], lacks (Debt & Shared Tabs): without them, what counts
/// there could not be picked. One whose subcategories show under a short name
/// in [visible] (Rent, for Housing & Utilities) is left out unless it was moved
/// itself.
List<String> webCategoriesIn(
  String bucket,
  Iterable<String> visible,
  Set<String> hidden,
  Map<String, String> choices,
  SubcategoryBucketMap subChoices,
) => [
  for (final g in kExpenseGroups)
    if (!visible.contains(g.name) &&
        !hidden.contains(g.name) &&
        (choices[g.name] == bucket ||
            ((subChoices[g.name]?.containsValue(bucket) ?? false) &&
                !visible.any((c) => subGroupFor(c) == g.name))))
      g.name,
];

/// The budgets a picker offers: those something counts in, and the workspace's
/// own even while empty, since a new one always starts so.
List<String> offeredBuckets(
  List<String> customs,
  bool Function(String bucket) used,
) => [
  for (final b in bucketsNeedsFirst(customs))
    if (customs.contains(b) || used(b)) b,
];

/// One category in a jar: all of it, or only [subs] moved there out of another
/// jar's category.
typedef BucketItem = ({String name, bool whole, List<String> subs, int of});

/// What counts in [bucket], of [categories] with the subcategories [subsOf]
/// gives each.
List<BucketItem> bucketContents(
  Iterable<String> categories,
  List<String> Function(String category) subsOf,
  String bucket,
  Map<String, String> choices,
  SubcategoryBucketMap subChoices,
) {
  final out = <BucketItem>[];
  for (final name in categories) {
    final all = subsOf(name);
    final here = [
      for (final s in all)
        if (bucketForSub(name, s, choices, subChoices) == bucket) s,
    ];
    final whole = bucketForCategory(name, choices) == bucket;
    if (whole || here.isNotEmpty) {
      out.add((name: name, whole: whole, subs: here, of: all.length));
    }
  }
  return out;
}
