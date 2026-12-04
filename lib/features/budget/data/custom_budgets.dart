import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/providers/providers.dart';
import '../../categories/data/category_settings.dart';
import '../domain/budget_names.dart';
import '../domain/custom_budgets.dart';
import '../domain/subcategory_buckets.dart' show bucketLabel;

export '../domain/budget_names.dart' show budgetNamesSettingKey;
export '../domain/custom_budgets.dart' show customBudgetsSettingKey;

/// The workspace's own budgets, beside the built-in seven: the same
/// `tenant_settings` row the web reads and writes.
final customBudgetsProvider = Provider<List<String>>(
  (ref) => parseCustomBudgets(
    ref.watch(categorySettingProvider(customBudgetsSettingKey)).value,
  ),
  name: 'customBudgets',
);

/// What the workspace calls the built-in budgets ("Needs" shown as "Food"): the
/// same `tenant_settings` row the web reads and writes.
final budgetNamesProvider = Provider<Map<String, String>>(
  (ref) => parseBudgetNames(
    ref.watch(categorySettingProvider(budgetNamesSettingKey)).value,
  ),
  name: 'budgetNames',
);

extension BudgetNameOf on WidgetRef {
  /// The name to show for [bucket], in a build: rebuilds when names change.
  String bucketName(String bucket) =>
      bucketLabel(bucket, watch(budgetNamesProvider));
}

/// The saved amounts of one budget, every month of them. RLS: an admin or owner
/// writes.
abstract interface class BudgetAmountsGateway {
  Future<bool> any(String tenantId, String bucket);
  Future<void> rename(String tenantId, String from, String to);

  /// Returns the ids of the rows that went.
  Future<List<String>> deleteAll(String tenantId, String bucket);
}

class SupabaseBudgetAmountsGateway implements BudgetAmountsGateway {
  SupabaseBudgetAmountsGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<bool> any(String tenantId, String bucket) async {
    try {
      final rows = await _client
          .from('budgets')
          .select('id')
          .eq('tenant_id', tenantId)
          .eq('bucket', bucket)
          .limit(1);
      return rows.isNotEmpty;
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<void> rename(String tenantId, String from, String to) async {
    try {
      await _client
          .from('budgets')
          .update({'bucket': to})
          .eq('tenant_id', tenantId)
          .eq('bucket', from);
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<List<String>> deleteAll(String tenantId, String bucket) async {
    try {
      final rows = await _client
          .from('budgets')
          .delete()
          .eq('tenant_id', tenantId)
          .eq('bucket', bucket)
          .select('id');
      return [for (final r in rows) r['id'] as String];
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }
}

final budgetAmountsGatewayProvider = Provider<BudgetAmountsGateway>(
  (ref) => SupabaseBudgetAmountsGateway(ref.watch(supabaseClientProvider)),
  name: 'budgetAmountsGateway',
);
