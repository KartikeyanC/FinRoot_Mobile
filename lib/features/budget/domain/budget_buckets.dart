import 'package:decimal/decimal.dart';

import '../../../domain/constants.dart';

/// The category → bucket bridge, ported from the FinRoot **web** repo's
/// `src/lib/budgetBuckets.ts` (single source of truth — ADR-0008;
/// `budget_buckets_parity_test` pins it).
///
/// Budgets use a 7-jar system; transactions carry everyday categories. This map
/// holds the defaults, for both the phone's short names and the main categories
/// of the web's expense form. The workspace can move any category to another
/// jar (Budget → What counts where); those choices are passed as `choices`.
/// Unmapped categories (user-created, "Other") fall back to `Needs` until
/// someone chooses, so spending is never silently dropped.
const Map<String, String> kCategoryToBucket = {
  'Rent': 'Needs',
  'Utilities': 'Needs',
  'Food & Dining': 'Needs',
  'Transport': 'Needs',
  'Healthcare': 'Needs',
  'Personal Care': 'Needs',
  'Shopping': 'Play',
  'Entertainment': 'Play',
  'Travel': 'Play',
  'Subscriptions': 'Play',
  'Education': 'Education',
  'Travel & Transport': 'Needs',
  'Housing & Utilities': 'Needs',
  'Healthcare & Wellness': 'Needs',
  'Debt & Shared Tabs': 'Needs',
  'Entertainment & Leisure': 'Play',
  'Shopping & Personal': 'Play',
  'Social & Celebrations': 'Play',
  'Subscriptions & Memberships': 'Play',
  'Education & Development': 'Education',
};

/// The stored `category_buckets` setting as it is, jars this phone does not
/// know included. Every save starts from this, so none of them is lost.
Map<String, String> storedCategoryBuckets(Object? value) {
  if (value is! Map) return const {};
  return {
    for (final e in value.entries)
      if (e.key is String &&
          (e.key as String).trim().isNotEmpty &&
          e.value is String)
        e.key as String: e.value as String,
  };
}

/// [storedCategoryBuckets] less anything that is not a real jar: a built-in one
/// or one of the workspace's own, [customs] (web `normalizeCategoryBuckets`).
Map<String, String> parseCategoryBuckets(
  Object? value, [
  List<String> customs = const [],
]) => {
  for (final e in storedCategoryBuckets(value).entries)
    if (kBudgetBuckets.contains(e.value) || customs.contains(e.value))
      e.key: e.value,
};

/// [choices] with [category] moved to [bucket]; choosing the default again
/// forgets the choice (web `withCategoryBucket`).
Map<String, String> withCategoryBucket(
  Map<String, String> choices,
  String category,
  String bucket,
) {
  final next = {...choices}..remove(category);
  if (bucketForCategory(category) != bucket) next[category] = bucket;
  return next;
}

/// Buckets no expense category feeds by default — money set aside, not spent.
/// Derived spend for them is legitimately zero and the UI should say so. Once
/// the workspace moves a category or a subcategory into one, it is spent from
/// like the rest.
const List<String> kNonExpenseBuckets = [
  'Financial Freedom',
  'Long-Term Savings',
  'Giving',
  'Agri',
];

/// Budgets that are money put aside rather than spent, though spending
/// categories may feed them: Financial Freedom and the workspace's own
/// "Responsibility". Home draws them in green, the rest in the expense colour.
const Set<String> kPutAsideBudgets = {'financial freedom', 'responsibility'};

bool isPutAsideBudget(String bucket) =>
    kPutAsideBudgets.contains(bucket.trim().toLowerCase());

bool isNonExpenseBucket(
  String bucket, [
  Map<String, String> choices = const {},
  Map<String, Map<String, String>> subChoices = const {},
]) =>
    kNonExpenseBuckets.contains(bucket) &&
    !choices.containsValue(bucket) &&
    !subChoices.values.any((subs) => subs.containsValue(bucket));

/// Which jar an expense category belongs to: the workspace's own choice, then
/// the default. Unknown / null / empty → `Needs`.
String bucketForCategory(
  String? category, [
  Map<String, String> choices = const {},
]) {
  if (category == null || category.isEmpty) return 'Needs';
  return choices[category] ?? kCategoryToBucket[category] ?? 'Needs';
}

/// Every category currently assigned to [bucket].
List<String> categoriesForBucket(
  String bucket, [
  Map<String, String> choices = const {},
]) => [
  for (final c in {...kCategoryToBucket.keys, ...choices.keys})
    if (bucketForCategory(c, choices) == bucket) c,
];

/// The half-open period window `[start, end)` a budget row covers. Month
/// arithmetic on UTC date parts so it never shifts by timezone.
({DateTime start, DateTime end}) periodWindow(
  DateTime periodStart, [
  String period = 'monthly',
]) {
  final y = periodStart.year;
  final m = periodStart.month;
  final d = periodStart.day;
  final start = DateTime.utc(y, m, d);
  final end = switch (period) {
    'weekly' => DateTime.utc(y, m, d + 7),
    'yearly' => DateTime.utc(y + 1, m, d),
    _ => DateTime.utc(y, m + 1, d),
  };
  return (start: start, end: end);
}

/// One expense row for the pure client spend computation.
typedef BudgetSpendInput = ({
  String type,
  String? category,
  Decimal amount,
  DateTime occurredAt,
});

/// Actual spend for one budget row — real expense transactions whose category
/// maps to [bucket] and which fall inside the period. The offline equivalent of
/// `budget_spend` + [foldBudgetSpend]; pinned equal by the parity test.
Decimal deriveSpent(
  Iterable<BudgetSpendInput> transactions,
  String bucket,
  DateTime periodStart, [
  String period = 'monthly',
  Map<String, String> choices = const {},
]) {
  final w = periodWindow(periodStart, period);
  var sum = Decimal.zero;
  for (final t in transactions) {
    if (t.type != 'expense') continue;
    if (bucketForCategory(t.category, choices) != bucket) continue;
    final at = t.occurredAt.toUtc();
    if (at.isBefore(w.start) || !at.isBefore(w.end)) continue;
    sum += t.amount;
  }
  return sum;
}

/// First day of the month [now] falls in, as UTC midnight — the default
/// `period_start` for a monthly budget.
DateTime currentMonthStart([DateTime? now]) {
  final n = now ?? DateTime.now();
  return DateTime.utc(n.year, n.month);
}
