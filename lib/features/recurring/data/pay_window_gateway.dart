import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/providers/providers.dart';
import '../domain/pay_window.dart';

/// The workspace's recurring pay window, in `tenant_settings` under
/// `recurring_pay_window` — the same row the web reads and writes
/// (`src/lib/tenantSettings.ts` registers the key). RLS: any member reads,
/// an admin or owner writes.
abstract interface class PayWindowGateway {
  Future<RecurringPayWindow> load(String tenantId);
  Future<void> save(String tenantId, String? userId, RecurringPayWindow value);
}

const payWindowSettingKey = 'recurring_pay_window';

class SupabasePayWindowGateway implements PayWindowGateway {
  SupabasePayWindowGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<RecurringPayWindow> load(String tenantId) async {
    try {
      final row = await _client
          .from('tenant_settings')
          .select('value')
          .eq('tenant_id', tenantId)
          .eq('key', payWindowSettingKey)
          .maybeSingle();
      return RecurringPayWindow.fromJson(row?['value']);
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<void> save(
    String tenantId,
    String? userId,
    RecurringPayWindow value,
  ) async {
    try {
      await _client.from('tenant_settings').upsert({
        'tenant_id': tenantId,
        'key': payWindowSettingKey,
        'value': value.toJson(),
        'updated_by': userId,
      }, onConflict: 'tenant_id,key');
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }
}

final payWindowGatewayProvider = Provider<PayWindowGateway>(
  (ref) => SupabasePayWindowGateway(ref.watch(supabaseClientProvider)),
  name: 'payWindowGateway',
);
