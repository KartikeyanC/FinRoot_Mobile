import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/providers/providers.dart';
import '../../transactions/data/transactions_repository.dart';

/// Confirms rows waiting in To review: `review_status = 'confirmed'` on the
/// server, then in the cache. A plain update under the existing `tx_update`
/// policy (admin or owner), the web's path too. It goes straight to the
/// server, not through the offline outbox, because the outbox's
/// `apply_transaction_mutation` only writes the fields it knows.
abstract interface class ReviewGateway {
  Future<void> confirm(String tenantId, List<String> ids);
}

class SupabaseReviewGateway implements ReviewGateway {
  SupabaseReviewGateway(this._client, this._repo);

  final SupabaseClient _client;
  final TransactionsRepository _repo;

  /// Ids per request: a long `in.(…)` list would overrun the URL.
  static const _chunk = 100;

  @override
  Future<void> confirm(String tenantId, List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      for (var i = 0; i < ids.length; i += _chunk) {
        final part = ids.sublist(i, (i + _chunk).clamp(0, ids.length));
        await _client
            .from('transactions')
            .update({'review_status': 'confirmed'})
            .eq('tenant_id', tenantId)
            .inFilter('id', part);
        await _repo.markConfirmed(part);
      }
    } catch (error, stack) {
      throw mapError(error, stack);
    }
  }
}

final reviewGatewayProvider = Provider<ReviewGateway>(
  (ref) => SupabaseReviewGateway(
    ref.watch(supabaseClientProvider),
    ref.watch(transactionsRepositoryProvider),
  ),
  name: 'reviewGateway',
);
