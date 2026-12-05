import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/providers/providers.dart';
import '../domain/card_alerts.dart';

/// `card_statements` / `email_route_status` are not in the database yet:
/// migration 20261205150000_card_mail.sql has not been applied. The Cards
/// screen hides card alerts and statements.
class CardMailMissing implements Exception {
  const CardMailMissing();

  @override
  String toString() => 'CardMailMissing';
}

/// A new forwarding address. The route's secret is never read: card alerts
/// arrive through FinRoot's own mail worker, which does not need it.
typedef NewEmailRoute = ({String routeId, String routeKey});

/// Card alerts by email (R5, 0.1.48) — live calls, not cached, like the
/// Refund Center: email-ingest's ping, the person's own forwarding addresses
/// and the statements email-ingest read from their mail.
abstract interface class CardAlertsGateway {
  /// The inbound mail domain when email-ingest can take mail, else null.
  Future<String?> ping();

  /// The caller's own active email addresses in [tenantId], newest first.
  /// Admins only (the server refuses viewers).
  Future<List<EmailRouteStatus>> routeStatus(String tenantId);

  Future<NewEmailRoute> createRoute(String tenantId);

  Future<void> revokeRoute(String routeId);

  /// The workspace's statements, newest first (at most 200).
  Future<List<CardStatement>> statements(String tenantId);

  /// Stamps `seen_at` on these statements (the only column the apps may set).
  Future<void> markSeen(List<String> ids);
}

class SupabaseCardAlertsGateway implements CardAlertsGateway {
  SupabaseCardAlertsGateway(this._client);
  final SupabaseClient _client;

  Never _rethrow(Object error, StackTrace stack) {
    if (error is PostgrestException &&
        isCardMailMissing(code: error.code, message: error.message)) {
      throw const CardMailMissing();
    }
    throw mapError(error, stack);
  }

  @override
  Future<String?> ping() async {
    try {
      final res = await _client.functions.invoke(
        'email-ingest',
        method: HttpMethod.get,
        queryParameters: const {'ping': '1'},
      );
      return res.status == 200 ? inboundDomainFromPing(res.data) : null;
    } on Object {
      // Offline, not deployed, or anything else: the feature stays hidden.
      return null;
    }
  }

  @override
  Future<List<EmailRouteStatus>> routeStatus(String tenantId) async {
    try {
      final res = await _client.rpc<dynamic>(
        'email_route_status',
        params: {'p_tenant_id': tenantId},
      );
      final rows = res is List ? res : const <dynamic>[];
      return [
        for (final r in rows)
          if (r is Map) EmailRouteStatus.fromRow(Map<String, dynamic>.from(r)),
      ];
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<NewEmailRoute> createRoute(String tenantId) async {
    try {
      final res = await _client.rpc<dynamic>(
        'create_ingest_route',
        params: {'p_tenant_id': tenantId, 'p_source': 'email'},
      );
      final first = res is List && res.isNotEmpty ? res.first : res;
      if (first is! Map) throw StateError('create_ingest_route: no row');
      // Only the id and key: the secret is dropped here, never kept.
      return (
        routeId: first['route_id'] as String,
        routeKey: first['route_key'] as String,
      );
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> revokeRoute(String routeId) async {
    try {
      await _client.rpc<dynamic>(
        'revoke_ingest_route',
        params: {'p_route_id': routeId},
      );
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<List<CardStatement>> statements(String tenantId) async {
    try {
      final rows = await _client
          .from('card_statements')
          .select()
          .eq('tenant_id', tenantId)
          .order('received_at', ascending: false)
          .limit(200);
      final out = <CardStatement>[];
      for (final r in rows) {
        try {
          out.add(CardStatement.fromRow(Map<String, dynamic>.from(r)));
        } on Object {
          // A row without a due date or issuer can't be shown; skip it.
        }
      }
      return out;
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> markSeen(List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      await _client
          .from('card_statements')
          .update({'seen_at': DateTime.now().toUtc().toIso8601String()})
          .inFilter('id', ids);
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }
}

final cardAlertsGatewayProvider = Provider<CardAlertsGateway>(
  (ref) => SupabaseCardAlertsGateway(ref.watch(supabaseClientProvider)),
  name: 'cardAlertsGateway',
);
