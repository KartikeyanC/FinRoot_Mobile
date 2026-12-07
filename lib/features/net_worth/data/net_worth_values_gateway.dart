import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../core/providers/providers.dart';
import '../domain/net_worth_shares.dart';

/// `net_worth_entry_values` is not in the database yet: the R6 migration
/// (20261207120000_net_worth_shares.sql) has not been applied. The history
/// shows a hint instead.
class NetWorthValuesMissing implements Exception {
  const NetWorthValuesMissing();

  String get message => kValuesNeedUpdate;

  @override
  String toString() => 'NetWorthValuesMissing';
}

/// R6 (Fold parity #42): what a manual net-worth item was worth over time.
/// A database trigger records a value whenever the item is added or its
/// amount changes; people can add a past value by hand. Live PostgREST, not
/// cached — the web's `useNetWorthValues`.
abstract interface class NetWorthValuesGateway {
  /// Newest first. Throws [NetWorthValuesMissing] when the table isn't there.
  Future<List<EntryValue>> list(String tenantId, String entryId);

  /// A value on a past day; the same day again replaces it.
  Future<void> add(
    String tenantId,
    String entryId, {
    required Money value,
    required DateTime asOf,
  });

  Future<void> remove(String tenantId, String id);
}

class SupabaseNetWorthValuesGateway implements NetWorthValuesGateway {
  SupabaseNetWorthValuesGateway(this._client);
  final SupabaseClient _client;

  static const _table = 'net_worth_entry_values';

  Never _rethrow(Object error, StackTrace stack) {
    if (error is PostgrestException &&
        isValuesMissing(code: error.code, message: error.message)) {
      throw const NetWorthValuesMissing();
    }
    throw mapError(error, stack);
  }

  @override
  Future<List<EntryValue>> list(String tenantId, String entryId) async {
    try {
      final rows = await _client
          .from(_table)
          .select('id, value, as_of')
          .eq('tenant_id', tenantId)
          .eq('entry_id', entryId)
          .order('as_of', ascending: false)
          .limit(500);
      return [
        for (final r in rows as List)
          EntryValue.fromRow(Map<String, dynamic>.from(r as Map)),
      ];
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> add(
    String tenantId,
    String entryId, {
    required Money value,
    required DateTime asOf,
  }) async {
    try {
      await _client.from(_table).upsert({
        'tenant_id': tenantId,
        'entry_id': entryId,
        'value': value.toStorageString(),
        'as_of': isoDate(asOf),
      }, onConflict: 'entry_id,as_of');
    } catch (error, stack) {
      _writeFailed(error, stack);
    }
  }

  @override
  Future<void> remove(String tenantId, String id) async {
    try {
      await _client
          .from(_table)
          .delete()
          .eq('id', id)
          .eq('tenant_id', tenantId);
    } catch (error, stack) {
      _writeFailed(error, stack);
    }
  }

  Never _writeFailed(Object error, StackTrace stack) {
    if (error is PostgrestException &&
        isValuesMissing(code: error.code, message: error.message)) {
      throw const ValidationFailure(kValuesNeedUpdate);
    }
    throw mapError(error, stack);
  }
}

final netWorthValuesGatewayProvider = Provider<NetWorthValuesGateway>(
  (ref) => SupabaseNetWorthValuesGateway(ref.watch(supabaseClientProvider)),
  name: 'netWorthValuesGateway',
);
