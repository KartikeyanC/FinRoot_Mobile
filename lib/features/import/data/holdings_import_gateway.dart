import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/providers/providers.dart';
import '../../investments/data/symbol_search_gateway.dart';
import '../domain/holdings_import.dart';

/// Saves imported holdings to `investments` — one upsert, as the web's
/// `upsertMany` does — and finds trading symbols for shares a file only
/// names. The rows come from `holdingToInvestmentRow`, whose ids are stable,
/// so importing a file again updates the holdings it made.
abstract interface class HoldingsImportGateway {
  Future<void> save(List<Map<String, dynamic>> rows);

  /// Listings for an ISIN or a company name; empty on any failure.
  Future<List<ShareHit>> findShare(String query);
}

class SupabaseHoldingsImportGateway implements HoldingsImportGateway {
  SupabaseHoldingsImportGateway(this._client, this._search);
  final SupabaseClient _client;
  final SymbolSearchGateway _search;

  @override
  Future<void> save(List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return;
    try {
      await _client.from('investments').upsert(rows);
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }

  @override
  Future<List<ShareHit>> findShare(String query) async => [
    for (final h in await _search.search(asset: 'stocks', query: query))
      (ticker: h.ticker, name: h.name),
  ];
}

final holdingsImportGatewayProvider = Provider<HoldingsImportGateway>(
  (ref) => SupabaseHoldingsImportGateway(
    ref.watch(supabaseClientProvider),
    ref.watch(symbolSearchGatewayProvider),
  ),
  name: 'holdingsImportGateway',
);
