import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/providers/providers.dart';
import '../domain/freedom.dart';

/// The workspace's Freedom plan, in `tenant_settings` under `freedom_plan` —
/// the same row the web reads and writes (`src/lib/tenantSettings.ts`
/// registers the key). RLS: any member reads, an admin or owner writes.
abstract interface class FreedomPlanGateway {
  Future<FreedomPlan> load(String tenantId);
  Future<void> save(String tenantId, String? userId, FreedomPlan value);
}

const freedomPlanSettingKey = 'freedom_plan';

class SupabaseFreedomPlanGateway implements FreedomPlanGateway {
  SupabaseFreedomPlanGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<FreedomPlan> load(String tenantId) async {
    try {
      final row = await _client
          .from('tenant_settings')
          .select('value')
          .eq('tenant_id', tenantId)
          .eq('key', freedomPlanSettingKey)
          .maybeSingle();
      return FreedomPlan.fromJson(row?['value']);
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<void> save(String tenantId, String? userId, FreedomPlan value) async {
    try {
      await _client.from('tenant_settings').upsert({
        'tenant_id': tenantId,
        'key': freedomPlanSettingKey,
        'value': value.toJson(),
        'updated_by': userId,
      }, onConflict: 'tenant_id,key');
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }
}

final freedomPlanGatewayProvider = Provider<FreedomPlanGateway>(
  (ref) => SupabaseFreedomPlanGateway(ref.watch(supabaseClientProvider)),
  name: 'freedomPlanGateway',
);
