import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../../data/local/database_providers.dart';
import '../../budget/application/budget_providers.dart';
import '../../budget/data/category_buckets.dart';
import '../../budget/data/subcategory_buckets.dart';
import '../../budget/domain/budget_buckets.dart';
import '../../budget/domain/subcategory_buckets.dart';
import '../../quick_add/data/custom_categories.dart';
import '../../quick_add/data/custom_subcategories.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../../recurring/application/recurring_providers.dart';
import '../../sync/application/sync_engine.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/category_settings.dart';
import '../domain/category_lists.dart';

/// Sends every entry still waiting on this phone; true when none is left. A
/// rename needs it: an entry sent later would arrive under the old name.
/// Overridden in tests.
final sendWaitingEntriesProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    await ref.read(syncEngineProvider.notifier).syncNow(force: true);
    return await ref.read(appDatabaseProvider).syncOutboxDao.countPending() ==
        0;
  },
  name: 'sendWaitingEntries',
);

/// Brings changed entries back after a rename. Overridden in tests.
final fetchChangedEntriesProvider = Provider<Future<void> Function()>(
  (ref) =>
      () => ref.read(syncEngineProvider.notifier).syncNow(force: true),
  name: 'fetchChangedEntries',
);

/// Every change the Categories page makes. Each one needs a connection, reads
/// the stored value again first (so a change made on the web meanwhile is
/// kept), and throws a [Failure] with a message for the person.
class CategoryEditor {
  CategoryEditor(this._ref);
  final Ref _ref;

  CategorySettingsGateway get _gateway =>
      _ref.read(categorySettingsGatewayProvider);

  String _tenant() {
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    if (!_ref.read(isOnlineProvider)) {
      throw const ValidationFailure(
        'Connect to the internet to change categories.',
      );
    }
    return tenantId;
  }

  /// Saves what [change] makes of the stored value; null: nothing to change.
  Future<void> _change(
    String tenantId,
    String key,
    Object? Function(Object? stored) change,
  ) async {
    final next = change(await _gateway.load(tenantId, key));
    if (next == null) return;
    await _gateway.save(tenantId, _ref.read(currentUserIdProvider), key, next);
    await _reload(key);
  }

  Future<void> _reload(String key) async {
    _ref.invalidate(categorySettingProvider(key));
    switch (key) {
      case customCategoriesSettingKey:
        _ref.invalidate(customExpenseCategoriesProvider);
        await _ref.read(customExpenseCategoriesProvider.future);
      case customSubcategoriesSettingKey:
        _ref.invalidate(customSubcategoriesProvider);
        await _ref.read(customSubcategoriesProvider.future);
      case categoryBucketsSettingKey:
        _ref.invalidate(categoryBucketsProvider);
        await _ref.read(categoryBucketsProvider.future);
      case subcategoryBucketsSettingKey:
        _ref.invalidate(subcategoryBucketsProvider);
        await _ref.read(subcategoryBucketsProvider.future);
    }
    await _ref.read(categorySettingProvider(key).future);
  }

  Future<String> addIncome(IncomeSort sort, String raw) async {
    final tenantId = _tenant();
    final name = raw.trim();
    await _change(tenantId, customCategoriesSettingKey, (stored) {
      final problem = categoryNameProblem(
        name,
        CategoryKind.income,
        customNames(stored, CategoryKind.income),
      );
      if (problem != null) throw ValidationFailure(problem);
      return withIncomeAdded(stored, sort, name);
    });
    return name;
  }

  Future<void> setHidden(CategoryKind kind, String name, {required bool hide}) =>
      _change(
        _tenant(),
        hiddenCategoriesKey,
        (stored) => withHidden(stored, kind, name, hide: hide),
      );

  /// Off the list for everyone. Past entries keep the name, and the budget it
  /// counts in, so no figure changes.
  Future<void> deleteCategory(CategoryKind kind, String name) async {
    final tenantId = _tenant();
    await _change(
      tenantId,
      customCategoriesSettingKey,
      (stored) => withCategoryRemoved(stored, kind, name),
    );
    if (_ref.read(hiddenCategoriesProvider(kind)).contains(name)) {
      await setHidden(kind, name, hide: false);
    }
  }

  /// Renames a category of the workspace's own, with its past entries,
  /// recurring items, subcategories and budget.
  ///
  /// The entries go first, the new name then gets a copy of everything the old
  /// one had, and only then does the list change. If the connection drops half
  /// way the old name is still listed, and renaming again finishes the job.
  Future<String> renameCategory(
    CategoryKind kind,
    String from,
    String raw,
  ) async {
    final to = raw.trim();
    if (to == from) return from;
    final tenantId = _tenant();
    final names = customNames(
      await _gateway.load(tenantId, customCategoriesSettingKey),
      kind,
    );
    final problem = categoryNameProblem(to, kind, names, renaming: from);
    if (problem != null) throw ValidationFailure(problem);
    if (!names.contains(from)) {
      throw ValidationFailure('"$from" is no longer in the list.');
    }
    if (!await _ref.read(sendWaitingEntriesProvider)()) {
      throw const ValidationFailure(
        'Some entries on this phone are still waiting to sync. Try again once '
        'they have.',
      );
    }

    await _gateway.refile(tenantId, kind, from, to);
    if (kind == CategoryKind.expense) {
      await _change(tenantId, categoryBucketsSettingKey, (stored) {
        final choices = storedCategoryBuckets(stored);
        final next = withCategoryBucket(
          choices,
          to,
          bucketForCategory(from, choices),
        );
        return next[to] == choices[to] ? null : next;
      });
      await _change(tenantId, subcategoryBucketsSettingKey, (stored) {
        final choices = storedSubcategoryBuckets(stored);
        final own = choices[from];
        return own == null
            ? null
            : {
                ...choices,
                to: {...?choices[to], ...own},
              };
      });
      for (final key in [
        customSubcategoriesSettingKey,
        hiddenSubcategoriesKey,
      ]) {
        await _change(tenantId, key, (stored) {
          final store = parseCustomSubcategories(stored);
          return store.containsKey(from)
              ? withGroupRenamed(store, from, to)
              : null;
        });
      }
    }
    await _change(tenantId, hiddenCategoriesKey, (stored) {
      final names = hiddenNames(stored, kind);
      final hide = names.contains(from);
      return hide == names.contains(to)
          ? null
          : withHidden(stored, kind, to, hide: hide);
    });
    await _change(
      tenantId,
      customCategoriesSettingKey,
      (stored) => withCategoryRenamed(stored, kind, from, to),
    );
    await _forget(tenantId, kind, from);

    _ref
      ..invalidate(recurringItemsProvider)
      ..invalidate(budgetSpendRowsProvider);
    await _ref.read(fetchChangedEntriesProvider)();
    return to;
  }

  /// Clears what is stored for a name no longer in use. The rename is done by
  /// now, and a leftover changes no figure, so a failure here is let go.
  Future<void> _forget(String tenantId, CategoryKind kind, String name) async {
    try {
      if (kind == CategoryKind.expense) {
        await _change(tenantId, categoryBucketsSettingKey, (stored) {
          final choices = storedCategoryBuckets(stored);
          return choices.containsKey(name)
              ? ({...choices}..remove(name))
              : null;
        });
        await _change(tenantId, subcategoryBucketsSettingKey, (stored) {
          final choices = storedSubcategoryBuckets(stored);
          return choices.containsKey(name)
              ? ({...choices}..remove(name))
              : null;
        });
      }
      await _change(
        tenantId,
        hiddenCategoriesKey,
        (stored) => hiddenNames(stored, kind).contains(name)
            ? withHidden(stored, kind, name, hide: false)
            : null,
      );
    } on Failure {
      // See above.
    }
  }

  /// Renames one of the workspace's own subcategories in the list. Past
  /// entries keep the old word: it is part of their note, so that word keeps
  /// its budget and the new one gets the same. It may be filed under
  /// [category] or under the web group that stands for it.
  Future<void> renameSub(String category, String from, String raw) async {
    final to = raw.trim();
    if (to == from) return;
    final tenantId = _tenant();
    final group = groupNameForCategory(category);
    final keys = {category, ?group};
    Map<String, List<String>> renamed(Object? stored) {
      final store = parseCustomSubcategories(stored);
      final others = {
        for (final e in store.entries)
          e.key: [
            for (final s in e.value)
              if (!keys.contains(e.key) || s != from) s,
          ],
      };
      for (final key in keys) {
        final problem = customSubcategoryProblem(to, key, others);
        if (problem != null) throw ValidationFailure(problem);
      }
      return {
        for (final e in store.entries)
          e.key: [
            for (final s in e.value)
              keys.contains(e.key) && s == from ? to : s,
          ],
      };
    }

    // Refuses a bad name before anything is saved.
    renamed(await _gateway.load(tenantId, customSubcategoriesSettingKey));
    await _change(tenantId, subcategoryBucketsSettingKey, (stored) {
      final choices = storedSubcategoryBuckets(stored);
      final filed = subGroupFor(category);
      final own = choices[filed]?[from];
      return own == null
          ? null
          : withSubcategoryBucket(choices, filed, to, own);
    });
    await _change(tenantId, customSubcategoriesSettingKey, renamed);
  }

  Future<void> setSubHidden(String group, String sub, {required bool hide}) =>
      _change(_tenant(), hiddenSubcategoriesKey, (stored) {
        final store = parseCustomSubcategories(stored);
        return {
          ...store,
          group: [
            for (final s in store[group] ?? const <String>[])
              if (s != sub) s,
            if (hide) sub,
          ],
        };
      });
}

final categoryEditorProvider = Provider<CategoryEditor>(
  CategoryEditor.new,
  name: 'categoryEditor',
);
