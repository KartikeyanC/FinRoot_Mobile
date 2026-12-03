import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../../data/local/kv_cache_store.dart';
import '../../categories/data/category_settings.dart';
import '../../sync/application/sync_engine.dart';
import '../../workspace/application/workspace_providers.dart';
import '../domain/budget_buckets.dart';
import '../domain/custom_budgets.dart';
import 'custom_budgets.dart' show customBudgetsProvider;

/// Which budget jar each expense category counts in, where the workspace chose
/// something other than the default: `{category: bucket}` in `tenant_settings`
/// under `category_buckets`, the same row the web reads and writes
/// (`src/hooks/useCategoryBuckets.ts`). RLS: any member reads, an admin or
/// owner writes.
const categoryBucketsSettingKey = 'category_buckets';

abstract interface class CategoryBucketsGateway {
  Future<Map<String, String>> load(String tenantId);
  Future<void> save(String tenantId, String? userId, Map<String, String> value);
}

class SupabaseCategoryBucketsGateway implements CategoryBucketsGateway {
  SupabaseCategoryBucketsGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<Map<String, String>> load(String tenantId) async {
    try {
      final row = await _client
          .from('tenant_settings')
          .select('value')
          .eq('tenant_id', tenantId)
          .eq('key', categoryBucketsSettingKey)
          .maybeSingle();
      return storedCategoryBuckets(row?['value']);
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<void> save(
    String tenantId,
    String? userId,
    Map<String, String> value,
  ) async {
    try {
      await _client.from('tenant_settings').upsert({
        'tenant_id': tenantId,
        'key': categoryBucketsSettingKey,
        'value': value,
        'updated_by': userId,
      }, onConflict: 'tenant_id,key');
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }
}

final categoryBucketsGatewayProvider = Provider<CategoryBucketsGateway>(
  (ref) => SupabaseCategoryBucketsGateway(ref.watch(supabaseClientProvider)),
  name: 'categoryBucketsGateway',
);

/// The workspace's choices. Online: fetched and cached to `kv_cache`; offline
/// or on an error: the last cached copy.
class CategoryBuckets extends AsyncNotifier<Map<String, String>> {
  @override
  Future<Map<String, String>> build() async {
    final tenantId = ref.watch(currentTenantIdProvider);
    if (tenantId == null) return const {};
    ref.watch(syncEngineProvider.select((s) => s.lastSyncedAt));
    final store = ref.watch(kvCacheStoreProvider);
    final own = ref.watch(
      categorySettingProvider(customBudgetsSettingKey).future,
    );
    final online = ref.watch(isOnlineProvider);
    // Before anything is shown: without the workspace's own jars, what counts
    // in them would fall back to its default.
    final customs = parseCustomBudgets(await own);

    if (online) {
      try {
        final value = await ref
            .read(categoryBucketsGatewayProvider)
            .load(tenantId);
        await store.write(
          tenantId,
          categoryBucketsSettingKey,
          jsonEncode(value),
        );
        return parseCategoryBuckets(value, customs);
      } on Failure {
        // fall through to cache
      }
    }
    final cached = await store.read(tenantId, categoryBucketsSettingKey);
    return cached == null
        ? const {}
        : parseCategoryBuckets(jsonDecode(cached), customs);
  }

  /// Counts [category] in [bucket] for the whole workspace, past entries
  /// included. Needs a connection.
  Future<void> setBucket(String category, String bucket) async {
    final tenantId = ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    if (!ref.read(isOnlineProvider)) {
      throw const ValidationFailure(
        'Connect to the internet to change where a category counts.',
      );
    }
    // A first load still running would land after this and undo it on screen.
    try {
      await future;
    } on Object {
      // Nothing loaded, so nothing to undo.
    }
    final gateway = ref.read(categoryBucketsGatewayProvider);
    // Re-read first so a choice made on the web meanwhile is kept.
    final next = withCategoryBucket(
      await gateway.load(tenantId),
      category,
      bucket,
    );
    await gateway.save(tenantId, ref.read(currentUserIdProvider), next);
    await ref
        .read(kvCacheStoreProvider)
        .write(tenantId, categoryBucketsSettingKey, jsonEncode(next));
    state = AsyncData(
      parseCategoryBuckets(next, ref.read(customBudgetsProvider)),
    );
  }
}

final categoryBucketsProvider =
    AsyncNotifierProvider<CategoryBuckets, Map<String, String>>(
      CategoryBuckets.new,
      name: 'categoryBuckets',
    );
