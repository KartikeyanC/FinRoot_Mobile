import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/providers/providers.dart';
import '../domain/share_links.dart';
import '../domain/statement_ledger.dart';

/// R7. Statements are built on the phone from the account's own payments, as
/// on the web (src/hooks/useStatements.ts). Shared links need migration
/// 20261207140000 (the statement-shares bucket and statement_shares table);
/// until it is applied [StatementSharesMissing] is thrown and only Share PDF
/// shows.

const kShareBucket = 'statement-shares';

/// One shared link, as statement_shares keeps it.
class StatementShare {
  const StatementShare({
    required this.id,
    required this.accountId,
    required this.accountName,
    required this.periodFrom,
    required this.periodTo,
    required this.objectPath,
    required this.expiresAt,
    required this.createdAt,
  });

  factory StatementShare.fromRow(Map<String, dynamic> r) => StatementShare(
    id: r['id'] as String,
    accountId: r['account_id'] as String?,
    accountName: (r['account_name'] as String?) ?? '',
    periodFrom: r['period_from'] as String,
    periodTo: r['period_to'] as String,
    objectPath: r['object_path'] as String,
    expiresAt: DateTime.parse(r['expires_at'] as String),
    createdAt: DateTime.tryParse('${r['created_at']}') ?? DateTime.now(),
  );

  final String id;
  final String? accountId;
  final String accountName;
  final String periodFrom;
  final String periodTo;
  final String objectPath;
  final DateTime expiresAt;
  final DateTime createdAt;
}

/// statement_shares (or its bucket) isn't there yet.
class StatementSharesMissing implements Exception {
  const StatementSharesMissing();
}

/// The table is missing, by PostgREST's error code or message.
bool isSharesTableMissing({String? code, String? message}) =>
    const ['42P01', 'PGRST205', 'PGRST202'].contains(code) ||
    (message ?? '').contains('statement_shares');

/// The web-only account columns the statement header uses.
typedef StatementAccountMeta = ({
  String holder,
  String bank,
  String type,
  String last4,
});

abstract interface class StatementsGateway {
  /// Every payment touching [accountId] up to the end of [to] (local day),
  /// with `occurred_at` cut to the day as the person lived it (local time).
  Future<List<LedgerTxn>> fetchLedger(
    String tenantId,
    String accountId,
    String to,
  );

  /// Holder, bank, type and last 4 digits for the header; blanks when unknown.
  Future<StatementAccountMeta> accountMeta(String tenantId, String accountId);

  /// Every share row in [tenantId], newest first. Throws
  /// [StatementSharesMissing] before the migration.
  Future<List<StatementShare>> listShares(String tenantId);

  Future<void> upload(String path, Uint8List bytes);
  Future<String> signedUrl(String path, int seconds);
  Future<void> insertShare(Map<String, dynamic> row);
  Future<void> removeObjects(List<String> paths);
  Future<void> deleteShares(List<String> ids);
}

class SupabaseStatementsGateway implements StatementsGateway {
  SupabaseStatementsGateway(this._client);
  final SupabaseClient _client;

  Never _rethrow(Object error, StackTrace stack) {
    if (error is PostgrestException &&
        isSharesTableMissing(code: error.code, message: error.message)) {
      throw const StatementSharesMissing();
    }
    throw mapError(error, stack);
  }

  static String _localDay(String occurredAt) {
    final t = DateTime.tryParse(occurredAt);
    if (t == null) {
      return occurredAt.length > 10 ? occurredAt.substring(0, 10) : occurredAt;
    }
    // A bare date has no time zone: it is already the day.
    if (occurredAt.length <= 10) return isoDay(t);
    return isoDay(t.toLocal());
  }

  @override
  Future<List<LedgerTxn>> fetchLedger(
    String tenantId,
    String accountId,
    String to,
  ) async {
    try {
      final d = DateTime.parse(to);
      final end = DateTime(
        d.year,
        d.month,
        d.day,
        23,
        59,
        59,
        999,
      ).toUtc().toIso8601String();
      final out = <LedgerTxn>[];
      for (var page = 0; page < 100; page++) {
        final rows = await _client
            .from('transactions')
            .select(
              'id, type, amount, description, account_id, '
              'transfer_to_account_id, occurred_at, category',
            )
            .eq('tenant_id', tenantId)
            .or('account_id.eq.$accountId,transfer_to_account_id.eq.$accountId')
            .lte('occurred_at', end)
            .order('occurred_at', ascending: true)
            .order('id', ascending: true)
            .range(page * 1000, page * 1000 + 999);
        for (final r in rows) {
          out.add(
            LedgerTxn.fromJson({
              ...r,
              'amount': r['amount'] is num
                  ? r['amount']
                  : double.tryParse('${r['amount']}') ?? 0,
              'occurred_at': _localDay('${r['occurred_at']}'),
            }),
          );
        }
        if (rows.length < 1000) break;
      }
      return out;
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<StatementAccountMeta> accountMeta(
    String tenantId,
    String accountId,
  ) async {
    try {
      final row = await _client
          .from('accounts')
          .select('holder, bank, bank_custom, last4, type')
          .eq('id', accountId)
          .eq('tenant_id', tenantId)
          .maybeSingle();
      String s(String k) => (row?[k] as String?)?.trim() ?? '';
      return (
        holder: s('holder'),
        bank: s('bank') == 'Other' ? s('bank_custom') : s('bank'),
        type: s('type'),
        last4: s('last4'),
      );
    } on Object {
      return (holder: '', bank: '', type: '', last4: '');
    }
  }

  @override
  Future<List<StatementShare>> listShares(String tenantId) async {
    try {
      final rows = await _client
          .from('statement_shares')
          .select(
            'id, account_id, account_name, period_from, period_to, '
            'object_path, expires_at, created_at',
          )
          .eq('tenant_id', tenantId)
          .order('created_at', ascending: false);
      return [for (final r in rows) StatementShare.fromRow(r)];
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> upload(String path, Uint8List bytes) async {
    try {
      await _client.storage
          .from(kShareBucket)
          .uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(
              contentType: 'application/octet-stream',
            ),
          );
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<String> signedUrl(String path, int seconds) async {
    try {
      return await _client.storage
          .from(kShareBucket)
          .createSignedUrl(path, seconds);
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> insertShare(Map<String, dynamic> row) async {
    try {
      await _client.from('statement_shares').insert(row);
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> removeObjects(List<String> paths) async {
    try {
      await _client.storage.from(kShareBucket).remove(paths);
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> deleteShares(List<String> ids) async {
    try {
      await _client.from('statement_shares').delete().inFilter('id', ids);
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }
}

final statementsGatewayProvider = Provider<StatementsGateway>(
  (ref) => SupabaseStatementsGateway(ref.watch(supabaseClientProvider)),
  name: 'statementsGateway',
);
