import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../domain/bank_sync.dart';

/// A refusal from aa-connect in its own words. [code] is `QUOTA`,
/// `NOT_ACTIVE` or `PLAN_LIMIT` when the server sent one.
class AaRefused implements Exception {
  const AaRefused(this.message, {this.code, this.quota});
  final String message;
  final String? code;
  final AaQuota? quota;
  @override
  String toString() => message;
}

const _kUnreachable =
    "The bank sync service couldn't be reached. Try again in a moment.";

/// Bank sync (R9): the `aa-connect` edge function, plus the
/// `aa_connections` / `aa_holdings` tables and their RPCs.
abstract interface class BankSyncGateway {
  Future<bool> available();
  Future<List<AaConnection>> connections(String tenantId);
  Future<List<AaHolding>> holdings(String connectionId);
  Future<AaQuota?> quota(String tenantId);
  Future<int> planLimit(String tenantId, String key);
  Future<({String id, String url})> start({
    required String tenantId,
    required String mobile,
    required String label,
    required String trackFrom,
    required String refresh,
    required int refreshHour,
    String? replacesId,
  });
  Future<AaStatus?> check(String connectionId);
  Future<AaQuota?> refresh(String connectionId);
  Future<void> disconnect(String connectionId);
  Future<void> setConnection(
    String id, {
    required String label,
    required String trackFrom,
    required String refresh,
    required int refreshHour,
  });
  Future<void> requestRefund(String id);
}

final bankSyncGatewayProvider = Provider<BankSyncGateway>(
  (ref) => SupabaseBankSyncGateway(ref.watch(supabaseClientProvider)),
  name: 'bankSyncGateway',
);

class SupabaseBankSyncGateway implements BankSyncGateway {
  SupabaseBankSyncGateway(this._client);
  final SupabaseClient _client;

  List<Map<String, dynamic>> _rows(Object? data) => [
    if (data is List)
      for (final r in data)
        if (r is Map) Map<String, dynamic>.from(r),
  ];

  @override
  Future<bool> available() async {
    try {
      final res = await _client.functions
          .invoke(
            'aa-connect',
            method: HttpMethod.get,
            queryParameters: const {'ping': '1'},
          )
          .timeout(const Duration(seconds: 10));
      return res.status == 200 && isBankSyncLive(res.data);
    } on Object {
      // Offline, not deployed, no vendor keys, or not migrated: stays hidden.
      return false;
    }
  }

  @override
  Future<List<AaConnection>> connections(String tenantId) async {
    try {
      final data = await _client
          .from('aa_connections')
          .select(
            'id, tenant_id, user_id, mobile_last4, label, status, track_from, '
            'refresh, refresh_hour, last_synced_at, last_error, last_counts, '
            'created_at',
          )
          .eq('tenant_id', tenantId)
          .order('created_at', ascending: true);
      return _rows(data).map(AaConnection.fromJson).toList();
    } catch (e, s) {
      throw mapError(e, s);
    }
  }

  @override
  Future<List<AaHolding>> holdings(String connectionId) async {
    try {
      final data = await _client
          .from('aa_holdings')
          .select('connection_id, kind, name, isin, units, value')
          .eq('connection_id', connectionId)
          .order('value', ascending: false);
      return _rows(data).map(AaHolding.fromJson).toList();
    } catch (e, s) {
      throw mapError(e, s);
    }
  }

  @override
  Future<AaQuota?> quota(String tenantId) async {
    try {
      final data = await _client.rpc<dynamic>(
        'aa_refresh_quota',
        params: {'p_tenant_id': tenantId},
      );
      return AaQuota.fromJson(data);
    } on Object {
      return null;
    }
  }

  @override
  Future<int> planLimit(String tenantId, String key) async {
    try {
      final v = await _client.rpc<dynamic>(
        'plan_limit',
        params: {'p_tenant_id': tenantId, 'p_key': key},
      );
      return v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    } on Object {
      return 0;
    }
  }

  Future<Object?> _post(Map<String, Object?> body) async {
    try {
      final res = await _client.functions.invoke('aa-connect', body: body);
      return res.data;
    } on FunctionException catch (e) {
      if (e is FunctionsFetchException) throw NetworkFailure(cause: e);
      final d = e.details;
      final text = d is Map && d['error'] is String && e.status != 401
          ? d['error'] as String
          : e.status == 401
          ? 'Sign in again.'
          : _kUnreachable;
      throw AaRefused(
        text,
        code: d is Map && d['code'] is String ? d['code'] as String : null,
        quota: AaQuota.fromJson(d),
      );
    }
  }

  @override
  Future<({String id, String url})> start({
    required String tenantId,
    required String mobile,
    required String label,
    required String trackFrom,
    required String refresh,
    required int refreshHour,
    String? replacesId,
  }) async {
    final data = await _post({
      'action': 'start',
      'tenant_id': tenantId,
      'mobile': mobile,
      'label': label,
      'track_from': trackFrom,
      'refresh': refresh,
      'refresh_hour': refreshHour,
      'return_to': 'app',
      'replaces_id': ?replacesId,
    });
    final started = parseStart(data);
    if (started == null) throw const AaRefused(_kUnreachable);
    return started;
  }

  @override
  Future<AaStatus?> check(String connectionId) async => parseStatus(
    await _post({'action': 'check', 'connection_id': connectionId}),
  );

  @override
  Future<AaQuota?> refresh(String connectionId) async => AaQuota.fromJson(
    await _post({'action': 'refresh', 'connection_id': connectionId}),
  );

  @override
  Future<void> disconnect(String connectionId) async {
    await _post({'action': 'disconnect', 'connection_id': connectionId});
  }

  @override
  Future<void> setConnection(
    String id, {
    required String label,
    required String trackFrom,
    required String refresh,
    required int refreshHour,
  }) async {
    try {
      await _client.rpc<dynamic>(
        'aa_set_connection',
        params: {
          'p_id': id,
          'p_label': label,
          'p_track_from': trackFrom,
          'p_refresh': refresh,
          'p_refresh_hour': refreshHour,
        },
      );
    } on PostgrestException catch (e) {
      throw ValidationFailure(settingsErrorText(e.message), cause: e);
    } catch (e, s) {
      throw mapError(e, s);
    }
  }

  @override
  Future<void> requestRefund(String id) async {
    try {
      await _client.rpc<dynamic>(
        'aa_request_sync_refund',
        params: {'p_id': id},
      );
    } on PostgrestException catch (e) {
      throw ValidationFailure(refundErrorText(e.message), cause: e);
    } catch (e, s) {
      throw mapError(e, s);
    }
  }
}
