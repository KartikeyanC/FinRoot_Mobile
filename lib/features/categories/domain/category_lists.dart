import '../../../domain/constants.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../../quick_add/domain/quick_add_draft.dart' show kTransferCategory;

/// The pure rules behind Settings → Categories. Everything here works on the
/// JSON the web also reads and writes in `tenant_settings`
/// (`src/lib/categories.ts`), so unknown parts of a value are kept as stored.

/// The two lists a category can be in.
enum CategoryKind {
  expense,
  income;

  List<String> get builtIn => switch (this) {
    CategoryKind.expense => kExpenseCategories,
    CategoryKind.income => kIncomeCategories,
  };

  String get label => switch (this) {
    CategoryKind.expense => 'Expense',
    CategoryKind.income => 'Income',
  };
}

/// Web `custom_categories.income`: earned by working, or coming in by itself.
enum IncomeSort {
  active('Active', 'Earned by working, like a salary'),
  passive('Passive', 'Comes in by itself, like rent');

  const IncomeSort(this.label, this.hint);
  final String label;
  final String hint;
}

/// The catch-all: a save with no pick goes here, so it can never be hidden.
const kOtherCategory = 'Other';

List<String> _strings(Object? list) => [
  if (list is List)
    for (final e in list)
      if (e is String && e.trim().isNotEmpty) e.trim(),
];

Map<String, dynamic> _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

/// The workspace's own names in a stored `custom_categories` value.
List<String> customNames(Object? value, CategoryKind kind) {
  final v = _map(value);
  if (kind == CategoryKind.expense) return _strings(v['expense']);
  final income = _map(v['income']);
  return [
    for (final s in IncomeSort.values) ..._strings(income[s.name]),
  ];
}

/// [value] with every list of [kind] passed through [change].
Map<String, dynamic> _changeNames(
  Object? value,
  CategoryKind kind,
  List<String> Function(List<String> names, IncomeSort? sort) change,
) {
  final v = _map(value);
  final income = _map(v['income']);
  for (final s in IncomeSort.values) {
    final names = _strings(income[s.name]);
    income[s.name] = kind == CategoryKind.income ? change(names, s) : names;
  }
  final expense = _strings(v['expense']);
  return {
    ...v,
    'income': income,
    'expense': kind == CategoryKind.expense ? change(expense, null) : expense,
  };
}

Map<String, dynamic> withIncomeAdded(
  Object? value,
  IncomeSort sort,
  String name,
) => _changeNames(
  value,
  CategoryKind.income,
  (names, s) => s == sort ? [...names, name] : names,
);

/// Renamed in place, so it keeps its spot in the pickers.
Map<String, dynamic> withCategoryRenamed(
  Object? value,
  CategoryKind kind,
  String from,
  String to,
) => _changeNames(
  value,
  kind,
  (names, _) => [for (final n in names) n == from ? to : n],
);

Map<String, dynamic> withCategoryRemoved(
  Object? value,
  CategoryKind kind,
  String name,
) => _changeNames(
  value,
  kind,
  (names, _) => [
    for (final n in names)
      if (n != name) n,
  ],
);

/// Null when [raw] can be a category of [kind], else why not. [renaming] is
/// the name it has now, so changing only its capitals is allowed.
String? categoryNameProblem(
  String raw,
  CategoryKind kind,
  Iterable<String> custom, {
  String? renaming,
}) {
  final n = raw.trim();
  if (n.isEmpty) return 'Type a name for the category.';
  if (n.length > 40) return 'Keep the name under 40 characters.';
  final lower = n.toLowerCase();
  final taken = {
    ...kind.builtIn,
    // The web's main categories are names too, though the phone's list is
    // shorter; and every transfer is filed under its own word.
    if (kind == CategoryKind.expense)
      for (final g in kExpenseGroups) g.name,
    kTransferCategory,
    for (final c in custom)
      if (c != renaming) c,
  };
  return taken.any((c) => c.toLowerCase() == lower)
      ? '"$n" is already a category.'
      : null;
}

/// The names left out of the pickers: web `hidden_categories`
/// (`{income: [], expense: []}`).
Set<String> hiddenNames(Object? value, CategoryKind kind) =>
    _strings(_map(value)[kind.name]).toSet();

Map<String, dynamic> withHidden(
  Object? value,
  CategoryKind kind,
  String name, {
  required bool hide,
}) {
  final rest = hiddenNames(value, kind)..remove(name);
  return {
    for (final k in CategoryKind.values) k.name: hiddenNames(value, k).toList(),
    kind.name: [...rest, if (hide) name],
  };
}

/// [list] without the hidden names. Other always stays, and so does [keep]
/// (the current pick: editing an old entry must still show it).
List<String> visibleCategories(
  Iterable<String> list,
  Set<String> hidden, {
  String? keep,
}) => [
  for (final c in list)
    if (c == kOtherCategory || c == keep || !hidden.contains(c)) c,
];

/// A `{group: [subcategory]}` value with [from]'s list filed under [to].
Map<String, List<String>> withGroupRenamed(
  Map<String, List<String>> store,
  String from,
  String to,
) {
  if (!store.containsKey(from)) return store;
  return {
    for (final e in store.entries)
      if (e.key != from && e.key != to) e.key: e.value,
    to: {...?store[to], ...store[from]!}.toList(),
  };
}
