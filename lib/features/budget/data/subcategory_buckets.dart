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
import '../domain/custom_budgets.dart';
import '../domain/subcategory_buckets.dart';
import 'custom_budgets.dart' show customBudgetsProvider;

/// Subcategories given a jar of their own: `{group: {sub: bucket}}` in
/// `tenant_settings` under `subcategory_buckets`, the same row the web reads
/// and writes (`src/hooks/useCategoryBuckets.ts`). RLS: any member reads, an
/// admin or owner writes.
const subcategoryBucketsSettingKey = 'subcategory_buckets';

abstract interface class SubcategoryBucketsGateway {
  Future<SubcategoryBucketMap> load(String tenantId);
  Future<void> save(String tenantId, String? userId, SubcategoryBucketMap value);
}

class SupabaseSubcategoryBucketsGateway implements SubcategoryBucketsGateway {
  SupabaseSubcategoryBucketsGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<SubcategoryBucketMap> load(String tenantId) async {
    try {
      final row = await _client
          .from('tenant_settings')
          .select('value')
          .eq('tenant_id', tenantId)
          .eq('key', subcategoryBucketsSettingKey)
          .maybeSingle();
      return storedSubcategoryBuckets(row?['value']);
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<void> save(
    String tenantId,
    String? userId,
    SubcategoryBucketMap value,
  ) async {
    try {
      await _client.from('tenant_settings').upsert({
        'tenant_id': tenantId,
        'key': subcategoryBucketsSettingKey,
        'value': value,
        'updated_by': userId,
      }, onConflict: 'tenant_id,key');
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }
}

final subcategoryBucketsGatewayProvider = Provider<SubcategoryBucketsGateway>(
  (ref) => SupabaseSubcategoryBucketsGateway(ref.watch(supabaseClientProvider)),
  name: 'subcategoryBucketsGateway',
);

/// The workspace's choices. Online: fetched and cached to `kv_cache`; offline
/// or on an error: the last cached copy.
class SubcategoryBuckets extends AsyncNotifier<SubcategoryBucketMap> {
  @override
  Future<SubcategoryBucketMap> build() async {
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
            .read(subcategoryBucketsGatewayProvider)
            .load(tenantId);
        await store.write(
          tenantId,
          subcategoryBucketsSettingKey,
          jsonEncode(value),
        );
        return parseSubcategoryBuckets(value, customs);
      } on Failure {
        // fall through to cache
      }
    }
    final cached = await store.read(tenantId, subcategoryBucketsSettingKey);
    return cached == null
        ? const {}
        : parseSubcategoryBuckets(jsonDecode(cached), customs);
  }

  /// Counts [sub] of [category] in [bucket] for the whole workspace, past
  /// entries included; null makes it follow its category again. Needs a
  /// connection.
  Future<void> setBucket(String category, String sub, String? bucket) async {
    final tenantId = ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    if (!ref.read(isOnlineProvider)) {
      throw const ValidationFailure(
        'Connect to the internet to change where a subcategory counts.',
      );
    }
    // A first load still running would land after this and undo it on screen.
    try {
      await future;
    } on Object {
      // Nothing loaded, so nothing to undo.
    }
    final gateway = ref.read(subcategoryBucketsGatewayProvider);
    // Re-read first so a choice made on the web meanwhile is kept.
    final next = withSubcategoryBucket(
      await gateway.load(tenantId),
      subGroupFor(category),
      sub,
      bucket,
    );
    await gateway.save(tenantId, ref.read(currentUserIdProvider), next);
    await ref
        .read(kvCacheStoreProvider)
        .write(tenantId, subcategoryBucketsSettingKey, jsonEncode(next));
    state = AsyncData(
      parseSubcategoryBuckets(next, ref.read(customBudgetsProvider)),
    );
  }
}

final subcategoryBucketsProvider =
    AsyncNotifierProvider<SubcategoryBuckets, SubcategoryBucketMap>(
      SubcategoryBuckets.new,
      name: 'subcategoryBuckets',
    );
