import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../domain/spaces.dart';

/// The Spaces tables aren't in the database yet (migration 20261207150000).
class SpacesMissing implements Exception {
  const SpacesMissing();
  @override
  String toString() => 'SpacesMissing';
}

/// Spaces (R8) — live PostgREST and RPCs, like the web's useSpaces. Every
/// write goes through a SECURITY DEFINER function that checks and audits it.
abstract interface class SpacesGateway {
  Future<List<Space>> list();
  Future<List<SpaceMemberTotals>> totals(String spaceId);
  Future<List<SpaceMonth>> history(String spaceId);
  Future<SpaceShare?> myShare(String spaceId);
  Future<String> create(String tenantId, String name);
  Future<String> join(String code, String tenantId);
  Future<void> setShare(String spaceId, SpaceShare share);
  Future<({String code, DateTime? expiresAt})> invite(
    String spaceId, {
    bool fresh = false,
  });
  Future<void> leave(String spaceId);
  Future<void> remove(String spaceId, String userId);
  Future<int> planLimit(String tenantId, String key);
}

final spacesGatewayProvider = Provider<SpacesGateway>(
  (ref) => SupabaseSpacesGateway(ref.watch(supabaseClientProvider)),
  name: 'spacesGateway',
);

class SupabaseSpacesGateway implements SpacesGateway {
  SupabaseSpacesGateway(this._client);
  final SupabaseClient _client;

  Never _rethrow(Object error, StackTrace stack) {
    if (error is PostgrestException) {
      if (isSpacesMissing(code: error.code, message: error.message)) {
        throw const SpacesMissing();
      }
      throw ValidationFailure(spaceErrorText(error.message));
    }
    throw mapError(error, stack);
  }

  List<Map<String, dynamic>> _rows(Object? data) => [
    if (data is List)
      for (final r in data)
        if (r is Map) Map<String, dynamic>.from(r),
  ];

  @override
  Future<List<Space>> list() async {
    try {
      final data = await _client
          .from('spaces')
          .select('id, name, owner_id, created_at')
          .order('created_at', ascending: true);
      return _rows(data).map(Space.fromJson).toList();
    } catch (e, s) {
      _rethrow(e, s);
    }
  }

  @override
  Future<List<SpaceMemberTotals>> totals(String spaceId) async {
    try {
      final data = await _client.rpc<dynamic>(
        'space_totals',
        params: {'p_space_id': spaceId},
      );
      return _rows(data).map(SpaceMemberTotals.fromJson).toList();
    } catch (e, s) {
      _rethrow(e, s);
    }
  }

  @override
  Future<List<SpaceMonth>> history(String spaceId) async {
    try {
      final data = await _client.rpc<dynamic>(
        'space_history',
        params: {'p_space_id': spaceId},
      );
      return _rows(data).map(SpaceMonth.fromJson).toList().reversed.toList();
    } catch (e, s) {
      _rethrow(e, s);
    }
  }

  @override
  Future<SpaceShare?> myShare(String spaceId) async {
    try {
      final data = await _client
          .from('space_shares')
          .select('tenant_id, share_net_worth, share_spending, share_income')
          .eq('space_id', spaceId);
      final rows = _rows(data);
      if (rows.isEmpty) return null;
      final r = rows.first;
      return SpaceShare(
        tenantId: '${r['tenant_id']}',
        netWorth: r['share_net_worth'] == true,
        spending: r['share_spending'] == true,
        income: r['share_income'] == true,
      );
    } catch (e, s) {
      _rethrow(e, s);
    }
  }

  @override
  Future<String> create(String tenantId, String name) async {
    try {
      final id = await _client.rpc<dynamic>(
        'create_space',
        params: {'p_tenant_id': tenantId, 'p_name': name},
      );
      return '$id';
    } catch (e, s) {
      _rethrow(e, s);
    }
  }

  @override
  Future<String> join(String code, String tenantId) async {
    try {
      final id = await _client.rpc<dynamic>(
        'join_space',
        params: {'p_code': code, 'p_tenant_id': tenantId},
      );
      return '$id';
    } catch (e, s) {
      _rethrow(e, s);
    }
  }

  @override
  Future<void> setShare(String spaceId, SpaceShare share) async {
    try {
      await _client.rpc<dynamic>(
        'set_space_share',
        params: {
          'p_space_id': spaceId,
          'p_tenant_id': share.tenantId,
          'p_net_worth': share.netWorth,
          'p_spending': share.spending,
          'p_income': share.income,
        },
      );
    } catch (e, s) {
      _rethrow(e, s);
    }
  }

  @override
  Future<({String code, DateTime? expiresAt})> invite(
    String spaceId, {
    bool fresh = false,
  }) async {
    try {
      final data = await _client.rpc<dynamic>(
        'space_invite',
        params: {'p_space_id': spaceId, 'p_new': fresh},
      );
      final rows = _rows(data);
      final r = rows.isNotEmpty
          ? rows.first
          : (data is Map ? Map<String, dynamic>.from(data) : const <String, dynamic>{});
      final code = r['code'];
      if (code is! String) throw const ValidationFailure("Couldn't make a code.");
      final until = r['expires_at'];
      return (
        code: code,
        expiresAt: until is String ? DateTime.tryParse(until)?.toLocal() : null,
      );
    } catch (e, s) {
      if (e is ValidationFailure) rethrow;
      _rethrow(e, s);
    }
  }

  @override
  Future<void> leave(String spaceId) async {
    try {
      await _client.rpc<dynamic>('leave_space', params: {'p_space_id': spaceId});
    } catch (e, s) {
      _rethrow(e, s);
    }
  }

  @override
  Future<void> remove(String spaceId, String userId) async {
    try {
      await _client.rpc<dynamic>(
        'remove_space_member',
        params: {'p_space_id': spaceId, 'p_user_id': userId},
      );
    } catch (e, s) {
      _rethrow(e, s);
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
}
