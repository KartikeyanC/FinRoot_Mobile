import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/providers/providers.dart';
import '../domain/net_worth.dart';
import '../domain/net_worth_shares.dart';

/// `net_worth_entries` (manual asset/liability lines) and `net_worth_snapshots`
/// (the trend). Not cached — live PostgREST, like the web.
abstract interface class NetWorthGateway {
  Future<List<NetWorthEntry>> listEntries(String tenantId);

  /// Saves without the ownership share, and says so, while the database
  /// lacks the column (R6 migration not applied yet).
  Future<NetWorthSaved> addEntry(String tenantId, NetWorthDraft draft);
  Future<NetWorthSaved> updateEntry(
    String tenantId,
    String id,
    NetWorthDraft draft,
  );
  Future<void> deleteEntry(String tenantId, String id);

  Future<List<NetWorthPoint>> history(String tenantId);

  /// Upsert today's figures on `(tenant_id, captured_on)` so history
  /// accumulates just by opening the screen. Silent on failure.
  Future<void> recordSnapshot(
    String tenantId, {
    required double assets,
    required double liabilities,
  });
}

class SupabaseNetWorthGateway implements NetWorthGateway {
  SupabaseNetWorthGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<List<NetWorthEntry>> listEntries(String tenantId) async {
    try {
      final rows = await _client
          .from('net_worth_entries')
          .select()
          .eq('tenant_id', tenantId)
          .order('created_at', ascending: true);
      return [
        for (final r in rows as List)
          NetWorthEntry.fromRow(Map<String, dynamic>.from(r as Map)),
      ];
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  Map<String, dynamic> _body(NetWorthDraft d, {required bool withShare}) => {
    'kind': d.kind,
    'grp': d.group,
    'name': d.name.trim(),
    'amount': d.amount.amount.toDouble(),
    if (withShare) 'ownership_pct': d.share.toStringAsFixed(2),
  };

  @override
  Future<NetWorthSaved> addEntry(String tenantId, NetWorthDraft draft) {
    // 100 is the column's default: leaving it out keeps an older database
    // happy.
    final partial = draft.share != kFullShare;
    return _guard(
      draft,
      withShare: partial,
      (withShare) => _client.from('net_worth_entries').insert({
        'tenant_id': tenantId,
        ..._body(draft, withShare: withShare),
      }),
    );
  }

  @override
  Future<NetWorthSaved> updateEntry(
    String tenantId,
    String id,
    NetWorthDraft draft,
  ) => _guard(
    draft,
    withShare: true,
    (withShare) => _client
        .from('net_worth_entries')
        .update(_body(draft, withShare: withShare))
        .eq('id', id)
        .eq('tenant_id', tenantId),
  );

  Future<NetWorthSaved> _guard(
    NetWorthDraft draft,
    Future<Object?> Function(bool withShare) write, {
    required bool withShare,
  }) async {
    try {
      return await saveWithShareFallback(draft, write, withShare: withShare);
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<void> deleteEntry(String tenantId, String id) async {
    try {
      await _client
          .from('net_worth_entries')
          .delete()
          .eq('id', id)
          .eq('tenant_id', tenantId);
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<List<NetWorthPoint>> history(String tenantId) async {
    try {
      final rows = await _client
          .from('net_worth_snapshots')
          .select('captured_on, assets, liabilities, net_worth')
          .eq('tenant_id', tenantId)
          .order('captured_on', ascending: true);
      return [
        for (final r in rows as List)
          NetWorthPoint.fromRow(Map<String, dynamic>.from(r as Map)),
      ];
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<void> recordSnapshot(
    String tenantId, {
    required double assets,
    required double liabilities,
  }) async {
    if (assets == 0 && liabilities == 0) return;
    final now = DateTime.now();
    final capturedOn =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    try {
      await _client.from('net_worth_snapshots').upsert({
        'tenant_id': tenantId,
        'captured_on': capturedOn,
        'assets': assets,
        'liabilities': liabilities,
        'net_worth': assets - liabilities,
      }, onConflict: 'tenant_id,captured_on');
    } catch (_) {
      // Recording history must never interrupt the screen.
    }
  }
}

/// Runs [write] (with the share column when [withShare]); when the database
/// has no `ownership_pct` yet, once more without it. Says whether a share
/// other than 100 % was dropped on the way.
@visibleForTesting
Future<NetWorthSaved> saveWithShareFallback(
  NetWorthDraft draft,
  Future<Object?> Function(bool withShare) write, {
  required bool withShare,
}) async {
  try {
    await write(withShare);
    return NetWorthSaved.saved;
  } on PostgrestException catch (e) {
    if (!withShare || !isOwnershipMissing(code: e.code, message: e.message)) {
      rethrow;
    }
  }
  await write(false);
  return draft.share == kFullShare
      ? NetWorthSaved.saved
      : NetWorthSaved.savedAtFullShare;
}

final netWorthGatewayProvider = Provider<NetWorthGateway>(
  (ref) => SupabaseNetWorthGateway(ref.watch(supabaseClientProvider)),
  name: 'netWorthGateway',
);
