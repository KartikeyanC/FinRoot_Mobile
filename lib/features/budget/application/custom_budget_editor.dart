import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../categories/application/category_editor.dart';
import '../../categories/data/category_settings.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/budgets_repository.dart';
import '../data/category_buckets.dart';
import '../data/custom_budgets.dart';
import '../data/subcategory_buckets.dart';
import '../domain/budget_buckets.dart';
import '../domain/budget_names.dart';
import '../domain/custom_budgets.dart';
import '../domain/subcategory_buckets.dart';
import 'budget_providers.dart';

/// Add, rename and delete the workspace's own budgets (web `useCustomBudgets`).
///
/// Each step is its own save, so the order matters: a budget is in the list
/// before anything points at it and leaves the list last. A lost connection
/// half way then loses no spending, and doing the same thing again finishes it.
/// Throws a [Failure] with a message for the person.
class CustomBudgetEditor {
  CustomBudgetEditor(this._ref);
  final Ref _ref;

  /// A rename that stopped half way has the new name in the list already.
  (String, String, String)? _halfDone;

  CategorySettingsGateway get _gateway =>
      _ref.read(categorySettingsGatewayProvider);

  String _tenant() {
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    if (!_ref.read(isOnlineProvider)) {
      throw const ValidationFailure(
        'Connect to the internet to change budgets.',
      );
    }
    return tenantId;
  }

  Future<List<String>> _customs(String tenantId) async => parseCustomBudgets(
    await _gateway.load(tenantId, customBudgetsSettingKey),
  );

  Future<Map<String, String>> _names(String tenantId) async =>
      parseBudgetNames(await _gateway.load(tenantId, budgetNamesSettingKey));

  Future<void> _save(String tenantId, String key, Object value) =>
      _gateway.save(tenantId, _ref.read(currentUserIdProvider), key, value);

  /// Points everything in [from] at [to], or back at its default when null.
  Future<void> _moveChoices(String tenantId, String from, String? to) async {
    final choices = storedCategoryBuckets(
      await _gateway.load(tenantId, categoryBucketsSettingKey),
    );
    if (choices.containsValue(from)) {
      await _save(
        tenantId,
        categoryBucketsSettingKey,
        moveCategoryChoices(choices, from, to),
      );
    }
    final subs = storedSubcategoryBuckets(
      await _gateway.load(tenantId, subcategoryBucketsSettingKey),
    );
    if (subs.values.any((s) => s.containsValue(from))) {
      await _save(
        tenantId,
        subcategoryBucketsSettingKey,
        moveSubcategoryChoices(subs, from, to),
      );
    }
  }

  /// Reads everything again, finished or not, so the screen shows what is true.
  Future<void> _reload() async {
    _ref.invalidate(categorySettingProvider(customBudgetsSettingKey));
    await _ref.read(categorySettingProvider(customBudgetsSettingKey).future);
    _ref
      ..invalidate(categoryBucketsProvider)
      ..invalidate(subcategoryBucketsProvider);
    await _ref.read(categoryBucketsProvider.future);
    await _ref.read(subcategoryBucketsProvider.future);
    _ref.invalidate(budgetSpendRowsProvider);
  }

  Future<String> add(String raw) async {
    final tenantId = _tenant();
    final customs = await _customs(tenantId);
    final problem = budgetNameProblem(raw, customs, await _names(tenantId));
    if (problem != null) throw ValidationFailure(problem);
    final name = raw.trim();
    await _save(tenantId, customBudgetsSettingKey, [...customs, name]);
    await _reload();
    return name;
  }

  Future<String> rename(String from, String raw) async {
    final to = raw.trim();
    if (to == from) return from;
    final tenantId = _tenant();
    final customs = await _customs(tenantId);
    final amounts = _ref.read(budgetAmountsGatewayProvider);
    if (_halfDone != (tenantId, from, to)) {
      final problem = budgetNameProblem(to, customs, await _names(tenantId));
      if (problem != null) throw ValidationFailure(problem);
      // Amounts left under the new name would clash with those moving there.
      if (await amounts.any(tenantId, to)) {
        throw ValidationFailure(
          'Amounts are already saved under “$to”. Pick another name.',
        );
      }
    }
    _halfDone = (tenantId, from, to);
    final before = [
      for (final c in customs)
        if (c != to) c,
    ];
    try {
      await _save(tenantId, customBudgetsSettingKey, [...before, to]);
      await _moveChoices(tenantId, from, to);
      await amounts.rename(tenantId, from, to);
      await _save(tenantId, customBudgetsSettingKey, [
        for (final c in before) c == from ? to : c,
      ]);
      _halfDone = null;
    } finally {
      await _reload();
    }
    // Brings the renamed amounts to this phone.
    await _ref.read(fetchChangedEntriesProvider)();
    return to;
  }

  Future<void> delete(String name) async {
    final tenantId = _tenant();
    try {
      await _moveChoices(tenantId, name, null);
      final gone = await _ref
          .read(budgetAmountsGatewayProvider)
          .deleteAll(tenantId, name);
      // A deleted row never comes back in a sync, so it is dropped here.
      final cache = _ref.read(budgetsRepositoryProvider);
      for (final id in gone) {
        await cache.removeFromCache(id);
      }
      await _save(tenantId, customBudgetsSettingKey, [
        for (final c in await _customs(tenantId))
          if (c != name) c,
      ]);
    } finally {
      await _reload();
    }
  }

  /// A built-in budget gets a new name to show; nothing stored moves (web
  /// `renameBuiltIn`). Null, or its own name, puts the usual name back.
  /// Returns the name now shown.
  Future<String> renameBuiltIn(String bucket, String? raw) async {
    final tenantId = _tenant();
    final names = await _names(tenantId);
    if (raw != null) {
      final problem = builtInNameProblem(
        bucket,
        raw,
        names,
        await _customs(tenantId),
      );
      if (problem != null) throw ValidationFailure(problem);
    }
    final next = withBudgetName(names, bucket, raw);
    await _save(tenantId, budgetNamesSettingKey, next);
    _ref.invalidate(categorySettingProvider(budgetNamesSettingKey));
    await _ref.read(categorySettingProvider(budgetNamesSettingKey).future);
    return budgetLabel(bucket, next);
  }
}

final customBudgetEditorProvider = Provider<CustomBudgetEditor>(
  CustomBudgetEditor.new,
  name: 'customBudgetEditor',
);
