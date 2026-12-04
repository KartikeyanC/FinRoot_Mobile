import '../../../domain/constants.dart';
import 'subcategory_buckets.dart';

/// Budgets the workspace added to the built-in seven ("Responsibility"), ported
/// from the web's `src/lib/customBudgets.ts` (keep the two in step).
///
/// Stored as a list of names. A budget is known by its name everywhere
/// (`budgets.bucket`, `category_buckets`, `subcategory_buckets`), so a rename
/// or a delete has to touch those too.
const customBudgetsSettingKey = 'custom_budgets';

const maxBudgetName = 40;

/// Names that would read as a built-in budget: Play is shown as Wants (Play).
final Set<String> _taken = {
  for (final b in [...kBudgetBuckets, 'Wants', 'Wants (Play)']) b.toLowerCase(),
};

/// Reads the stored list defensively: real, new names only, each once (web
/// `normalizeCustomBudgets`).
List<String> parseCustomBudgets(Object? value) {
  if (value is! List) return const [];
  final seen = {..._taken};
  return [
    for (final v in value)
      if (v is String &&
          v.trim().isNotEmpty &&
          seen.add(v.trim().toLowerCase()))
        v.trim(),
  ];
}

/// Why [name] cannot be a new budget, or null (web `budgetNameProblem`).
/// [names]: what the built-in budgets are called now.
String? budgetNameProblem(
  String name,
  List<String> customs, [
  Map<String, String> names = const {},
]) {
  final n = name.trim().toLowerCase();
  if (n.isEmpty) return 'Type a name.';
  if (name.trim().length > maxBudgetName) {
    return 'Use $maxBudgetName letters or fewer.';
  }
  if (_taken.contains(n) ||
      [...customs, ...names.values].any((c) => c.toLowerCase() == n)) {
    return 'There is already a budget with that name.';
  }
  return null;
}

/// [choices] with everything in [from] moved to [to]. Null sends each category
/// back to its default, so a deleted budget's spending still counts (web
/// `moveCategoryChoices`).
Map<String, String> moveCategoryChoices(
  Map<String, String> choices,
  String from,
  String? to,
) => {
  for (final e in choices.entries)
    if (e.value != from) e.key: e.value else e.key: ?to,
};

/// The same for subcategories. Null: they follow their category again (web
/// `moveSubcategoryChoices`).
SubcategoryBucketMap moveSubcategoryChoices(
  SubcategoryBucketMap choices,
  String from,
  String? to,
) {
  final out = <String, Map<String, String>>{};
  for (final e in choices.entries) {
    final subs = moveCategoryChoices(e.value, from, to);
    if (subs.isNotEmpty) out[e.key] = subs;
  }
  return out;
}
