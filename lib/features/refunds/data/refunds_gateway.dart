import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../domain/refunds.dart';

/// `refund_claims` / `refund_links` are not in the database yet: migration
/// 20261205140000 has not been applied. Screens hide the feature.
class RefundsMissing implements Exception {
  const RefundsMissing();

  String get message => kRefundsMissingMessage;

  @override
  String toString() => 'RefundsMissing';
}

/// Every claim and link in a workspace.
class RefundsData {
  const RefundsData({required this.claims, required this.links});

  final List<RefundClaim> claims;
  final List<RefundLink> links;
}

/// Refund Center (R5) — live PostgREST, not cached, like the web's
/// useRefunds and the phone's split dues. Claims are made by hand, so the
/// lists stay small.
abstract interface class RefundsGateway {
  Future<RefundsData> list(String tenantId);

  /// The claimed expenses and repayments by id, plus the money that came in
  /// since [incomeSince] (the candidates for "Match a payment").
  Future<({Map<String, RefundTxn> byId, List<RefundTxn> incomes})> txns(
    String tenantId,
    List<String> ids,
    DateTime? incomeSince,
  );

  Future<void> saveClaim(
    String tenantId, {
    String? id,
    required String expenseId,
    required double expectedAmount,
    String? person,
    String? groupName,
    String? note,
  });

  Future<void> closeClaim(String id, {required bool closed});

  Future<void> deleteClaim(String id);

  Future<void> link(
    String tenantId, {
    required RefundClaim claim,
    required String refundTxId,
    required double amount,
  });

  Future<void> unlink(String linkId);
}

class SupabaseRefundsGateway implements RefundsGateway {
  SupabaseRefundsGateway(this._client);
  final SupabaseClient _client;

  Never _rethrow(Object error, StackTrace stack) {
    if (error is PostgrestException) {
      if (isRefundsMissing(code: error.code, message: error.message)) {
        throw const RefundsMissing();
      }
      final plain = refundErrorMessage(error.message);
      if (plain != null) throw ValidationFailure(plain);
    }
    throw mapError(error, stack);
  }

  static double _round2(double n) => (n * 100).round() / 100;

  static RefundTxn _txn(Map<String, dynamic> r) => RefundTxn(
    id: r['id'] as String,
    type: r['type'] as String,
    amount: (r['amount'] as num).toDouble(),
    occurredAt: DateTime.parse(r['occurred_at'] as String),
    description: r['description'] as String?,
    category: r['category'] as String?,
  );

  @override
  Future<RefundsData> list(String tenantId) async {
    try {
      final results = await Future.wait([
        _client
            .from('refund_claims')
            .select()
            .eq('tenant_id', tenantId)
            .order('created_at', ascending: false)
            .limit(2000),
        _client.from('refund_links').select().eq('tenant_id', tenantId).limit(5000),
      ]);
      return RefundsData(
        claims: [
          for (final r in results[0] as List)
            RefundClaim.fromRow(Map<String, dynamic>.from(r as Map)),
        ],
        links: [
          for (final r in results[1] as List)
            RefundLink.fromRow(Map<String, dynamic>.from(r as Map)),
        ],
      );
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<({Map<String, RefundTxn> byId, List<RefundTxn> incomes})> txns(
    String tenantId,
    List<String> ids,
    DateTime? incomeSince,
  ) async {
    const cols = 'id, type, amount, occurred_at, description, category';
    try {
      final byId = <String, RefundTxn>{};
      for (var i = 0; i < ids.length; i += 150) {
        final rows = await _client
            .from('transactions')
            .select(cols)
            .eq('tenant_id', tenantId)
            .inFilter('id', ids.sublist(i, i + 150 > ids.length ? ids.length : i + 150));
        for (final r in rows as List) {
          final t = _txn(Map<String, dynamic>.from(r as Map));
          byId[t.id] = t;
        }
      }
      var incomes = const <RefundTxn>[];
      if (incomeSince != null) {
        final rows = await _client
            .from('transactions')
            .select(cols)
            .eq('tenant_id', tenantId)
            .eq('type', 'income')
            .gte('occurred_at', incomeSince.toUtc().toIso8601String())
            .order('occurred_at', ascending: true)
            .limit(1000);
        incomes = [
          for (final r in rows as List) _txn(Map<String, dynamic>.from(r as Map)),
        ];
      }
      return (byId: byId, incomes: incomes);
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> saveClaim(
    String tenantId, {
    String? id,
    required String expenseId,
    required double expectedAmount,
    String? person,
    String? groupName,
    String? note,
  }) async {
    String? clean(String? s) {
      final t = s?.trim() ?? '';
      return t.isEmpty ? null : t;
    }

    final row = {
      'expected_amount': _round2(expectedAmount),
      'person': clean(person),
      'group_name': clean(groupName),
      'note': clean(note),
    };
    try {
      if (id != null) {
        await _client.from('refund_claims').update(row).eq('id', id);
      } else {
        await _client.from('refund_claims').insert({
          ...row,
          'tenant_id': tenantId,
          'expense_id': expenseId,
        });
      }
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> closeClaim(String id, {required bool closed}) async {
    try {
      await _client
          .from('refund_claims')
          .update({
            'closed_at': closed ? DateTime.now().toUtc().toIso8601String() : null,
          })
          .eq('id', id);
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> deleteClaim(String id) async {
    try {
      await _client.from('refund_claims').delete().eq('id', id);
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> link(
    String tenantId, {
    required RefundClaim claim,
    required String refundTxId,
    required double amount,
  }) async {
    try {
      await _client.from('refund_links').insert({
        'tenant_id': tenantId,
        'claim_id': claim.id,
        'expense_id': claim.expenseId,
        'refund_tx_id': refundTxId,
        'amount': _round2(amount),
      });
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> unlink(String linkId) async {
    try {
      await _client.from('refund_links').delete().eq('id', linkId);
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }
}

final refundsGatewayProvider = Provider<RefundsGateway>(
  (ref) => SupabaseRefundsGateway(ref.watch(supabaseClientProvider)),
  name: 'refundsGateway',
);
