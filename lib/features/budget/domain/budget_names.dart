import '../../../domain/constants.dart';

/// Names the workspace gave the built-in budgets ("Needs" shown as "Food"),
/// ported from the web's `src/lib/budgetNames.ts` (keep the two in step).
///
/// Stored as `{stored name: shown name}`. Only the name people see changes:
/// budgets, `category_buckets`, `subcategory_buckets` and `budget_spend` keep
/// the stored name, so past months and older app versions keep working with
/// nothing to move. The workspace's own budgets are renamed for real instead.
const budgetNamesSettingKey = 'budget_names';

const maxBuiltInName = 40;

/// How a built-in budget is shown when the workspace did not rename it.
String defaultBudgetLabel(String bucket) =>
    bucket == 'Play' ? 'Wants (Play)' : bucket;

/// Names that stand for a built-in budget, whatever it is called now.
List<String> _aliasesOf(String bucket) =>
    bucket == 'Play' ? const ['Play', 'Wants', 'Wants (Play)'] : [bucket];

String _lower(String s) => s.trim().toLowerCase();

bool _isAlias(String bucket, String name) =>
    _aliasesOf(bucket).any((a) => _lower(a) == _lower(name));

/// The name shown for [bucket] (web `budgetLabel`).
String budgetLabel(String bucket, [Map<String, String> names = const {}]) =>
    names[bucket] ?? defaultBudgetLabel(bucket);

/// Why built-in [bucket] cannot be called [name], or null (web
/// `builtInNameProblem`). It may take back its own name; it may not take
/// another budget's name, stored or shown.
String? builtInNameProblem(
  String bucket,
  String name,
  Map<String, String> names,
  List<String> customs,
) {
  final n = _lower(name);
  if (n.isEmpty) return 'Type a name.';
  if (name.trim().length > maxBuiltInName) {
    return 'Use $maxBuiltInName letters or fewer.';
  }
  if (_isAlias(bucket, name)) return null;
  final taken = [
    for (final b in kBudgetBuckets)
      if (b != bucket) ...[..._aliasesOf(b), ?names[b]],
    ...customs,
  ];
  if (taken.any((t) => _lower(t) == n)) {
    return 'There is already a budget with that name.';
  }
  return null;
}

/// [names] with [bucket] called [name]. Null, or its own name, forgets the
/// choice (web `withBudgetName`).
Map<String, String> withBudgetName(
  Map<String, String> names,
  String bucket,
  String? name,
) {
  final next = {...names}..remove(bucket);
  final n = name?.trim() ?? '';
  if (n.isEmpty || _isAlias(bucket, n)) return next;
  return {...next, bucket: n};
}

/// Reads a stored value defensively (web `normalizeBudgetNames`): built-in
/// budgets only, real names, no two alike.
Map<String, String> parseBudgetNames(Object? value) {
  if (value is! Map) return const {};
  final out = <String, String>{};
  for (final bucket in kBudgetBuckets) {
    final raw = value[bucket];
    if (raw is! String) continue;
    final name = raw.trim();
    if (name.isEmpty || name.length > maxBuiltInName) continue;
    if (_isAlias(bucket, name)) continue;
    if (builtInNameProblem(bucket, name, out, const []) != null) continue;
    out[bucket] = name;
  }
  return out;
}

/// The stored budget a typed name stands for, or null (web `bucketFromName`).
String? bucketFromName(
  String name,
  Map<String, String> names,
  List<String> customs,
) {
  final n = _lower(name);
  if (n.isEmpty) return null;
  for (final b in kBudgetBuckets) {
    if (_isAlias(b, name) || (names[b] != null && _lower(names[b]!) == n)) {
      return b;
    }
  }
  for (final c in customs) {
    if (_lower(c) == n) return c;
  }
  return null;
}
