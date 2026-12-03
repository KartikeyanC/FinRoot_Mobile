import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../../data/local/kv_cache_store.dart';
import '../../quick_add/data/custom_categories.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../../sync/application/sync_engine.dart';
import '../../workspace/application/workspace_providers.dart';
import '../domain/category_lists.dart';

/// Web `hidden_categories`: names left out of the pickers on both clients.
const hiddenCategoriesKey = 'hidden_categories';

/// Built-in subcategories left out of the phone's pickers, `{group: [sub]}`.
/// The web has no such list, so there they still show.
const hiddenSubcategoriesKey = 'hidden_subcategories';

/// The `tenant_settings` rows the Categories page edits, and the entries a
/// rename has to follow. RLS: any member reads, an admin or owner writes.
abstract interface class CategorySettingsGateway {
  /// The stored JSON, or null when the workspace never saved one.
  Future<Object?> load(String tenantId, String key);
  Future<void> save(String tenantId, String? userId, String key, Object value);

  /// Refiles every entry and recurring item of [kind] from [from] to [to].
  Future<void> refile(
    String tenantId,
    CategoryKind kind,
    String from,
    String to,
  );
}

class SupabaseCategorySettingsGateway implements CategorySettingsGateway {
  SupabaseCategorySettingsGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<Object?> load(String tenantId, String key) async {
    try {
      final row = await _client
          .from('tenant_settings')
          .select('value')
          .eq('tenant_id', tenantId)
          .eq('key', key)
          .maybeSingle();
      return row?['value'];
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<void> save(
    String tenantId,
    String? userId,
    String key,
    Object value,
  ) async {
    try {
      await _client.from('tenant_settings').upsert({
        'tenant_id': tenantId,
        'key': key,
        'value': value,
        'updated_by': userId,
      }, onConflict: 'tenant_id,key');
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<void> refile(
    String tenantId,
    CategoryKind kind,
    String from,
    String to,
  ) async {
    try {
      for (final table in ['transactions', 'recurring_items']) {
        await _client
            .from(table)
            .update({'category': to})
            .eq('tenant_id', tenantId)
            .eq('type', kind.name)
            .eq('category', from);
      }
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }
}

final categorySettingsGatewayProvider = Provider<CategorySettingsGateway>(
  (ref) => SupabaseCategorySettingsGateway(ref.watch(supabaseClientProvider)),
  name: 'categorySettingsGateway',
);

/// One workspace setting's raw JSON. Online: fetched and cached to `kv_cache`;
/// offline or on an error: the last cached copy.
final categorySettingProvider = FutureProvider.family<Object?, String>((
  ref,
  key,
) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return null;
  ref.watch(syncEngineProvider.select((s) => s.lastSyncedAt));
  final store = ref.watch(kvCacheStoreProvider);

  if (ref.watch(isOnlineProvider)) {
    try {
      final value = await ref
          .read(categorySettingsGatewayProvider)
          .load(tenantId, key);
      await store.write(tenantId, key, jsonEncode(value));
      return value;
    } on Failure {
      // fall through to cache
    }
  }
  final cached = await store.read(tenantId, key);
  return cached == null ? null : jsonDecode(cached);
}, name: 'categorySetting');

/// The workspace's own income categories (expense ones: see
/// [customExpenseCategoriesProvider]).
final customIncomeCategoriesProvider = Provider<List<String>>(
  (ref) => customNames(
    ref.watch(categorySettingProvider(customCategoriesSettingKey)).value,
    CategoryKind.income,
  ),
  name: 'customIncomeCategories',
);

/// The names of a kind left out of the pickers.
final hiddenCategoriesProvider = Provider.family<Set<String>, CategoryKind>(
  (ref, kind) => hiddenNames(
    ref.watch(categorySettingProvider(hiddenCategoriesKey)).value,
    kind,
  ),
  name: 'hiddenCategories',
);

/// Subcategories left out of the pickers, by web group name.
final hiddenSubcategoriesProvider = Provider<Map<String, List<String>>>(
  (ref) => parseCustomSubcategories(
    ref.watch(categorySettingProvider(hiddenSubcategoriesKey)).value,
  ),
  name: 'hiddenSubcategories',
);
