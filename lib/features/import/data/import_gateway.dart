import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/providers/providers.dart';
import '../domain/import_rows.dart';

/// How an import went: rows written, and rows the database already had.
class ImportOutcome {
  const ImportOutcome({required this.inserted, required this.attempted});
  final int inserted;
  final int attempted;
  int get skipped => attempted - inserted;
}

/// Writes imported rows exactly as the web does
/// (`src/hooks/useImportTransactions.ts`): one upsert on
/// `(tenant_id, import_hash)` with duplicates ignored, so a statement
/// imported twice — on either device — is stored once.
abstract class ImportGateway {
  Future<ImportOutcome> importRows({
    required String tenantId,
    required String userId,
    required List<ImportRow> rows,
  });
}

class SupabaseImportGateway implements ImportGateway {
  SupabaseImportGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<ImportOutcome> importRows({
    required String tenantId,
    required String userId,
    required List<ImportRow> rows,
  }) async {
    if (rows.isEmpty) return const ImportOutcome(inserted: 0, attempted: 0);
    final payload = [
      for (final r in rows)
        {
          'user_id': userId,
          'tenant_id': tenantId,
          'type': r.type,
          'amount': r.amount.toStringAsFixed(2),
          'currency': r.currency,
          'category': r.category,
          'description': r.description.isEmpty ? null : r.description,
          'occurred_at': r.occurredAt,
          'import_hash': r.importHash,
          // Imported rows wait in To review (R3).
          'review_status': 'pending',
        },
    ];
    try {
      List<dynamic> written;
      try {
        written = await _upsert(payload);
      } on PostgrestException catch (e) {
        if (!isMissingReviewColumn(e)) rethrow;
        // Migration 20261205120000 not applied yet: save them confirmed.
        written = await _upsert([
          for (final row in payload) {...row}..remove('review_status'),
        ]);
      }
      return ImportOutcome(inserted: written.length, attempted: rows.length);
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  Future<List<dynamic>> _upsert(List<Map<String, Object?>> payload) => _client
      .from('transactions')
      .upsert(
        payload,
        onConflict: 'tenant_id,import_hash',
        ignoreDuplicates: true,
      )
      .select('id');
}

/// The server refused a write because `review_status` does not exist on
/// `transactions` yet: PostgREST's PGRST204 or Postgres's 42703, or any
/// message naming the column (the web's `isMissingArchivedColumn` pattern).
bool isMissingReviewColumn(PostgrestException e) {
  final text = '${e.message} ${e.details ?? ''} ${e.hint ?? ''}';
  if (text.toLowerCase().contains('review_status')) return true;
  return (e.code == 'PGRST204' || e.code == '42703') &&
      text.toLowerCase().contains('review');
}

final importGatewayProvider = Provider<ImportGateway>(
  (ref) => SupabaseImportGateway(ref.watch(supabaseClientProvider)),
  name: 'importGateway',
);
